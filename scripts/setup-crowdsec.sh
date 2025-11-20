#!/bin/bash

#############################################################
# Geochasse Docker - CrowdSec Setup Script
#############################################################
# This script initializes CrowdSec for the first time:
# - Creates the bouncer API key
# - Configures environment variables
# - Starts CrowdSec services
#
# Usage: ./scripts/setup-crowdsec.sh
# Run this ONCE after deploying to production
#############################################################

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
CROWDSEC_DIR="$PROJECT_DIR/crowdsec"
ENV_FILE="$CROWDSEC_DIR/.env"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo "=================================================="
echo "CrowdSec Setup for Geochasse"
echo "=================================================="
echo ""

# Check if Docker is running
if ! docker info &> /dev/null; then
    echo "${RED}Error: Docker is not running${NC}"
    exit 1
fi

# Check if .env file exists
if [ -f "$ENV_FILE" ]; then
    echo "${YELLOW}Warning: $ENV_FILE already exists${NC}"
    read -p "Do you want to regenerate it? This will create a new bouncer key. (yes/no): " -r
    echo
    if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
        echo "Keeping existing configuration. Exiting."
        exit 0
    fi
fi

echo "${BLUE}Step 1: Creating environment file${NC}"
echo "---------------------------------------------------"

# Copy template
cp "$CROWDSEC_DIR/.env.dist" "$ENV_FILE"

# Set GID
USER_GID=$(id -g)
sed -i.bak "s/GID=1000/GID=$USER_GID/" "$ENV_FILE"
rm "$ENV_FILE.bak" 2>/dev/null || true

echo "${GREEN}✓ Environment file created${NC}"
echo ""

echo "${BLUE}Step 2: Starting CrowdSec container (temporary)${NC}"
echo "---------------------------------------------------"

# Start only CrowdSec container to generate configs
cd "$PROJECT_DIR"
docker compose up -d crowdsec

# Wait for CrowdSec to be ready
echo "Waiting for CrowdSec to initialize..."
sleep 10

# Check if container is running
if ! docker ps | grep -q "crowdsec"; then
    echo "${RED}Error: CrowdSec container failed to start${NC}"
    echo "Check logs with: docker compose logs crowdsec"
    exit 1
fi

echo "${GREEN}✓ CrowdSec is running${NC}"
echo ""

echo "${BLUE}Step 3: Generating bouncer API key${NC}"
echo "---------------------------------------------------"

# Generate bouncer API key
BOUNCER_KEY=$(docker exec crowdsec cscli bouncers add caddy-bouncer -o raw 2>/dev/null || true)

if [ -z "$BOUNCER_KEY" ]; then
    echo "${RED}Error: Failed to generate bouncer API key${NC}"
    exit 1
fi

# Update .env file with the key
sed -i.bak "s/CROWDSEC_BOUNCER_API_KEY=/CROWDSEC_BOUNCER_API_KEY=$BOUNCER_KEY/" "$ENV_FILE"
rm "$ENV_FILE.bak" 2>/dev/null || true

echo "${GREEN}✓ Bouncer API key generated and saved${NC}"
echo ""

echo "${BLUE}Step 4: Installing CrowdSec collections${NC}"
echo "---------------------------------------------------"

# Install recommended collections
echo "Installing Caddy collection..."
docker exec crowdsec cscli collections install crowdsecurity/caddy

echo "Installing HTTP CVE collection..."
docker exec crowdsec cscli collections install crowdsecurity/http-cve

echo "Installing base HTTP scenarios..."
docker exec crowdsec cscli collections install crowdsecurity/base-http-scenarios

echo "${GREEN}✓ Collections installed${NC}"
echo ""

echo "${BLUE}Step 5: Restarting all services${NC}"
echo "---------------------------------------------------"

# Restart all services to apply new configuration
docker compose down
docker compose up -d

# Wait for services to start
echo "Waiting for services to start..."
sleep 15

echo "${GREEN}✓ All services restarted${NC}"
echo ""

echo "=================================================="
echo "${GREEN}CrowdSec Setup Complete!${NC}"
echo "=================================================="
echo ""
echo "Next steps:"
echo ""
echo "1. Verify CrowdSec is running:"
echo "   docker compose ps | grep crowdsec"
echo ""
echo "2. Check CrowdSec metrics:"
echo "   docker exec crowdsec cscli metrics"
echo ""
echo "3. View detected scenarios:"
echo "   docker exec crowdsec cscli decisions list"
echo ""
echo "4. (Optional) Register for CrowdSec Console:"
echo "   https://app.crowdsec.net"
echo "   This enables community blocklists and advanced analytics"
echo ""
echo "5. (Optional) Enroll your instance:"
echo "   docker exec crowdsec cscli console enroll YOUR_ENROLL_KEY"
echo "   (Get YOUR_ENROLL_KEY from https://app.crowdsec.net)"
echo ""
echo "Configuration files:"
echo "  - Environment: $ENV_FILE"
echo "  - Acquisitions: $CROWDSEC_DIR/config/acquis.yaml"
echo "  - Data: $CROWDSEC_DIR/data/"
echo ""
echo "${YELLOW}Security note:${NC}"
echo "  - Keep $ENV_FILE secure (it's gitignored)"
echo "  - The bouncer API key is sensitive information"
echo "  - Monitor CrowdSec logs regularly"
echo ""
