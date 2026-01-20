#!/bin/bash

# Complete setup script for distributed log aggregator
# This script sets up everything from scratch

set -e

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${BLUE}"
echo "╔════════════════════════════════════════════════════════╗"
echo "║  Distributed Log Aggregator - Complete Setup          ║"
echo "║  Rust + Go + Redis + PostgreSQL + Monitoring          ║"
echo "╚════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# Function to check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to print status
print_status() {
    echo -e "\n${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${YELLOW}$1${NC}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"
}

# Check prerequisites
print_status "Step 1/7: Checking Prerequisites"

if ! command_exists docker; then
    echo -e "${RED}✗ Docker not found${NC}"
    echo "Please install Docker: https://docs.docker.com/get-docker/"
    exit 1
fi
echo -e "${GREEN}✓ Docker installed${NC}"

if ! command_exists docker-compose; then
    echo -e "${RED}✗ Docker Compose not found${NC}"
    echo "Please install Docker Compose: https://docs.docker.com/compose/install/"
    exit 1
fi
echo -e "${GREEN}✓ Docker Compose installed${NC}"

if ! command_exists rustc; then
    echo -e "${YELLOW}⚠ Rust not found - will build using Docker${NC}"
else
    echo -e "${GREEN}✓ Rust installed ($(rustc --version))${NC}"
fi

if ! command_exists go; then
    echo -e "${YELLOW}⚠ Go not found - will build using Docker${NC}"
else
    echo -e "${GREEN}✓ Go installed ($(go version))${NC}"
fi

# Make all scripts executable
print_status "Step 2/7: Setting Up Scripts"

chmod +x build.sh start.sh stop.sh test.sh load-test.sh 2>/dev/null || true
chmod +x monitoring/start-monitoring.sh 2>/dev/null || true
chmod +x docker/build-prod.sh 2>/dev/null || true
chmod +x kubernetes/deploy.sh 2>/dev/null || true

echo -e "${GREEN}✓ All scripts are executable${NC}"

# Create necessary directories
print_status "Step 3/7: Creating Directories"

mkdir -p monitoring/grafana-provisioning/datasources 2>/dev/null || true
mkdir -p monitoring/grafana-provisioning/dashboards 2>/dev/null || true

echo -e "${GREEN}✓ Directory structure created${NC}"

# Build applications
print_status "Step 4/7: Building Applications"

if command_exists rustc && command_exists cargo; then
    echo "Building Rust agent locally..."
    cd rust-agent
    cargo build --release
    cd ..
    echo -e "${GREEN}✓ Rust agent built${NC}"
else
    echo -e "${YELLOW}Skipping local Rust build (will use Docker)${NC}"
fi

if command_exists go; then
    echo "Building Go collector locally..."
    cd go-collector
    go mod download
    go build -o collector .
    cd ..
    echo -e "${GREEN}✓ Go collector built${NC}"
else
    echo -e "${YELLOW}Skipping local Go build (will use Docker)${NC}"
fi

# Build Docker images
print_status "Step 5/7: Building Docker Images"

docker-compose build
echo -e "${GREEN}✓ Docker images built successfully${NC}"

# Start the system
print_status "Step 6/7: Starting Services"

docker-compose up -d

echo -e "${YELLOW}Waiting for services to be ready (30 seconds)...${NC}"
sleep 30

# Verify services
if docker-compose ps | grep -q "Up"; then
    echo -e "${GREEN}✓ Services are running${NC}"
else
    echo -e "${RED}✗ Some services failed to start${NC}"
    docker-compose ps
    exit 1
fi

# Run tests
print_status "Step 7/7: Running Tests"

# Wait a bit more for logs to accumulate
sleep 10

# Simple health check
if curl -f -s http://localhost:8080/health > /dev/null; then
    echo -e "${GREEN}✓ Collector health check passed${NC}"
else
    echo -e "${RED}✗ Collector health check failed${NC}"
    exit 1
fi

# Check metrics
METRICS=$(curl -s http://localhost:8080/metrics)
if [ -n "$METRICS" ]; then
    echo -e "${GREEN}✓ Metrics endpoint responding${NC}"
    echo -e "\n${BLUE}Current Stats:${NC}"
    echo "$METRICS" | jq '.' 2>/dev/null || echo "$METRICS"
else
    echo -e "${RED}✗ Metrics endpoint not responding${NC}"
fi

# Final summary
echo -e "\n${GREEN}"
echo "╔════════════════════════════════════════════════════════╗"
echo "║                  Setup Complete! 🎉                    ║"
echo "╚════════════════════════════════════════════════════════╝"
echo -e "${NC}"

echo -e "${BLUE}📊 Access Points:${NC}"
echo -e "  • Collector API:  ${YELLOW}http://localhost:8080${NC}"
echo -e "  • Metrics:        ${YELLOW}http://localhost:8080/metrics${NC}"
echo -e "  • Health Check:   ${YELLOW}http://localhost:8080/health${NC}"
echo -e "  • Recent Logs:    ${YELLOW}http://localhost:8080/logs/recent${NC}"

echo -e "\n${BLUE}🗄️  Database:${NC}"
echo -e "  • PostgreSQL:     ${YELLOW}localhost:5432${NC}"
echo -e "  • Connect:        ${YELLOW}psql -h localhost -U postgres -d logs${NC}"
echo -e "  • Password:       ${YELLOW}postgres${NC}"

echo -e "\n${BLUE}📝 Useful Commands:${NC}"
echo -e "  • View logs:      ${YELLOW}docker-compose logs -f${NC}"
echo -e "  • Run tests:      ${YELLOW}./test.sh${NC}"
echo -e "  • Load test:      ${YELLOW}./load-test.sh${NC}"
echo -e "  • Stop system:    ${YELLOW}./stop.sh${NC}"

echo -e "\n${BLUE}🔍 Monitoring (Optional):${NC}"
echo -e "  • Start:          ${YELLOW}cd monitoring && ./start-monitoring.sh${NC}"
echo -e "  • Grafana:        ${YELLOW}http://localhost:3000${NC} (admin/admin)"
echo -e "  • Prometheus:     ${YELLOW}http://localhost:9090${NC}"

echo -e "\n${BLUE}☸️  Kubernetes (Optional):${NC}"
echo -e "  • Deploy:         ${YELLOW}cd kubernetes && ./deploy.sh${NC}"

echo -e "\n${GREEN}✨ Your distributed log aggregator is running!${NC}"
echo -e "${YELLOW}Let it run for a few minutes to accumulate data, then run ./test.sh${NC}\n"