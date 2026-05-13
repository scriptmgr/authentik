#!/bin/sh

# Authentik Server Installation Script - Distro Agnostic
# Configures Authentik in Docker Compose behind host Nginx
# POSIX compliant

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

AUTHENTIK_DIR="/opt/authentik"
AUTHENTIK_ENV_DIR="/etc/authentik"
AUTHENTIK_STATE_FILE="$AUTHENTIK_ENV_DIR/install.conf"
AUTHENTIK_COMPOSE_FILE="$AUTHENTIK_DIR/compose.yml"
AUTHENTIK_ENV_FILE="$AUTHENTIK_DIR/.env"
AUTHENTIK_PASSWORD_FILE="$AUTHENTIK_ENV_DIR/bootstrap-password"
AUTHENTIK_BOOTSTRAP_MARKER="$AUTHENTIK_ENV_DIR/bootstrap-complete"
AUTHENTIK_BLUEPRINT_DIR="$AUTHENTIK_DIR/blueprints"
AUTHENTIK_DEFAULT_ORG_BLUEPRINT="$AUTHENTIK_BLUEPRINT_DIR/scriptmgr-default-org.yaml"
AUTHENTIK_ACME_DIR="$AUTHENTIK_DIR/acme"

log() {
    echo "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo "${YELLOW}[WARN] $1${NC}"
}

error() {
    echo "${RED}[ERROR] $1${NC}"
    exit 1
}

check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        error "This script must be run as root"
    fi
}

can_use_systemctl() {
    if ! command -v systemctl >/dev/null 2>&1; then
        return 1
    fi

    systemctl list-unit-files >/dev/null 2>&1
}

detect_distro() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO="$ID"
        DISTRO_FAMILY="$ID_LIKE"
        if [ -z "$DISTRO_FAMILY" ]; then
            DISTRO_FAMILY="$ID"
        fi
        VERSION="$VERSION_ID"
    elif [ -f /etc/redhat-release ]; then
        DISTRO="rhel"
        DISTRO_FAMILY="rhel fedora"
    elif [ -f /etc/debian_version ]; then
        DISTRO="debian"
        DISTRO_FAMILY="debian"
    else
        error "Cannot detect distribution"
    fi

    log "Detected distribution: $DISTRO (family: $DISTRO_FAMILY)"
}

check_requirements() {
    log "Checking system requirements..."

    MEM_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    MEM_GB=$((MEM_KB / 1024 / 1024))
    if [ "$MEM_GB" -lt 2 ]; then
        warn "System has less than 2GB RAM ($MEM_GB GB). Authentik may not perform well."
    fi

    DISK_AVAIL=$(df / | tail -1 | awk '{print $4}')
    DISK_GB=$((DISK_AVAIL / 1024 / 1024))
    if [ "$DISK_GB" -lt 10 ]; then
        warn "Less than 10GB disk space available ($DISK_GB GB). Consider freeing up space."
    fi

    log "System requirements check completed"
}

load_install_state() {
    if [ -f "$AUTHENTIK_STATE_FILE" ]; then
        . "$AUTHENTIK_STATE_FILE"
    fi
}

load_compose_env() {
    EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME_SET=false
    if [ "${AUTHENTIK_DEFAULT_ORG_NAME+x}" = x ]; then
        EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME_SET=true
        EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME=$AUTHENTIK_DEFAULT_ORG_NAME
    fi

    if [ -f "$AUTHENTIK_ENV_FILE" ]; then
        . "$AUTHENTIK_ENV_FILE"
    fi

    if [ "$EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME_SET" = true ]; then
        AUTHENTIK_DEFAULT_ORG_NAME=$EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME
    fi
}

quote_persisted_value() {
    printf "'%s'" "$(printf "%s" "$1" | sed "s/'/'\\\\''/g")"
}

write_persisted_var() {
    FILE_PATH=$1
    VAR_NAME=$2
    VAR_VALUE=$3

    printf "%s=%s\n" "$VAR_NAME" "$(quote_persisted_value "$VAR_VALUE")" >> "$FILE_PATH"
}

persist_install_state() {
    mkdir -p "$AUTHENTIK_ENV_DIR"

    : > "$AUTHENTIK_STATE_FILE"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "HOSTNAME" "$HOSTNAME"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "DOMAIN" "$DOMAIN"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_PORT" "$AUTHENTIK_PORT"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_HTTP_PORT" "$NGINX_HTTP_PORT"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_HTTPS_PORT" "$NGINX_HTTPS_PORT"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "CERT_PATH" "$CERT_PATH"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "KEY_PATH" "$KEY_PATH"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "USE_LETSENCRYPT" "$USE_LETSENCRYPT"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "USE_SELFSIGNED" "$USE_SELFSIGNED"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_CONF" "$NGINX_CONF"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "USE_SITES_STYLE" "$USE_SITES_STYLE"
    write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_ENABLE_DIR" "$NGINX_ENABLE_DIR"

    chmod 600 "$AUTHENTIK_STATE_FILE"
}

