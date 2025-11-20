# Geochasse Docker - Directus CMS with Caddy

Production-ready Docker Compose setup for Directus CMS with Caddy reverse proxy, PostgreSQL/PostGIS database, automated backups, and monitoring.

## 📋 Table of Contents

- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Configuration](#configuration)
- [Security Features](#security-features)
- [Backup & Restore](#backup--restore)
- [Monitoring & Alerts](#monitoring--alerts)
- [Troubleshooting](#troubleshooting)
- [Production Deployment](#production-deployment)

---

## 🏗️ Architecture

### Services

- **Caddy** (ports 8080, 8443): Reverse proxy with automatic HTTPS
- **Directus** (internal only): Headless CMS
- **PostgreSQL/PostGIS**: Database with geospatial support

### Network Segmentation

- **Frontend network**: Caddy ↔ Directus
- **Backend network**: Directus ↔ Database

The database is isolated from direct internet access.

---

## ✅ Prerequisites

- Docker Engine 20.10+
- Docker Compose 2.0+
- Minimum 4GB RAM
- 20GB free disk space
- (Production) Domain name with DNS configured

---

## 🚀 Quick Start

### 1. Clone and Setup

```bash
# Navigate to project directory
cd geochasse_docker

# Create secrets from templates
cp secrets/database_password.txt.dist secrets/database_password.txt
cp secrets/directus_admin_password.txt.dist secrets/directus_admin_password.txt

# Edit secrets with strong passwords
nano secrets/database_password.txt
nano secrets/directus_admin_password.txt

# Generate Directus secret key
echo "$(openssl rand -base64 64)" > secrets/directus_secret.txt

# Set email password
echo "your-email-password" > secrets/email_smtp_password.txt

# Secure permissions
chmod 600 secrets/*.txt
chmod 700 secrets/
```

### 2. Development Setup

```bash
# Copy override template
cp compose.override.yml.dist compose.override.yml

# Start services
docker compose up -d

# View logs
docker compose logs -f

# Access Directus
# Open http://localhost:8056 in your browser
```

### 3. Production Setup

```bash
# Edit production configuration
nano compose.yml
# Update PUBLIC_URL to your domain

# Start services
docker compose up -d

# Directus will be available at your configured domain via HTTPS
```

---

## ⚙️ Configuration

### Environment Variables

Key environment variables in `compose.yml`:

```yaml
# Directus
PUBLIC_URL: 'https://geochasse_directus.bhdev.org'
ADMIN_EMAIL: 'humbert.dev@gmail.com'
LOG_LEVEL: 'warn'
CORS_ORIGIN: 'https://your-frontend.com'

# Email (SMTP)
EMAIL_SMTP_HOST: 'mail.your-server.de'
EMAIL_SMTP_USER: 'no-reply-geochasse@bhdev.org'
```

### Resource Limits

Current configuration:
- **Caddy**: 1 CPU, 512 MB RAM
- **Directus**: 2 CPUs, 2 GB RAM
- **Database**: 2 CPUs, 2 GB RAM

Adjust in `compose.yml` under each service's `deploy.resources` section.

### Logging

All services use JSON logging with rotation:
- Max file size: 10 MB
- Files kept: 3
- Total max per service: ~30 MB

---

## 🔒 Security Features

### Network Security
- ✅ Network segmentation (frontend/backend)
- ✅ Database not exposed to internet
- ✅ Directus only accessible via Caddy reverse proxy

### Caddy Security Headers
- ✅ HSTS (HTTP Strict Transport Security)
- ✅ X-Frame-Options (prevents clickjacking)
- ✅ X-Content-Type-Options (prevents MIME sniffing)
- ✅ Content Security Policy
- ✅ Referrer Policy

### Rate Limiting
- Production: 100 requests/minute per IP
- Development: 200 requests/minute per IP

### CORS Configuration
- Whitelist specific origins only
- Credentials support enabled
- Specific methods and headers allowed

### Docker Secrets
All sensitive data stored as Docker secrets:
- Database password
- Directus secret key
- Admin password
- SMTP password

---

## 💾 Backup & Restore

### Automated Backups

Setup automated backups:

```bash
# Install cron jobs (daily backups + monitoring)
./scripts/setup-cron.sh
```

This creates:
- Daily database backup at 2:00 AM
- Daily uploads backup
- Health checks every 15 minutes
- Email alerts to humbert.dev@gmail.com

### Manual Backup

```bash
# Run backup script
./scripts/backup.sh

# Backups are saved in ./backups/ directory:
# - database_YYYYMMDD_HHMMSS.sql.gz
# - uploads_YYYYMMDD_HHMMSS.tar.gz
# - configs_YYYYMMDD_HHMMSS.tar.gz
```

### List Available Backups

```bash
./scripts/restore.sh list
```

### Restore from Backup

```bash
# Restore database
./scripts/restore.sh database backups/database_20250120_020000.sql.gz

# Restore uploads
./scripts/restore.sh uploads backups/uploads_20250120_020000.tar.gz

# Restore configs
./scripts/restore.sh configs backups/configs_20250120_020000.tar.gz
```

**Important**: The restore script creates safety backups before restoring.

### Backup Retention

- Automatic cleanup of backups older than 30 days
- Configurable in `scripts/backup.sh` (RETENTION_DAYS variable)

---

## 📊 Monitoring & Alerts

### Health Checks

Run manual health check:

```bash
./scripts/healthcheck.sh
```

Checks:
- ✅ Docker running
- ✅ Container status (caddy, database, directus)
- ✅ Disk usage (alerts if >85%)
- ✅ Service availability (HTTP responses)
- ✅ Recent errors in logs
- ✅ SSL certificate status

### Email Alerts

Alerts are sent to `humbert.dev@gmail.com` for:
- 🚨 Docker not running
- 🚨 Container stopped or unhealthy
- ⚠️ High disk usage (>85%)
- ⚠️ Service unavailable
- ⚠️ High error count in logs
- ✅ Backup success/failure

**Alert Cooldown**: Minimum 1 hour between identical alerts to prevent spam.

### Test Email Configuration

```bash
./scripts/setup-cron.sh
# Follow prompts to send test email
```

**Note**: Requires `mail` command installed on the system.

---

## 🔧 Troubleshooting

### Containers Won't Start

```bash
# Check container logs
docker compose logs caddy
docker compose logs directus
docker compose logs database

# Check container status
docker compose ps

# Restart specific service
docker compose restart directus
```

### Database Connection Issues

```bash
# Test database connection
docker exec database pg_isready -U directus -h localhost

# Access database directly
docker exec -it database psql -U directus

# Check database logs
docker compose logs database --tail 50
```

### "Port already in use" Error

The project is configured to use:
- Port 8080 (HTTP)
- Port 8443 (HTTPS)
- No Directus port exposed (internal only)

If ports conflict, edit `compose.yml`:

```yaml
caddy:
  ports:
    - "8080:80"    # Change 8080 to another port
    - "8443:443"   # Change 8443 to another port
```

### Directus Not Accessible

**Development**:
```bash
# Directus should be accessible via Caddy only
curl http://localhost:8080/_/health
```

**Production**:
```bash
# Check if Caddy is routing correctly
curl https://your-domain.com/_/health
```

### High Disk Usage

```bash
# Check disk usage breakdown
du -sh data/ directus/uploads/ backups/ caddy/data/

# Clean old backups manually
find backups/ -name "*.gz" -mtime +30 -delete

# Clean Docker system
docker system prune -a --volumes
```

### Email Alerts Not Working

```bash
# Check if mail command exists
which mail

# Install mail (Ubuntu/Debian)
sudo apt-get install mailutils

# Install mail (CentOS/RHEL)
sudo yum install mailx

# Test email manually
echo "Test" | mail -s "Test Subject" humbert.dev@gmail.com
```

---

## 🚀 Production Deployment

### Pre-Deployment Checklist

- [ ] Update `PUBLIC_URL` in `compose.yml`
- [ ] Update `CORS_ORIGIN` with your frontend domains
- [ ] Generate strong secrets (64+ characters)
- [ ] Set correct `ADMIN_EMAIL`
- [ ] Configure SMTP settings
- [ ] Update Caddy domain in `caddy/Caddyfile`
- [ ] Test backup/restore process
- [ ] Setup automated backups (cron)
- [ ] Configure off-site backup storage (optional)
- [ ] Test email alerts
- [ ] Review resource limits

### Deploy

```bash
# Pull latest images
docker compose pull

# Build custom Directus image
docker compose build

# Start in production mode
docker compose up -d

# Verify all containers are healthy
docker compose ps

# Check logs
docker compose logs -f

# Run health check
./scripts/healthcheck.sh
```

### First-Time Setup

1. Access Directus admin panel at your domain
2. Login with credentials from `secrets/directus_admin_password.txt`
3. Configure your data model
4. Test backup: `./scripts/backup.sh`
5. Test restore: `./scripts/restore.sh list`

### Updates & Maintenance

```bash
# Backup before update
./scripts/backup.sh

# Pull new images
docker compose pull

# Rebuild if needed
docker compose build --no-cache

# Restart services
docker compose up -d

# Verify
docker compose ps
./scripts/healthcheck.sh
```

### SSL Certificate

Caddy automatically obtains and renews Let's Encrypt certificates.

**Requirements**:
- Domain pointing to server's IP
- Ports 80 and 443 accessible from internet (in production)
- Correct domain in `caddy/Caddyfile`

---

## 📁 Project Structure

```
geochasse_docker/
├── compose.yml                 # Main Docker Compose file (production)
├── compose.override.yml.dist   # Development override template
├── compose.override.yml        # Development override (gitignored)
├── .gitignore                  # Git ignore rules
├── README.md                   # This file
│
├── caddy/
│   ├── Caddyfile               # Production Caddy config
│   ├── Caddyfile.dev           # Development Caddy config
│   ├── data/                   # SSL certs & runtime data (gitignored)
│   └── config/                 # Runtime config (gitignored)
│
├── directus/
│   ├── Dockerfile              # Custom Directus image
│   ├── uploads/                # User uploads (gitignored)
│   └── templates/              # Email templates
│
├── secrets/
│   ├── *.txt                   # Secret files (gitignored)
│   └── *.txt.dist              # Secret templates
│
├── scripts/
│   ├── backup.sh               # Automated backup script
│   ├── restore.sh              # Restore script
│   ├── healthcheck.sh          # Monitoring & alerts
│   └── setup-cron.sh           # Cron job installer
│
├── data/
│   └── database/               # PostgreSQL data (gitignored)
│
├── backups/                    # Backup storage (gitignored)
└── logs/                       # Application logs (gitignored)
```

---

## 📞 Support & Contact

- **Admin Email**: humbert.dev@gmail.com
- **Alert Email**: humbert.dev@gmail.com

---

## 📝 License

Private project - Geochasse

---

## 🔄 Changelog

### Version 2.0 (2025-01-20)

**Security Enhancements**:
- Added network segmentation (frontend/backend)
- Removed direct Directus port exposure
- Added Caddy security headers (HSTS, CSP, X-Frame-Options, etc.)
- Implemented rate limiting (100 req/min)
- Enhanced CORS configuration

**Infrastructure**:
- Upgraded PostgreSQL: 13-master → 16-3.4 (stable)
- Added resource limits to all services
- Configured log rotation (10MB max, 3 files)
- Changed log level: error → warn

**Monitoring & Backups**:
- Created automated backup script
- Created restore script with safety backups
- Implemented health check monitoring
- Added email alerting system
- Created cron setup script

**Documentation**:
- Complete README with troubleshooting
- Inline script documentation
- Configuration examples

---

## 🛡️ Security Notes

### Important Security Practices

1. **Never commit secrets**: All secrets are gitignored
2. **Use strong passwords**: Minimum 64 characters for secrets
3. **Rotate secrets regularly**: Change passwords every 90 days
4. **Monitor logs**: Check for suspicious activity
5. **Keep updated**: Regularly update Docker images
6. **Backup regularly**: Test restore process monthly
7. **Limit access**: Use firewall rules in production
8. **Review CORS**: Only allow trusted origins

### Secrets Management

All secrets must have `600` permissions:

```bash
chmod 600 secrets/*.txt
chmod 700 secrets/
```

To generate secure secrets:

```bash
# Database password (64 characters)
openssl rand -base64 48

# Directus secret (larger)
openssl rand -base64 64
```

---

**Last Updated**: 2025-01-20
**Version**: 2.0
**Maintainer**: humbert.dev@gmail.com
