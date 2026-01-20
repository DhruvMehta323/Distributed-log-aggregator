#!/bin/bash

# Load test script - spawns multiple log agents to test high concurrency

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Load Testing Log Aggregator${NC}"
echo -e "${BLUE}========================================${NC}"

# Number of additional agents to spawn
NUM_AGENTS=10
LOGS_PER_SECOND=50

echo -e "\n${YELLOW}Spawning $NUM_AGENTS additional log agents...${NC}"
echo -e "${YELLOW}Each generating $LOGS_PER_SECOND logs/second${NC}"

# Scale up agents
docker-compose up -d --scale agent-service-1=$NUM_AGENTS

echo -e "\n${GREEN}✓ Load test started!${NC}"
echo -e "\n${BLUE}Monitoring for 30 seconds...${NC}"

# Monitor for 30 seconds
for i in {1..30}; do
    sleep 1
    stats=$(curl -s http://localhost:8080/metrics)
    processed=$(echo $stats | jq -r '.logs_processed')
    stored=$(echo $stats | jq -r '.logs_stored')
    failed=$(echo $stats | jq -r '.logs_failed')
    buffer=$(echo $stats | jq -r '.buffer_size')
    
    echo -e "${BLUE}[$i/30]${NC} Processed: $processed | Stored: $stored | Failed: $failed | Buffer: $buffer"
done

echo -e "\n${YELLOW}Final Statistics:${NC}"
curl -s http://localhost:8080/metrics | jq '.'

echo -e "\n${YELLOW}Scaling back down...${NC}"
docker-compose up -d --scale agent-service-1=1

echo -e "\n${GREEN}Load test complete!${NC}"