# TODO - Déploiement Production Geochasse

Liste des tâches à effectuer avant et après le déploiement en production.

---

## ✅ Checklist rapide (décisions architecturales)

Avant de commencer le déploiement, décider :

- [ ] **Base de données** : Locale sur Docker OU serveur externe ?
  - Locale : Plus simple, tout sur un serveur
  - Externe : Meilleure scalabilité, réplication, backups séparés
  - 👉 Si externe : voir étape 6b et [docs/EXTERNAL_DATABASE.md](docs/EXTERNAL_DATABASE.md)

- [ ] **Ports Caddy** : Décommenter les ports 80/443 dans `compose.yml` (lignes 11-14)

- [ ] **Secrets** : Utiliser `printf` (pas `echo`) pour éviter les retours à la ligne

- [ ] **Pas de `compose.override.yml`** sur le serveur de production (uniquement en dev)

---

## 📋 Avant le déploiement

### 1. Préparer le serveur Hetzner

- [ ] Commander/configurer le serveur Hetzner
- [ ] Noter l'adresse IP du serveur
- [ ] Configurer le DNS pour pointer vers l'IP du serveur
  - Domaine: `geochasse_directus.bhdev.org` → IP serveur

### 2. Installer les dépendances sur le serveur

```bash
# Se connecter au serveur
ssh root@VOTRE_IP_SERVEUR

# Mettre à jour le système
sudo apt-get update
sudo apt-get upgrade -y

# Installer Docker
curl -fsSL https://get.docker.com -o get-docker.sh
sh get-docker.sh

# Installer Docker Compose
sudo apt-get install docker-compose-plugin

# Vérifier les installations
docker --version
docker compose version
```

### 3. Configurer les emails (alertes système)

```bash
# Installer mailutils pour les alertes email
sudo apt-get install mailutils -y

# Configurer MSMTP pour utiliser votre serveur SMTP
sudo nano /etc/msmtprc
```

**Contenu de `/etc/msmtprc` :**

```
# Configuration SMTP
defaults
auth           on
tls            on
tls_trust_file /etc/ssl/certs/ca-certificates.crt
logfile        /var/log/msmtp.log

# Votre serveur SMTP
account        production
host           mail.your-server.de
port           587
from           no-reply-geochasse@bhdev.org
user           no-reply-geochasse@bhdev.org
password       VOTRE_MOT_DE_PASSE_EMAIL

# Compte par défaut
account default : production
```

```bash
# Sécuriser le fichier
sudo chmod 600 /etc/msmtprc

# Tester l'envoi d'email
echo "Test email from server" | mail -s "Test" humbert.dev@gmail.com
```

---

## 🚀 Déploiement initial

### 4. Transférer le projet sur le serveur

```bash
# Option A: Via Git (recommandé)
ssh root@VOTRE_IP_SERVEUR
cd /opt
git clone https://VOTRE_REPO_GIT.git geochasse_docker
cd geochasse_docker

# Option B: Via SCP (si pas de Git)
# Sur votre machine locale:
scp -r geochasse_docker/ root@VOTRE_IP_SERVEUR:/opt/
```

### 5. Configurer les secrets

```bash
# Sur le serveur
cd /opt/geochasse_docker

# Créer les secrets à partir des templates
cp secrets/database_password.txt.dist secrets/database_password.txt
cp secrets/directus_admin_password.txt.dist secrets/directus_admin_password.txt

# Générer des mots de passe forts (IMPORTANT: utiliser printf pour éviter les retours à la ligne)
printf "%s" "$(openssl rand -base64 48)" > secrets/database_password.txt
printf "%s" "$(openssl rand -base64 48)" > secrets/directus_admin_password.txt
printf "%s" "$(openssl rand -base64 64)" > secrets/directus_secret.txt

# Ajouter le mot de passe email SMTP
printf "VOTRE_MOT_DE_PASSE_SMTP" > secrets/email_smtp_password.txt

# Sécuriser les permissions
chmod 600 secrets/*.txt
chmod 700 secrets/

# IMPORTANT: Noter les mots de passe générés dans un gestionnaire de mots de passe
cat secrets/directus_admin_password.txt  # Copier ce mot de passe!
```