persist_compose_env() {
    mkdir -p "$AUTHENTIK_DIR"

    : > "$AUTHENTIK_ENV_FILE"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "PG_DB" "$PG_DB"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "PG_USER" "$PG_USER"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "PG_PASS" "$PG_PASS"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_SECRET_KEY" "$AUTHENTIK_SECRET_KEY"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_IMAGE" "$AUTHENTIK_IMAGE"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_TAG" "$AUTHENTIK_TAG"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_ERROR_REPORTING__ENABLED" "false"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_DISABLE_UPDATE_CHECK" "true"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_DISABLE_STARTUP_ANALYTICS" "true"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__HOST" "localhost"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__PORT" "25"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__USE_TLS" "false"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__USE_SSL" "false"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__FROM" "authentik@$DOMAIN"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_LISTEN__HTTP" "0.0.0.0:9000"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS" "$AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_BOOTSTRAP_EMAIL" "admin@$DOMAIN"
    write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_DEFAULT_ORG_NAME" "$AUTHENTIK_DEFAULT_ORG_NAME"

    if [ ! -f "$AUTHENTIK_BOOTSTRAP_MARKER" ]; then
        write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_BOOTSTRAP_PASSWORD" "$ADMIN_PASSWORD"
    fi

    chmod 600 "$AUTHENTIK_ENV_FILE"
}

detect_domain() {
    if [ -n "$HOSTNAME" ] && [ -n "$DOMAIN" ]; then
        log "Using saved hostname: $HOSTNAME"
        log "Using saved domain: $DOMAIN"
        return
    fi

    if [ -z "$HOSTNAME" ]; then
        HOSTNAME=$(hostname -f 2>/dev/null || hostname)
    fi

    if echo "$HOSTNAME" | grep -q '\.'; then
        if [ -z "$DOMAIN" ]; then
            DOMAIN=$(echo "$HOSTNAME" | cut -d'.' -f2-)
        fi
    else
        if [ -z "$DOMAIN" ]; then
            DOMAIN=$HOSTNAME
        fi
        warn "No DNS domain detected; using hostname for both host and domain: $HOSTNAME"
    fi

    log "Using hostname: $HOSTNAME"
    log "Using domain: $DOMAIN"
}

port_in_use() {
    PORT_TO_CHECK=$1

    if command -v ss >/dev/null 2>&1; then
        ss -H -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]$PORT_TO_CHECK$"
        return $?
    fi

    if command -v netstat >/dev/null 2>&1; then
        netstat -tln 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]$PORT_TO_CHECK$"
        return $?
    fi

    return 1
}

find_unused_port() {
    EXCLUDED_PORT=$1
    PORT=64000

    while [ "$PORT" -le 64999 ]; do
        if [ -n "$EXCLUDED_PORT" ] && [ "$PORT" -eq "$EXCLUDED_PORT" ]; then
            PORT=$((PORT + 1))
            continue
        fi

        if ! port_in_use "$PORT"; then
            echo "$PORT"
            return 0
        fi

        PORT=$((PORT + 1))
    done

    error "No unused ports found in range 64000-64999"
}

ensure_ports() {
    if [ -z "$AUTHENTIK_PORT" ]; then
        AUTHENTIK_PORT=$(find_unused_port "")
        log "Selected Authentik internal port: $AUTHENTIK_PORT"
    else
        log "Using saved Authentik internal port: $AUTHENTIK_PORT"
    fi
}

install_host_dependencies() {
    case "$DISTRO_FAMILY" in
        *"rhel"*|*"fedora"*|*"centos"*)
            if command -v dnf >/dev/null 2>&1; then
                PKG_MGR="dnf"
            else
                PKG_MGR="yum"
            fi

            log "Installing host dependencies using $PKG_MGR..."
            $PKG_MGR install -y nginx openssl curl ca-certificates firewalld policycoreutils policycoreutils-python-utils
            ;;

        *"debian"*|*"ubuntu"*)
            export DEBIAN_FRONTEND=noninteractive
            log "Installing host dependencies using apt..."
            apt-get update
            apt-get install -y nginx openssl curl ca-certificates
            ;;

        *"suse"*)
            log "Installing host dependencies using zypper..."
            zypper --non-interactive refresh
            zypper --non-interactive install nginx openssl curl ca-certificates firewalld
            ;;

        *)
            error "Unsupported distribution family: $DISTRO_FAMILY"
            ;;
    esac

    log "Host dependencies installed successfully"
}

