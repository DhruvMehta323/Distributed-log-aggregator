# Monitoring Stack

Complete monitoring solution for the distributed log aggregator using Prometheus, Grafana, and AlertManager.

## Components

- **Prometheus**: Metrics collection and alerting
- **Grafana**: Visualization and dashboards
- **AlertManager**: Alert routing and notifications
- **Redis Exporter**: Redis metrics
- **PostgreSQL Exporter**: Database metrics
- **Node Exporter**: System metrics

## Quick Start

### Start Monitoring Stack

```bash
cd monitoring
chmod +x start-monitoring.sh
./start-monitoring.sh
```

This starts both the main application and monitoring stack.

### Access Dashboards

| Service | URL | Credentials |
|---------|-----|-------------|
| Grafana | http://localhost:3000 | admin / admin |
| Prometheus | http://localhost:9090 | - |
| AlertManager | http://localhost:9093 | - |

## Grafana Setup

### 1. First Login

1. Go to http://localhost:3000
2. Login with `admin` / `admin`
3. Change password when prompted (or skip)

### 2. Import Dashboard

1. Click **+** → **Import**
2. Upload `grafana-dashboard.json`
3. Select **Prometheus** as datasource
4. Click **Import**

### 3. Create Custom Dashboards

Useful queries for custom panels:

**Throughput**:
```promql
rate(logs_processed[1m])
```

**Success Rate**:
```promql
(sum(logs_stored) / sum(logs_processed)) * 100
```

**Error Rate**:
```promql
rate(logs_failed[1m])
```

**Buffer Size**:
```promql
buffer_size
```

**Logs by Service**:
```promql
sum by (service_name) (logs_processed)
```

## Prometheus Queries

### Basic Metrics

```promql
# Current logs per second
rate(logs_processed[1m])

# Total logs processed
sum(logs_processed)

# Error percentage
(sum(logs_failed) / sum(logs_processed)) * 100

# Average buffer size
avg(buffer_size)
```

### Advanced Queries

```promql
# Top 5 services by log volume
topk(5, sum by (service_name) (rate(logs_processed[5m])))

# 99th percentile latency (if instrumented)
histogram_quantile(0.99, rate(log_processing_duration_seconds_bucket[5m]))

# Database connection pool usage
pg_stat_database_numbackends / pg_settings_max_connections * 100
```

## Alerts

### Configured Alerts

1. **CollectorDown**: Collector unavailable for >1min
2. **LowLogProcessingRate**: Processing <10 logs/sec for >5min
3. **HighLogFailureRate**: >5% failure rate for >5min
4. **BufferFillup**: Buffer >1000 entries for >2min
5. **RedisDown**: Redis unavailable for >1min
6. **PostgreSQLDown**: Database unavailable for >1min

### Testing Alerts

```bash
# Trigger high buffer alert by stopping collector
docker stop log-collector

# Check AlertManager
open http://localhost:9093

# Check Prometheus alerts
open http://localhost:9090/alerts
```

## AlertManager Configuration

### Slack Integration

1. Create Slack webhook: https://api.slack.com/messaging/webhooks
2. Edit `alertmanager.yml`:
   ```yaml
   slack_api_url: 'https://hooks.slack.com/services/YOUR/WEBHOOK/URL'
   ```
3. Restart AlertManager:
   ```bash
   docker-compose -f docker-compose.yml -f monitoring/docker-compose.monitoring.yml restart alertmanager
   ```

### Email Integration

1. Edit `alertmanager.yml`:
   ```yaml
   global:
     smtp_smarthost: 'smtp.gmail.com:587'
     smtp_from: 'alerts@yourdomain.com'
     smtp_auth_username: 'your-email@gmail.com'
     smtp_auth_password: 'your-app-password'
   ```
2. Uncomment email receivers
3. Restart AlertManager

## Metrics Exporters

### Redis Metrics

- **Endpoint**: http://localhost:9121/metrics
- **Key Metrics**:
  - `redis_connected_clients`
  - `redis_used_memory_bytes`
  - `redis_keyspace_hits_total`
  - `redis_evicted_keys_total`

### PostgreSQL Metrics

- **Endpoint**: http://localhost:9187/metrics
- **Key Metrics**:
  - `pg_stat_database_numbackends`
  - `pg_stat_database_tup_inserted`
  - `pg_database_size_bytes`
  - `pg_stat_database_conflicts`

### System Metrics

- **Endpoint**: http://localhost:9100/metrics
- **Key Metrics**:
  - `node_cpu_seconds_total`
  - `node_memory_MemAvailable_bytes`
  - `node_disk_io_time_seconds_total`
  - `node_network_receive_bytes_total`

## Troubleshooting

### Prometheus Not Scraping Targets

```bash
# Check Prometheus targets
open http://localhost:9090/targets

# View Prometheus logs
docker logs log-prometheus

# Test endpoint manually
curl http://collector:8080/metrics
```

### Grafana Dashboard Shows No Data

1. Check Prometheus datasource: **Configuration** → **Data Sources**
2. Test connection
3. Verify time range in dashboard
4. Check if metrics exist in Prometheus

### Alerts Not Firing

```bash
# Check AlertManager logs
docker logs log-alertmanager

# Verify rules loaded in Prometheus
open http://localhost:9090/rules

# Check alert state
open http://localhost:9090/alerts
```

## Performance Tuning

### Prometheus Storage

Default retention: 15 days

To change retention:
```yaml
# In docker-compose.monitoring.yml
command:
  - '--storage.tsdb.retention.time=30d'  # 30 days
  - '--storage.tsdb.retention.size=10GB' # or size-based
```

### Scrape Intervals

Adjust in `prometheus.yml`:
```yaml
global:
  scrape_interval: 15s  # Decrease for more frequent updates
  evaluation_interval: 15s
```

### Grafana Performance

For large datasets:
- Use smaller time ranges
- Increase refresh interval
- Use aggregation in queries

## Custom Metrics

### Adding Metrics to Go Collector

```go
import "github.com/prometheus/client_golang/prometheus"

var (
    logsProcessed = prometheus.NewCounter(
        prometheus.CounterOpts{
            Name: "logs_processed_total",
            Help: "Total number of logs processed",
        },
    )
)

func init() {
    prometheus.MustRegister(logsProcessed)
}

// Increment counter
logsProcessed.Inc()
```

### Exposing Metrics

Already implemented in `/metrics` endpoint.

## Monitoring Best Practices

1. **Set Appropriate Thresholds**: Adjust alert thresholds based on actual traffic
2. **Use Dashboards**: Create role-specific dashboards (ops, dev, business)
3. **Alert Fatigue**: Don't over-alert; use appropriate severity levels
4. **Test Alerts**: Regularly test alert routing
5. **Document Runbooks**: Add runbook links to alert annotations
6. **Monitor the Monitoring**: Set up alerts for Prometheus/Grafana downtime

## Cleanup

```bash
# Stop monitoring stack
docker-compose -f docker-compose.yml -f monitoring/docker-compose.monitoring.yml down

# Remove volumes (deletes metrics data)
docker-compose -f docker-compose.yml -f monitoring/docker-compose.monitoring.yml down -v
```

## Production Considerations

### High Availability

- Run multiple Prometheus instances with federation
- Use Thanos for long-term storage
- Deploy Grafana behind a load balancer

### Security

- Enable authentication on Prometheus
- Use HTTPS for Grafana
- Restrict network access with firewall rules
- Rotate Grafana admin password

### Scaling

- Use remote storage for Prometheus (e.g., Cortex, M3DB)
- Implement service discovery for dynamic targets
- Use recording rules for expensive queries