### 6. Vérifier la configuration

```bash
# Vérifier que compose.yml est correct
docker compose config

# Vérifier les variables d'environnement critiques
grep -E "(PUBLIC_URL|ADMIN_EMAIL|CORS_ORIGIN)" compose.yml
```

**Vérifier que :**
- [ ] `PUBLIC_URL: 'https://geochasse_directus.bhdev.org'`
- [ ] `ADMIN_EMAIL: 'humbert.dev@gmail.com'`
- [ ] `CORS_ORIGIN` contient vos domaines frontend
- [ ] **IMPORTANT**: Pas de fichier `compose.override.yml` sur le serveur (uniquement pour dev)
- [ ] Les ports sont décommentés dans le service `caddy` (lignes 11-14) pour exposer 80/443

### 6b. (Optionnel) Base de données externe

**Si vous souhaitez héberger PostgreSQL sur un serveur séparé pour plus de scalabilité :**

📖 **Voir le guide complet : [docs/EXTERNAL_DATABASE.md](docs/EXTERNAL_DATABASE.md)**

**Avantages :**
- ✅ Séparation des services (Directus sur un serveur, DB sur un autre)
- ✅ Réplication PostgreSQL pour haute disponibilité
- ✅ Scalabilité horizontale plus facile
- ✅ Backups indépendants

**Modifications à faire dans `compose.yml` :**
1. Commenter toute la section `database` (lignes 40-85)
2. Modifier `DB_HOST: "database"` → `DB_HOST: "db.example.com"` (ligne 144→148)
3. Décommenter `DB_SSL: "true"` (ligne 150) pour sécuriser la connexion
4. Commenter `depends_on: database` (lignes 100-102)
5. Optionnel : Retirer le réseau `backend`

**Note** : Toutes les instructions sont déjà commentées dans `compose.yml`, il suffit de suivre les indications.

### 7. Démarrer les services

```bash
# Créer les réseaux Docker
docker network create geochasse_frontend 2>/dev/null || true
docker network create geochasse_backend 2>/dev/null || true

# Démarrer TOUS les services (CrowdSec inclus)
docker compose up -d

# Vérifier que tout démarre correctement
docker compose ps
docker compose logs -f

# Attendre que tous les services soient "healthy"
watch -n 2 'docker compose ps'
```

**IMPORTANT**:
- En **production** : `docker compose up -d` (sans `compose.override.yml` = CrowdSec actif)
- En **développement** : `docker compose up -d` (avec `compose.override.yml` = CrowdSec désactivé)

### 8. Configurer CrowdSec (protection avancée)

**Note**: CrowdSec démarre automatiquement en production (pas de `compose.override.yml`).

#### 📌 IMPORTANT : Comprendre CrowdSec

**Sans bouncer firewall (configuration actuelle) :**
- ✅ CrowdSec **DÉTECTE** les attaques dans les logs
- ✅ CrowdSec **ANALYSE** les comportements suspects
- ✅ CrowdSec **ALERTE** sur les menaces
- ❌ CrowdSec **ne BLOQUE PAS** automatiquement les IPs

**Avec bouncer firewall (étape 8.1 ci-dessous) :**
- ✅ CrowdSec détecte **ET bloque automatiquement** les IPs
- ✅ Les IPs malveillantes sont bannies via iptables
- ✅ Protection en temps réel active

---

#### Étape 8A : Initialiser CrowdSec (détection uniquement)

```bash
# Initialiser CrowdSec
./scripts/setup-crowdsec.sh

# Suivre les instructions à l'écran
# Cela va :
# - Installer les collections de règles
# - Configurer l'analyse des logs Caddy

# Redémarrer les services
docker compose down
docker compose up -d
```

**Vérifier CrowdSec :**
```bash
# Vérifier que CrowdSec tourne
docker compose ps crowdsec

# Voir les métriques
docker exec crowdsec cscli metrics

# Voir les décisions (IPs détectées)
docker exec crowdsec cscli decisions list

# Voir les alertes
docker exec crowdsec cscli alerts list
```

