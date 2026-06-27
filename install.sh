#!/usr/bin/env sh
# shellcheck shell=sh
# - - - - - - - - - - - - - - - - - - - - - - - - -
##@Version           :  202605200110-git
# @@Author           :  Jason Hempstead
# @@Contact          :  git-admin@casjaysdev.pro
# @@License          :  MIT or LICENSE.md
# @@ReadME           :  install.sh --help
# @@Copyright        :  Copyright: (c) 2026 Jason Hempstead, Casjays Developments
# @@Created          :  Tuesday, May 19, 2026 15:14 EDT
# @@File             :  install.sh
# @@Description      :  Self-contained idempotent Authentik installer: Docker Compose stack behind host Nginx
# @@Changelog        :  Auto-detect SMTP relay (172.17.0.1 then $DOMAIN, ports 25/465/587); no-reply@ from; SSO Auth System display name
# @@TODO             :  None
# @@Other            :
# @@Resource         :  https://goauthentik.io/docs/installation/docker-compose
# @@Terminal App     :  yes
# @@sudo/root        :  yes
# @@Template         :  shell/sh
# - - - - - - - - - - - - - - - - - - - - - - - - -
# shellcheck disable=SC1001,SC1003,SC1090,SC2001,SC2003,SC2016,SC2031,SC2090,SC2115,SC2120,SC2155,SC2199,SC2229,SC2317,SC2329
# - - - - - - - - - - - - - - - - - - - - - - - - -
VERSION="202605200110-git"
APPNAME="${0##*/}"
# - - - - - - - - - - - - - - - - - - - - - - - - -
COLOR_RED="$(printf '\033[0;31m')"
COLOR_GREEN="$(printf '\033[0;32m')"
COLOR_YELLOW="$(printf '\033[1;33m')"
COLOR_RESET="$(printf '\033[0m')"

if [ -n "${NO_COLOR:-}" ]; then
    COLOR_RED=""
    COLOR_GREEN=""
    COLOR_YELLOW=""
    COLOR_RESET=""
fi
# - - - - - - - - - - - - - - - - - - - - - - - - -
AUTHENTIK_DIR="/opt/authentik"
AUTHENTIK_ENV_DIR="/etc/authentik"
AUTHENTIK_STATE_FILE="$AUTHENTIK_ENV_DIR/install.conf"
AUTHENTIK_COMPOSE_FILE="$AUTHENTIK_DIR/compose.yml"
AUTHENTIK_ENV_FILE="$AUTHENTIK_DIR/.env"
AUTHENTIK_PASSWORD_FILE="$AUTHENTIK_ENV_DIR/bootstrap-password"
AUTHENTIK_BOOTSTRAP_MARKER="$AUTHENTIK_ENV_DIR/bootstrap-complete"
AUTHENTIK_BLUEPRINT_DIR="$AUTHENTIK_DIR/blueprints"
AUTHENTIK_DEFAULT_ORG_BLUEPRINT="$AUTHENTIK_BLUEPRINT_DIR/scriptmgr-default-org.yaml"
AUTHENTIK_ADMIN_USER_BLUEPRINT="$AUTHENTIK_BLUEPRINT_DIR/scriptmgr-admin-user.yaml"
AUTHENTIK_ADMIN_PASSWORD_FILE="$AUTHENTIK_ENV_DIR/admin-password"
AUTHENTIK_ADMIN_MARKER="$AUTHENTIK_ENV_DIR/admin-user-complete"
AUTHENTIK_ACME_DIR="$AUTHENTIK_DIR/acme"
# - - - - - - - - - - - - - - - - - - - - - - - - -
# Config globals — all initialized to empty; sourced state file or initialize_defaults fills them in
HOSTNAME="${HOSTNAME:-}"
DOMAIN="${DOMAIN:-}"
AUTHENTIK_FQDN="${AUTHENTIK_FQDN:-}"
AUTHENTIK_PORT="${AUTHENTIK_PORT:-}"
NGINX_HTTP_PORT="${NGINX_HTTP_PORT:-}"
NGINX_HTTPS_PORT="${NGINX_HTTPS_PORT:-}"
CERT_PATH="${CERT_PATH:-}"
KEY_PATH="${KEY_PATH:-}"
USE_LETSENCRYPT="${USE_LETSENCRYPT:-false}"
USE_SELFSIGNED="${USE_SELFSIGNED:-false}"
NGINX_CONF="${NGINX_CONF:-}"
USE_SITES_STYLE="${USE_SITES_STYLE:-false}"
NGINX_ENABLE_DIR="${NGINX_ENABLE_DIR:-}"
PG_DB="${PG_DB:-}"
PG_USER="${PG_USER:-}"
PG_PASS="${PG_PASS:-}"
AUTHENTIK_SECRET_KEY="${AUTHENTIK_SECRET_KEY:-}"
AUTHENTIK_IMAGE="${AUTHENTIK_IMAGE:-}"
AUTHENTIK_TAG="${AUTHENTIK_TAG:-}"
AUTHENTIK_DEFAULT_ORG_NAME="${AUTHENTIK_DEFAULT_ORG_NAME:-}"
AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS="${AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS:-}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
AUTHENTIK_EMAIL__HOST="${AUTHENTIK_EMAIL__HOST:-}"
AUTHENTIK_EMAIL__PORT="${AUTHENTIK_EMAIL__PORT:-}"
AUTHENTIK_EMAIL__USE_TLS="${AUTHENTIK_EMAIL__USE_TLS:-false}"
AUTHENTIK_EMAIL__USE_SSL="${AUTHENTIK_EMAIL__USE_SSL:-false}"
AUTHENTIK_ADMIN_USERNAME="${AUTHENTIK_ADMIN_USERNAME:-}"
AUTHENTIK_ADMIN_PASSWORD="${AUTHENTIK_ADMIN_PASSWORD:-}"
AUTHENTIK_ADMIN_EMAIL="${AUTHENTIK_ADMIN_EMAIL:-}"
DISTRO="${DISTRO:-}"
DISTRO_FAMILY="${DISTRO_FAMILY:-}"
OS_VERSION_ID="${OS_VERSION_ID:-}"
OS_VERSION_CODENAME="${OS_VERSION_CODENAME:-}"
INSTALL_DEBUG="${INSTALL_DEBUG:-0}"
# - - - - - - - - - - - - - - - - - - - - - - - - -
set -eu
# - - - - - - - - - - - - - - - - - - - - - - - - -

