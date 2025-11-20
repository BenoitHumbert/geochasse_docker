#!/bin/bash

#############################################################
# Geochasse Docker - Health Check & Monitoring Script
#############################################################
# This script monitors:
# - Docker container status
# - Disk usage
# - Service availability
# - Log errors
#
# Sends email alerts to: humbert.dev@gmail.com
#
# Usage: ./scripts/healthcheck.sh
# Recommended: Run every 15 minutes via cron
#############################################################

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
ALERT_EMAIL="humbert.dev@gmail.com"
HOSTNAME=$(hostname)

# Thresholds
DISK_USAGE_THRESHOLD=85  # Alert if disk usage > 85%
ERROR_LOG_THRESHOLD=10   # Alert if more than 10 errors in last check

# State file to track alerts (prevents spam)
STATE_DIR="$PROJECT_DIR/.healthcheck"
mkdir -p "$STATE_DIR"
LAST_ALERT_FILE="$STATE_DIR/last_alert"
ALERT_COOLDOWN=3600  # Minimum 1 hour between identical alerts

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to send email alert
send_alert() {
    local subject="$1"
    local message="$2"
    local alert_key="$3"

    # Check cooldown
    if [ -f "${LAST_ALERT_FILE}_${alert_key}" ]; then
        local last_alert=$(cat "${LAST_ALERT_FILE}_${alert_key}")
        local now=$(date +%s)
        local diff=$((now - last_alert))

        if [ $diff -lt $ALERT_COOLDOWN ]; then
            echo "${YELLOW}Alert cooldown active for '$alert_key' ($diff seconds ago)${NC}"
            return 0
        fi
    fi

    # Send alert
    if command -v mail &> /dev/null; then
        echo "$message" | mail -s "$subject" "$ALERT_EMAIL"
        echo "${GREEN}✓ Alert email sent: $subject${NC}"

        # Update last alert time
        date +%s > "${LAST_ALERT_FILE}_${alert_key}"
    else
        echo "${YELLOW}Warning: 'mail' command not found. Cannot send email alert.${NC}"
        echo "Subject: $subject"
        echo "Message: $message"
    fi
}

# Function to check if Docker is running
check_docker() {
    if ! docker info &> /dev/null; then
        echo "${RED}✗ Docker is not running${NC}"
        send_alert "🚨 CRITICAL: Docker Down - $HOSTNAME" \
                   "Docker is not running on $HOSTNAME. Please check immediately!" \
                   "docker_down"
        exit 1
    else
        echo "${GREEN}✓ Docker is running${NC}"
    fi
}

# Function to check container status
check_containers() {
    echo ""
    echo "---------------------------------------------------"
    echo "Checking Container Status..."
    echo "---------------------------------------------------"

    local containers=("caddy" "database" "directus")
    local all_healthy=true

    for container in "${containers[@]}"; do
        if docker ps | grep -q "$container"; then
            # Container is running - check health
            local health_status=$(docker inspect --format='{{.State.Health.Status}}' "$container" 2>/dev/null || echo "none")

            if [ "$health_status" = "healthy" ] || [ "$health_status" = "none" ]; then
                echo "${GREEN}✓ $container: running${NC}"
            else
                echo "${RED}✗ $container: unhealthy (status: $health_status)${NC}"
                all_healthy=false

                send_alert "⚠️ Container Unhealthy: $container - $HOSTNAME" \
                          "Container '$container' is unhealthy on $HOSTNAME.\nStatus: $health_status\nTime: $(date)" \
                          "container_unhealthy_$container"
            fi
        else
            echo "${RED}✗ $container: NOT RUNNING${NC}"
            all_healthy=false

            send_alert "🚨 Container Down: $container - $HOSTNAME" \
                      "Container '$container' is not running on $HOSTNAME.\nTime: $(date)" \
                      "container_down_$container"
        fi
    done

    if $all_healthy; then
        echo ""
        echo "${GREEN}All containers are healthy${NC}"
    fi
}

# Function to check disk usage
check_disk_usage() {
    echo ""
    echo "---------------------------------------------------"
    echo "Checking Disk Usage..."
    echo "---------------------------------------------------"

    # Get disk usage for project directory
    local disk_usage=$(df -h "$PROJECT_DIR" | awk 'NR==2 {print $5}' | sed 's/%//')
    local mount_point=$(df -h "$PROJECT_DIR" | awk 'NR==2 {print $6}')

    echo "Disk usage: ${disk_usage}% (mounted on $mount_point)"

    if [ "$disk_usage" -gt "$DISK_USAGE_THRESHOLD" ]; then
        echo "${RED}✗ Disk usage is above threshold ($DISK_USAGE_THRESHOLD%)${NC}"

        send_alert "⚠️ High Disk Usage - $HOSTNAME" \
                  "Disk usage is at ${disk_usage}% on $HOSTNAME (threshold: $DISK_USAGE_THRESHOLD%).\nMount point: $mount_point\nTime: $(date)" \
                  "disk_usage"
    else
        echo "${GREEN}✓ Disk usage is normal${NC}"
    fi

    # Check specific directories
    echo ""
    echo "Directory sizes:"
    du -sh "$PROJECT_DIR/data" 2>/dev/null | awk '{print "  Database: " $1}' || echo "  Database: N/A"
    du -sh "$PROJECT_DIR/directus/uploads" 2>/dev/null | awk '{print "  Uploads: " $1}' || echo "  Uploads: N/A"
    du -sh "$PROJECT_DIR/backups" 2>/dev/null | awk '{print "  Backups: " $1}' || echo "  Backups: N/A"
    du -sh "$PROJECT_DIR/caddy/data" 2>/dev/null | awk '{print "  Caddy data: " $1}' || echo "  Caddy data: N/A"
}

