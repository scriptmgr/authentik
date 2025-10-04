#!/bin/sh

# Authentik Server Installation Script - Distro Agnostic
# Configures Authentik to run behind a reverse proxy (no Docker)
# POSIX compliant

set -e

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging function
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

# Function to detect distribution
detect_distro() {
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO="$ID"
        DISTRO_FAMILY="$ID_LIKE"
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

# Function to check if running as root
check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        error "This script must be run as root"
    fi
}

# Function to find unused port in 64xxx range
find_unused_port() {
    PORT_START=64000
    PORT_END=64999
    
    for port in $(seq $PORT_START $PORT_END | shuf); do
        if ! netstat -tuln 2>/dev/null | grep -q ":$port " && \
           ! ss -tuln 2>/dev/null | grep -q ":$port "; then
            echo "$port"
            return
        fi
    done
    
    error "No unused ports found in range $PORT_START-$PORT_END"
}

# Function to detect domain intelligently
detect_domain() {
    HOSTNAME=$(hostname -f 2>/dev/null || hostname)
    
    # Try to get domain from hostname
    if echo "$HOSTNAME" | grep -q '\.'; then
        # Extract domain part (everything after first dot)
        DOMAIN=$(echo "$HOSTNAME" | cut -d'.' -f2-)
        
        # Handle cases like server.sso.example.co.uk
        if [ "$(echo "$DOMAIN" | tr '.' '\n' | wc -l)" -gt 2 ]; then
            # For complex domains, use last two parts as primary domain
            DOMAIN_PARTS=$(echo "$DOMAIN" | tr '.' '\n' | wc -l)
            if [ "$DOMAIN_PARTS" -gt 2 ]; then
                PRIMARY_DOMAIN=$(echo "$DOMAIN" | rev | cut -d'.' -f1-2 | rev)
                log "Detected complex domain structure. Using $PRIMARY_DOMAIN as primary domain"
            fi
        fi
    else
        warn "No domain detected in hostname. Please enter domain manually:"
        printf "Enter domain (e.g., example.com): "
        read -r DOMAIN
        HOSTNAME="$HOSTNAME.$DOMAIN"
    fi
    
    log "Using hostname: $HOSTNAME"
    log "Using domain: $DOMAIN"
}

# Function to install system dependencies
install_dependencies() {
    case "$DISTRO_FAMILY" in
        *"rhel"*|*"fedora"*|*"centos"*)
            if command -v dnf >/dev/null 2>&1; then
                PKG_MGR="dnf"
            else
                PKG_MGR="yum"
            fi
            
            log "Installing dependencies using $PKG_MGR..."
            $PKG_MGR update -y
            $PKG_MGR install -y python3 python3-pip python3-devel python3-venv \
                postgresql postgresql-server postgresql-contrib \
                redis nginx openssl git gcc make \
                libpq-devel systemd-devel
            
            # Initialize PostgreSQL if needed
            if [ ! -f /var/lib/pgsql/data/PG_VERSION ]; then
                postgresql-setup --initdb
            fi
            ;;
            
        *"debian"*|*"ubuntu"*)
            export DEBIAN_FRONTEND=noninteractive
            log "Installing dependencies using apt..."
            apt-get update
            apt-get install -y python3 python3-pip python3-venv python3-dev \
                postgresql postgresql-contrib \
                redis-server nginx openssl git gcc make \
                libpq-dev libsystemd-dev pkg-config
            ;;
            
        *"suse"*)
            log "Installing dependencies using zypper..."
            zypper refresh
            zypper install -y python3 python3-pip python3-devel python3-virtualenv \
                postgresql postgresql-server postgresql-contrib \
                redis nginx openssl git gcc make \
                postgresql-devel systemd-devel
            ;;
            
        *)
            error "Unsupported distribution family: $DISTRO_FAMILY"
            ;;
    esac
    
    log "Dependencies installed successfully"
}