install_docker() {
    if command -v docker >/dev/null 2>&1; then
        log "Docker is already installed"
    else
        case "$DISTRO_FAMILY" in
            *"rhel"*|*"fedora"*|*"centos"*)
                if command -v dnf >/dev/null 2>&1; then
                    PKG_MGR="dnf"
                else
                    PKG_MGR="yum"
                fi

                log "Installing Docker packages using $PKG_MGR..."
                $PKG_MGR install -y dnf-plugins-core
                $PKG_MGR config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
                $PKG_MGR install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
                ;;

            *"debian"*|*"ubuntu"*)
                export DEBIAN_FRONTEND=noninteractive
                log "Installing Docker packages using apt..."
                apt-get update
                apt-get install -y ca-certificates curl gnupg
                install -m 0755 -d /etc/apt/keyrings
                curl -fsSL https://download.docker.com/linux/"$ID"/gpg -o /etc/apt/keyrings/docker.asc
                chmod a+r /etc/apt/keyrings/docker.asc
                printf "deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/%s %s stable\n" \
                    "$(dpkg --print-architecture)" "$ID" "$VERSION_CODENAME" > /etc/apt/sources.list.d/docker.list
                apt-get update
                apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
                ;;

            *"suse"*)
                log "Installing Docker packages using zypper..."
                zypper --non-interactive addrepo https://download.docker.com/linux/sles/docker-ce.repo docker-ce
                zypper --gpg-auto-import-keys --non-interactive refresh
                zypper --non-interactive install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
                ;;

            *)
                error "Unsupported distribution family for Docker installation: $DISTRO_FAMILY"
                ;;
        esac
    fi

    if docker info >/dev/null 2>&1; then
        docker compose version >/dev/null 2>&1 || error "Docker Compose plugin is not available"
        log "Docker and Docker Compose are ready"
        return
    fi

    if can_use_systemctl; then
        systemctl enable docker
        systemctl start docker
    else
        warn "systemctl is not usable; starting dockerd directly"
        mkdir -p /var/log

        dockerd >/var/log/dockerd.log 2>&1 &
        DOCKERD_PID=$!
        DOCKER_READY=false

        ATTEMPT=1
        while [ "$ATTEMPT" -le 10 ]; do
            if docker info >/dev/null 2>&1; then
                DOCKER_READY=true
                break
            fi
            sleep 2
            ATTEMPT=$((ATTEMPT + 1))
        done

        if [ "$DOCKER_READY" != true ]; then
            kill "$DOCKERD_PID" >/dev/null 2>&1 || true
            dockerd --storage-driver=vfs --iptables=false --bridge=none >/var/log/dockerd.log 2>&1 &
            DOCKERD_PID=$!

            ATTEMPT=1
            while [ "$ATTEMPT" -le 20 ]; do
                if docker info >/dev/null 2>&1; then
                    DOCKER_READY=true
                    break
                fi
                sleep 2
                ATTEMPT=$((ATTEMPT + 1))
            done
        fi

        if [ "$DOCKER_READY" != true ]; then
            warn "dockerd log follows:"
            tail -n 100 /var/log/dockerd.log 2>/dev/null || true
            error "Docker daemon failed to start"
        fi
    fi

    docker info >/dev/null 2>&1 || error "Docker is installed but not responding"
    docker compose version >/dev/null 2>&1 || error "Docker Compose plugin is not available"

    log "Docker and Docker Compose are ready"
}

