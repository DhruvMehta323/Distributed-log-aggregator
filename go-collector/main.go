package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/go-redis/redis/v8"
	"github.com/gorilla/mux"
	_ "github.com/lib/pq"
)

// LogEntry represents a single log message from a microservice
// This structure must match the Rust agent's LogEntry struct
type LogEntry struct {
	ID          string                 `json:"id"`
	Timestamp   string                 `json:"timestamp"`
	Level       string                 `json:"level"`
	ServiceName string                 `json:"service_name"`
	Host        string                 `json:"host"`
	Message     string                 `json:"message"`
	Metadata    map[string]interface{} `json:"metadata"`
}

// Collector is the main structure that manages log collection
type Collector struct {
	// Redis client for subscribing to log streams
	redisClient *redis.Client
	// PostgreSQL database connection for persistent storage
	db *sql.DB
	// Channel name to subscribe to in Redis
	channel string
	// Context for graceful shutdown
	ctx context.Context
	// Cancel function to trigger shutdown
	cancel context.CancelFunc
	// WaitGroup to wait for all goroutines to finish
	wg sync.WaitGroup
	// Atomic counter for total logs processed (thread-safe)
	logsProcessed uint64
	// Atomic counter for logs successfully stored in DB
	logsStored uint64
	// Atomic counter for failed log processing attempts
	logsFailed uint64
	// Buffer channel for batching logs before DB insertion
	logBuffer chan LogEntry
	// Size of batches to insert into DB at once
	batchSize int
}

// NewCollector creates a new collector instance and initializes connections
func NewCollector(redisURL, postgresURL, channel string, batchSize int) (*Collector, error) {
	// Parse Redis connection string
	opt, err := redis.ParseURL(redisURL)
	if err != nil {
		return nil, fmt.Errorf("failed to parse Redis URL: %w", err)
	}

	// Create Redis client
	redisClient := redis.NewClient(opt)

	// Test Redis connection
	ctx := context.Background()
	if err := redisClient.Ping(ctx).Err(); err != nil {
		return nil, fmt.Errorf("failed to connect to Redis: %w", err)
	}
	log.Println("✓ Connected to Redis successfully")

	// Connect to PostgreSQL
	db, err := sql.Open("postgres", postgresURL)
	if err != nil {
		return nil, fmt.Errorf("failed to open database: %w", err)
	}

	// Configure connection pool for high concurrency
	db.SetMaxOpenConns(25)                 // Maximum number of open connections
	db.SetMaxIdleConns(10)                 // Maximum number of idle connections
	db.SetConnMaxLifetime(5 * time.Minute) // Connection lifetime

	// Test database connection
	if err := db.Ping(); err != nil {
		return nil, fmt.Errorf("failed to ping database: %w", err)
	}
	log.Println("✓ Connected to PostgreSQL successfully")

	// Create logs table if it doesn't exist
	if err := createLogsTable(db); err != nil {
		return nil, fmt.Errorf("failed to create logs table: %w", err)
	}

	// Create context for managing goroutine lifecycles
	ctx, cancel := context.WithCancel(context.Background())

	return &Collector{
		redisClient:   redisClient,
		db:            db,
		channel:       channel,
		ctx:           ctx,
		cancel:        cancel,
		logsProcessed: 0,
		logsStored:    0,
		logsFailed:    0,
		logBuffer:     make(chan LogEntry, batchSize*10), // 10x buffer for burst handling
		batchSize:     batchSize,
	}, nil
}

// createLogsTable creates the logs table in PostgreSQL with appropriate indexes
func createLogsTable(db *sql.DB) error {
	query := `
	CREATE TABLE IF NOT EXISTS logs (
		id VARCHAR(255) PRIMARY KEY,
		timestamp TIMESTAMP NOT NULL,
		level VARCHAR(50) NOT NULL,
		service_name VARCHAR(255) NOT NULL,
		host VARCHAR(255) NOT NULL,
		message TEXT NOT NULL,
		metadata JSONB,
		created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
	);

	-- Create indexes for common query patterns
	CREATE INDEX IF NOT EXISTS idx_logs_timestamp ON logs(timestamp DESC);
	CREATE INDEX IF NOT EXISTS idx_logs_service ON logs(service_name);
	CREATE INDEX IF NOT EXISTS idx_logs_level ON logs(level);
	CREATE INDEX IF NOT EXISTS idx_logs_host ON logs(host);
	`

	_, err := db.Exec(query)
	if err != nil {
		return err
	}

	log.Println("✓ Logs table ready")
	return nil
}

// Start begins the log collection process with multiple worker goroutines
func (c *Collector) Start(numWorkers int) error {
	log.Printf("Starting collector with %d workers...\n", numWorkers)

	// Start batch writer goroutine - this handles DB insertions
	c.wg.Add(1)
	go c.batchWriter()

	// Start multiple subscriber workers for high concurrency
	// Each worker maintains its own Redis subscription
	for i := 0; i < numWorkers; i++ {
		c.wg.Add(1)
		workerID := i
		go c.subscribeWorker(workerID)
	}

	log.Println("✓ All workers started successfully")
	return nil
}