# Function to check service availability
check_service_availability() {
    echo ""
    echo "---------------------------------------------------"
    echo "Checking Service Availability..."
    echo "---------------------------------------------------"

    # Check if Caddy is responding
    if curl -f -s -o /dev/null -w "%{http_code}" http://localhost:8080 > /dev/null 2>&1; then
        echo "${GREEN}✓ Caddy is responding on port 8080${NC}"
    else
        echo "${RED}✗ Caddy is not responding on port 8080${NC}"

        send_alert "⚠️ Service Unavailable: Caddy - $HOSTNAME" \
                  "Caddy is not responding on $HOSTNAME.\nTime: $(date)" \
                  "caddy_unavailable"
    fi

    # Check Directus health endpoint (internal)
    if docker exec directus wget --spider -q http://127.0.0.1:8055/_/health 2>/dev/null; then
        echo "${GREEN}✓ Directus health endpoint is responding${NC}"
    else
        echo "${RED}✗ Directus health endpoint is not responding${NC}"

        send_alert "⚠️ Service Unavailable: Directus - $HOSTNAME" \
                  "Directus health endpoint is not responding on $HOSTNAME.\nTime: $(date)" \
                  "directus_unavailable"
    fi

    # Check database connectivity
    if docker exec database pg_isready -U directus -h localhost > /dev/null 2>&1; then
        echo "${GREEN}✓ Database is accepting connections${NC}"
    else
        echo "${RED}✗ Database is not accepting connections${NC}"

        send_alert "🚨 Database Unavailable - $HOSTNAME" \
                  "PostgreSQL is not accepting connections on $HOSTNAME.\nTime: $(date)" \
                  "database_unavailable"
    fi
}

# Function to check recent errors in logs
check_error_logs() {
    echo ""
    echo "---------------------------------------------------"
    echo "Checking Recent Errors in Logs..."
    echo "---------------------------------------------------"

    local error_count=0

    # Check Directus logs for errors (last 100 lines)
    if docker ps | grep -q "directus"; then
        local directus_errors=$(docker logs directus --tail 100 2>&1 | grep -i "error" | wc -l)
        error_count=$((error_count + directus_errors))

        if [ "$directus_errors" -gt 0 ]; then
            echo "${YELLOW}⚠ Found $directus_errors error(s) in Directus logs${NC}"
        else
            echo "${GREEN}✓ No errors in Directus logs${NC}"
        fi
    fi

    # Check database logs for errors (last 100 lines)
    if docker ps | grep -q "database"; then
        local db_errors=$(docker logs database --tail 100 2>&1 | grep -i "error\|fatal" | wc -l)
        error_count=$((error_count + db_errors))

        if [ "$db_errors" -gt 0 ]; then
            echo "${YELLOW}⚠ Found $db_errors error(s) in Database logs${NC}"
        else
            echo "${GREEN}✓ No errors in Database logs${NC}"
        fi
    fi

    # Alert if too many errors
    if [ "$error_count" -gt "$ERROR_LOG_THRESHOLD" ]; then
        echo "${RED}✗ Total errors ($error_count) exceed threshold ($ERROR_LOG_THRESHOLD)${NC}"

        send_alert "⚠️ High Error Count - $HOSTNAME" \
                  "Found $error_count errors in recent logs on $HOSTNAME (threshold: $ERROR_LOG_THRESHOLD).\nTime: $(date)\n\nCheck logs with:\ndocker logs directus --tail 50\ndocker logs database --tail 50" \
                  "high_error_count"
    fi
}

# Function to check SSL certificate expiry (if in production)
check_ssl_cert() {
    echo ""
    echo "---------------------------------------------------"
    echo "Checking SSL Certificate..."
    echo "---------------------------------------------------"

    # Check if Caddy has certificates
    local cert_dir="$PROJECT_DIR/caddy/data/caddy/certificates"

    if [ -d "$cert_dir" ]; then
        echo "${GREEN}✓ SSL certificate directory exists${NC}"

        # Check expiry (simplified - Caddy auto-renews)
        echo "Note: Caddy handles SSL certificate renewal automatically"
    else
        echo "${YELLOW}⚠ SSL certificate directory not found (may not be in production)${NC}"
    fi
}

# Function to display summary
display_summary() {
    echo ""
    echo "=================================================="
    echo "Health Check Summary - $(date)"
    echo "=================================================="
    echo "Hostname: $HOSTNAME"
    echo "Project: $PROJECT_DIR"
    echo "Alert email: $ALERT_EMAIL"
    echo "=================================================="
}

# Main function
main() {
    display_summary

    check_docker
    check_containers
    check_disk_usage
    check_service_availability
    check_error_logs
    check_ssl_cert

    echo ""
    echo "${GREEN}Health check complete${NC}"
    echo ""
}

# Run main function
main