---

#### Étape 8B : Activer le Dashboard Web (monitoring graphique) 🎨

**Accès au dashboard CrowdSec Console** (gratuit, hébergé par CrowdSec) :

1. **Créer un compte** sur https://app.crowdsec.net

2. **Obtenir votre clé d'enroll** :
   - Connectez-vous sur https://app.crowdsec.net
   - Allez dans "Enroll" ou "Add Instance"
   - Copiez votre clé d'enroll

3. **Enregistrer votre serveur** :
   ```bash
   docker exec crowdsec cscli console enroll VOTRE_CLE_ENROLL
   ```

4. **Accéder au dashboard** : https://app.crowdsec.net

**Ce que vous verrez dans le dashboard :**
- 📊 **Graphiques en temps réel** : Nombre d'attaques, IPs bloquées, alertes
- 🌍 **Carte mondiale** : Origine géographique des attaques
- 📈 **Historique** : Évolution des menaces sur 7/30 jours
- 🚨 **Alertes détaillées** : Type d'attaque, scénarios déclenchés
- 📋 **Liste des décisions** : IPs bannies avec durée et raison
- 🔔 **Notifications** : Alertes par email sur activité suspecte

**Gratuit, aucune limitation !**

---

#### Étape 8C : Activer le BLOCAGE automatique (Firewall Bouncer) 🛡️

**Installation du bouncer firewall sur le serveur** :

```bash
# Installer le dépôt CrowdSec
curl -s https://packagecloud.io/install/repositories/crowdsec/crowdsec/script.deb.sh | sudo bash

# Installer le firewall bouncer
sudo apt-get install crowdsec-firewall-bouncer-iptables -y
```

**Générer une clé API pour le bouncer** :

```bash
# Générer une clé API bouncer dans CrowdSec Docker
docker exec crowdsec cscli bouncers add firewall-bouncer

# Copier la clé API affichée (exemple: a1b2c3d4e5f6...)
```

**Configurer le bouncer** :

```bash
# Éditer la configuration
sudo nano /etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml
```

**Contenu du fichier** :
```yaml
# API de CrowdSec (Docker sur localhost)
api_url: http://127.0.0.1:8080
api_key: VOTRE_CLE_API_BOUNCER_ICI

# Mode de blocage
mode: iptables

# Action sur les décisions
deny_action: DROP
deny_log: true

# Durée de ban (en secondes, 0 = durée décidée par CrowdSec)
ban_duration: 0

# Mise à jour des décisions
update_frequency: 10s
```

**Démarrer le bouncer** :

```bash
# Démarrer et activer au démarrage
sudo systemctl enable crowdsec-firewall-bouncer
sudo systemctl start crowdsec-firewall-bouncer

# Vérifier le statut
sudo systemctl status crowdsec-firewall-bouncer
```

**Vérifier que le blocage fonctionne** :

```bash
# Voir les règles iptables ajoutées
sudo iptables -L -n | grep CROWDSEC

# Voir les IPs bannies
docker exec crowdsec cscli decisions list

# Tester : simuler une attaque (attention, va bloquer votre IP !)
# for i in {1..20}; do curl -I https://geochasse_directus.bhdev.org/admin; done
# Votre IP devrait être bannie après 10-15 tentatives rapides
```

**Débannir une IP manuellement (si besoin)** :

```bash
# Débannir une IP spécifique
docker exec crowdsec cscli decisions delete --ip 1.2.3.4

# Débannir toutes les décisions
docker exec crowdsec cscli decisions delete --all
```

---

#### Résumé CrowdSec

**Ce que vous avez maintenant :**
- ✅ **Détection** : Analyse des logs Caddy (étape 8A)
- ✅ **Monitoring** : Dashboard web graphique (étape 8B)
- ✅ **Blocage** : IPs bannies automatiquement (étape 8C)
- ✅ **Intelligence** : Protection collective mondiale