// subscribeWorker is a goroutine that subscribes to Redis and processes logs
func (c *Collector) subscribeWorker(workerID int) {
	defer c.wg.Done()

	log.Printf("Worker %d: Subscribing to channel '%s'\n", workerID, c.channel)

	// Create a new pubsub connection for this worker
	pubsub := c.redisClient.Subscribe(c.ctx, c.channel)
	defer pubsub.Close()

	// Get the channel to receive messages
	ch := pubsub.Channel()

	// Process messages until context is cancelled
	for {
		select {
		case <-c.ctx.Done():
			log.Printf("Worker %d: Shutting down\n", workerID)
			return
		case msg, ok := <-ch:
			if !ok {
				log.Printf("Worker %d: Channel closed\n", workerID)
				return
			}

			// Process the received log message
			c.processLog(workerID, msg.Payload)
		}
	}
}

// processLog deserializes and queues a log entry for database insertion
func (c *Collector) processLog(workerID int, payload string) {
	// Increment processed counter (thread-safe)
	atomic.AddUint64(&c.logsProcessed, 1)

	// Deserialize JSON payload into LogEntry struct
	var entry LogEntry
	if err := json.Unmarshal([]byte(payload), &entry); err != nil {
		log.Printf("Worker %d: Failed to unmarshal log: %v\n", workerID, err)
		atomic.AddUint64(&c.logsFailed, 1)
		return
	}

	// Send to buffer channel for batch processing
	// This is non-blocking if buffer has space
	select {
	case c.logBuffer <- entry:
		// Successfully buffered
	default:
		// Buffer is full - this indicates backpressure
		log.Printf("Worker %d: Log buffer full, dropping log %s\n", workerID, entry.ID)
		atomic.AddUint64(&c.logsFailed, 1)
	}
}

// batchWriter collects logs from buffer and inserts them in batches
func (c *Collector) batchWriter() {
	defer c.wg.Done()

	// Create a ticker to force batch writes every second
	// This ensures logs don't sit in buffer too long
	ticker := time.NewTicker(1 * time.Second)
	defer ticker.Stop()

	batch := make([]LogEntry, 0, c.batchSize)

	for {
		select {
		case <-c.ctx.Done():
			// Flush remaining logs before shutdown
			if len(batch) > 0 {
				c.insertBatch(batch)
			}
			log.Println("Batch writer: Shutting down")
			return

		case entry := <-c.logBuffer:
			// Add log to current batch
			batch = append(batch, entry)

			// If batch is full, write it immediately
			if len(batch) >= c.batchSize {
				c.insertBatch(batch)
				batch = make([]LogEntry, 0, c.batchSize)
			}

		case <-ticker.C:
			// Periodic flush - write whatever we have
			if len(batch) > 0 {
				c.insertBatch(batch)
				batch = make([]LogEntry, 0, c.batchSize)
			}
		}
	}
}

// insertBatch performs a bulk insert of logs into PostgreSQL
func (c *Collector) insertBatch(logs []LogEntry) {
	if len(logs) == 0 {
		return
	}

	// Begin a database transaction for atomicity
	tx, err := c.db.BeginTx(c.ctx, nil)
	if err != nil {
		log.Printf("Failed to begin transaction: %v\n", err)
		atomic.AddUint64(&c.logsFailed, uint64(len(logs)))
		return
	}

	// Prepare insert statement
	stmt, err := tx.Prepare(`
		INSERT INTO logs (id, timestamp, level, service_name, host, message, metadata)
		VALUES ($1, $2, $3, $4, $5, $6, $7)
		ON CONFLICT (id) DO NOTHING
	`)
	if err != nil {
		tx.Rollback()
		log.Printf("Failed to prepare statement: %v\n", err)
		atomic.AddUint64(&c.logsFailed, uint64(len(logs)))
		return
	}
	defer stmt.Close()

	// Insert each log in the batch
	successCount := 0
	for _, entry := range logs {
		// Parse timestamp
		timestamp, err := time.Parse(time.RFC3339, entry.Timestamp)
		if err != nil {
			log.Printf("Failed to parse timestamp for log %s: %v\n", entry.ID, err)
			continue
		}

		// Serialize metadata to JSON
		var metadataJSON []byte
		if entry.Metadata != nil {
			metadataJSON, err = json.Marshal(entry.Metadata)
			if err != nil {
				log.Printf("Failed to marshal metadata for log %s: %v\n", entry.ID, err)
				continue
			}
		}

		// Execute insert
		_, err = stmt.Exec(
			entry.ID,
			timestamp,
			entry.Level,
			entry.ServiceName,
			entry.Host,
			entry.Message,
			metadataJSON,
		)
		if err != nil {
			log.Printf("Failed to insert log %s: %v\n", entry.ID, err)
			continue
		}
		successCount++
	}

	// Commit transaction
	if err := tx.Commit(); err != nil {
		log.Printf("Failed to commit transaction: %v\n", err)
		atomic.AddUint64(&c.logsFailed, uint64(len(logs)))
		return
	}

	// Update counters
	atomic.AddUint64(&c.logsStored, uint64(successCount))
	failedCount := len(logs) - successCount
	if failedCount > 0 {
		atomic.AddUint64(&c.logsFailed, uint64(failedCount))
	}

	log.Printf("Inserted batch: %d successful, %d failed\n", successCount, failedCount)
}

