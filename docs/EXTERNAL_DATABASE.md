# Configuration avec base de données externe

Ce guide explique comment configurer Directus avec une base de données PostgreSQL hébergée sur un serveur distant.

## Avantages

- ✅ Séparation complète des services
- ✅ Réplication PostgreSQL native (master/replica)
- ✅ Scalabilité horizontale
- ✅ Backups indépendants
- ✅ Haute disponibilité
- ✅ Meilleure performance (ressources dédiées)

## Configuration rapide

**Toutes les modifications nécessaires sont déjà commentées dans le fichier `compose.yml`**. Il suffit de :

1. Suivre les étapes ci-dessous pour préparer le serveur PostgreSQL distant
2. Modifier `compose.yml` selon les commentaires (commenter la section `database`, décommenter les variables `DB_HOST`, etc.)
3. Redéployer avec `docker compose up -d`

---

## Option 1 : PostgreSQL sur serveur distant (Recommandé)

### 1. Préparer le serveur de base de données

Sur le **serveur PostgreSQL** (par exemple : `db.example.com`) :

```bash
# Installer PostgreSQL et PostGIS
sudo apt update
sudo apt install -y postgresql-16 postgresql-16-postgis-3

# Configurer PostgreSQL pour accepter les connexions distantes
sudo nano /etc/postgresql/16/main/postgresql.conf
```

Modifier :
```conf
listen_addresses = '*'  # Accepter les connexions de toutes les IPs
max_connections = 100
shared_buffers = 256MB
```

Configurer l'authentification :
```bash
sudo nano /etc/postgresql/16/main/pg_hba.conf
```

Ajouter à la fin :
```conf
# Allow connections from Directus server
host    directus    directus    <IP_SERVEUR_DIRECTUS>/32    scram-sha-256
```

Redémarrer PostgreSQL :
```bash
sudo systemctl restart postgresql
```

### 2. Créer l'utilisateur et la base

```bash
sudo -u postgres psql
```

```sql
-- Créer l'utilisateur
CREATE USER directus WITH ENCRYPTED PASSWORD 'votre_mot_de_passe_fort';

-- Créer la base de données
CREATE DATABASE directus OWNER directus;

-- Se connecter à la base
\c directus

-- Activer PostGIS
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS postgis_topology;

-- Donner tous les privilèges
GRANT ALL PRIVILEGES ON DATABASE directus TO directus;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO directus;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO directus;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO directus;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO directus;

\q
```

### 3. Configurer le firewall

```bash
# Autoriser uniquement le serveur Directus
sudo ufw allow from <IP_SERVEUR_DIRECTUS> to any port 5432
sudo ufw enable
```

### 4. Modifier compose.yml sur le serveur Directus

Éditer le fichier `compose.yml` en suivant les commentaires déjà présents dans le fichier :

1. **Commenter le service `database`** (lignes 50-85) :
```yaml
# database:
#   image: postgis/postgis:16-3.4
#   ...toute la section
```

2. **Modifier les variables dans le service `directus`** :
```yaml
# Commenter cette ligne:
# DB_HOST: "database"

# Décommenter et modifier:
DB_HOST: "db.example.com"      # Votre serveur PostgreSQL
DB_PORT: "5432"
DB_SSL: "true"                 # Activer SSL
```

3. **Optionnel : Commenter `depends_on` dans le service `directus`** (lignes 100-102)
4. **Optionnel : Retirer `backend` des networks du service `directus`** (ligne 91)
5. **Optionnel : Commenter le réseau `backend`** (lignes 225-226)

### 5. Créer le fichier secret avec le mot de passe

```bash
# Sur le serveur Directus
printf "votre_mot_de_passe_fort" > secrets/database_password.txt
chmod 600 secrets/database_password.txt
```

### 6. Tester la connexion

Avant de lancer Directus, tester la connexion :

```bash
# Installer psql client si nécessaire
sudo apt install postgresql-client

# Tester la connexion
psql -h db.example.com -U directus -d directus
# Entrer le mot de passe quand demandé
```

### 7. Déployer

```bash
docker compose up -d
docker compose logs -f directus
```

---

## Option 2 : Réplication PostgreSQL (Haute disponibilité)

Pour une vraie réplication avec failover automatique :

### Architecture

```
Serveur 1 (Master)        Serveur 2 (Replica)
   PostgreSQL  ------------>  PostgreSQL
   (Lecture/Écriture)         (Lecture seule)
        ^                           |
        |                           |
        +------ Directus -----------+
                (Failover automatique)
```

### Configuration du Master

```bash
# Sur le serveur PostgreSQL master
sudo nano /etc/postgresql/16/main/postgresql.conf
```

```conf
wal_level = replica
max_wal_senders = 3
wal_keep_size = 64
```

```bash
# Créer un utilisateur de réplication
sudo -u postgres psql
```

```sql
CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD 'replication_password';
```

### Configuration du Replica

```bash
# Sur le serveur PostgreSQL replica
# Arrêter PostgreSQL
sudo systemctl stop postgresql

# Supprimer les données existantes
sudo rm -rf /var/lib/postgresql/16/main/*

# Copier les données du master
sudo -u postgres pg_basebackup -h <MASTER_IP> -D /var/lib/postgresql/16/main -U replicator -P -v -R

# Démarrer le replica
sudo systemctl start postgresql
```

### Configuration Directus avec PgBouncer (Recommandé)

Pour gérer le failover automatique, utiliser PgBouncer :

