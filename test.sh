#!/bin/bash

# Color codes
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Testing Distributed Log Aggregator${NC}"
echo -e "${BLUE}========================================${NC}"

# Test 1: Health Check
echo -e "\n${YELLOW}[Test 1/5] Health Check...${NC}"
response=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/health)
if [ "$response" = "200" ]; then
    echo -e "${GREEN}✓ Health check passed${NC}"
else
    echo -e "${RED}✗ Health check failed (HTTP $response)${NC}"
    exit 1
fi

# Test 2: Metrics Endpoint
echo -e "\n${YELLOW}[Test 2/5] Checking Metrics Endpoint...${NC}"
metrics=$(curl -s http://localhost:8080/metrics)
if [ -n "$metrics" ]; then
    echo -e "${GREEN}✓ Metrics endpoint working${NC}"
    echo -e "${BLUE}Current Stats:${NC}"
    echo "$metrics" | jq '.'
else
    echo -e "${RED}✗ Metrics endpoint failed${NC}"
    exit 1
fi

# Test 3: Wait for logs to be processed
echo -e "\n${YELLOW}[Test 3/5] Waiting for logs to be processed (10 seconds)...${NC}"
sleep 10

# Test 4: Check if logs are in database
echo -e "\n${YELLOW}[Test 4/5] Checking PostgreSQL for logs...${NC}"
log_count=$(docker exec log-postgres psql -U postgres -d logs -t -c "SELECT COUNT(*) FROM logs;")
log_count=$(echo $log_count | xargs) # Trim whitespace

if [ "$log_count" -gt 0 ]; then
    echo -e "${GREEN}✓ Found $log_count logs in database${NC}"
else
    echo -e "${RED}✗ No logs found in database${NC}"
    exit 1
fi

# Test 5: Verify different services
echo -e "\n${YELLOW}[Test 5/5] Checking logs from different services...${NC}"
services=$(docker exec log-postgres psql -U postgres -d logs -t -c "SELECT DISTINCT service_name FROM logs;")
echo -e "${BLUE}Services logging:${NC}"
echo "$services"

if echo "$services" | grep -q "user-service"; then
    echo -e "${GREEN}✓ user-service logs found${NC}"
else
    echo -e "${YELLOW}⚠ user-service logs not found yet${NC}"
fi

if echo "$services" | grep -q "payment-service"; then
    echo -e "${GREEN}✓ payment-service logs found${NC}"
else
    echo -e "${YELLOW}⚠ payment-service logs not found yet${NC}"
fi

if echo "$services" | grep -q "notification-service"; then
    echo -e "${GREEN}✓ notification-service logs found${NC}"
else
    echo -e "${YELLOW}⚠ notification-service logs not found yet${NC}"
fi

# Show sample logs
echo -e "\n${YELLOW}Sample logs from database:${NC}"
docker exec log-postgres psql -U postgres -d logs -c "SELECT timestamp, level, service_name, message FROM logs ORDER BY timestamp DESC LIMIT 5;"

# Final metrics
echo -e "\n${BLUE}Final Metrics:${NC}"
curl -s http://localhost:8080/metrics | jq '.'

echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}All tests completed!${NC}"
echo -e "${GREEN}========================================${NC}"

echo -e "\n${BLUE}Performance Summary:${NC}"
echo -e "  - Total logs processed: $(curl -s http://localhost:8080/metrics | jq -r '.logs_processed')"
echo -e "  - Total logs stored: $(curl -s http://localhost:8080/metrics | jq -r '.logs_stored')"
echo -e "  - Failed logs: $(curl -s http://localhost:8080/metrics | jq -r '.logs_failed')"
echo -e "  - Current buffer size: $(curl -s http://localhost:8080/metrics | jq -r '.buffer_size')"

echo -e "\n${YELLOW}Note:${NC} Let the system run for a few minutes to accumulate more data!"