// GetStats returns current processing statistics
func (c *Collector) GetStats() map[string]uint64 {
	return map[string]uint64{
		"logs_processed": atomic.LoadUint64(&c.logsProcessed),
		"logs_stored":    atomic.LoadUint64(&c.logsStored),
		"logs_failed":    atomic.LoadUint64(&c.logsFailed),
		"buffer_size":    uint64(len(c.logBuffer)),
	}
}

// Shutdown gracefully stops the collector
func (c *Collector) Shutdown() {
	log.Println("Initiating graceful shutdown...")

	// Cancel context to signal all goroutines to stop
	c.cancel()

	// Wait for all workers to finish
	c.wg.Wait()

	// Close connections
	c.redisClient.Close()
	c.db.Close()

	log.Println("✓ Shutdown complete")
}

// setupHTTPServer creates an HTTP server for health checks and metrics
func setupHTTPServer(collector *Collector) *http.Server {
	router := mux.NewRouter()

	// Health check endpoint
	router.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		json.NewEncoder(w).Encode(map[string]string{
			"status": "healthy",
		})
	}).Methods("GET")

	// Metrics endpoint - returns processing statistics
	router.HandleFunc("/metrics", func(w http.ResponseWriter, r *http.Request) {
		stats := collector.GetStats()
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(stats)
	}).Methods("GET")

	// Recent logs endpoint - queries last 100 logs from DB
	router.HandleFunc("/logs/recent", func(w http.ResponseWriter, r *http.Request) {
		rows, err := collector.db.Query(`
			SELECT id, timestamp, level, service_name, host, message
			FROM logs
			ORDER BY timestamp DESC
			LIMIT 100
		`)
		if err != nil {
			http.Error(w, err.Error(), http.StatusInternalServerError)
			return
		}
		defer rows.Close()

		var logs []map[string]interface{}
		for rows.Next() {
			var id, level, serviceName, host, message string
			var timestamp time.Time

			if err := rows.Scan(&id, &timestamp, &level, &serviceName, &host, &message); err != nil {
				continue
			}

			logs = append(logs, map[string]interface{}{
				"id":           id,
				"timestamp":    timestamp,
				"level":        level,
				"service_name": serviceName,
				"host":         host,
				"message":      message,
			})
		}

		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(logs)
	}).Methods("GET")

	server := &http.Server{
		Addr:         ":8080",
		Handler:      router,
		ReadTimeout:  10 * time.Second,
		WriteTimeout: 10 * time.Second,
	}

	return server
}

func main() {
	// Read configuration from environment variables with defaults
	redisURL := getEnv("REDIS_URL", "redis://localhost:6379/0")
	postgresURL := getEnv("POSTGRES_URL", "postgres://postgres:postgres@localhost:5432/logs?sslmode=disable")
	channel := getEnv("REDIS_CHANNEL", "log-stream")
	numWorkers := 5  // Number of concurrent Redis subscribers
	batchSize := 50  // Number of logs to batch before DB insert

	// Create collector instance
	collector, err := NewCollector(redisURL, postgresURL, channel, batchSize)
	if err != nil {
		log.Fatalf("Failed to create collector: %v", err)
	}

	// Start log collection
	if err := collector.Start(numWorkers); err != nil {
		log.Fatalf("Failed to start collector: %v", err)
	}

	// Start HTTP server for monitoring
	httpServer := setupHTTPServer(collector)
	go func() {
		log.Println("HTTP server listening on :8080")
		if err := httpServer.ListenAndServe(); err != http.ErrServerClosed {
			log.Printf("HTTP server error: %v\n", err)
		}
	}()

	// Print stats every 10 seconds
	statsTicker := time.NewTicker(10 * time.Second)
	go func() {
		for range statsTicker.C {
			stats := collector.GetStats()
			log.Printf("📊 Stats - Processed: %d | Stored: %d | Failed: %d | Buffer: %d\n",
				stats["logs_processed"],
				stats["logs_stored"],
				stats["logs_failed"],
				stats["buffer_size"],
			)
		}
	}()

	// Wait for interrupt signal for graceful shutdown
	sigChan := make(chan os.Signal, 1)
	signal.Notify(sigChan, os.Interrupt, syscall.SIGTERM)
	<-sigChan

	// Cleanup
	statsTicker.Stop()
	httpServer.Shutdown(context.Background())
	collector.Shutdown()
}

// getEnv retrieves environment variable or returns default value
func getEnv(key, defaultValue string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return defaultValue
}