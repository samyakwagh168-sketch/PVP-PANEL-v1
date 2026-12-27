
#!/usr/bin/env bash
# =========================================================
# PVP PANEL - INSTALLER & MANAGER
# Version: Initial Installer
# =========================================================

set -o pipefail

APP_NAME="PVP Panel"
REPO="https://github.com/samyakwagh168-sketch/PVP-PANEL-v1.git"
INSTALL_DIR="/opt/pvp-panel"
PM2_NAME="pvp-panel"
DEV_PM2_NAME="pvp-admin"
PROD_PORT="6767"
DEV_PORT="3000"

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "Please run as root: sudo bash install.sh"
        exit 1
    fi
}

check_requirements() {
    info "Checking system requirements..."

    if ! command -v apt-get >/dev/null 2>&1; then
        error "This installer currently supports Debian/Ubuntu."
        return 1
    fi

    apt-get update || return 1
    apt-get install -y git curl ca-certificates || return 1

    if ! command -v node >/dev/null 2>&1; then
        info "Installing Node.js 22..."
        curl -fsSL https://deb.nodesource.com/setup_22.x | bash - || return 1
        apt-get install -y nodejs || return 1
    fi

    command -v npm >/dev/null 2>&1 || {
        error "npm not found."
        return 1
    }

    success "Node.js $(node -v) ready."
}

prepare_project() {
    if [[ -f "$PWD/package.json" ]]; then
        PROJECT_DIR="$PWD"
        info "Using current project directory: $PROJECT_DIR"
    else
        PROJECT_DIR="$INSTALL_DIR"

        if [[ -d "$PROJECT_DIR/.git" ]]; then
            info "Updating existing repository..."
            git -C "$PROJECT_DIR" pull --ff-only || return 1
        else
            info "Cloning PVP Panel..."
            mkdir -p "$(dirname "$PROJECT_DIR")"
            git clone "$REPO" "$PROJECT_DIR" || return 1
        fi
    fi

    [[ -f "$PROJECT_DIR/package.json" ]] || {
        error "package.json not found in project."
        return 1
    }
}

setup_pm2() {
    if ! command -v pm2 >/dev/null 2>&1; then
        info "Installing PM2..."
        npm install -g pm2 || return 1
    fi

    success "PM2 ready."
}

install_dependencies() {
    cd "$PROJECT_DIR" || return 1

    info "Installing project dependencies..."

    if [[ -f package-lock.json ]]; then
        npm ci || npm install || return 1
    else
        npm install || return 1
    fi

    success "Dependencies installed."
}

setup_docker() {
    if command -v docker >/dev/null 2>&1; then
        success "Docker is already installed."
        return 0
    fi

    info "Installing Docker..."

    curl -fsSL https://get.docker.com -o /tmp/pvp-docker.sh || return 1
    sh /tmp/pvp-docker.sh || return 1
    rm -f /tmp/pvp-docker.sh

    systemctl enable --now docker || return 1

    success "Docker installed."
}

create_pm2_config() {
    cd "$PROJECT_DIR" || return 1

    cat > ecosystem.config.cjs <<EOF
module.exports = {
  apps: [
    {
      name: "$PM2_NAME",
      script: "npm",
      args: "start",
      cwd: "$PROJECT_DIR",
      autorestart: true,
      max_restarts: 10
    },
    {
      name: "$DEV_PM2_NAME",
      script: "npm",
      args: "run dev",
      cwd: "$PROJECT_DIR",
      autorestart: true,
      max_restarts: 10
    }
  ]
};
EOF

    success "PM2 configuration created."
}

start_main() {
    cd "$PROJECT_DIR" || return 1

    if ! node -e "process.exit(require('./package.json').scripts?.start ? 0 : 1)"; then
        error "No start script found in package.json."
        return 1
    fi

    pm2 delete "$PM2_NAME" >/dev/null 2>&1 || true
    pm2 start ecosystem.config.cjs --only "$PM2_NAME" || return 1
    pm2 save

    success "PVP Panel started."
    echo "Configured production port: $PROD_PORT"
}

start_dev() {
    cd "$PROJECT_DIR" || return 1

    if ! node -e "process.exit(require('./package.json').scripts?.dev ? 0 : 1)"; then
        error "No dev script found in package.json."
        return 1
    fi

    pm2 delete "$DEV_PM2_NAME" >/dev/null 2>&1 || true
    pm2 start ecosystem.config.cjs --only "$DEV_PM2_NAME" || return 1
    pm2 save

    success "Development server started."
    echo "Configured development port: $DEV_PORT"
}

update_panel() {
    prepare_project || return 1
    install_dependencies || return 1

    cd "$PROJECT_DIR" || return 1

    if node -e "process.exit(require('./package.json').scripts?.build ? 0 : 1)"; then
        npm run build || return 1
    fi

    pm2 restart "$PM2_NAME" || warn "Main process was not running."
    success "Panel update completed."
}

show_status() {
    echo
    echo "========== PVP PANEL STATUS =========="
    pm2 status
    echo "======================================"
}

restart_panel() {
    pm2 restart "$PM2_NAME" || error "Panel process not found."
}

stop_panel() {
    pm2 stop "$PM2_NAME" || error "Panel process not found."
}

uninstall_panel() {
    read -rp "Are you sure you want to uninstall PVP Panel? (yes/no): " confirm

    if [[ "$confirm" == "yes" ]]; then
        pm2 delete "$PM2_NAME" >/dev/null 2>&1 || true
        pm2 delete "$DEV_PM2_NAME" >/dev/null 2>&1 || true
        pm2 save

        rm -rf "$INSTALL_DIR"

        success "PVP Panel files removed."
        warn "Docker and Node.js were not removed."
    else
        info "Uninstall cancelled."
    fi
}

install_all() {
    check_root
    check_requirements || return 1
    prepare_project || return 1
    setup_pm2 || return 1
    install_dependencies || return 1
    create_pm2_config || return 1

    cd "$PROJECT_DIR" || return 1

    if node -e "process.exit(require('./package.json').scripts?.build ? 0 : 1)"; then
        npm run build || return 1
    fi

    start_main || return 1

    success "PVP Panel installation completed."
}

menu() {
    while true; do
        clear

        echo -e "${BLUE}"
        echo "======================================"
        echo "              PVP PANEL"
        echo "          INSTALLER MANAGER"
        echo "======================================"
        echo -e "${NC}"

        echo "[1] Install PVP Panel"
        echo "[2] Start Development Mode"
        echo "[3] Update Panel"
        echo "[4] Docker Setup"
        echo "[5] Panel Status"
        echo "[6] Restart Panel"
        echo "[7] Stop Panel"
        echo "[8] Uninstall Panel"
        echo "[0] Exit"
        echo

        read -rp "Select option: " choice

        case "$choice" in
            1) install_all ;;
            2) PROJECT_DIR="$INSTALL_DIR"; start_dev ;;
            3) update_panel ;;
            4) check_root; setup_docker ;;
            5) show_status ;;
            6) restart_panel ;;
            7) stop_panel ;;
            8) uninstall_panel ;;
            0) exit 0 ;;
            *) warn "Invalid option." ;;
        esac

        echo
        read -rp "Press Enter to continue..."
    done
}

case "${1:-}" in
    install)
        install_all
        ;;
    update)
        check_root
        update_panel
        ;;
    start)
        pm2 restart "$PM2_NAME"
        ;;
    stop)
        stop_panel
        ;;
    status)
        show_status
        ;;
    docker)
        check_root
        setup_docker
        ;;
    *)
        menu
        ;;
esac
