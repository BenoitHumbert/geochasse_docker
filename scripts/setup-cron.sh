#!/bin/bash

#############################################################
# Geochasse Docker - Cron Setup Script
#############################################################
# This script sets up automated tasks via cron:
# - Daily backups at 2:00 AM
# - Health checks every 15 minutes
#
# Usage: sudo ./scripts/setup-cron.sh
#############################################################

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "=================================================="
echo "Geochasse Docker - Cron Setup"
echo "=================================================="
echo ""

# Check if running as root (required for cron setup on some systems)
if [ "$EUID" -ne 0 ] && [ "$(uname)" != "Darwin" ]; then
    echo "${YELLOW}Note: You may need to run this with sudo on Linux systems${NC}"
fi

# Create cron jobs
CRON_BACKUP="0 2 * * * cd $PROJECT_DIR && $SCRIPT_DIR/backup.sh >> $PROJECT_DIR/backups/backup_cron.log 2>&1"
CRON_HEALTHCHECK="*/15 * * * * cd $PROJECT_DIR && $SCRIPT_DIR/healthcheck.sh >> $PROJECT_DIR/logs/healthcheck.log 2>&1"

# Create logs directory
mkdir -p "$PROJECT_DIR/logs"

echo "Setting up the following cron jobs:"
echo ""
echo "1. Daily Backup (2:00 AM):"
echo "   $CRON_BACKUP"
echo ""
echo "2. Health Check (every 15 minutes):"
echo "   $CRON_HEALTHCHECK"
echo ""

# Function to add cron job if it doesn't exist
add_cron_job() {
    local cron_job="$1"
    local description="$2"

    # Check if cron job already exists
    if crontab -l 2>/dev/null | grep -F "$SCRIPT_DIR" | grep -F "$description" > /dev/null; then
        echo "${YELLOW}✓ $description cron job already exists${NC}"
    else
        # Add cron job
        (crontab -l 2>/dev/null; echo "$cron_job") | crontab -
        echo "${GREEN}✓ Added $description cron job${NC}"
    fi
}

# Detect OS
if [ "$(uname)" = "Darwin" ]; then
    echo "${YELLOW}macOS detected${NC}"
    echo ""
    echo "On macOS, you have two options:"
    echo ""
    echo "Option 1: Use cron (traditional, may need Full Disk Access permission)"
    echo "Option 2: Use launchd (recommended for macOS)"
    echo ""
    read -p "Would you like to set up cron jobs? (yes/no): " -r
    echo

    if [[ $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
        add_cron_job "$CRON_BACKUP" "backup"
        add_cron_job "$CRON_HEALTHCHECK" "healthcheck"

        echo ""
        echo "${GREEN}Cron jobs have been set up!${NC}"
        echo ""
        echo "${YELLOW}Important for macOS:${NC}"
        echo "1. Give Terminal/iTerm Full Disk Access in System Settings > Privacy & Security"
        echo "2. Allow cron to access files when prompted"
        echo ""
    fi

    echo "To set up launchd (recommended for macOS):"
    echo "1. Create plist files in ~/Library/LaunchAgents/"
    echo "2. Load them with: launchctl load ~/Library/LaunchAgents/com.geochasse.backup.plist"
    echo ""
    echo "Example plist files are available in the documentation."

else
    # Linux
    echo "${GREEN}Linux detected${NC}"
    echo ""

    add_cron_job "$CRON_BACKUP" "backup"
    add_cron_job "$CRON_HEALTHCHECK" "healthcheck"

    echo ""
    echo "${GREEN}Cron jobs have been set up!${NC}"
fi

# Display current cron jobs
echo ""
echo "=================================================="
echo "Current Cron Jobs:"
echo "=================================================="
crontab -l 2>/dev/null | grep "$SCRIPT_DIR" || echo "No Geochasse cron jobs found"

echo ""
echo "=================================================="
echo "Setup Complete!"
echo "=================================================="
echo ""
echo "The following tasks are now automated:"
echo "✓ Daily backups at 2:00 AM"
echo "✓ Health checks every 15 minutes"
echo ""
echo "Logs will be saved to:"
echo "  Backup logs: $PROJECT_DIR/backups/backup_cron.log"
echo "  Health check logs: $PROJECT_DIR/logs/healthcheck.log"
echo ""
echo "To view cron jobs: crontab -l"
echo "To edit cron jobs: crontab -e"
echo "To remove all Geochasse cron jobs:"
echo "  crontab -l | grep -v '$SCRIPT_DIR' | crontab -"
echo ""

# Test email configuration
echo "Testing email configuration..."
echo ""

if command -v mail &> /dev/null; then
    echo "${GREEN}✓ 'mail' command is available${NC}"
    echo ""
    read -p "Would you like to send a test email to humbert.dev@gmail.com? (yes/no): " -r
    echo

    if [[ $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
        echo "Test email from Geochasse monitoring system on $(hostname)" | \
            mail -s "✅ Test Email - Geochasse Monitoring Setup" humbert.dev@gmail.com
        echo "${GREEN}✓ Test email sent!${NC}"
    fi
else
    echo "${RED}✗ 'mail' command not found${NC}"
    echo ""
    echo "Email alerts will not work without a mail command."
    echo "To install on Debian/Ubuntu: sudo apt-get install mailutils"
    echo "To install on CentOS/RHEL: sudo yum install mailx"
    echo "To install on macOS: (built-in, but may need configuration)"
fi

echo ""
