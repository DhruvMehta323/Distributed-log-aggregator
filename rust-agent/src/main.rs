use rand::Rng;
use anyhow::Result;
use chrono::Utc;
use clap::Parser;
use redis::AsyncCommands;
use serde::{Deserialize, Serialize};
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::Semaphore;
use tracing::{error, info, warn};
use uuid::Uuid;

/// Represents a single log entry that will be sent to the central collector
#[derive(Debug, Serialize, Deserialize, Clone)]
struct LogEntry {
    /// Unique identifier for this log entry
    id: String,
    /// Timestamp when the log was generated (ISO 8601 format)
    timestamp: String,
    /// Severity level: DEBUG, INFO, WARN, ERROR, CRITICAL
    level: String,
    /// Name of the microservice that generated this log
    service_name: String,
    /// Hostname or pod name where the service is running
    host: String,
    /// The actual log message content
    message: String,
    /// Optional metadata as JSON (e.g., user_id, request_id, etc.)
    metadata: Option<serde_json::Value>,
}

/// Command-line arguments for the log agent
#[derive(Parser, Debug)]
#[command(author, version, about, long_about = None)]
struct Args {
    /// Name of this microservice
    #[arg(short, long, default_value = "default-service")]
    service_name: String,

    /// Redis connection URL
    #[arg(short, long, default_value = "redis://localhost:6379")]
    redis_url: String,

    /// Redis channel name to publish logs to
    #[arg(short, long, default_value = "log-stream")]
    channel: String,

    /// Number of logs to generate per second (for demo purposes)
    #[arg(short, long, default_value = "10")]
    logs_per_second: u64,
}

/// Main log agent structure that handles log generation and publishing
struct LogAgent {
    /// Service name for this agent
    service_name: String,
    /// Redis connection manager for reliable publishing
    redis_client: redis::aio::ConnectionManager,
    /// Channel name in Redis to publish to
    channel: String,
    /// Hostname of this machine
    hostname: String,
    /// Semaphore to limit concurrent Redis operations
    semaphore: Arc<Semaphore>,
}

impl LogAgent {
    /// Creates a new LogAgent instance and connects to Redis
    async fn new(service_name: String, redis_url: String, channel: String) -> Result<Self> {
        info!("Connecting to Redis at {}", redis_url);
        
        // Create Redis client with connection pooling
        let client = redis::Client::open(redis_url)?;
        let redis_client = redis::aio::ConnectionManager::new(client).await?;
        
        // Get hostname for identifying where logs come from
        let hostname = hostname::get()
            .unwrap_or_else(|_| "unknown-host".into())
            .to_string_lossy()
            .to_string();

        // Limit concurrent Redis operations to prevent overwhelming the connection
        let semaphore = Arc::new(Semaphore::new(100));

        info!("Log agent initialized for service: {}", service_name);
        
        Ok(Self {
            service_name,
            redis_client,
            channel,
            hostname,
            semaphore,
        })
    }

    /// Generates a realistic log entry with random severity and message
    fn generate_log(&self) -> LogEntry {
        // Randomly select log level to simulate real-world scenarios
        // let levels = ["DEBUG", "INFO", "WARN", "ERROR"];
        // let level = levels[rand::random::<usize>() % levels.len()].to_string();
        
        let levels = ["INFO", "WARN", "ERROR", "DEBUG"];
        let mut rng = rand::thread_rng();
        let level = levels[rng.gen_range(0..levels.len())].to_string();
        // Generate contextual messages based on log level
        let message = match level.as_str() {
            "DEBUG" => format!("Processing request with correlation_id: {}", Uuid::new_v4()),
            "INFO" => "User authentication successful".to_string(),
            "WARN" => "Cache miss, falling back to database query".to_string(),
            "ERROR" => "Failed to connect to downstream service, retrying...".to_string(),
            _ => "Unknown event occurred".to_string(),
        };

        // Add metadata that might be useful for debugging
        let metadata = serde_json::json!({
            "request_id": Uuid::new_v4().to_string(),
            "user_id": format!("user_{}", rand::random::<u32>() % 1000),
            "endpoint": "/api/v1/users",
            "response_time_ms": rand::random::<u32>() % 500,
        });

        LogEntry {
            id: Uuid::new_v4().to_string(),
            timestamp: Utc::now().to_rfc3339(),
            level,
            service_name: self.service_name.clone(),
            host: self.hostname.clone(),
            message,
            metadata: Some(metadata),
        }
    }