```yaml
services:
  pgbouncer:
    image: edoburu/pgbouncer:latest
    restart: always
    environment:
      DB_HOST: db-master.example.com
      DB_PORT: 5432
      DB_NAME: directus
      DB_USER: directus
      DB_PASSWORD_FILE: /run/secrets/database_password
      POOL_MODE: transaction
      MAX_CLIENT_CONN: 100
      DEFAULT_POOL_SIZE: 20
    secrets:
      - database_password
    networks:
      - frontend
    expose:
      - "5432"

  directus:
    # ...
    environment:
      DB_HOST: "pgbouncer"  # Se connecter via PgBouncer
      DB_PORT: "5432"
      # ... reste de la config
```

---

## Option 3 : Base de données managée (Cloud)

Utiliser un service managé comme :
- **AWS RDS PostgreSQL**
- **Google Cloud SQL**
- **DigitalOcean Managed Database**
- **Azure Database for PostgreSQL**

**Avantages :**
- ✅ Backups automatiques
- ✅ Réplication automatique
- ✅ Monitoring intégré
- ✅ Scalabilité automatique
- ✅ Pas de maintenance

**Configuration :**

```yaml
services:
  directus:
    environment:
      DB_HOST: "your-db-instance.region.rds.amazonaws.com"
      DB_PORT: "5432"
      DB_DATABASE: "directus"
      DB_USER: "directus"
      DB_PASSWORD_FILE: "/run/secrets/database_password"
      DB_SSL: "true"  # Toujours activer SSL pour les DB cloud
```

---

## Monitoring et Maintenance

### 1. Monitoring de la connexion

Ajouter un script de monitoring :

```bash
#!/bin/bash
# /usr/local/bin/check-db-connection.sh

HOST="db.example.com"
PORT="5432"
DB="directus"
USER="directus"

if PGPASSWORD="$(cat /path/to/secrets/database_password.txt)" psql -h "$HOST" -p "$PORT" -U "$USER" -d "$DB" -c "SELECT 1" > /dev/null 2>&1; then
    echo "✅ Database connection OK"
    exit 0
else
    echo "❌ Database connection FAILED"
    exit 1
fi
```

### 2. Backups

```bash
#!/bin/bash
# /usr/local/bin/backup-db.sh

BACKUP_DIR="/backups/postgres"
DATE=$(date +%Y%m%d_%H%M%S)
DB_HOST="db.example.com"
DB_NAME="directus"
DB_USER="directus"

mkdir -p "$BACKUP_DIR"

PGPASSWORD="$(cat /path/to/secrets/database_password.txt)" pg_dump \
    -h "$DB_HOST" \
    -U "$DB_USER" \
    -d "$DB_NAME" \
    -F c \
    -f "$BACKUP_DIR/directus_$DATE.dump"

# Garder seulement les 7 derniers jours
find "$BACKUP_DIR" -name "*.dump" -mtime +7 -delete
```

Ajouter au cron :
```bash
# Backup quotidien à 2h du matin
0 2 * * * /usr/local/bin/backup-db.sh >> /var/log/db-backup.log 2>&1
```

---

## Sécurité

### 1. Connexion SSL/TLS

Configurer PostgreSQL pour utiliser SSL :

```bash
# Générer les certificats
sudo openssl req -new -x509 -days 365 -nodes -text \
    -out /etc/postgresql/16/main/server.crt \
    -keyout /etc/postgresql/16/main/server.key

sudo chmod 600 /etc/postgresql/16/main/server.key
sudo chown postgres:postgres /etc/postgresql/16/main/server.*
```

```conf
# postgresql.conf
ssl = on
ssl_cert_file = '/etc/postgresql/16/main/server.crt'
ssl_key_file = '/etc/postgresql/16/main/server.key'
```

Dans Directus :
```yaml
environment:
  DB_SSL: "true"
```

### 2. Firewall

```bash
# Autoriser uniquement l'IP du serveur Directus
sudo ufw allow from <DIRECTUS_SERVER_IP> to any port 5432

# Si vous utilisez plusieurs serveurs Directus
sudo ufw allow from <DIRECTUS_SERVER_2_IP> to any port 5432
```

### 3. Rotation des mots de passe

```bash
# Script de rotation mensuelle
#!/bin/bash
NEW_PASSWORD=$(openssl rand -base64 32)

# Changer dans PostgreSQL
psql -U postgres -c "ALTER USER directus WITH PASSWORD '$NEW_PASSWORD';"

# Mettre à jour le secret
printf "%s" "$NEW_PASSWORD" > /path/to/secrets/database_password.txt

# Redémarrer Directus
docker compose restart directus
```

---

## Troubleshooting

### Problème : Directus ne peut pas se connecter

```bash
# Vérifier que PostgreSQL écoute sur toutes les interfaces
sudo netstat -tuln | grep 5432

# Tester la connexion depuis le serveur Directus
telnet db.example.com 5432

# Vérifier les logs PostgreSQL
sudo tail -f /var/log/postgresql/postgresql-16-main.log

# Vérifier pg_hba.conf
sudo cat /etc/postgresql/16/main/pg_hba.conf
```

### Problème : Performances lentes

```bash
# Activer les logs de requêtes lentes
# postgresql.conf
log_min_duration_statement = 1000  # Log queries > 1s

# Analyser les requêtes
sudo tail -f /var/log/postgresql/postgresql-16-main.log | grep "duration"
```

### Problème : Connection pool saturé

Augmenter les connexions dans PostgreSQL :
```conf
max_connections = 200
```

Ou utiliser PgBouncer pour pooling.

---

## Ressources

- [PostgreSQL Replication Documentation](https://www.postgresql.org/docs/16/high-availability.html)
- [Directus Database Configuration](https://docs.directus.io/self-hosted/config-options.html#database)
- [PostGIS Documentation](https://postgis.net/documentation/)