__help() {
    printf 'Usage: %s [OPTIONS]\n\n' "$APPNAME"
    printf 'Self-contained idempotent installer for Authentik (Docker Compose + host Nginx).\n\n'
    printf 'Options:\n'
    printf '  -h, --help       Show this help and exit\n'
    printf '  -v, --version    Show version and exit\n'
    printf '      --debug      Enable debug output (set -x)\n'
    printf '      --no-color   Disable color output\n'
    printf '\nEnvironment overrides (checked before auto-detection):\n'
    printf '  HOSTNAME                          Hostname for Nginx and Authentik\n'
    printf '  DOMAIN                            Domain name\n'
    printf '  AUTHENTIK_DEFAULT_ORG_NAME        Default org group name (default: SSO)\n'
    printf '  AUTHENTIK_TAG                     Authentik image tag (default: 2026.2.2)\n'
    printf '  NO_COLOR                          Disable color output\n'
    printf '\nInstall paths:\n'
    printf '  Compose stack:   %s\n' "$AUTHENTIK_DIR"
    printf '  Persistent state: %s\n' "$AUTHENTIK_ENV_DIR"
}

__version() {
    printf '%s version %s\n' "$APPNAME" "$VERSION"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__log() {
    printf '%s[%s] %s%s\n' "$COLOR_GREEN" "$(date +'%Y-%m-%d %H:%M:%S')" "$1" "$COLOR_RESET"
}

__warn() {
    printf '%s[WARN] %s%s\n' "$COLOR_YELLOW" "$1" "$COLOR_RESET"
}

__error() {
    printf '%s[ERROR] %s%s\n' "$COLOR_RED" "$1" "$COLOR_RESET" >&2
    exit 1
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        __error "This script must be run as root"
    fi
}

__can_use_systemctl() {
    if ! command -v systemctl >/dev/null 2>&1; then
        return 1
    fi
    systemctl list-unit-files >/dev/null 2>&1
}

__detect_distro() {
    if [ -f /etc/os-release ]; then
        DISTRO="$(grep -- '^ID=' /etc/os-release | cut -d= -f2- | tr -d '"')"
        DISTRO_FAMILY="$(grep -- '^ID_LIKE=' /etc/os-release | cut -d= -f2- | tr -d '"')"
        OS_VERSION_ID="$(grep -- '^VERSION_ID=' /etc/os-release | cut -d= -f2- | tr -d '"')"
        OS_VERSION_CODENAME="$(grep -- '^VERSION_CODENAME=' /etc/os-release | cut -d= -f2- | tr -d '"')"
        if [ -z "$DISTRO_FAMILY" ]; then
            DISTRO_FAMILY="$DISTRO"
        fi
    elif [ -f /etc/redhat-release ]; then
        DISTRO="rhel"
        DISTRO_FAMILY="rhel fedora"
    elif [ -f /etc/debian_version ]; then
        DISTRO="debian"
        DISTRO_FAMILY="debian"
    else
        __error "Cannot detect distribution"
    fi

    __log "Detected distribution: $DISTRO (family: $DISTRO_FAMILY)"
}

__check_requirements() {
    __log "Checking system requirements..."

    MEM_KB="$(awk '/MemTotal/ {print $2; exit}' /proc/meminfo)"
    MEM_GB=$((MEM_KB / 1024 / 1024))
    if [ "$MEM_GB" -lt 2 ]; then
        __warn "System has less than 2GB RAM (${MEM_GB}GB). Authentik may not perform well."
    fi

    DISK_AVAIL="$(df / | awk 'NR==2{print $4}')"
    DISK_GB=$((DISK_AVAIL / 1024 / 1024))
    if [ "$DISK_GB" -lt 10 ]; then
        __warn "Less than 10GB disk space available (${DISK_GB}GB). Consider freeing up space."
    fi

    __log "System requirements check completed"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__load_install_state() {
    if [ -f "$AUTHENTIK_STATE_FILE" ]; then
        . "$AUTHENTIK_STATE_FILE"
    fi
}

__load_compose_env() {
    EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME_SET=false
    EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME=""

    if [ "${AUTHENTIK_DEFAULT_ORG_NAME+x}" = x ]; then
        EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME_SET=true
        EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME="$AUTHENTIK_DEFAULT_ORG_NAME"
    fi

    if [ -f "$AUTHENTIK_ENV_FILE" ]; then
        . "$AUTHENTIK_ENV_FILE"
    fi

    if [ "$EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME_SET" = true ]; then
        AUTHENTIK_DEFAULT_ORG_NAME="$EXTERNAL_AUTHENTIK_DEFAULT_ORG_NAME"
    fi
}

__quote_persisted_value() {
    printf "'%s'" "$(printf "%s" "$1" | sed "s/'/'\\\\''/g")"
}

__write_persisted_var() {
    FILE_PATH="$1"
    VAR_NAME="$2"
    VAR_VALUE="$3"

    printf "%s=%s\n" "$VAR_NAME" "$(__quote_persisted_value "$VAR_VALUE")" >> "$FILE_PATH"
}

__persist_install_state() {
    mkdir -p "$AUTHENTIK_ENV_DIR"

    # Create/truncate with mode 600 before writing any values — prevents a
    # world-readable window that would exist if we truncated first then chmod'd.
    install -m 600 /dev/null "$AUTHENTIK_STATE_FILE"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "HOSTNAME" "$HOSTNAME"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "DOMAIN" "$DOMAIN"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_FQDN" "$AUTHENTIK_FQDN"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_PORT" "$AUTHENTIK_PORT"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_HTTP_PORT" "$NGINX_HTTP_PORT"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_HTTPS_PORT" "$NGINX_HTTPS_PORT"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "CERT_PATH" "$CERT_PATH"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "KEY_PATH" "$KEY_PATH"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "USE_LETSENCRYPT" "$USE_LETSENCRYPT"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "USE_SELFSIGNED" "$USE_SELFSIGNED"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_CONF" "$NGINX_CONF"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "USE_SITES_STYLE" "$USE_SITES_STYLE"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "NGINX_ENABLE_DIR" "$NGINX_ENABLE_DIR"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_EMAIL__HOST" "$AUTHENTIK_EMAIL__HOST"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_EMAIL__PORT" "$AUTHENTIK_EMAIL__PORT"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_EMAIL__USE_TLS" "$AUTHENTIK_EMAIL__USE_TLS"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_EMAIL__USE_SSL" "$AUTHENTIK_EMAIL__USE_SSL"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_ADMIN_USERNAME" "$AUTHENTIK_ADMIN_USERNAME"
    __write_persisted_var "$AUTHENTIK_STATE_FILE" "AUTHENTIK_ADMIN_EMAIL" "$AUTHENTIK_ADMIN_EMAIL"
}

__persist_compose_env() {
    mkdir -p "$AUTHENTIK_DIR"

    # Create/truncate with mode 600 before writing any values — prevents a
    # world-readable window that would exist if we truncated first then chmod'd.
    install -m 600 /dev/null "$AUTHENTIK_ENV_FILE"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "PG_DB" "$PG_DB"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "PG_USER" "$PG_USER"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "PG_PASS" "$PG_PASS"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_SECRET_KEY" "$AUTHENTIK_SECRET_KEY"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_IMAGE" "$AUTHENTIK_IMAGE"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_TAG" "$AUTHENTIK_TAG"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_ERROR_REPORTING__ENABLED" "false"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_DISABLE_UPDATE_CHECK" "true"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_DISABLE_STARTUP_ANALYTICS" "true"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__HOST" "$AUTHENTIK_EMAIL__HOST"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__PORT" "$AUTHENTIK_EMAIL__PORT"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__USE_TLS" "$AUTHENTIK_EMAIL__USE_TLS"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__USE_SSL" "$AUTHENTIK_EMAIL__USE_SSL"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_EMAIL__FROM" "SSO Auth System <no-reply@$AUTHENTIK_FQDN>"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_LISTEN__HTTP" "0.0.0.0:9000"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS" "$AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_BOOTSTRAP_EMAIL" "administrator@$AUTHENTIK_FQDN"
    # Always persist AUTHENTIK_BOOTSTRAP_PASSWORD so the worker's effective
    # environment is identical across all runs.  Authentik ignores this var once
    # the admin account already exists, so leaving it in .env is safe.
    # Removing it after bootstrap caused Docker Compose to detect an env-var
    # change and recreate the worker container on every subsequent run.
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_BOOTSTRAP_PASSWORD" "$ADMIN_PASSWORD"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_DEFAULT_ORG_NAME" "$AUTHENTIK_DEFAULT_ORG_NAME"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_ADMIN_USERNAME" "$AUTHENTIK_ADMIN_USERNAME"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_ADMIN_PASSWORD" "$AUTHENTIK_ADMIN_PASSWORD"
    __write_persisted_var "$AUTHENTIK_ENV_FILE" "AUTHENTIK_ADMIN_EMAIL" "$AUTHENTIK_ADMIN_EMAIL"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__detect_domain() {
    if [ -n "$HOSTNAME" ] && [ -n "$DOMAIN" ]; then
        __log "Using saved hostname: $HOSTNAME"
        __log "Using saved domain: $DOMAIN"
        return
    fi

    if [ -z "$HOSTNAME" ]; then
        HOSTNAME="$(hostname -f 2>/dev/null || hostname 2>/dev/null || printf 'localhost')"
    fi

    if [ -z "$DOMAIN" ]; then
        # Try hostname -d first; some systems return "(none)" — treat that as empty
        _detected_domain="$(hostname -d 2>/dev/null || true)"
        case "$_detected_domain" in
            ''|'(none)') _detected_domain="" ;;
        esac

        # Accept only values that look like a real domain (contain at least one dot)
        case "$_detected_domain" in
            *.*)
                DOMAIN="$_detected_domain"
                ;;
            *)
                # Fall back: strip first label from the FQDN
                case "$HOSTNAME" in
                    *.*)
                        DOMAIN="${HOSTNAME#*.}"
                        ;;
                    *)
                        DOMAIN="$HOSTNAME"
                        __warn "No DNS domain detected; using hostname as domain: $HOSTNAME"
                        ;;
                esac
                ;;
        esac
    fi

    __log "Using hostname: $HOSTNAME"
    __log "Using domain: $DOMAIN"
}

