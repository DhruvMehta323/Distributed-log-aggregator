#!/bin/bash

# Color codes
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Stopping Distributed Log Aggregator${NC}"
echo -e "${BLUE}========================================${NC}"

# Show final stats before stopping
echo -e "\n${YELLOW}Final Statistics:${NC}"
curl -s http://localhost:8080/metrics 2>/dev/null | jq '.' || echo "Collector already stopped"

# Stop all containers
echo -e "\n${YELLOW}Stopping all services...${NC}"
docker-compose down

echo -e "\n${GREEN}✓ All services stopped${NC}"

echo -e "\n${BLUE}Data retention:${NC}"
echo -e "  PostgreSQL data is preserved in Docker volume 'postgres-data'"
echo -e "  To remove all data: ${YELLOW}docker-compose down -v${NC}"

echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}Shutdown complete!${NC}"
echo -e "${GREEN}========================================${NC}"