    /// Publishes a log entry to Redis with error handling and retries
    async fn publish_log(&mut self, log: LogEntry) -> Result<()> {
        // Acquire semaphore permit to limit concurrent operations
        let _permit = self.semaphore.clone().acquire_owned().await?;

        // Serialize log to JSON
        let payload = serde_json::to_string(&log)?;

        // Attempt to publish with retry logic
        let mut retries = 3;
        while retries > 0 {
            match self.redis_client.publish::<_, _, i32>(&self.channel, &payload).await {
                Ok(_) => {
                    info!(
                        log_id = %log.id,
                        level = %log.level,
                        "Published log successfully"
                    );
                    return Ok(());
                }
                Err(e) => {
                    retries -= 1;
                    if retries == 0 {
                        error!(error = %e, "Failed to publish log after retries");
                        return Err(e.into());
                    }
                    warn!(error = %e, retries_left = retries, "Publish failed, retrying...");
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
            }
        }

        Ok(())
    }

    /// Main loop that continuously generates and publishes logs
    async fn run(&mut self, logs_per_second: u64) -> Result<()> {
        info!("Starting log generation: {} logs/second", logs_per_second);
        
        // Calculate interval between logs
        let interval_ms = 1000 / logs_per_second;
        let mut interval = tokio::time::interval(Duration::from_millis(interval_ms));

        let mut log_count = 0u64;
        
        loop {
            interval.tick().await;

            // Generate and publish log
            let log = self.generate_log();
            
            // Spawn a task to publish asynchronously (non-blocking)
            let mut agent_clone = self.clone_for_publish();
            tokio::spawn(async move {
                if let Err(e) = agent_clone.publish_log(log).await {
                    error!(error = %e, "Failed to publish log");
                }
            });

            log_count += 1;
            
            // Print stats every 100 logs
            if log_count % 100 == 0 {
                info!("Published {} logs so far", log_count);
            }
        }
    }

    /// Helper method to clone necessary fields for async publishing
    fn clone_for_publish(&self) -> Self {
        Self {
            service_name: self.service_name.clone(),
            redis_client: self.redis_client.clone(),
            channel: self.channel.clone(),
            hostname: self.hostname.clone(),
            semaphore: self.semaphore.clone(),
        }
    }
}

#[tokio::main]
async fn main() -> Result<()> {
    // Initialize logging with environment-based filtering
    // Set RUST_LOG=debug for verbose output, RUST_LOG=info for normal
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info"))
        )
        .init();

    // Parse command line arguments
    let args = Args::parse();

    info!("Starting Distributed Log Agent");
    info!("Service: {}", args.service_name);
    info!("Redis: {}", args.redis_url);
    info!("Channel: {}", args.channel);

    // Create and run the log agent
    let mut agent = LogAgent::new(
        args.service_name,
        args.redis_url,
        args.channel,
    ).await?;

    // Run indefinitely, generating logs
    agent.run(args.logs_per_second).await?;

    Ok(())
}

// Simple random number generation using system entropy
// mod rand {
//     use std::collections::hash_map::RandomState;
//     use std::hash::{BuildHasher, Hash, Hasher};

//     pub fn random<T: Hash>() -> u64 {
//         let state = RandomState::new();
//         let mut hasher = state.build_hasher();
//         std::time::SystemTime::now().hash(&mut hasher);
//         hasher.finish()
//     }
// }