__port_in_use() {
    PORT_TO_CHECK="$1"

    if command -v ss >/dev/null 2>&1; then
        if ss -H -ltn 2>/dev/null | awk '{print $4}' | grep -Eq -- "[:.]${PORT_TO_CHECK}$"; then
            return 0
        else
            return 1
        fi
    fi

    if command -v netstat >/dev/null 2>&1; then
        if netstat -tln 2>/dev/null | awk '{print $4}' | grep -Eq -- "[:.]${PORT_TO_CHECK}$"; then
            return 0
        else
            return 1
        fi
    fi

    return 1
}

__find_unused_port() {
    _fp_excluded="${1:-}"
    _fp_attempts=0

    while [ "$_fp_attempts" -lt 100 ]; do
        _fp_rand="$(od -An -N2 -tu2 /dev/urandom | tr -d ' \t\n')"
        _fp_port=$(( 64000 + _fp_rand % 1000 ))

        if [ -n "$_fp_excluded" ] && [ "$_fp_port" -eq "$_fp_excluded" ]; then
            _fp_attempts=$(( _fp_attempts + 1 ))
            continue
        fi

        if ! __port_in_use "$_fp_port"; then
            printf '%s\n' "$_fp_port"
            return 0
        fi

        _fp_attempts=$(( _fp_attempts + 1 ))
    done

    __error "No unused port found in range 64000-64999 after 100 attempts"
}

__ensure_ports() {
    if [ -z "$AUTHENTIK_PORT" ]; then
        AUTHENTIK_PORT="$(__find_unused_port "")"
        __log "Selected Authentik internal port: $AUTHENTIK_PORT"
    else
        __log "Using saved Authentik internal port: $AUTHENTIK_PORT"
    fi
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

# Attempt a brief SMTP connection to HOST:PORT.  Returns 0 if the server
# accepts the connection and sends an SMTP banner, non-zero otherwise.
# Port 465 uses implicit TLS (smtps://); all others use plain smtp://.
# --insecure is intentional: we are probing reachability, not validating certs.
__probe_smtp_port() {
    _probe_host="$1"
    _probe_port="$2"

    case "$_probe_port" in
        465) _smtp_scheme="smtps" ;;
        *)   _smtp_scheme="smtp"  ;;
    esac

    curl -fsS --insecure --connect-timeout 3 --max-time 6 \
        "${_smtp_scheme}://${_probe_host}:${_probe_port}" >/dev/null 2>&1
}

