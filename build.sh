#!/bin/bash

# Color codes for output
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Building Distributed Log Aggregator${NC}"
echo -e "${BLUE}========================================${NC}"

# Step 1: Build Rust Agent
echo -e "\n${YELLOW}[1/3] Building Rust Log Agent...${NC}"
cd rust-agent
cargo build --release
if [ $? -ne 0 ]; then
    echo -e "${RED}❌ Rust build failed${NC}"
    exit 1
fi
echo -e "${GREEN}✓ Rust agent built successfully${NC}"
cd ..

# Step 2: Build Go Collector
echo -e "\n${YELLOW}[2/3] Building Go Central Collector...${NC}"
cd go-collector
go mod download
go build -o collector .
if [ $? -ne 0 ]; then
    echo -e "${RED}❌ Go build failed${NC}"
    exit 1
fi
echo -e "${GREEN}✓ Go collector built successfully${NC}"
cd ..

# Step 3: Build Docker images
echo -e "\n${YELLOW}[3/3] Building Docker images...${NC}"
docker-compose build
if [ $? -ne 0 ]; then
    echo -e "${RED}❌ Docker build failed${NC}"
    exit 1
fi
echo -e "${GREEN}✓ Docker images built successfully${NC}"

echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}Build completed successfully!${NC}"
echo -e "${GREEN}========================================${NC}"
echo -e "\nNext steps:"
echo -e "  1. Run: ${BLUE}./start.sh${NC} to start all services"
echo -e "  2. Visit: ${BLUE}http://localhost:8080/metrics${NC} to see stats"
echo -e "  3. Run: ${BLUE}./test.sh${NC} to verify the system"