**Pourquoi désactivé en développement ?**
- Pas de menace externe en local
- Économise CPU/RAM (~100-200MB)
- Simplifie les logs
- Pas besoin de configuration CrowdSec

---

### 9. Vérifier l'installation

```bash
# Tester le healthcheck
./scripts/healthcheck.sh

# Vérifier l'accès via Caddy (en local sur le serveur)
curl http://localhost/_/health

# Vérifier les certificats SSL (attendre 1-2 minutes)
curl https://geochasse_directus.bhdev.org/_/health
```

**Sur votre navigateur :**
- [ ] Ouvrir `https://geochasse_directus.bhdev.org`
- [ ] Vérifier que le certificat SSL est valide (cadenas vert)
- [ ] Se connecter avec l'email admin et le mot de passe généré

---

## 🔒 Sécurisation post-installation

### 9. Configurer le firewall

```bash
# Installer UFW (si pas déjà installé)
sudo apt-get install ufw

# Configurer les règles
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow ssh
sudo ufw allow 80/tcp    # HTTP (redirect vers HTTPS)
sudo ufw allow 443/tcp   # HTTPS

# Activer le firewall
sudo ufw enable

# Vérifier le statut
sudo ufw status verbose
```

### 10. Configurer les backups automatiques

```bash
# Installer les tâches cron
cd /opt/geochasse_docker
./scripts/setup-cron.sh

# Vérifier que les cron jobs sont installés
crontab -l | grep geochasse

# Tester un backup manuel
./scripts/backup.sh

# Vérifier que le backup a fonctionné
ls -lh backups/

# Vérifier que l'email de confirmation a été reçu
```

### 11. Tester la restauration

```bash
# Important: Toujours tester la restauration!

# Lister les backups
./scripts/restore.sh list

# Faire un test de restauration (crée un safety backup avant)
./scripts/restore.sh database backups/database_XXXXXX.sql.gz

# Vérifier que Directus fonctionne toujours après restauration
curl https://geochasse_directus.bhdev.org/_/health
```

---

## 📊 Configuration du monitoring

### 12. Vérifier les alertes email

Les alertes sont configurées pour `humbert.dev@gmail.com`. Vous recevrez des emails pour :

- 🚨 Docker arrêté
- 🚨 Container down ou unhealthy
- ⚠️ Disque >85% plein
- ⚠️ Service indisponible
- ⚠️ Trop d'erreurs dans les logs
- ✅ Backup réussi/échoué (quotidien à 2h00)
- ✅ Healthcheck toutes les 15 minutes

**Actions :**
- [ ] Vérifier que l'email de test a été reçu
- [ ] Ajouter `noreply@geochasse.bhdev.org` à vos contacts (éviter spam)
- [ ] Vérifier les filtres anti-spam de votre boîte email

### 13. Configurer un monitoring externe (optionnel mais recommandé)

**Option A: UptimeRobot (gratuit)**
1. Créer un compte sur https://uptimerobot.com
2. Ajouter un monitor HTTP(S):
   - URL: `https://geochasse_directus.bhdev.org/_/health`
   - Intervalle: 5 minutes
   - Email: `humbert.dev@gmail.com`

**Option B: Hetrixtools (gratuit)**
1. Créer un compte sur https://hetrixtools.com
2. Ajouter un uptime monitor
3. Ajouter un monitor d'espace disque

---

## 🔄 Maintenance régulière

### 14. Tâches hebdomadaires

- [ ] Vérifier les logs d'erreur
  ```bash
  docker compose logs --tail 100 | grep -i error
  ```

- [ ] Vérifier l'espace disque
  ```bash
  df -h
  du -sh /opt/geochasse_docker/data/
  du -sh /opt/geochasse_docker/backups/
  ```

- [ ] Vérifier que les backups fonctionnent
  ```bash
  ls -lht /opt/geochasse_docker/backups/ | head
  ```

### 15. Tâches mensuelles

- [ ] Tester une restauration complète
- [ ] Mettre à jour Docker et Docker Compose
  ```bash
  sudo apt-get update
  sudo apt-get upgrade docker-ce docker-ce-cli containerd.io
  ```