__detect_smtp() {
    # Reuse saved relay from a previous run.
    if [ -n "${AUTHENTIK_EMAIL__HOST:-}" ]; then
        __log "Using saved email relay: ${AUTHENTIK_EMAIL__HOST}:${AUTHENTIK_EMAIL__PORT}"
        return
    fi

    __log "Auto-detecting SMTP relay..."

    for _smtp_host in "172.17.0.1" "$DOMAIN"; do
        for _smtp_port in 25 465 587; do
            if __probe_smtp_port "$_smtp_host" "$_smtp_port"; then
                AUTHENTIK_EMAIL__HOST="$_smtp_host"
                AUTHENTIK_EMAIL__PORT="$_smtp_port"
                case "$_smtp_port" in
                    465) AUTHENTIK_EMAIL__USE_SSL="true";  AUTHENTIK_EMAIL__USE_TLS="false" ;;
                    587) AUTHENTIK_EMAIL__USE_TLS="true";  AUTHENTIK_EMAIL__USE_SSL="false" ;;
                    *)   AUTHENTIK_EMAIL__USE_TLS="false"; AUTHENTIK_EMAIL__USE_SSL="false" ;;
                esac
                __log "Found SMTP relay: ${AUTHENTIK_EMAIL__HOST}:${AUTHENTIK_EMAIL__PORT}"
                return
            fi
        done
    done

    __warn "No reachable SMTP relay found on 172.17.0.1 or $DOMAIN (ports 25/465/587); falling back to localhost:25"
    AUTHENTIK_EMAIL__HOST="localhost"
    AUTHENTIK_EMAIL__PORT="25"
    AUTHENTIK_EMAIL__USE_TLS="false"
    AUTHENTIK_EMAIL__USE_SSL="false"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__install_host_dependencies() {
    case "$DISTRO_FAMILY" in
        *"rhel"*|*"fedora"*|*"centos"*)
            if command -v dnf >/dev/null 2>&1; then
                PKG_MGR="dnf"
            else
                PKG_MGR="yum"
            fi

            __log "Installing host dependencies using $PKG_MGR..."
            $PKG_MGR install -y nginx openssl curl ca-certificates firewalld policycoreutils policycoreutils-python-utils
            ;;

        *"debian"*|*"ubuntu"*)
            export DEBIAN_FRONTEND=noninteractive
            __log "Installing host dependencies using apt..."
            apt-get update
            apt-get install -y nginx openssl curl ca-certificates
            ;;

        *"suse"*)
            __log "Installing host dependencies using zypper..."
            zypper --non-interactive refresh
            zypper --non-interactive install nginx openssl curl ca-certificates firewalld
            ;;

        *)
            __error "Unsupported distribution family: $DISTRO_FAMILY"
            ;;
    esac

    __log "Host dependencies installed successfully"
}

__install_docker() {
    if command -v docker >/dev/null 2>&1; then
        __log "Docker is already installed"
    else
        case "$DISTRO_FAMILY" in
            *"rhel"*|*"fedora"*|*"centos"*)
                if command -v dnf >/dev/null 2>&1; then
                    PKG_MGR="dnf"
                else
                    PKG_MGR="yum"
                fi

                __log "Installing Docker packages using $PKG_MGR..."
                $PKG_MGR install -y dnf-plugins-core
                $PKG_MGR config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
                $PKG_MGR install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
                ;;

            *"debian"*|*"ubuntu"*)
                export DEBIAN_FRONTEND=noninteractive
                __log "Installing Docker packages using apt..."
                apt-get update
                apt-get install -y ca-certificates curl gnupg
                install -m 0755 -d /etc/apt/keyrings
                curl -q -LSs "https://download.docker.com/linux/$DISTRO/gpg" -o /etc/apt/keyrings/docker.asc
                chmod a+r /etc/apt/keyrings/docker.asc
                printf "deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/%s %s stable\n" \
                    "$(dpkg --print-architecture)" "$DISTRO" "$OS_VERSION_CODENAME" > /etc/apt/sources.list.d/docker.list
                apt-get update
                apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
                ;;

            *"suse"*)
                __log "Installing Docker packages using zypper..."
                zypper --non-interactive addrepo https://download.docker.com/linux/sles/docker-ce.repo docker-ce
                zypper --gpg-auto-import-keys --non-interactive refresh
                zypper --non-interactive install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
                ;;

            *)
                __error "Unsupported distribution family for Docker installation: $DISTRO_FAMILY"
                ;;
        esac
    fi

    if docker info >/dev/null 2>&1; then
        docker compose version >/dev/null 2>&1 || __error "Docker Compose plugin is not available"
        __log "Docker and Docker Compose are ready"
        return
    fi

    if __can_use_systemctl; then
        systemctl enable docker
        systemctl start docker
    else
        __warn "systemctl is not usable; starting dockerd directly"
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
            __warn "dockerd log follows:"
            tail -n 100 /var/log/dockerd.log 2>/dev/null || true
            __error "Docker daemon failed to start"
        fi
    fi

    docker info >/dev/null 2>&1 || __error "Docker is installed but not responding"
    docker compose version >/dev/null 2>&1 || __error "Docker Compose plugin is not available"

    __log "Docker and Docker Compose are ready"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__check_letsencrypt_certs() {
    LE_LIVE_DIR="/etc/letsencrypt/live"
    CERT_FOUND=false
    CERT_PATH=""
    KEY_PATH=""
    MATCHING_CERT_DIR=""

    if [ ! -d "$LE_LIVE_DIR" ]; then
        return 1
    fi

    __log "Checking for Let's Encrypt certificates..."

    CERT_DIRS=""
    CERT_COUNT=0
    for cert_dir in "$LE_LIVE_DIR"/*; do
        if [ -d "$cert_dir" ] && [ -f "$cert_dir/fullchain.pem" ] && [ -f "$cert_dir/privkey.pem" ]; then
            cert_name="${cert_dir##*/}"
            if [ "$cert_name" = "README" ]; then
                continue
            fi
            CERT_DIRS="$CERT_DIRS $cert_dir"
            CERT_COUNT=$((CERT_COUNT + 1))
        fi
    done

    if [ "$CERT_COUNT" -eq 0 ]; then
        __log "No Let's Encrypt certificates found in $LE_LIVE_DIR"
        return 1
    fi

    for cert_dir in $CERT_DIRS; do
        if openssl x509 -in "$cert_dir/fullchain.pem" -noout -checkhost "$HOSTNAME" >/dev/null 2>&1; then
            MATCHING_CERT_DIR="$cert_dir"
            CERT_FOUND=true
            break
        fi
    done

    if [ "$CERT_FOUND" != true ]; then
        if [ "$CERT_COUNT" -eq 1 ]; then
            MATCHING_CERT_DIR="$(printf '%s' "$CERT_DIRS" | awk '{print $1}')"
            CERT_FOUND=true
        else
            MATCHING_CERT_DIR="$(printf '%s' "$CERT_DIRS" | awk '{print $1}')"
            CERT_FOUND=true
            __warn "Multiple Let's Encrypt certificates found; using $(printf '%s' "$MATCHING_CERT_DIR" | awk -F/ '{print $NF}')"
        fi
    fi

    if [ "$CERT_FOUND" = true ]; then
        CERT_PATH="$MATCHING_CERT_DIR/fullchain.pem"
        KEY_PATH="$MATCHING_CERT_DIR/privkey.pem"
        __log "Using Let's Encrypt certificate: ${MATCHING_CERT_DIR##*/}"
        return 0
    fi

    return 1
}

