#!/bin/bash

#############################################################
# Geochasse Docker - Restore Script
#############################################################
# This script restores backups created by backup.sh
#
# Usage:
#   ./scripts/restore.sh database <backup_file>
#   ./scripts/restore.sh uploads <backup_file>
#   ./scripts/restore.sh configs <backup_file>
#   ./scripts/restore.sh list
#
# Examples:
#   ./scripts/restore.sh list
#   ./scripts/restore.sh database backups/database_20250120_020000.sql.gz
#   ./scripts/restore.sh uploads backups/uploads_20250120_020000.tar.gz
#############################################################

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_DIR="$PROJECT_DIR/backups"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to display usage
usage() {
    echo "Usage: $0 {database|uploads|configs|list} [backup_file]"
    echo ""
    echo "Commands:"
    echo "  list                          - List available backups"
    echo "  database <backup_file.sql.gz> - Restore database from backup"
    echo "  uploads <backup_file.tar.gz>  - Restore uploads from backup"
    echo "  configs <backup_file.tar.gz>  - Restore configs from backup"
    echo ""
    echo "Examples:"
    echo "  $0 list"
    echo "  $0 database backups/database_20250120_020000.sql.gz"
    echo "  $0 uploads backups/uploads_20250120_020000.tar.gz"
    exit 1
}

# Function to check if Docker is running
check_docker() {
    if ! docker info &> /dev/null; then
        echo "${RED}Error: Docker is not running${NC}"
        exit 1
    fi
}

# Function to list available backups
list_backups() {
    echo ""
    echo "=================================================="
    echo "Available Backups"
    echo "=================================================="

    if [ ! -d "$BACKUP_DIR" ]; then
        echo "${YELLOW}No backup directory found${NC}"
        exit 0
    fi

    echo ""
    echo "${BLUE}Database Backups:${NC}"
    if ls "$BACKUP_DIR"/database_*.sql.gz 1> /dev/null 2>&1; then
        ls -lht "$BACKUP_DIR"/database_*.sql.gz | awk '{print $9, "-", $5, "-", $6, $7, $8}'
    else
        echo "  No database backups found"
    fi

    echo ""
    echo "${BLUE}Uploads Backups:${NC}"
    if ls "$BACKUP_DIR"/uploads_*.tar.gz 1> /dev/null 2>&1; then
        ls -lht "$BACKUP_DIR"/uploads_*.tar.gz | awk '{print $9, "-", $5, "-", $6, $7, $8}'
    else
        echo "  No uploads backups found"
    fi

    echo ""
    echo "${BLUE}Config Backups:${NC}"
    if ls "$BACKUP_DIR"/configs_*.tar.gz 1> /dev/null 2>&1; then
        ls -lht "$BACKUP_DIR"/configs_*.tar.gz | awk '{print $9, "-", $5, "-", $6, $7, $8}'
    else
        echo "  No config backups found"
    fi

    echo ""
}

# Function to confirm action
confirm() {
    local message="$1"
    echo ""
    echo "${YELLOW}WARNING: $message${NC}"
    read -p "Are you sure you want to continue? (yes/no): " -r
    echo
    if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
        echo "Operation cancelled"
        exit 0
    fi
}

# Function to restore database
restore_database() {
    local backup_file="$1"

    if [ ! -f "$backup_file" ]; then
        echo "${RED}Error: Backup file not found: $backup_file${NC}"
        exit 1
    fi

    confirm "This will REPLACE the current database with the backup!"

    echo ""
    echo "=================================================="
    echo "Restoring Database"
    echo "=================================================="

    # Check if containers are running
    if ! docker ps | grep -q "database"; then
        echo "${RED}Error: Database container is not running${NC}"
        echo "Start it with: docker compose up -d database"
        exit 1
    fi

    # Create a safety backup of current database
    SAFETY_BACKUP="$BACKUP_DIR/pre-restore_database_$(date +%Y%m%d_%H%M%S).sql"
    echo "Creating safety backup of current database..."
    if docker exec database pg_dump -U directus directus > "$SAFETY_BACKUP" 2>&1; then
        gzip "$SAFETY_BACKUP"
        echo "${GREEN}✓ Safety backup created: ${SAFETY_BACKUP}.gz${NC}"
    else
        echo "${RED}✗ Failed to create safety backup${NC}"
        exit 1
    fi

    # Stop Directus to prevent connections during restore
    echo "Stopping Directus container..."
    docker compose stop directus

    # Restore database
    echo "Restoring database from: $backup_file"

    if [[ "$backup_file" == *.gz ]]; then
        # Decompress and restore
        if gunzip -c "$backup_file" | docker exec -i database psql -U directus directus 2>&1; then
            echo "${GREEN}✓ Database restored successfully${NC}"
        else
            echo "${RED}✗ Database restore failed${NC}"
            echo "You can restore from the safety backup: ${SAFETY_BACKUP}.gz"
            exit 1
        fi
    else
        # Restore uncompressed file
        if docker exec -i database psql -U directus directus < "$backup_file" 2>&1; then
            echo "${GREEN}✓ Database restored successfully${NC}"
        else
            echo "${RED}✗ Database restore failed${NC}"
            echo "You can restore from the safety backup: ${SAFETY_BACKUP}.gz"
            exit 1
        fi
    fi

    # Restart Directus
    echo "Restarting Directus..."
    docker compose start directus

    echo ""
    echo "${GREEN}Database restoration complete!${NC}"
    echo "Safety backup available at: ${SAFETY_BACKUP}.gz"
}

