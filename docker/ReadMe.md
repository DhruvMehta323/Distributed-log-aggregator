# Docker Configurations

This directory contains Docker configurations for different environments and use cases.

## Files

- `Dockerfile.collector.prod` - Production-optimized Go collector image
- `Dockerfile.agent.prod` - Production-optimized Rust agent image
- `docker-compose.dev.yml` - Development environment with admin tools
- `build-prod.sh` - Script to build and push production images

## Development Environment

The development compose file includes additional tools:

- **PgAdmin**: PostgreSQL admin interface (http://localhost:5050)
- **Redis Commander**: Redis admin interface (http://localhost:8081)
- Development PostgreSQL and Redis instances

### Start Development Environment

```bash
docker-compose -f docker/docker-compose.dev.yml up
```

### Access Tools

**PgAdmin**:
- URL: http://localhost:5050
- Email: admin@admin.com
- Password: admin

**Redis Commander**:
- URL: http://localhost:8081

## Production Images

### Building

```bash
cd docker
chmod +x build-prod.sh

# Build with default settings
./build-prod.sh

# Or with custom registry
DOCKER_REGISTRY=gcr.io \
DOCKER_NAMESPACE=my-project \
VERSION=v1.0.0 \
./build-prod.sh
```

### Image Optimizations

**Collector Image**:
- Multi-stage build
- Static binary (no CGO)
- Scratch base (minimal size)
- Debug symbols stripped
- ~15MB final size

**Agent Image**:
- Multi-stage build with Rust
- MUSL target for static linking
- Scratch base
- Stripped binary
- ~10MB final size

### Security Features

Both images include:
- Non-root user
- Minimal attack surface (scratch base)
- No shell or package manager
- CA certificates for HTTPS
- Health checks

## Image Tags

Images are tagged with:
- Version tag: `v1.0.0`
- Latest tag: `latest`

## Registry Configuration

### Docker Hub

```bash
docker login
DOCKER_REGISTRY=docker.io DOCKER_NAMESPACE=yourusername ./build-prod.sh
```

### Google Container Registry (GCR)

```bash
gcloud auth configure-docker
DOCKER_REGISTRY=gcr.io DOCKER_NAMESPACE=your-project ./build-prod.sh
```

### Amazon ECR

```bash
aws ecr get-login-password | docker login --username AWS --password-stdin YOUR_ACCOUNT.dkr.ecr.REGION.amazonaws.com
DOCKER_REGISTRY=YOUR_ACCOUNT.dkr.ecr.REGION.amazonaws.com DOCKER_NAMESPACE=log-aggregator ./build-prod.sh
```

## Local Development Workflow

### 1. Start Dependencies

```bash
docker-compose -f docker/docker-compose.dev.yml up redis postgres
```

### 2. Run Collector Locally

```bash
cd go-collector
export REDIS_URL=redis://localhost:6379/0
export POSTGRES_URL=postgres://postgres:postgres@localhost:5432/logs?sslmode=disable
go run main.go
```

### 3. Run Agent Locally

```bash
cd rust-agent
cargo run -- \
  --service-name local-dev \
  --redis-url redis://localhost:6379 \
  --logs-per-second 10
```

## Debugging

### View Container Logs

```bash
docker logs -f <container-name>
```

### Exec into Container

```bash
# For development images (not scratch)
docker exec -it <container-name> /bin/sh
```

### Check Image Size

```bash
docker images | grep log-
```

### Inspect Image Layers

```bash
docker history <image-name>
```

## Cleanup

```bash
# Stop development environment
docker-compose -f docker/docker-compose.dev.yml down

# Remove volumes
docker-compose -f docker/docker-compose.dev.yml down -v

# Remove images
docker rmi $(docker images | grep log- | awk '{print $3}')
```