__generate_selfsigned_cert() {
    __log "Generating self-signed SSL certificate..."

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

    __log "Self-signed certificate generated at $CERT_PATH"
}

__configure_ssl_certs() {
    if [ -n "${CERT_PATH:-}" ] && [ -n "${KEY_PATH:-}" ] && [ -f "$CERT_PATH" ] && [ -f "$KEY_PATH" ]; then
        __log "Reusing saved SSL certificate configuration"
        return
    fi

    if [ -n "${CERT_PATH:-}" ] || [ -n "${KEY_PATH:-}" ]; then
        if [ ! -f "${CERT_PATH:-/nonexistent}" ] || [ ! -f "${KEY_PATH:-/nonexistent}" ]; then
            __warn "Configured certificate files were not found; auto-detecting or generating replacements"
        fi
    fi

    __log "Setting up SSL certificate options..."

    if __check_letsencrypt_certs; then
        USE_LETSENCRYPT=true
        USE_SELFSIGNED=false
        return
    fi

    USE_LETSENCRYPT=false
    USE_SELFSIGNED=true
    __generate_selfsigned_cert
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__ensure_directories() {
    mkdir -p "$AUTHENTIK_DIR" \
        "$AUTHENTIK_DIR/data" \
        "$AUTHENTIK_ACME_DIR/.well-known/acme-challenge" \
        "$AUTHENTIK_BLUEPRINT_DIR" \
        "$AUTHENTIK_DIR/certs" \
        "$AUTHENTIK_DIR/custom-templates" \
        "$AUTHENTIK_ENV_DIR"
}

__initialize_defaults() {
    : "${PG_DB:=authentik}"
    : "${PG_USER:=authentik}"
    : "${AUTHENTIK_IMAGE:=ghcr.io/goauthentik/server}"
    : "${AUTHENTIK_TAG:=2026.2.2}"
    : "${NGINX_HTTP_PORT:=80}"
    : "${NGINX_HTTPS_PORT:=443}"
    : "${AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS:=127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,fe80::/10,::1/128}"
    : "${AUTHENTIK_DEFAULT_ORG_NAME:=SSO}"

    if [ -z "$PG_PASS" ]; then
        PG_PASS="$(openssl rand -base64 36 | tr -d '\n')"
    fi

    if [ -z "$AUTHENTIK_SECRET_KEY" ]; then
        AUTHENTIK_SECRET_KEY="$(openssl rand -base64 60 | tr -d '\n')"
    fi

    if [ ! -f "$AUTHENTIK_PASSWORD_FILE" ]; then
        ADMIN_PASSWORD="$(openssl rand -base64 24 | tr -d '\n')"
        printf "%s\n" "$ADMIN_PASSWORD" > "$AUTHENTIK_PASSWORD_FILE"
        chmod 600 "$AUTHENTIK_PASSWORD_FILE"
        __log "Generated initial admin password"
    else
        read -r ADMIN_PASSWORD < "$AUTHENTIK_PASSWORD_FILE"
        __log "Reusing saved initial admin password"
    fi

    if [ ! -f "$AUTHENTIK_ADMIN_PASSWORD_FILE" ]; then
        AUTHENTIK_ADMIN_PASSWORD="$(openssl rand -base64 24 | tr -d '\n')"
        install -m 600 /dev/null "$AUTHENTIK_ADMIN_PASSWORD_FILE"
        printf "%s\n" "$AUTHENTIK_ADMIN_PASSWORD" > "$AUTHENTIK_ADMIN_PASSWORD_FILE"
        __log "Generated admin user password"
    else
        read -r AUTHENTIK_ADMIN_PASSWORD < "$AUTHENTIK_ADMIN_PASSWORD_FILE"
        __log "Reusing saved admin user password"
    fi

    : "${AUTHENTIK_FQDN:=${DOMAIN:-$HOSTNAME}}"
    : "${AUTHENTIK_ADMIN_USERNAME:=administrator}"
    : "${AUTHENTIK_ADMIN_EMAIL:=${AUTHENTIK_ADMIN_USERNAME}@${AUTHENTIK_FQDN}}"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__write_default_org_blueprint() {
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

__write_admin_user_blueprint() {
    cat > "$AUTHENTIK_ADMIN_USER_BLUEPRINT" << 'EOF'
# yaml-language-server: $schema=https://goauthentik.io/blueprints/schema.json
version: 1
metadata:
    name: scriptmgr-admin-user
    labels:
        blueprints.goauthentik.io/description: "Admin user created by install.sh — applied once, not auto-instantiated"
entries:
    - model: authentik_core.user
      identifiers:
          username: !Env [AUTHENTIK_ADMIN_USERNAME, administrator]
      attrs:
          name: !Env [AUTHENTIK_ADMIN_USERNAME, administrator]
          email: !Env [AUTHENTIK_ADMIN_EMAIL, "administrator@localhost"]
          is_active: true
          is_superuser: true
          password: !Env [AUTHENTIK_ADMIN_PASSWORD, ""]
EOF
}

__write_compose_file() {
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

  redis:
    container_name: authentik-redis
    image: docker.io/library/redis:alpine
    restart: unless-stopped
    command: --save 60 1 --loglevel warning
    healthcheck:
      test:
        - CMD-SHELL
        - redis-cli ping | grep PONG
      interval: 30s
      timeout: 5s
      retries: 5
      start_period: 20s
    volumes:
      - redis:/var/lib/redis

  server:
    container_name: authentik-server
    image: \${AUTHENTIK_IMAGE:-ghcr.io/goauthentik/server}:\${AUTHENTIK_TAG:-2026.2.2}
    command: server
    restart: unless-stopped
    shm_size: 512mb
    depends_on:
      postgresql:
        condition: service_healthy
      redis:
        condition: service_healthy
    environment:
      AUTHENTIK_POSTGRESQL__HOST: postgresql
      AUTHENTIK_POSTGRESQL__NAME: \${PG_DB:-authentik}
      AUTHENTIK_POSTGRESQL__USER: \${PG_USER:-authentik}
      AUTHENTIK_POSTGRESQL__PASSWORD: \${PG_PASS}
      AUTHENTIK_REDIS__HOST: redis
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
      - "172.17.0.1:$AUTHENTIK_PORT:9000"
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
      redis:
        condition: service_healthy
      server:
        condition: service_healthy
    environment:
      AUTHENTIK_POSTGRESQL__HOST: postgresql
      AUTHENTIK_POSTGRESQL__NAME: \${PG_DB:-authentik}
      AUTHENTIK_POSTGRESQL__USER: \${PG_USER:-authentik}
      AUTHENTIK_POSTGRESQL__PASSWORD: \${PG_PASS}
      AUTHENTIK_REDIS__HOST: redis
      AUTHENTIK_SECRET_KEY: \${AUTHENTIK_SECRET_KEY:?secret key required}
      AUTHENTIK_BOOTSTRAP_PASSWORD: \${AUTHENTIK_BOOTSTRAP_PASSWORD:-}
      AUTHENTIK_BOOTSTRAP_EMAIL: \${AUTHENTIK_BOOTSTRAP_EMAIL}
      AUTHENTIK_DEFAULT_ORG_NAME: \${AUTHENTIK_DEFAULT_ORG_NAME:-SSO}
      AUTHENTIK_ADMIN_USERNAME: \${AUTHENTIK_ADMIN_USERNAME:-administrator}
      AUTHENTIK_ADMIN_PASSWORD: \${AUTHENTIK_ADMIN_PASSWORD:-}
      AUTHENTIK_ADMIN_EMAIL: \${AUTHENTIK_ADMIN_EMAIL:-}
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
  redis:
    driver: local
EOF
    chmod 640 "$AUTHENTIK_COMPOSE_FILE"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__compose() {
    docker compose --project-name authentik --file "$AUTHENTIK_COMPOSE_FILE" --env-file "$AUTHENTIK_ENV_FILE" "$@"
}

__pull_images() {
    __log "Pulling Docker images..."
    __compose pull
}

__wait_for_health() {
    CONTAINER_NAME="$1"
    EXPECTED_STATUS="$2"
    ATTEMPTS="$3"
    DELAY="$4"
    CURRENT_ATTEMPT=1

    while [ "$CURRENT_ATTEMPT" -le "$ATTEMPTS" ]; do
        STATUS="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$CONTAINER_NAME" 2>/dev/null || true)"

        if [ "$STATUS" = "$EXPECTED_STATUS" ]; then
            __log "$CONTAINER_NAME is $EXPECTED_STATUS"
            return 0
        fi

        if [ "$STATUS" = "unhealthy" ] || [ "$STATUS" = "exited" ] || [ "$STATUS" = "dead" ]; then
            docker logs --tail 50 "$CONTAINER_NAME" 2>/dev/null || true
            __error "$CONTAINER_NAME became $STATUS"
        fi

        sleep "$DELAY"
        CURRENT_ATTEMPT=$((CURRENT_ATTEMPT + 1))
    done

    docker logs --tail 50 "$CONTAINER_NAME" 2>/dev/null || true
    __error "Timed out waiting for $CONTAINER_NAME to become $EXPECTED_STATUS"
}

__wait_for_http_ready() {
    URL="$1"
    ATTEMPTS="$2"
    DELAY="$3"
    CURRENT_ATTEMPT=1

    while [ "$CURRENT_ATTEMPT" -le "$ATTEMPTS" ]; do
        if curl -fsS -o /dev/null "$URL"; then
            __log "HTTP readiness check succeeded: $URL"
            return 0
        fi

        sleep "$DELAY"
        CURRENT_ATTEMPT=$((CURRENT_ATTEMPT + 1))
    done

    __error "Timed out waiting for $URL"
}

__wait_for_default_org() {
    ATTEMPT=1
    ORG_NAME_SQL="$(printf "%s" "$AUTHENTIK_DEFAULT_ORG_NAME" | sed "s/'/''/g")"

    while [ "$ATTEMPT" -le 60 ]; do
        ORG_COUNT="$(__compose exec -T postgresql \
            psql -U "$PG_USER" -d "$PG_DB" -tAc \
            "SELECT COUNT(*) FROM authentik_core_group WHERE name = '$ORG_NAME_SQL' AND attributes @> '{\"scriptmgr_authentik_default_org\": true}'" \
            2>/dev/null | tr -d '[:space:]')" || ORG_COUNT=""

        if [ -n "$ORG_COUNT" ] && [ "$ORG_COUNT" -ge 1 ] 2>/dev/null; then
            __log "Default organization group is present"
            return 0
        fi

        sleep 5
        ATTEMPT=$((ATTEMPT + 1))
    done

    __error "Timed out waiting for the default organization group to be created"
}

__apply_default_org_blueprint() {
    __log "Applying managed default organization blueprint..."
    __compose exec -T worker /lifecycle/ak apply_blueprint /blueprints/scriptmgr-default-org.yaml >/dev/null
}

__bootstrap_admin_user() {
    if [ -f "$AUTHENTIK_ADMIN_MARKER" ]; then
        __log "Admin user already provisioned; skipping"
        return
    fi
    __log "Provisioning admin user '$AUTHENTIK_ADMIN_USERNAME' via blueprint..."
    __compose exec -T worker /lifecycle/ak apply_blueprint /blueprints/scriptmgr-admin-user.yaml
    install -m 600 /dev/null "$AUTHENTIK_ADMIN_MARKER"
    __log "Admin user '$AUTHENTIK_ADMIN_USERNAME' provisioned"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__disable_legacy_services() {
    if ! __can_use_systemctl; then
        return
    fi

    for service in authentik-server authentik-worker; do
        if systemctl list-unit-files | grep -Eq -- "^${service}(\\.service)?[[:space:]]"; then
            __warn "Disabling legacy systemd service: $service"
            systemctl disable --now "$service" >/dev/null 2>&1 || true
        fi
    done
}

__select_nginx_config_path() {
    if [ -n "${NGINX_CONF:-}" ]; then
        __log "Using saved Nginx config path: $NGINX_CONF"
        return
    fi

    USE_SITES_STYLE=false
    NGINX_ENABLE_DIR=""

    if [ -d /etc/nginx/vhosts.d ]; then
        NGINX_CONF="/etc/nginx/vhosts.d/${HOSTNAME}.conf"
        __log "Detected vhosts.d style configuration"
    elif [ -d /etc/nginx/sites-available ]; then
        NGINX_CONF="/etc/nginx/sites-available/authentik"
        NGINX_ENABLE_DIR="/etc/nginx/sites-enabled"
        USE_SITES_STYLE=true
        __log "Detected sites-available style configuration"
    elif [ -d /etc/nginx/conf.d ]; then
        NGINX_CONF="/etc/nginx/conf.d/authentik.conf"
        __log "Detected conf.d style configuration"
    else
        NGINX_DIR="/etc/nginx/conf.d"
        mkdir -p "$NGINX_DIR"
        NGINX_CONF="$NGINX_DIR/authentik.conf"
        __log "Using custom path: $NGINX_CONF"
    fi
}

__configure_nginx() {
    __log "Configuring Nginx as reverse proxy..."
    __select_nginx_config_path

    if [ -f "$NGINX_CONF" ] && ! grep -q -- "Managed by Authentik install.sh" "$NGINX_CONF"; then
        BACKUP_FILE="${NGINX_CONF}.backup.$(date +%s)"
        cp "$NGINX_CONF" "$BACKUP_FILE"
        __log "Backed up existing config to: $BACKUP_FILE"
    fi

    cat > "$NGINX_CONF" << EOF
# Managed by Authentik install.sh
upstream authentik {
    server 172.17.0.1:$AUTHENTIK_PORT;
    keepalive 10;
}

map \$http_upgrade \$connection_upgrade_keepalive {
    default upgrade;
    '' '';
}

server {
    listen $NGINX_HTTP_PORT;
    server_name $AUTHENTIK_FQDN;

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
    server_name $AUTHENTIK_FQDN;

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
        __log "Enabled Nginx site: authentik"
    fi

    nginx -t >/dev/null 2>&1 || __error "Nginx configuration test failed"
    __log "Nginx configuration created successfully at $NGINX_CONF"
}

__configure_selinux() {
    if ! command -v getenforce >/dev/null 2>&1; then
        return
    fi

    SELINUX_MODE="$(getenforce)"
    if [ "$SELINUX_MODE" = "Disabled" ]; then
        return
    fi

    if ! command -v setsebool >/dev/null 2>&1; then
        __error "SELinux is enabled but setsebool is not available"
    fi

    setsebool -P httpd_can_network_connect 1 >/dev/null
    __log "Configured SELinux to allow Nginx proxy connections"
}

__configure_firewall() {
    if command -v firewall-cmd >/dev/null 2>&1; then
        if __can_use_systemctl; then
            systemctl enable firewalld >/dev/null 2>&1 || true
            systemctl start firewalld >/dev/null 2>&1 || true
        fi

        if firewall-cmd --state >/dev/null 2>&1; then
            firewall-cmd --permanent --add-service=ssh >/dev/null
            firewall-cmd --permanent --add-service=http >/dev/null
            firewall-cmd --permanent --add-service=https >/dev/null
            # Mosh server uses UDP 60000-61000 for encrypted remote terminal sessions
            firewall-cmd --permanent --add-port=60000-61000/udp >/dev/null
            # Allow ICMP ping for monitoring
            firewall-cmd --permanent --remove-icmp-block=echo-request >/dev/null 2>&1 || true
            firewall-cmd --permanent --remove-icmp-block=echo-reply >/dev/null 2>&1 || true
            firewall-cmd --reload >/dev/null
            __log "Configured firewalld for SSH, HTTP, HTTPS, mosh, and ICMP"
            return
        fi
    fi

    if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q -- "Status: active"; then
        ufw allow 22/tcp >/dev/null
        ufw allow "$NGINX_HTTP_PORT/tcp" >/dev/null
        ufw allow "$NGINX_HTTPS_PORT/tcp" >/dev/null
        # Mosh server uses UDP 60000-61000 for encrypted remote terminal sessions
        ufw allow 60000:61000/udp >/dev/null
        # Allow ICMP ping — inject into before.rules if not already present
        if [ -f /etc/ufw/before.rules ] && ! grep -q "# ICMP ping allow" /etc/ufw/before.rules 2>/dev/null; then
            sed -i '/^COMMIT$/i # ICMP ping allow\n-A ufw-before-input -p icmp --icmp-type echo-request -j ACCEPT\n-A ufw-before-input -p icmp --icmp-type echo-reply -j ACCEPT' /etc/ufw/before.rules 2>/dev/null || true
        fi
        __log "Configured UFW for SSH, HTTP, HTTPS, mosh, and ICMP"
        return
    fi

    __warn "No active supported firewall manager detected; ensure TCP ports $NGINX_HTTP_PORT and $NGINX_HTTPS_PORT are reachable"
}

__configure_letsencrypt_renewal() {
    __log "Configuring Let's Encrypt certificate renewal integration..."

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
    __log "Created Let's Encrypt renewal hook at $RENEWAL_HOOK_DIR/authentik-renew.sh"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__start_compose_stack() {
    __log "Validating generated Docker Compose configuration..."
    __compose config >/dev/null

    __log "Starting PostgreSQL..."
    __compose up -d postgresql
    __wait_for_health authentik-postgresql healthy 30 5

    __log "Starting Redis..."
    __compose up -d redis
    __wait_for_health authentik-redis healthy 30 5

    __log "Starting Authentik server..."
    __compose up -d server
    # Poll HTTP directly — first boot runs all DB migrations and can take 10+ minutes.
    # Docker's own healthcheck has a 180s start_period before it even begins, making
    # __wait_for_health unreliable here.  Allow up to 30 minutes (180 x 10s).
    __wait_for_http_ready "http://172.17.0.1:$AUTHENTIK_PORT/-/health/ready/" 180 10

    __log "Starting Authentik worker..."
    __compose up -d worker
    # Worker has no HTTP endpoint; wait up to 10 minutes for Docker health status.
    __wait_for_health authentik-worker healthy 120 5
    __apply_default_org_blueprint
    __wait_for_default_org
    __bootstrap_admin_user
}

__finalize_bootstrap_credentials() {
    if [ -f "$AUTHENTIK_BOOTSTRAP_MARKER" ]; then
        return
    fi

    touch "$AUTHENTIK_BOOTSTRAP_MARKER"
    chmod 600 "$AUTHENTIK_BOOTSTRAP_MARKER"
}

__start_nginx() {
    if __can_use_systemctl; then
        systemctl enable nginx
        systemctl restart nginx
        systemctl is-active --quiet nginx || __error "Nginx failed to start"
    else
        nginx -s reload >/dev/null 2>&1 || nginx
    fi

    __log "Nginx started successfully"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__display_summary() {
    __log "Authentik Installation Summary"
    printf '==========================\n'
    printf 'Hostname: %s\n' "$HOSTNAME"
    printf 'Domain: %s\n' "$DOMAIN"
    printf 'Authentik FQDN: %s\n' "$AUTHENTIK_FQDN"
    printf 'Compose Directory: %s\n' "$AUTHENTIK_DIR"
    printf 'Compose File: %s\n' "$AUTHENTIK_COMPOSE_FILE"
    printf 'Compose Env File: %s\n' "$AUTHENTIK_ENV_FILE"
    printf 'Internal Authentik Port: %s\n' "$AUTHENTIK_PORT"
    printf 'Nginx HTTP Port: %s\n' "$NGINX_HTTP_PORT"
    printf 'Nginx HTTPS Port: %s\n' "$NGINX_HTTPS_PORT"
    printf 'Bootstrap Account Username: akadmin\n'
    printf 'Bootstrap Account Password File: %s\n' "$AUTHENTIK_PASSWORD_FILE"
    printf 'Admin Username: %s\n' "$AUTHENTIK_ADMIN_USERNAME"
    printf 'Admin Password File: %s\n' "$AUTHENTIK_ADMIN_PASSWORD_FILE"
    printf 'Admin Email: %s\n' "$AUTHENTIK_ADMIN_EMAIL"
    printf 'Default Organization Group: %s\n' "$AUTHENTIK_DEFAULT_ORG_NAME"
    printf 'Database: PostgreSQL (Compose service)\n'
    printf 'Cache: Redis (Compose service)\n'
    printf 'Containers: authentik-postgresql, authentik-redis, authentik-server, authentik-worker\n'

    if [ "$USE_LETSENCRYPT" = true ]; then
        printf 'SSL Certificate: Lets Encrypt\n'
        printf 'Certificate Path: %s\n' "$CERT_PATH"
        printf 'Auto-renewal: Configured\n'
    elif [ "$USE_SELFSIGNED" = true ]; then
        printf 'SSL Certificate: Self-signed\n'
        printf 'Certificate Path: %s\n' "$CERT_PATH"
    else
        printf 'SSL Certificate: Manual configuration required\n'
    fi

    printf '==========================\n'
    printf '\n'
    printf 'Access Authentik:\n'
    printf '  Internal readiness: http://172.17.0.1:%s/-/health/ready/\n' "$AUTHENTIK_PORT"
    printf '  HTTP redirect endpoint: http://%s\n' "$AUTHENTIK_FQDN"
    printf '  Reverse proxy: https://%s\n' "$AUTHENTIK_FQDN"
    printf '  Admin UI: https://%s/if/admin/\n' "$AUTHENTIK_FQDN"
    printf '\n'
    printf 'Next Steps:\n'
    printf '1. Sign in as %s using the password saved in %s\n' "$AUTHENTIK_ADMIN_USERNAME" "$AUTHENTIK_ADMIN_PASSWORD_FILE"
    printf '2. The akadmin bootstrap account password is in %s — rotate or disable it after first login\n' "$AUTHENTIK_PASSWORD_FILE"
    printf '3. Point DNS for %s at this server if it is not already in place\n' "$AUTHENTIK_FQDN"
    printf '\n'
    printf 'Compose Management:\n'
    printf '  docker compose --project-name authentik --file %s --env-file %s ps\n' "$AUTHENTIK_COMPOSE_FILE" "$AUTHENTIK_ENV_FILE"
    printf '  docker compose --project-name authentik --file %s --env-file %s logs -f\n' "$AUTHENTIK_COMPOSE_FILE" "$AUTHENTIK_ENV_FILE"
    printf '\n'
    printf 'Health Checks:\n'
    printf '  curl -fsS http://172.17.0.1:%s/-/health/live/\n' "$AUTHENTIK_PORT"
    printf '  curl -fsS http://172.17.0.1:%s/-/health/ready/\n' "$AUTHENTIK_PORT"
    printf "  docker inspect --format '{{.State.Health.Status}}' authentik-server\n"
    printf "  docker inspect --format '{{.State.Health.Status}}' authentik-worker\n"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

__main() {
    __log "Starting Authentik installation script"

    __check_root
    __detect_distro
    __load_install_state
    __load_compose_env
    __detect_domain
    __check_requirements
    __install_host_dependencies
    __install_docker
    __ensure_directories
    __ensure_ports
    __initialize_defaults
    __detect_smtp
    __configure_ssl_certs
    __disable_legacy_services
    __persist_compose_env
    __write_default_org_blueprint
    __write_admin_user_blueprint
    __write_compose_file
    __pull_images
    __configure_nginx
    __configure_selinux
    __configure_firewall
    __persist_install_state

    if [ "$USE_LETSENCRYPT" = true ]; then
        __configure_letsencrypt_renewal
    fi

    __start_compose_stack
    __finalize_bootstrap_credentials
    __start_nginx
    __display_summary

    __log "Authentik installation and configuration completed successfully!"
}
# - - - - - - - - - - - - - - - - - - - - - - - - -

# Argument parsing — must run before __main so --help/--version never require root
while getopts ":hv-:" opt; do
    case "$opt" in
        h) __help; exit 0 ;;
        v) __version; exit 0 ;;
        -)
            case "$OPTARG" in
                help)     __help; exit 0 ;;
                version)  __version; exit 0 ;;
                debug)    INSTALL_DEBUG=1; set -x ;;
                no-color) NO_COLOR=1; COLOR_RED=""; COLOR_GREEN=""; COLOR_YELLOW=""; COLOR_RESET="" ;;
                *) printf 'Unknown option: --%s\n' "$OPTARG" >&2; exit 2 ;;
            esac ;;
        *) printf 'Unknown option: -%s\n' "$OPTARG" >&2; exit 2 ;;
    esac
done
shift $((OPTIND - 1))

# Reject stray positional arguments — this script takes no non-option arguments.
if [ $# -gt 0 ]; then
    printf '%s: unexpected argument: %s\n' "$APPNAME" "$1" >&2
    printf 'Try: %s --help\n' "$APPNAME" >&2
    exit 2
fi

# Run when executed directly (./install.sh) but not when dot-sourced (. install.sh).
# Matching the literal script name avoids the `. install.sh` pitfall where $0 is
# "sh", "dash", "bash", etc. — all of which would incorrectly satisfy a pattern
# derived from $0 itself.
case "$0" in
    *install.sh|*install) __main "$@" ;;
esac

# ex: ts=2 sw=2 et filetype=sh
