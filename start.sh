#!/bin/bash

# Color codes
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Starting Distributed Log Aggregator${NC}"
echo -e "${BLUE}========================================${NC}"

# Start all services
echo -e "\n${YELLOW}Starting all services with Docker Compose...${NC}"
docker-compose up -d

if [ $? -ne 0 ]; then
    echo -e "${RED}❌ Failed to start services${NC}"
    exit 1
fi

echo -e "\n${GREEN}✓ All services started!${NC}"

# Wait for services to be healthy
echo -e "\n${YELLOW}Waiting for services to be ready...${NC}"
sleep 10

# Check service status
echo -e "\n${BLUE}Service Status:${NC}"
docker-compose ps

echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}System is running!${NC}"
echo -e "${GREEN}========================================${NC}"

echo -e "\n${BLUE}Available endpoints:${NC}"
echo -e "  📊 Metrics:        ${YELLOW}http://localhost:8080/metrics${NC}"
echo -e "  🏥 Health Check:   ${YELLOW}http://localhost:8080/health${NC}"
echo -e "  📋 Recent Logs:    ${YELLOW}http://localhost:8080/logs/recent${NC}"

echo -e "\n${BLUE}Useful commands:${NC}"
echo -e "  View logs:         ${YELLOW}docker-compose logs -f${NC}"
echo -e "  View collector:    ${YELLOW}docker-compose logs -f collector${NC}"
echo -e "  Stop system:       ${YELLOW}docker-compose down${NC}"
echo -e "  Run tests:         ${YELLOW}./test.sh${NC}"

echo -e "\n${BLUE}Database connection:${NC}"
echo -e "  ${YELLOW}psql -h localhost -U postgres -d logs${NC}"
echo -e "  Password: postgres"

echo -e "\n${GREEN}Tip:${NC} Run ${BLUE}curl http://localhost:8080/metrics${NC} to see real-time stats!"