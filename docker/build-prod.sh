#!/bin/bash

# Build production Docker images with optimizations

set -e

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# Configuration
REGISTRY="${DOCKER_REGISTRY:-docker.io}"
NAMESPACE="${DOCKER_NAMESPACE:-yourusername}"
VERSION="${VERSION:-latest}"

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Building Production Images${NC}"
echo -e "${BLUE}========================================${NC}"
echo -e "\nRegistry: ${REGISTRY}"
echo -e "Namespace: ${NAMESPACE}"
echo -e "Version: ${VERSION}\n"

# Build Rust Agent
echo -e "${YELLOW}[1/2] Building Rust Agent...${NC}"
docker build \
    -f Dockerfile.agent.prod \
    -t ${REGISTRY}/${NAMESPACE}/log-agent:${VERSION} \
    -t ${REGISTRY}/${NAMESPACE}/log-agent:latest \
    --build-arg BUILDKIT_INLINE_CACHE=1 \
    ../rust-agent

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ Rust agent built successfully${NC}"
    
    # Get image size
    SIZE=$(docker images ${REGISTRY}/${NAMESPACE}/log-agent:${VERSION} --format "{{.Size}}")
    echo -e "  Image size: ${SIZE}"
else
    echo -e "${RED}✗ Rust agent build failed${NC}"
    exit 1
fi

# Build Go Collector
echo -e "\n${YELLOW}[2/2] Building Go Collector...${NC}"
docker build \
    -f Dockerfile.collector.prod \
    -t ${REGISTRY}/${NAMESPACE}/log-collector:${VERSION} \
    -t ${REGISTRY}/${NAMESPACE}/log-collector:latest \
    --build-arg BUILDKIT_INLINE_CACHE=1 \
    ../go-collector

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ Go collector built successfully${NC}"
    
    # Get image size
    SIZE=$(docker images ${REGISTRY}/${NAMESPACE}/log-collector:${VERSION} --format "{{.Size}}")
    echo -e "  Image size: ${SIZE}"
else
    echo -e "${RED}✗ Go collector build failed${NC}"
    exit 1
fi

echo -e "\n${GREEN}========================================${NC}"
echo -e "${GREEN}Build Complete!${NC}"
echo -e "${GREEN}========================================${NC}"

# Show built images
echo -e "\n${BLUE}Built Images:${NC}"
docker images | grep -E "(log-agent|log-collector)" | grep -E "(${VERSION}|latest)"

# Ask if user wants to push
echo -e "\n${YELLOW}Push images to registry? (y/n)${NC}"
read -r PUSH

if [ "$PUSH" = "y" ] || [ "$PUSH" = "Y" ]; then
    echo -e "\n${YELLOW}Pushing images...${NC}"
    
    docker push ${REGISTRY}/${NAMESPACE}/log-agent:${VERSION}
    docker push ${REGISTRY}/${NAMESPACE}/log-agent:latest
    docker push ${REGISTRY}/${NAMESPACE}/log-collector:${VERSION}
    docker push ${REGISTRY}/${NAMESPACE}/log-collector:latest
    
    echo -e "${GREEN}✓ Images pushed successfully${NC}"
fi

echo -e "\n${BLUE}Next steps:${NC}"
echo -e "  1. Update Kubernetes manifests with image tags"
echo -e "  2. Deploy to cluster: ${YELLOW}cd kubernetes && ./deploy.sh${NC}"
echo -e "  3. Verify deployment: ${YELLOW}kubectl get pods -n log-aggregator${NC}"