- [ ] Mettre à jour les images Docker
  ```bash
  cd /opt/geochasse_docker
  docker compose pull
  docker compose up -d
  ```

- [ ] Nettoyer les anciennes images Docker
  ```bash
  docker system prune -a
  ```

### 16. Tâches trimestrielles

- [ ] Changer les mots de passe (secrets)
- [ ] Vérifier les certificats SSL (Caddy le fait automatiquement)
- [ ] Revoir les règles CORS si nouveaux domaines frontend
- [ ] Audit de sécurité des logs

---

## 🆘 Procédures d'urgence

### En cas de problème

**Container qui ne démarre pas :**
```bash
docker compose logs [service_name]
docker compose restart [service_name]
```

**Base de données corrompue :**
```bash
# Restaurer depuis le dernier backup
./scripts/restore.sh list
./scripts/restore.sh database backups/database_XXXXXX.sql.gz
```

**Disque plein :**
```bash
# Nettoyer les vieux backups
find backups/ -name "*.gz" -mtime +30 -delete

# Nettoyer Docker
docker system prune -a --volumes

# Nettoyer les logs
truncate -s 0 /var/log/syslog
```

**Site inaccessible :**
```bash
# Vérifier le statut
docker compose ps
./scripts/healthcheck.sh

# Redémarrer tout
docker compose restart

# En dernier recours
docker compose down
docker compose up -d
```

---

## 📞 Contacts & Ressources

**Support :**
- Email admin: humbert.dev@gmail.com
- Hébergeur: Hetzner
- Documentation Directus: https://docs.directus.io

**Fichiers importants :**
- Configuration principale: `/opt/geochasse_docker/compose.yml`
- Secrets: `/opt/geochasse_docker/secrets/`
- Backups: `/opt/geochasse_docker/backups/`
- Logs: `/opt/geochasse_docker/logs/`
- Scripts: `/opt/geochasse_docker/scripts/`

**Commandes utiles :**
```bash
# Voir les logs en temps réel
docker compose logs -f

# Statut des containers
docker compose ps

# Redémarrer un service
docker compose restart [service_name]

# Voir l'utilisation des ressources
docker stats

# Backup manuel
./scripts/backup.sh

# Healthcheck manuel
./scripts/healthcheck.sh
```

---

## ✅ Checklist finale

Avant de considérer le déploiement comme terminé :

**Sécurité :**
- [ ] Firewall configuré (UFW)
- [ ] Secrets avec permissions 600
- [ ] Certificats SSL valides
- [ ] CORS configuré correctement
- [ ] Rate limiting actif

**Backups :**
- [ ] Backups automatiques configurés (cron)
- [ ] Test de restauration réussi
- [ ] Alertes email fonctionnelles
- [ ] Rétention 30 jours active

**Monitoring :**
- [ ] Healthcheck toutes les 15 min
- [ ] Alertes email configurées
- [ ] Monitoring externe configuré (optionnel)
- [ ] Logs rotatifs configurés

**Performance :**
- [ ] Resource limits configurés
- [ ] Log rotation active
- [ ] Compression gzip activée
- [ ] Network segmentation en place

**Documentation :**
- [ ] Mots de passe sauvegardés dans gestionnaire
- [ ] Procédures d'urgence testées
- [ ] Contacts à jour

---

**Date de création :** 2025-01-20
**Dernière mise à jour :** 2025-01-20
**Version :** 1.0
**Statut :** 🟡 En attente de serveur

---

## 📝 Notes personnelles

_Utilisez cet espace pour vos notes :_

```
Serveur Hetzner:
- IP:
- Commande:
- Date installation:

Credentials admin Directus:
- Email: humbert.dev@gmail.com
- Password: [voir gestionnaire de mots de passe]

Domaines configurés:
- Backend: geochasse_directus.bhdev.org
- Frontend: geochasseoffice.bhdev.org
- Unsubscribe: unsubscribegeochasse.bhdev.org
- Reset password: geochasseresetpassword.bhdev.org

Dernière mise à jour:
```