# Function to check system requirements
check_requirements() {
    log "Checking system requirements..."
    
    # Check memory (minimum 2GB recommended)
    MEM_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    MEM_GB=$((MEM_KB / 1024 / 1024))
    
    if [ "$MEM_GB" -lt 2 ]; then
        warn "System has less than 2GB RAM ($MEM_GB GB). Authentik may not perform well."
    fi
    
    # Check disk space (minimum 10GB recommended)
    DISK_AVAIL=$(df / | tail -1 | awk '{print $4}')
    DISK_GB=$((DISK_AVAIL / 1024 / 1024))
    
    if [ "$DISK_GB" -lt 10 ]; then
        warn "Less than 10GB disk space available ($DISK_GB GB). Consider freeing up space."
    fi
    
    log "System requirements check completed"
}

# Function to check for Let's Encrypt certificates
check_letsencrypt_certs() {
    LE_LIVE_DIR="/etc/letsencrypt/live"
    CERT_FOUND=false
    CERT_PATH=""
    KEY_PATH=""
    CHAIN_PATH=""
    
    if [ ! -d "$LE_LIVE_DIR" ]; then
        return 1
    fi
    
    log "Checking for Let's Encrypt certificates..."
    
    # Collect all valid certificate directories
    CERT_DIRS=""
    CERT_COUNT=0
    
    for cert_dir in "$LE_LIVE_DIR"/*; do
        if [ -d "$cert_dir" ] && [ -f "$cert_dir/cert.pem" ] && [ -f "$cert_dir/privkey.pem" ]; then
            cert_name=$(basename "$cert_dir")
            # Skip README files
            if [ "$cert_name" = "README" ]; then
                continue
            fi
            CERT_DIRS="$CERT_DIRS $cert_dir"
            CERT_COUNT=$((CERT_COUNT + 1))
        fi
    done
    
    # If no certificates found, return
    if [ "$CERT_COUNT" -eq 0 ]; then
        log "No Let's Encrypt certificates found in $LE_LIVE_DIR"
        return 1
    fi
    
    # If only one certificate found, use it
    if [ "$CERT_COUNT" -eq 1 ]; then
        CERT_DIR=$(echo "$CERT_DIRS" | tr -d ' ')
        cert_name=$(basename "$CERT_DIR")
        log "Found 1 Let's Encrypt certificate: $cert_name"
        CERT_FOUND=true
    else
        # Multiple certificates found - let user choose
        log "Found $CERT_COUNT Let's Encrypt certificates:"
        i=1
        for cert_dir in $CERT_DIRS; do
            cert_name=$(basename "$cert_dir")
            printf "  %d) %s\n" "$i" "$cert_name"
            i=$((i + 1))
        done
        
        printf "Select certificate to use (1-%d, 0 to skip): " "$CERT_COUNT"
        read -r CERT_CHOICE
        
        if [ "$CERT_CHOICE" -eq 0 ] 2>/dev/null; then
            log "Skipping Let's Encrypt certificates"
            return 1
        elif [ "$CERT_CHOICE" -ge 1 ] 2>/dev/null && [ "$CERT_CHOICE" -le "$CERT_COUNT" ]; then
            # Get the selected certificate directory
            i=1
            for cert_dir in $CERT_DIRS; do
                if [ "$i" -eq "$CERT_CHOICE" ]; then
                    CERT_DIR="$cert_dir"
                    CERT_FOUND=true
                    break
                fi
                i=$((i + 1))
            done
        else
            warn "Invalid selection, skipping Let's Encrypt certificates"
            return 1
        fi
    fi
    
    if [ "$CERT_FOUND" = true ]; then
        # Verify all required files exist
        if [ -f "$CERT_DIR/cert.pem" ] && [ -f "$CERT_DIR/privkey.pem" ]; then
            CERT_PATH="$CERT_DIR/cert.pem"
            KEY_PATH="$CERT_DIR/privkey.pem"
            CHAIN_PATH="$CERT_DIR/chain.pem"
            FULLCHAIN_PATH="$CERT_DIR/fullchain.pem"
            
            log "Using certificate: $(basename "$CERT_DIR")"
            log "Certificate files validated:"
            log "  - Certificate: $CERT_PATH"
            log "  - Private Key: $KEY_PATH"
            log "  - Fullchain: $FULLCHAIN_PATH"
            
            return 0
        else
            warn "Certificate directory found but required files missing"
            CERT_FOUND=false
        fi
    fi
    
    return 1
}

# Function to configure SSL certificates
configure_ssl_certs() {
    log "Setting up SSL certificate options..."
    
    # First check for Let's Encrypt certificates
    if check_letsencrypt_certs; then
        printf "\nFound existing Let's Encrypt certificate!\n"
        printf "Certificate: %s\n" "$CERT_PATH"
        printf "Use this certificate? (y/n): "
        read -r USE_LE
        
        if [ "$USE_LE" = "y" ] || [ "$USE_LE" = "Y" ]; then
            log "Will use Let's Encrypt certificate"
            USE_LETSENCRYPT=true
            USE_SELFSIGNED=false
            return
        fi
    fi
    
    USE_LETSENCRYPT=false
    
    printf "\nSSL Certificate setup:\n"
    printf "1) Generate self-signed certificate\n"
    printf "2) I will provide certificates later\n"
    printf "Choose option (1-2): "
    read -r SSL_CHOICE
    
    case "$SSL_CHOICE" in
        1)
            log "Will generate self-signed certificates"
            USE_SELFSIGNED=true
            generate_selfsigned_cert
            ;;
        2)
            log "SSL certificates will need to be configured manually after installation"
            USE_SELFSIGNED=false
            # Create placeholder paths
            CERT_PATH="/etc/authentik/certs/server.crt"
            KEY_PATH="/etc/authentik/certs/server.key"
            ;;
        *)
            warn "Invalid choice, defaulting to self-signed certificates"
            USE_SELFSIGNED=true
            generate_selfsigned_cert
            ;;
    esac
}

# Function to generate self-signed certificate
generate_selfsigned_cert() {
    log "Generating self-signed SSL certificate..."
    
    CERT_DIR="/etc/authentik/certs"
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

# Function to setup PostgreSQL database
setup_postgresql() {
    log "Setting up PostgreSQL database..."
    
    # Detect PostgreSQL service name
    PG_SERVICE=""
    for service in postgresql postgresql.service postgresql-14 postgresql-13 postgresql-12 postgresql-11; do
        if systemctl list-unit-files | grep -q "^$service"; then
            PG_SERVICE="$service"
            break
        fi
    done
    
    if [ -z "$PG_SERVICE" ]; then
        error "Could not detect PostgreSQL service name"
    fi
    
    log "Detected PostgreSQL service: $PG_SERVICE"
    
    # Start and enable PostgreSQL
    systemctl enable "$PG_SERVICE"
    systemctl start "$PG_SERVICE"
    
    # Wait for PostgreSQL to be ready
    sleep 3
    
    # Generate database password
    DB_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
    
    # Detect postgres user home or method to run commands
    if id postgres >/dev/null 2>&1; then
        PG_USER="postgres"
    else
        error "PostgreSQL user 'postgres' not found"
    fi
    
    # Create database and user
    su - "$PG_USER" -c "psql" << EOF
CREATE DATABASE authentik;
CREATE USER authentik WITH PASSWORD '$DB_PASSWORD';
ALTER ROLE authentik SET client_encoding TO 'utf8';
ALTER ROLE authentik SET default_transaction_isolation TO 'read committed';
ALTER ROLE authentik SET timezone TO 'UTC';
GRANT ALL PRIVILEGES ON DATABASE authentik TO authentik;
\q
EOF

    if [ $? -eq 0 ]; then
        log "PostgreSQL database created successfully"
        log "Database name: authentik"
        log "Database user: authentik"
        log "Database password: $DB_PASSWORD"
    else
        error "Failed to create PostgreSQL database"
    fi
}

# Function to setup Redis
setup_redis() {
    log "Setting up Redis..."
    
    # Detect Redis service name
    REDIS_SERVICE=""
    for service in redis redis.service redis-server redis-server.service; do
        if systemctl list-unit-files | grep -q "^$service"; then
            REDIS_SERVICE="$service"
            break
        fi
    done
    
    if [ -z "$REDIS_SERVICE" ]; then
        error "Could not detect Redis service name"
    fi
    
    log "Detected Redis service: $REDIS_SERVICE"
    
    # Start and enable Redis
    systemctl enable "$REDIS_SERVICE"
    systemctl start "$REDIS_SERVICE"
    
    log "Redis started successfully"
}

# Function to install Authentik
install_authentik() {
    log "Installing Authentik..."
    
    # Create authentik user
    if ! id -u authentik >/dev/null 2>&1; then
        useradd -r -s /bin/false -d /opt/authentik authentik
        log "Created authentik user"
    fi
    
    # Create installation directory
    AUTHENTIK_DIR="/opt/authentik"
    mkdir -p "$AUTHENTIK_DIR"
    cd "$AUTHENTIK_DIR"
    
    # Create Python virtual environment
    log "Creating Python virtual environment..."
    python3 -m venv venv
    . venv/bin/activate
    
    # Upgrade pip
    pip install --upgrade pip
    
    # Install Authentik
    log "Installing Authentik package (this may take several minutes)..."
    pip install authentik
    
    # Install additional required packages
    pip install psycopg2-binary redis celery gunicorn
    
    log "Authentik installed successfully"
}

# Function to configure Authentik
configure_authentik() {
    log "Configuring Authentik..."
    
    # Create configuration directory
    mkdir -p /etc/authentik
    
    # Generate secret key
    SECRET_KEY=$(openssl rand -base64 60 | tr -d "=+/" | cut -c1-50)
    
    # Create environment file
    cat > /etc/authentik/authentik.env << EOF
# Authentik Configuration
AUTHENTIK_SECRET_KEY=$SECRET_KEY
AUTHENTIK_ERROR_REPORTING__ENABLED=false

# PostgreSQL Database
AUTHENTIK_POSTGRESQL__HOST=localhost
AUTHENTIK_POSTGRESQL__NAME=authentik
AUTHENTIK_POSTGRESQL__USER=authentik
AUTHENTIK_POSTGRESQL__PASSWORD=$DB_PASSWORD

# Redis
AUTHENTIK_REDIS__HOST=localhost

# Server Configuration
AUTHENTIK_LISTEN__HTTP=0.0.0.0:$AUTHENTIK_PORT
AUTHENTIK_LISTEN__HTTPS=0.0.0.0:$AUTHENTIK_PORT
AUTHENTIK_LISTEN__TRUSTED_PROXY_CIDRS=127.0.0.1/32,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16

# Email (configure as needed)
AUTHENTIK_EMAIL__HOST=localhost
AUTHENTIK_EMAIL__PORT=25
AUTHENTIK_EMAIL__USE_TLS=false
AUTHENTIK_EMAIL__USE_SSL=false
AUTHENTIK_EMAIL__FROM=authentik@$DOMAIN

# Disable embedded outpost
AUTHENTIK_DISABLE_UPDATE_CHECK=true
AUTHENTIK_DISABLE_STARTUP_ANALYTICS=true
EOF

    chmod 600 /etc/authentik/authentik.env
    
    log "Authentik configuration created"
}

# Function to run database migrations
run_migrations() {
    log "Running database migrations..."
    
    cd /opt/authentik
    . venv/bin/activate
    
    # Set environment variables
    export $(cat /etc/authentik/authentik.env | grep -v '^#' | xargs)
    
    # Run migrations
    python -m authentik migrate
    
    log "Database migrations completed"
}

# Function to create admin user
create_admin_user() {
    log "Creating admin user..."
    
    cd /opt/authentik
    . venv/bin/activate
    
    # Set environment variables
    export $(cat /etc/authentik/authentik.env | grep -v '^#' | xargs)
    
    # Generate admin password
    ADMIN_PASSWORD=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)
    
    # Create superuser
    python -m authentik shell << EOF
from authentik.core.models import User
if not User.objects.filter(username='akadmin').exists():
    User.objects.create_superuser('akadmin', 'admin@$DOMAIN', '$ADMIN_PASSWORD')
    print("Admin user created")
EOF

    log "Admin user created: akadmin"
    log "Admin password: $ADMIN_PASSWORD"
}

# Function to create systemd services
create_systemd_services() {
    log "Creating systemd services..."
    
    # Authentik Server service
    cat > /etc/systemd/system/authentik-server.service << EOF
[Unit]
Description=Authentik Server
After=network.target postgresql.service redis.service
Requires=postgresql.service redis.service

[Service]
Type=notify
User=authentik
Group=authentik
WorkingDirectory=/opt/authentik
EnvironmentFile=/etc/authentik/authentik.env
ExecStart=/opt/authentik/venv/bin/python -m authentik.server
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

    # Authentik Worker service
    cat > /etc/systemd/system/authentik-worker.service << EOF
[Unit]
Description=Authentik Worker
After=network.target postgresql.service redis.service
Requires=postgresql.service redis.service

[Service]
Type=simple
User=authentik
Group=authentik
WorkingDirectory=/opt/authentik
EnvironmentFile=/etc/authentik/authentik.env
ExecStart=/opt/authentik/venv/bin/python -m authentik.worker
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

    # Set permissions
    chown -R authentik:authentik /opt/authentik
    chown -R authentik:authentik /etc/authentik
    
    # Reload systemd
    systemctl daemon-reload
    
    log "Systemd services created"
}

# Function to configure Nginx
configure_nginx() {
    log "Configuring Nginx as reverse proxy..."
    
    # Detect Nginx configuration directory structure
    NGINX_CONF=""
    USE_SITES_STYLE=false
    
    # Check for various common Nginx config directory patterns
    if [ -d "/etc/nginx/vhosts.d" ]; then
        # Custom vhosts.d style (use FQDN as filename)
        NGINX_CONF="/etc/nginx/vhosts.d/${HOSTNAME}.conf"
        log "Detected vhosts.d style configuration"
    elif [ -d "/etc/nginx/sites-available" ]; then
        # Debian/Ubuntu style
        NGINX_CONF="/etc/nginx/sites-available/authentik"
        NGINX_ENABLE_DIR="/etc/nginx/sites-enabled"
        USE_SITES_STYLE=true
        log "Detected sites-available style configuration"
    elif [ -d "/etc/nginx/conf.d" ]; then
        # RHEL/CentOS/Fedora style
        NGINX_CONF="/etc/nginx/conf.d/authentik.conf"
        log "Detected conf.d style configuration"
    else
        # Ask user or create default
        warn "Could not detect Nginx configuration directory"
        printf "Enter Nginx config directory path (default: /etc/nginx/conf.d): "
        read -r NGINX_DIR
        
        if [ -z "$NGINX_DIR" ]; then
            NGINX_DIR="/etc/nginx/conf.d"
        fi
        
        mkdir -p "$NGINX_DIR"
        NGINX_CONF="$NGINX_DIR/authentik.conf"
        log "Using custom path: $NGINX_CONF"
    fi
    
    log "Nginx config will be created at: $NGINX_CONF"
    
    # Backup existing nginx config if it exists
    if [ -f "$NGINX_CONF" ]; then
        BACKUP_FILE="${NGINX_CONF}.backup.$(date +%s)"
        cp "$NGINX_CONF" "$BACKUP_FILE"
        log "Backed up existing config to: $BACKUP_FILE"
    fi
    
    cat > "$NGINX_CONF" << EOF
upstream authentik {
    server 127.0.0.1:$AUTHENTIK_PORT;
}

server {
    listen $NGINX_PORT ssl http2;
    server_name $HOSTNAME;

    ssl_certificate $CERT_PATH;
    ssl_certificate_key $KEY_PATH;
    
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    client_max_body_size 10M;

    location / {
        proxy_pass https://authentik;
        proxy_http_version 1.1;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header Host \$host;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
EOF

    # Enable site if using sites-available/sites-enabled structure
    if [ "$USE_SITES_STYLE" = true ]; then
        mkdir -p "$NGINX_ENABLE_DIR"
        ln -sf "$NGINX_CONF" "$NGINX_ENABLE_DIR/authentik"
        log "Enabled Nginx site: authentik"
    fi
    
    # Test nginx configuration
    if nginx -t 2>/dev/null; then
        log "Nginx configuration created successfully at $NGINX_CONF"
    else
        warn "Nginx configuration test had warnings, but continuing..."
        warn "You may need to manually verify: nginx -t"
    fi
}

# Function to configure Let's Encrypt renewal
configure_letsencrypt_renewal() {
    log "Configuring Let's Encrypt certificate renewal integration..."
    
    # Create renewal hook script
    RENEWAL_HOOK_DIR="/etc/letsencrypt/renewal-hooks/deploy"
    mkdir -p "$RENEWAL_HOOK_DIR"
    
    cat > "$RENEWAL_HOOK_DIR/authentik-renew.sh" << 'EOF'
#!/bin/sh
# Authentik Certificate Renewal Hook for Let's Encrypt

CERT_DOMAIN="$RENEWED_DOMAINS"
CERT_PATH="$RENEWED_LINEAGE/fullchain.pem"
KEY_PATH="$RENEWED_LINEAGE/privkey.pem"

# Reload Nginx to pick up new certificate
if [ -f "$CERT_PATH" ] && [ -f "$KEY_PATH" ]; then
    systemctl reload nginx
    logger -t letsencrypt "Authentik certificates renewed for $CERT_DOMAIN"
fi
EOF

    chmod +x "$RENEWAL_HOOK_DIR/authentik-renew.sh"
    log "Created Let's Encrypt renewal hook at $RENEWAL_HOOK_DIR/authentik-renew.sh"
}

# Function to start services
start_services() {
    log "Starting Authentik services..."
    
    # Enable and start Authentik services
    systemctl enable authentik-server
    systemctl enable authentik-worker
    systemctl start authentik-server
    systemctl start authentik-worker
    
    # Wait for services to start
    sleep 5
    
    # Check service status
    if systemctl is-active --quiet authentik-server && systemctl is-active --quiet authentik-worker; then
        log "Authentik services started successfully"
    else
        warn "Some Authentik services may not have started correctly. Check with: systemctl status authentik-server authentik-worker"
    fi
    
    # Start nginx
    systemctl enable nginx
    systemctl restart nginx
    
    log "Nginx started successfully"
}

# Function to display configuration summary
display_summary() {
    log "Authentik Installation Summary"
    echo "=========================="
    printf "Hostname: %s\n" "$HOSTNAME"
    printf "Domain: %s\n" "$DOMAIN"
    printf "Internal Port: %s\n" "$AUTHENTIK_PORT"
    printf "Nginx Port: %s\n" "$NGINX_PORT"
    printf "Admin Username: akadmin\n"
    printf "Admin Password: %s\n" "$ADMIN_PASSWORD"
    printf "Database: PostgreSQL (authentik)\n"
    printf "Cache: Redis\n"
    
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
    echo "  Internal: https://$HOSTNAME:$NGINX_PORT"
    echo "  Admin UI: https://$HOSTNAME:$NGINX_PORT/if/admin/"
    echo ""
    echo "Next Steps:"
    echo "1. Configure your external reverse proxy to forward to https://$HOSTNAME:$NGINX_PORT"
    echo "2. Access the admin interface and complete initial setup"
    echo "3. Configure applications, providers, and flows as needed"
    echo "4. Save the admin password securely"
    
    if [ "$USE_LETSENCRYPT" = true ]; then
        echo "5. Let's Encrypt certificates will auto-renew (renewal hook configured)"
    fi
    
    echo ""
    echo "Service Management:"
    echo "  systemctl status authentik-server"
    echo "  systemctl status authentik-worker"
    echo "  systemctl status nginx"
    echo ""
    echo "Logs:"
    echo "  journalctl -u authentik-server -f"
    echo "  journalctl -u authentik-worker -f"
    echo ""
    echo "Reverse Proxy Configuration Example (External Nginx):"
    echo "    location / {"
    echo "        proxy_pass https://$HOSTNAME:$NGINX_PORT;"
    echo "        proxy_set_header Host \$host;"
    echo "        proxy_set_header X-Real-IP \$remote_addr;"
    echo "        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;"
    echo "        proxy_set_header X-Forwarded-Proto \$scheme;"
    
    if [ "$USE_SELFSIGNED" = true ]; then
        echo "        proxy_ssl_verify off;"
    fi
    
    echo "    }"
}

# Main execution
main() {
    log "Starting Authentik installation script"
    
    check_root
    detect_distro
    detect_domain
    check_requirements
    
    # Find unused ports
    AUTHENTIK_PORT=$(find_unused_port)
    log "Selected Authentik internal port: $AUTHENTIK_PORT"
    
    NGINX_PORT=$(find_unused_port)
    log "Selected Nginx port: $NGINX_PORT"
    
    install_dependencies
    configure_ssl_certs
    setup_postgresql
    setup_redis
    install_authentik
    configure_authentik
    run_migrations
    create_admin_user
    create_systemd_services
    configure_nginx
    
    if [ "$USE_LETSENCRYPT" = true ]; then
        configure_letsencrypt_renewal
    fi
    
    start_services
    display_summary
    
    log "Authentik installation and configuration completed successfully!"
}

# Execute main function
main "$@"