# Function to restore uploads
restore_uploads() {
    local backup_file="$1"

    if [ ! -f "$backup_file" ]; then
        echo "${RED}Error: Backup file not found: $backup_file${NC}"
        exit 1
    fi

    confirm "This will REPLACE the current uploads directory!"

    echo ""
    echo "=================================================="
    echo "Restoring Uploads"
    echo "=================================================="

    UPLOADS_DIR="$PROJECT_DIR/directus/uploads"

    # Create safety backup of current uploads
    if [ -d "$UPLOADS_DIR" ]; then
        SAFETY_BACKUP="$BACKUP_DIR/pre-restore_uploads_$(date +%Y%m%d_%H%M%S).tar.gz"
        echo "Creating safety backup of current uploads..."
        tar -czf "$SAFETY_BACKUP" -C "$PROJECT_DIR/directus" uploads
        echo "${GREEN}✓ Safety backup created: $SAFETY_BACKUP${NC}"

        # Remove current uploads
        echo "Removing current uploads directory..."
        rm -rf "$UPLOADS_DIR"
    fi

    # Restore uploads
    echo "Restoring uploads from: $backup_file"
    tar -xzf "$backup_file" -C "$PROJECT_DIR/directus"

    echo "${GREEN}✓ Uploads restored successfully${NC}"
    echo "Safety backup available at: $SAFETY_BACKUP"
}

# Function to restore configs
restore_configs() {
    local backup_file="$1"

    if [ ! -f "$backup_file" ]; then
        echo "${RED}Error: Backup file not found: $backup_file${NC}"
        exit 1
    fi

    confirm "This will REPLACE the current configuration files!"

    echo ""
    echo "=================================================="
    echo "Restoring Configurations"
    echo "=================================================="

    # Create safety backup of current configs
    SAFETY_BACKUP="$BACKUP_DIR/pre-restore_configs_$(date +%Y%m%d_%H%M%S).tar.gz"
    echo "Creating safety backup of current configs..."
    cd "$PROJECT_DIR"
    tar -czf "$SAFETY_BACKUP" \
        compose.yml \
        compose.override.yml.dist \
        caddy/Caddyfile \
        caddy/Caddyfile.dev \
        directus/Dockerfile \
        .gitignore 2>/dev/null || true
    echo "${GREEN}✓ Safety backup created: $SAFETY_BACKUP${NC}"

    # Restore configs
    echo "Restoring configs from: $backup_file"
    tar -xzf "$backup_file" -C "$PROJECT_DIR"

    echo "${GREEN}✓ Configs restored successfully${NC}"
    echo "Safety backup available at: $SAFETY_BACKUP"
    echo ""
    echo "${YELLOW}Note: You may need to restart containers for changes to take effect:${NC}"
    echo "  docker compose down"
    echo "  docker compose up -d"
}

# Main function
main() {
    if [ $# -eq 0 ]; then
        usage
    fi

    local command="$1"
    local backup_file="$2"

    case "$command" in
        list)
            list_backups
            ;;
        database)
            if [ -z "$backup_file" ]; then
                echo "${RED}Error: Please specify a backup file${NC}"
                usage
            fi
            check_docker
            restore_database "$backup_file"
            ;;
        uploads)
            if [ -z "$backup_file" ]; then
                echo "${RED}Error: Please specify a backup file${NC}"
                usage
            fi
            restore_uploads "$backup_file"
            ;;
        configs)
            if [ -z "$backup_file" ]; then
                echo "${RED}Error: Please specify a backup file${NC}"
                usage
            fi
            restore_configs "$backup_file"
            ;;
        *)
            echo "${RED}Error: Unknown command '$command'${NC}"
            usage
            ;;
    esac
}

# Run main function
main "$@"
