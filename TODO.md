# TODO - Déploiement Production Geochasse

Liste des tâches à effectuer avant et après le déploiement en production.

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

# Générer des mots de passe forts
echo "$(openssl rand -base64 48)" > secrets/database_password.txt
echo "$(openssl rand -base64 48)" > secrets/directus_admin_password.txt
echo "$(openssl rand -base64 64)" > secrets/directus_secret.txt

# Ajouter le mot de passe email SMTP
echo "VOTRE_MOT_DE_PASSE_SMTP" > secrets/email_smtp_password.txt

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
- [ ] Pas de `compose.override.yml` présent (c'est pour le dev uniquement)

### 7. Démarrer les services

```bash
# Créer les réseaux Docker
docker network create geochasse_frontend 2>/dev/null || true
docker network create geochasse_backend 2>/dev/null || true

# Démarrer les services
docker compose up -d

# Vérifier que tout démarre correctement
docker compose ps
docker compose logs -f

# Attendre que tous les services soient "healthy"
watch -n 2 'docker compose ps'
```

### 8. Configurer CrowdSec (protection avancée)

```bash
# Initialiser CrowdSec
./scripts/setup-crowdsec.sh

# Suivre les instructions à l'écran
# Cela va :
# - Générer la clé API du bouncer
# - Installer les collections de règles
# - Configurer l'analyse des logs Caddy
```

**Vérifier CrowdSec :**
```bash
# Voir les métriques
docker exec crowdsec cscli metrics

# Voir les décisions (IPs bannies)
docker exec crowdsec cscli decisions list

# Voir les alertes
docker exec crowdsec cscli alerts list
```

**(Optionnel) Inscription CrowdSec Console :**
1. Créer un compte sur https://app.crowdsec.net
2. Obtenir une clé d'inscription (enroll key)
3. Enregistrer votre instance :
   ```bash
   docker exec crowdsec cscli console enroll VOTRE_CLE_INSCRIPTION
   ```
4. Accéder au dashboard web pour voir les statistiques

**Ce que CrowdSec vous apporte :**
- ✅ Bannissement automatique des IPs malveillantes
- ✅ Protection contre brute-force
- ✅ Intelligence collective (blocklists partagées)
- ✅ Dashboard web de monitoring
- ✅ Alertes sur attaques détectées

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