check_letsencrypt_certs() {
    LE_LIVE_DIR="/etc/letsencrypt/live"
    CERT_FOUND=false
    CERT_PATH=""
    KEY_PATH=""
    MATCHING_CERT_DIR=""

    if [ ! -d "$LE_LIVE_DIR" ]; then
        return 1
    fi

    log "Checking for Let's Encrypt certificates..."

    CERT_DIRS=""
    CERT_COUNT=0
    for cert_dir in "$LE_LIVE_DIR"/*; do
        if [ -d "$cert_dir" ] && [ -f "$cert_dir/fullchain.pem" ] && [ -f "$cert_dir/privkey.pem" ]; then
            cert_name=$(basename "$cert_dir")
            if [ "$cert_name" = "README" ]; then
                continue
            fi
            CERT_DIRS="$CERT_DIRS $cert_dir"
            CERT_COUNT=$((CERT_COUNT + 1))
        fi
    done

    if [ "$CERT_COUNT" -eq 0 ]; then
        log "No Let's Encrypt certificates found in $LE_LIVE_DIR"
        return 1
    fi

    for cert_dir in $CERT_DIRS; do
        if openssl x509 -in "$cert_dir/fullchain.pem" -noout -checkhost "$HOSTNAME" >/dev/null 2>&1; then
            MATCHING_CERT_DIR=$cert_dir
            CERT_FOUND=true
            break
        fi
    done

    if [ "$CERT_FOUND" != true ]; then
        if [ "$CERT_COUNT" -eq 1 ]; then
            MATCHING_CERT_DIR=$(echo "$CERT_DIRS" | awk '{print $1}')
            CERT_FOUND=true
        else
            MATCHING_CERT_DIR=$(echo "$CERT_DIRS" | awk '{print $1}')
            CERT_FOUND=true
            warn "Multiple Let's Encrypt certificates found; using $(basename "$MATCHING_CERT_DIR")"
        fi
    fi

    if [ "$CERT_FOUND" = true ]; then
        CERT_PATH="$MATCHING_CERT_DIR/fullchain.pem"
        KEY_PATH="$MATCHING_CERT_DIR/privkey.pem"
        log "Using Let's Encrypt certificate: $(basename "$MATCHING_CERT_DIR")"
        return 0
    fi

    return 1
}

generate_selfsigned_cert() {
    log "Generating self-signed SSL certificate..."

    CERT_DIR="$AUTHENTIK_ENV_DIR/certs"
    mkdir -p "$CERT_DIR"

    CERT_PATH="$CERT_DIR/server.crt"
    KEY_PATH="$CERT_DIR/server.key"

    openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
        -keyout "$KEY_PATH" \
        -out "$CERT_PATH" \
        -subj "/C=US/ST=State/L=City/O=Organization/CN=$HOSTNAME"

    chmod 600 "$KEY_PATH"
    chmod 644 "$CERT_PATH"

    log "Self-signed certificate generated at $CERT_PATH"
}

configure_ssl_certs() {
    if [ -n "$CERT_PATH" ] && [ -n "$KEY_PATH" ] && [ -f "$CERT_PATH" ] && [ -f "$KEY_PATH" ]; then
        log "Reusing saved SSL certificate configuration"
        return
    fi

    if [ -n "$CERT_PATH" ] || [ -n "$KEY_PATH" ]; then
        if [ ! -f "$CERT_PATH" ] || [ ! -f "$KEY_PATH" ]; then
            warn "Configured certificate files were not found; auto-detecting or generating replacements"
        fi
    fi

    log "Setting up SSL certificate options..."

    if check_letsencrypt_certs; then
        USE_LETSENCRYPT=true
        USE_SELFSIGNED=false
        return
    fi

    USE_LETSENCRYPT=false
    USE_SELFSIGNED=true
    generate_selfsigned_cert
}

ensure_directories() {
    mkdir -p "$AUTHENTIK_DIR" \
        "$AUTHENTIK_DIR/data" \
        "$AUTHENTIK_ACME_DIR/.well-known/acme-challenge" \
        "$AUTHENTIK_BLUEPRINT_DIR" \
        "$AUTHENTIK_DIR/certs" \
        "$AUTHENTIK_DIR/custom-templates" \
        "$AUTHENTIK_ENV_DIR"
}

initialize_defaults() {
    : "${PG_DB:=authentik}"
    : "${PG_USER:=authentik}"
    : "${AUTHENTIK_IMAGE:=ghcr.io/goauthentik/server}"
    : "${AUTHENTIK_TAG:=2026.2.2}"
    : "${NGINX_HTTP_PORT:=80}"
    : "${NGINX_HTTPS_PORT:=443}"
    : "${AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS:=127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,fe80::/10,::1/128}"
    : "${AUTHENTIK_DEFAULT_ORG_NAME:=SSO}"

    if [ -z "$PG_PASS" ]; then
        PG_PASS=$(openssl rand -base64 36 | tr -d '\n')
    fi

    if [ -z "$AUTHENTIK_SECRET_KEY" ]; then
        AUTHENTIK_SECRET_KEY=$(openssl rand -base64 60 | tr -d '\n')
    fi

    if [ ! -f "$AUTHENTIK_PASSWORD_FILE" ]; then
        ADMIN_PASSWORD=$(openssl rand -base64 24 | tr -d '\n')
        printf "%s\n" "$ADMIN_PASSWORD" > "$AUTHENTIK_PASSWORD_FILE"
        chmod 600 "$AUTHENTIK_PASSWORD_FILE"
        log "Generated initial admin password"
    else
        ADMIN_PASSWORD=$(cat "$AUTHENTIK_PASSWORD_FILE")
        log "Reusing saved initial admin password"
    fi
}

write_default_org_blueprint() {
    cat > "$AUTHENTIK_DEFAULT_ORG_BLUEPRINT" << 'EOF'
# yaml-language-server: $schema=https://goauthentik.io/blueprints/schema.json
version: 1
metadata:
    name: scriptmgr-default-org
    labels:
        blueprints.goauthentik.io/instantiate: "true"
        blueprints.goauthentik.io/description: "Managed default group created by install.sh"
entries:
    - model: authentik_core.group
      identifiers:
          attributes:
              scriptmgr_authentik_default_org: true
      attrs:
          name: !Env [AUTHENTIK_DEFAULT_ORG_NAME, SSO]
          attributes:
              scriptmgr_authentik_default_org: true
EOF
}

write_compose_file() {
    cat > "$AUTHENTIK_COMPOSE_FILE" << EOF
services:
  postgresql:
    container_name: authentik-postgresql
    image: docker.io/library/postgres:16-alpine
    restart: unless-stopped
    environment:
      POSTGRES_DB: \${PG_DB:-authentik}
      POSTGRES_USER: \${PG_USER:-authentik}
      POSTGRES_PASSWORD: \${PG_PASS:?database password required}
    healthcheck:
      test:
        - CMD-SHELL
        - pg_isready -d \$\$POSTGRES_DB -U \$\$POSTGRES_USER
      interval: 30s
      timeout: 5s
      retries: 5
      start_period: 20s
    volumes:
      - database:/var/lib/postgresql/data

  server:
    container_name: authentik-server
    image: \${AUTHENTIK_IMAGE:-ghcr.io/goauthentik/server}:\${AUTHENTIK_TAG:-2026.2.2}
    command: server
    restart: unless-stopped
    shm_size: 512mb
    depends_on:
      postgresql:
        condition: service_healthy
    environment:
      AUTHENTIK_POSTGRESQL__HOST: postgresql
      AUTHENTIK_POSTGRESQL__NAME: \${PG_DB:-authentik}
      AUTHENTIK_POSTGRESQL__USER: \${PG_USER:-authentik}
      AUTHENTIK_POSTGRESQL__PASSWORD: \${PG_PASS}
      AUTHENTIK_SECRET_KEY: \${AUTHENTIK_SECRET_KEY:?secret key required}
      AUTHENTIK_LISTEN__HTTP: \${AUTHENTIK_LISTEN__HTTP:-0.0.0.0:9000}
      AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS: \${AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS}
      AUTHENTIK_ERROR_REPORTING__ENABLED: \${AUTHENTIK_ERROR_REPORTING__ENABLED:-false}
      AUTHENTIK_DISABLE_UPDATE_CHECK: \${AUTHENTIK_DISABLE_UPDATE_CHECK:-true}
      AUTHENTIK_DISABLE_STARTUP_ANALYTICS: \${AUTHENTIK_DISABLE_STARTUP_ANALYTICS:-true}
      AUTHENTIK_EMAIL__HOST: \${AUTHENTIK_EMAIL__HOST:-localhost}
      AUTHENTIK_EMAIL__PORT: \${AUTHENTIK_EMAIL__PORT:-25}
      AUTHENTIK_EMAIL__USE_TLS: \${AUTHENTIK_EMAIL__USE_TLS:-false}
      AUTHENTIK_EMAIL__USE_SSL: \${AUTHENTIK_EMAIL__USE_SSL:-false}
      AUTHENTIK_EMAIL__FROM: \${AUTHENTIK_EMAIL__FROM}
    ports:
      - "127.0.0.1:$AUTHENTIK_PORT:9000"
    healthcheck:
      test:
        - CMD
        - ak
        - healthcheck
        - server
      interval: 30s
      timeout: 10s
      retries: 20
      start_period: 180s
    volumes:
      - ./data:/data
      - ./blueprints:/blueprints
      - ./custom-templates:/templates

  worker:
    container_name: authentik-worker
    image: \${AUTHENTIK_IMAGE:-ghcr.io/goauthentik/server}:\${AUTHENTIK_TAG:-2026.2.2}
    command: worker
    restart: unless-stopped
    shm_size: 512mb
    user: root
    depends_on:
      postgresql:
        condition: service_healthy
      server:
        condition: service_healthy
    environment:
      AUTHENTIK_POSTGRESQL__HOST: postgresql
      AUTHENTIK_POSTGRESQL__NAME: \${PG_DB:-authentik}
      AUTHENTIK_POSTGRESQL__USER: \${PG_USER:-authentik}
      AUTHENTIK_POSTGRESQL__PASSWORD: \${PG_PASS}
      AUTHENTIK_SECRET_KEY: \${AUTHENTIK_SECRET_KEY:?secret key required}
      AUTHENTIK_BOOTSTRAP_PASSWORD: \${AUTHENTIK_BOOTSTRAP_PASSWORD:-}
      AUTHENTIK_BOOTSTRAP_EMAIL: \${AUTHENTIK_BOOTSTRAP_EMAIL}
      AUTHENTIK_DEFAULT_ORG_NAME: \${AUTHENTIK_DEFAULT_ORG_NAME:-SSO}
      AUTHENTIK_EMAIL__HOST: \${AUTHENTIK_EMAIL__HOST:-localhost}
      AUTHENTIK_EMAIL__PORT: \${AUTHENTIK_EMAIL__PORT:-25}
      AUTHENTIK_EMAIL__USE_TLS: \${AUTHENTIK_EMAIL__USE_TLS:-false}
      AUTHENTIK_EMAIL__USE_SSL: \${AUTHENTIK_EMAIL__USE_SSL:-false}
      AUTHENTIK_EMAIL__FROM: \${AUTHENTIK_EMAIL__FROM}
      AUTHENTIK_DISABLE_UPDATE_CHECK: \${AUTHENTIK_DISABLE_UPDATE_CHECK:-true}
      AUTHENTIK_DISABLE_STARTUP_ANALYTICS: \${AUTHENTIK_DISABLE_STARTUP_ANALYTICS:-true}
    healthcheck:
      test:
        - CMD
        - ak
        - healthcheck
        - worker
      interval: 30s
      timeout: 10s
      retries: 20
      start_period: 90s
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - ./data:/data
      - ./blueprints:/blueprints
      - ./certs:/certs
      - ./custom-templates:/templates

volumes:
  database:
    driver: local
EOF
}

compose() {
    docker compose --project-name authentik --file "$AUTHENTIK_COMPOSE_FILE" --env-file "$AUTHENTIK_ENV_FILE" "$@"
}

pull_images() {
    log "Pulling Docker images..."
    compose pull
}

wait_for_health() {
    CONTAINER_NAME=$1
    EXPECTED_STATUS=$2
    ATTEMPTS=$3
    DELAY=$4
    CURRENT_ATTEMPT=1

    while [ "$CURRENT_ATTEMPT" -le "$ATTEMPTS" ]; do
        STATUS=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$CONTAINER_NAME" 2>/dev/null || true)

        if [ "$STATUS" = "$EXPECTED_STATUS" ]; then
            log "$CONTAINER_NAME is $EXPECTED_STATUS"
            return 0
        fi

        if [ "$STATUS" = "unhealthy" ] || [ "$STATUS" = "exited" ] || [ "$STATUS" = "dead" ]; then
            docker logs --tail 50 "$CONTAINER_NAME" 2>/dev/null || true
            error "$CONTAINER_NAME became $STATUS"
        fi

        sleep "$DELAY"
        CURRENT_ATTEMPT=$((CURRENT_ATTEMPT + 1))
    done

    docker logs --tail 50 "$CONTAINER_NAME" 2>/dev/null || true
    error "Timed out waiting for $CONTAINER_NAME to become $EXPECTED_STATUS"
}

wait_for_http_ready() {
    URL=$1
    ATTEMPTS=$2
    DELAY=$3
    CURRENT_ATTEMPT=1

    while [ "$CURRENT_ATTEMPT" -le "$ATTEMPTS" ]; do
        if curl -fsS -o /dev/null "$URL"; then
            log "HTTP readiness check succeeded: $URL"
            return 0
        fi

        sleep "$DELAY"
        CURRENT_ATTEMPT=$((CURRENT_ATTEMPT + 1))
    done

    error "Timed out waiting for $URL"
}

wait_for_default_org() {
    ATTEMPT=1
    ORG_NAME_SQL=$(printf "%s" "$AUTHENTIK_DEFAULT_ORG_NAME" | sed "s/'/''/g")

    while [ "$ATTEMPT" -le 60 ]; do
        ORG_COUNT=$(compose exec -T postgresql \
            psql -U "$PG_USER" -d "$PG_DB" -tAc \
            "SELECT COUNT(*) FROM authentik_core_group WHERE name = '$ORG_NAME_SQL' AND attributes @> '{\"scriptmgr_authentik_default_org\": true}'" \
            2>/dev/null | tr -d '[:space:]')

        if [ -n "$ORG_COUNT" ] && [ "$ORG_COUNT" -ge 1 ] 2>/dev/null; then
            log "Default organization group is present"
            return 0
        fi

        sleep 5
        ATTEMPT=$((ATTEMPT + 1))
    done

    error "Timed out waiting for the default organization group to be created"
}

apply_default_org_blueprint() {
    log "Applying managed default organization blueprint..."
    compose exec -T worker /lifecycle/ak apply_blueprint /blueprints/scriptmgr-default-org.yaml >/dev/null
}

disable_legacy_services() {
    if ! can_use_systemctl; then
        return
    fi

    for service in authentik-server authentik-worker; do
        if systemctl list-unit-files | grep -Eq "^${service}(\\.service)?[[:space:]]"; then
            warn "Disabling legacy systemd service: $service"
            systemctl disable --now "$service" >/dev/null 2>&1 || true
        fi
    done
}

select_nginx_config_path() {
    if [ -n "$NGINX_CONF" ]; then
        log "Using saved Nginx config path: $NGINX_CONF"
        return
    fi

    USE_SITES_STYLE=false
    NGINX_ENABLE_DIR=""

    if [ -d /etc/nginx/vhosts.d ]; then
        NGINX_CONF="/etc/nginx/vhosts.d/${HOSTNAME}.conf"
        log "Detected vhosts.d style configuration"
    elif [ -d /etc/nginx/sites-available ]; then
        NGINX_CONF="/etc/nginx/sites-available/authentik"
        NGINX_ENABLE_DIR="/etc/nginx/sites-enabled"
        USE_SITES_STYLE=true
        log "Detected sites-available style configuration"
    elif [ -d /etc/nginx/conf.d ]; then
        NGINX_CONF="/etc/nginx/conf.d/authentik.conf"
        log "Detected conf.d style configuration"
    else
        NGINX_DIR="/etc/nginx/conf.d"
        mkdir -p "$NGINX_DIR"
        NGINX_CONF="$NGINX_DIR/authentik.conf"
        log "Using custom path: $NGINX_CONF"
    fi
}

configure_nginx() {
    log "Configuring Nginx as reverse proxy..."
    select_nginx_config_path

    if [ -f "$NGINX_CONF" ] && ! grep -q "Managed by Authentik install.sh" "$NGINX_CONF"; then
        BACKUP_FILE="${NGINX_CONF}.backup.$(date +%s)"
        cp "$NGINX_CONF" "$BACKUP_FILE"
        log "Backed up existing config to: $BACKUP_FILE"
    fi

    cat > "$NGINX_CONF" << EOF
# Managed by Authentik install.sh
upstream authentik {
    server 127.0.0.1:$AUTHENTIK_PORT;
    keepalive 10;
}

map \$http_upgrade \$connection_upgrade_keepalive {
    default upgrade;
    '' '';
}

server {
    listen $NGINX_HTTP_PORT;
    server_name $HOSTNAME;

    location ^~ /.well-known/acme-challenge/ {
        root $AUTHENTIK_ACME_DIR;
        default_type "text/plain";
        try_files \$uri =404;
    }

    location / {
        return 301 https://\$host\$request_uri;
    }
}

server {
    listen $NGINX_HTTPS_PORT ssl http2;
    server_name $HOSTNAME;

    ssl_certificate $CERT_PATH;
    ssl_certificate_key $KEY_PATH;

    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    client_max_body_size 10M;

    location ^~ /.well-known/acme-challenge/ {
        root $AUTHENTIK_ACME_DIR;
        default_type "text/plain";
        try_files \$uri =404;
    }

    location / {
        proxy_pass http://authentik;
        proxy_http_version 1.1;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_set_header X-Forwarded-Port \$server_port;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection \$connection_upgrade_keepalive;
        proxy_read_timeout 300s;
    }
}
EOF

    if [ "$USE_SITES_STYLE" = true ]; then
        mkdir -p "$NGINX_ENABLE_DIR"
        ln -sf "$NGINX_CONF" "$NGINX_ENABLE_DIR/authentik"
        log "Enabled Nginx site: authentik"
    fi

    nginx -t >/dev/null 2>&1 || error "Nginx configuration test failed"
    log "Nginx configuration created successfully at $NGINX_CONF"
}

configure_selinux() {
    if ! command -v getenforce >/dev/null 2>&1; then
        return
    fi

    SELINUX_MODE=$(getenforce)
    if [ "$SELINUX_MODE" = "Disabled" ]; then
        return
    fi

    if ! command -v setsebool >/dev/null 2>&1; then
        error "SELinux is enabled but setsebool is not available"
    fi

    setsebool -P httpd_can_network_connect 1 >/dev/null
    log "Configured SELinux to allow Nginx proxy connections"
}

configure_firewall() {
    if command -v firewall-cmd >/dev/null 2>&1; then
        if can_use_systemctl; then
            systemctl enable firewalld >/dev/null 2>&1 || true
            systemctl start firewalld >/dev/null 2>&1 || true
        fi

        if firewall-cmd --state >/dev/null 2>&1; then
            firewall-cmd --permanent --add-service=http >/dev/null
            firewall-cmd --permanent --add-service=https >/dev/null
            firewall-cmd --reload >/dev/null
            log "Configured firewalld for HTTP and HTTPS"
            return
        fi
    fi

    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
        ufw allow "$NGINX_HTTP_PORT/tcp" >/dev/null
        ufw allow "$NGINX_HTTPS_PORT/tcp" >/dev/null
        log "Configured UFW for HTTP and HTTPS"
        return
    fi

    warn "No active supported firewall manager detected; ensure TCP ports $NGINX_HTTP_PORT and $NGINX_HTTPS_PORT are reachable"
}

configure_letsencrypt_renewal() {
    log "Configuring Let's Encrypt certificate renewal integration..."

    RENEWAL_HOOK_DIR="/etc/letsencrypt/renewal-hooks/deploy"
    mkdir -p "$RENEWAL_HOOK_DIR"

    cat > "$RENEWAL_HOOK_DIR/authentik-renew.sh" << 'EOF'
#!/bin/sh

if [ -n "$RENEWED_LINEAGE" ] && [ -f "$RENEWED_LINEAGE/fullchain.pem" ] && [ -f "$RENEWED_LINEAGE/privkey.pem" ]; then
    if command -v systemctl >/dev/null 2>&1; then
        systemctl reload nginx
    else
        nginx -s reload
    fi
    logger -t letsencrypt "Authentik certificates renewed for $RENEWED_DOMAINS"
fi
EOF

    chmod +x "$RENEWAL_HOOK_DIR/authentik-renew.sh"
    log "Created Let's Encrypt renewal hook at $RENEWAL_HOOK_DIR/authentik-renew.sh"
}

start_compose_stack() {
    log "Validating generated Docker Compose configuration..."
    compose config >/dev/null

    log "Starting PostgreSQL..."
    compose up -d postgresql
    wait_for_health authentik-postgresql healthy 30 5

    log "Starting Authentik server..."
    compose up -d server
    wait_for_health authentik-server healthy 90 5
    wait_for_http_ready "http://127.0.0.1:$AUTHENTIK_PORT/-/health/ready/" 90 5

    log "Starting Authentik worker..."
    compose up -d worker
    wait_for_health authentik-worker healthy 60 5
    apply_default_org_blueprint
    wait_for_default_org
}

finalize_bootstrap_credentials() {
    if [ -f "$AUTHENTIK_BOOTSTRAP_MARKER" ]; then
        return
    fi

    touch "$AUTHENTIK_BOOTSTRAP_MARKER"
    chmod 600 "$AUTHENTIK_BOOTSTRAP_MARKER"
    persist_compose_env
}

start_nginx() {
    if can_use_systemctl; then
        systemctl enable nginx
        systemctl restart nginx
        systemctl is-active --quiet nginx || error "Nginx failed to start"
    else
        nginx -s reload >/dev/null 2>&1 || nginx
    fi

    log "Nginx started successfully"
}

display_summary() {
    log "Authentik Installation Summary"
    echo "=========================="
    printf "Hostname: %s\n" "$HOSTNAME"
    printf "Domain: %s\n" "$DOMAIN"
    printf "Compose Directory: %s\n" "$AUTHENTIK_DIR"
    printf "Compose File: %s\n" "$AUTHENTIK_COMPOSE_FILE"
    printf "Compose Env File: %s\n" "$AUTHENTIK_ENV_FILE"
    printf "Internal Authentik Port: %s\n" "$AUTHENTIK_PORT"
    printf "Nginx HTTP Port: %s\n" "$NGINX_HTTP_PORT"
    printf "Nginx HTTPS Port: %s\n" "$NGINX_HTTPS_PORT"
    printf "Initial Admin Username: akadmin\n"
    printf "Initial Admin Password File: %s\n" "$AUTHENTIK_PASSWORD_FILE"
    printf "Default Organization Group: %s\n" "$AUTHENTIK_DEFAULT_ORG_NAME"
    printf "Database: PostgreSQL (Compose service)\n"
    printf "Containers: authentik-postgresql, authentik-server, authentik-worker\n"

    if [ "$USE_LETSENCRYPT" = true ]; then
        printf "SSL Certificate: Let's Encrypt\n"
        printf "Certificate Path: %s\n" "$CERT_PATH"
        printf "Auto-renewal: Configured\n"
    elif [ "$USE_SELFSIGNED" = true ]; then
        printf "SSL Certificate: Self-signed\n"
        printf "Certificate Path: %s\n" "$CERT_PATH"
    else
        printf "SSL Certificate: Manual configuration required\n"
    fi

    echo "=========================="
    echo ""
    echo "Access Authentik:"
    echo "  Internal readiness: http://127.0.0.1:$AUTHENTIK_PORT/-/health/ready/"
    echo "  HTTP redirect endpoint: http://$HOSTNAME"
    echo "  Reverse proxy: https://$HOSTNAME"
    echo "  Admin UI: https://$HOSTNAME/if/admin/"
    echo ""
    echo "Next Steps:"
    echo "1. Open the initial setup flow and sign in as akadmin using the saved bootstrap password"
    echo "2. Save or rotate the admin password after first login"
    echo "3. Point DNS for $HOSTNAME at this server if it is not already in place"
    echo ""
    echo "Compose Management:"
    echo "  docker compose --project-name authentik --file $AUTHENTIK_COMPOSE_FILE --env-file $AUTHENTIK_ENV_FILE ps"
    echo "  docker compose --project-name authentik --file $AUTHENTIK_COMPOSE_FILE --env-file $AUTHENTIK_ENV_FILE logs -f"
    echo ""
    echo "Health Checks:"
    echo "  curl -fsS http://127.0.0.1:$AUTHENTIK_PORT/-/health/live/"
    echo "  curl -fsS http://127.0.0.1:$AUTHENTIK_PORT/-/health/ready/"
    echo "  docker inspect --format '{{.State.Health.Status}}' authentik-server"
    echo "  docker inspect --format '{{.State.Health.Status}}' authentik-worker"
}

main() {
    log "Starting Authentik installation script"

    check_root
    detect_distro
    load_install_state
    load_compose_env
    detect_domain
    check_requirements
    install_host_dependencies
    install_docker
    ensure_directories
    ensure_ports
    initialize_defaults
    configure_ssl_certs
    disable_legacy_services
    persist_compose_env
    write_default_org_blueprint
    write_compose_file
    pull_images
    configure_nginx
    configure_selinux
    configure_firewall
    persist_install_state

    if [ "$USE_LETSENCRYPT" = true ]; then
        configure_letsencrypt_renewal
    fi

    start_compose_stack
    finalize_bootstrap_credentials
    start_nginx
    display_summary

    log "Authentik installation and configuration completed successfully!"
}

main "$@"
