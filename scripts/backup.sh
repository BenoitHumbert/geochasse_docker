#!/bin/bash

#############################################################
# Geochasse Docker - Automated Backup Script
#############################################################
# This script backs up:
# - PostgreSQL database
# - Directus uploads directory
# - Configuration files
#
# Usage: ./scripts/backup.sh
# Recommended: Run daily via cron at 2 AM
#############################################################

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_DIR="$PROJECT_DIR/backups"
DATE=$(date +%Y%m%d_%H%M%S)
RETENTION_DAYS=30

# Email configuration for alerts
ALERT_EMAIL="humbert.dev@gmail.com"
HOSTNAME=$(hostname)

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Create backup directory if it doesn't exist
mkdir -p "$BACKUP_DIR"

# Logging
LOG_FILE="$BACKUP_DIR/backup_$DATE.log"
exec 1> >(tee -a "$LOG_FILE")
exec 2>&1

echo "=================================================="
echo "Geochasse Backup Started: $(date)"
echo "=================================================="

# Function to send email alert
send_alert() {
    local subject="$1"
    local message="$2"

    if command -v mail &> /dev/null; then
        echo "$message" | mail -s "$subject" "$ALERT_EMAIL"
    else
        echo "${YELLOW}Warning: 'mail' command not found. Cannot send email alert.${NC}"
        echo "Subject: $subject"
        echo "Message: $message"
    fi
}

# Function to check if Docker is running
check_docker() {
    if ! docker info &> /dev/null; then
        echo "${RED}Error: Docker is not running${NC}"
        send_alert "❌ Backup Failed - $HOSTNAME" "Docker is not running on $HOSTNAME"
        exit 1
    fi
}

# Function to backup PostgreSQL database
backup_database() {
    echo ""
    echo "---------------------------------------------------"
    echo "Backing up PostgreSQL database..."
    echo "---------------------------------------------------"

    DB_BACKUP_FILE="$BACKUP_DIR/database_$DATE.sql"

    if docker exec database pg_dump -U directus directus > "$DB_BACKUP_FILE" 2>&1; then
        # Compress the backup
        gzip "$DB_BACKUP_FILE"
        DB_SIZE=$(du -h "${DB_BACKUP_FILE}.gz" | cut -f1)
        echo "${GREEN}✓ Database backup successful: ${DB_BACKUP_FILE}.gz ($DB_SIZE)${NC}"
        return 0
    else
        echo "${RED}✗ Database backup failed${NC}"
        send_alert "❌ Database Backup Failed - $HOSTNAME" "PostgreSQL backup failed on $HOSTNAME at $(date)"
        return 1
    fi
}

# Function to backup uploads directory
backup_uploads() {
    echo ""
    echo "---------------------------------------------------"
    echo "Backing up Directus uploads..."
    echo "---------------------------------------------------"

    UPLOADS_DIR="$PROJECT_DIR/directus/uploads"
    UPLOADS_BACKUP_FILE="$BACKUP_DIR/uploads_$DATE.tar.gz"

    if [ -d "$UPLOADS_DIR" ]; then
        if tar -czf "$UPLOADS_BACKUP_FILE" -C "$PROJECT_DIR/directus" uploads 2>&1; then
            UPLOADS_SIZE=$(du -h "$UPLOADS_BACKUP_FILE" | cut -f1)
            echo "${GREEN}✓ Uploads backup successful: $UPLOADS_BACKUP_FILE ($UPLOADS_SIZE)${NC}"
            return 0
        else
            echo "${RED}✗ Uploads backup failed${NC}"
            send_alert "⚠️ Uploads Backup Failed - $HOSTNAME" "Directus uploads backup failed on $HOSTNAME at $(date)"
            return 1
        fi
    else
        echo "${YELLOW}⚠ Uploads directory not found, skipping...${NC}"
        return 0
    fi
}

# Function to backup configuration files
backup_configs() {
    echo ""
    echo "---------------------------------------------------"
    echo "Backing up configuration files..."
    echo "---------------------------------------------------"

    CONFIG_BACKUP_FILE="$BACKUP_DIR/configs_$DATE.tar.gz"

    cd "$PROJECT_DIR"
    if tar -czf "$CONFIG_BACKUP_FILE" \
        compose.yml \
        compose.override.yml.dist \
        caddy/Caddyfile \
        caddy/Caddyfile.dev \
        directus/Dockerfile \
        .gitignore 2>&1; then
        CONFIG_SIZE=$(du -h "$CONFIG_BACKUP_FILE" | cut -f1)
        echo "${GREEN}✓ Configuration backup successful: $CONFIG_BACKUP_FILE ($CONFIG_SIZE)${NC}"
        return 0
    else
        echo "${RED}✗ Configuration backup failed${NC}"
        return 1
    fi
}

# Function to clean old backups
cleanup_old_backups() {
    echo ""
    echo "---------------------------------------------------"
    echo "Cleaning up old backups (older than $RETENTION_DAYS days)..."
    echo "---------------------------------------------------"

    DELETED_COUNT=$(find "$BACKUP_DIR" -name "database_*.sql.gz" -type f -mtime +$RETENTION_DAYS -delete -print | wc -l)
    echo "Deleted $DELETED_COUNT old database backups"

    DELETED_COUNT=$(find "$BACKUP_DIR" -name "uploads_*.tar.gz" -type f -mtime +$RETENTION_DAYS -delete -print | wc -l)
    echo "Deleted $DELETED_COUNT old upload backups"

    DELETED_COUNT=$(find "$BACKUP_DIR" -name "configs_*.tar.gz" -type f -mtime +$RETENTION_DAYS -delete -print | wc -l)
    echo "Deleted $DELETED_COUNT old config backups"

    DELETED_COUNT=$(find "$BACKUP_DIR" -name "backup_*.log" -type f -mtime +$RETENTION_DAYS -delete -print | wc -l)
    echo "Deleted $DELETED_COUNT old log files"
}

# Function to display backup summary
backup_summary() {
    echo ""
    echo "=================================================="
    echo "Backup Summary"
    echo "=================================================="

    TOTAL_SIZE=$(du -sh "$BACKUP_DIR" | cut -f1)
    BACKUP_COUNT=$(find "$BACKUP_DIR" -name "database_*.sql.gz" | wc -l)

    echo "Total backups: $BACKUP_COUNT"
    echo "Total backup size: $TOTAL_SIZE"
    echo "Backup location: $BACKUP_DIR"
    echo ""

    echo "Recent backups:"
    ls -lht "$BACKUP_DIR" | grep -E "(database_|uploads_|configs_)" | head -10
}

# Main backup process
main() {
    local exit_code=0

    # Check Docker
    check_docker

    # Run backups
    backup_database || exit_code=1
    backup_uploads || exit_code=1
    backup_configs || exit_code=1

    # Cleanup old backups
    cleanup_old_backups

    # Display summary
    backup_summary

    echo ""
    echo "=================================================="
    if [ $exit_code -eq 0 ]; then
        echo "${GREEN}Backup completed successfully: $(date)${NC}"
        echo "=================================================="
        send_alert "✅ Backup Successful - $HOSTNAME" "All backups completed successfully on $HOSTNAME at $(date)"
    else
        echo "${RED}Backup completed with errors: $(date)${NC}"
        echo "=================================================="
        send_alert "⚠️ Backup Completed with Errors - $HOSTNAME" "Some backups failed on $HOSTNAME at $(date). Check logs at $LOG_FILE"
    fi

    exit $exit_code
}

# Run main function
main
