#!/bin/bash

# Start monitoring stack with main application

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Starting Monitoring Stack${NC}"
echo -e "${BLUE}========================================${NC}"

# Create necessary directories
echo -e "\n${YELLOW}Creating provisioning directories...${NC}"
mkdir -p grafana-provisioning/datasources
mkdir -p grafana-provisioning/dashboards

# Start both docker-compose files
echo -e "\n${YELLOW}Starting application and monitoring services...${NC}"
cd ..
docker-compose -f docker-compose.yml -f monitoring/docker-compose.monitoring.yml up -d

if [ $? -ne 0 ]; then
    echo -e "${RED}Failed to start services${NC}"
    exit 1
fi

echo -e "\n${GREEN}✓ All services started!${NC}"

# Wait for services
echo -e "\n${YELLOW}Waiting for services to be ready...${NC}"
sleep 15

echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}Monitoring Stack Ready!${NC}"
echo -e "${GREEN}========================================${NC}"

echo -e "\n${BLUE}Access URLs:${NC}"
echo -e "  📊 Grafana:       ${YELLOW}http://localhost:3000${NC}"
echo -e "     Login:         admin / admin"
echo -e ""
echo -e "  📈 Prometheus:    ${YELLOW}http://localhost:9090${NC}"
echo -e "  🔔 AlertManager:  ${YELLOW}http://localhost:9093${NC}"
echo -e "  📋 Collector API: ${YELLOW}http://localhost:8080/metrics${NC}"

echo -e "\n${BLUE}Service Status:${NC}"
docker-compose -f docker-compose.yml -f monitoring/docker-compose.monitoring.yml ps

echo -e "\n${YELLOW}Tip:${NC} Import the dashboard from ${BLUE}monitoring/grafana-dashboard.json${NC}"
echo -e "      in Grafana to visualize metrics!"

echo -e "\n${GREEN}To view logs:${NC}"
echo -e "  ${YELLOW}docker-compose -f docker-compose.yml -f monitoring/docker-compose.monitoring.yml logs -f${NC}"