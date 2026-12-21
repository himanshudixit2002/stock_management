#!/usr/bin/env bash
# Idempotent first-boot setup for SmartShelfKart on Oracle Cloud Always Free
# Ampere A1 (Ubuntu 22.04 / 24.04, aarch64).
#
# What this script does, and nothing else:
#   1. Installs Docker Engine + the Compose plugin
#   2. Opens TCP 80/443 in ufw *and* iptables (Oracle Ubuntu images ship a
#      REJECT rule that ignores ufw unless iptables is updated too)
#   3. Places the repo at /opt/smartshelfkart
#   4. Starts the compose stack when .env and the Firebase JSON are present
#
# Usage (on the VM, as the ubuntu user):
#   git clone https://github.com/himanshudixit2002/stock_management.git
#   cd stock_management
#   sudo bash deploy/oracle-free/bootstrap-vm.sh
#
# Re-running is safe: packages are left in place, firewall rules are not
# duplicated, and an existing /opt/smartshelfkart checkout is fast-forwarded.

set -euo pipefail

APP_DIR="${APP_DIR:-/opt/smartshelfkart}"
REPO_URL="${REPO_URL:-https://github.com/himanshudixit2002/stock_management.git}"
BRANCH="${BRANCH:-main}"
COMPOSE_DIR_REL="deploy/oracle-free"
FIREBASE_JSON_NAME="firebase-service-account.json"

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

need_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    die "run as root: sudo bash deploy/oracle-free/bootstrap-vm.sh"
  fi
}

detect_ubuntu() {
  if [[ ! -f /etc/os-release ]]; then
    die "cannot detect OS (missing /etc/os-release)"
  fi
  # shellcheck disable=SC1091
  . /etc/os-release
  if [[ "${ID:-}" != "ubuntu" ]]; then
    die "this script supports Ubuntu 22.04/24.04 only (found ${ID:-unknown})"
  fi
  case "${VERSION_ID:-}" in
    22.04|24.04) ;;
    *) warn "tested on Ubuntu 22.04 and 24.04; continuing on ${VERSION_ID}" ;;
  esac
  local arch
  arch="$(uname -m)"
  if [[ "${arch}" != "aarch64" && "${arch}" != "arm64" ]]; then
    warn "expected aarch64 Always Free ARM, found ${arch}. Continuing anyway."
  fi
}

apt_install() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y --no-install-recommends "$@"
}

install_docker() {
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    log "Docker and Compose plugin already installed"
  else
    log "Installing Docker Engine and the Compose plugin"
    apt_install ca-certificates curl gnupg
    install -m 0755 -d /etc/apt/keyrings
    if [[ ! -f /etc/apt/keyrings/docker.asc ]]; then
      curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
      chmod a+r /etc/apt/keyrings/docker.asc
    fi
    # shellcheck disable=SC1091
    . /etc/os-release
    local arch
    arch="$(dpkg --print-architecture)"
    echo "deb [arch=${arch} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
      > /etc/apt/sources.list.d/docker.list
    apt-get update -y
    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi

  systemctl enable --now docker
  if id ubuntu >/dev/null 2>&1; then
    usermod -aG docker ubuntu
  fi
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    usermod -aG docker "${SUDO_USER}"
  fi
}

# Insert an ACCEPT rule only when an equivalent rule is not already present.
iptables_allow_tcp() {
  local port="$1"
  if iptables -C INPUT -p tcp --dport "${port}" -j ACCEPT >/dev/null 2>&1; then
    return 0
  fi
  # Oracle's default INPUT chain ends in REJECT. Insert near the top so the
  # new rule is reached. Position 1 is safe and idempotent because of -C above.
  iptables -I INPUT 1 -p tcp --dport "${port}" -j ACCEPT
}

open_firewall() {
  log "Opening TCP 80 and 443 (ufw + iptables)"
  apt_install ufw iptables iptables-persistent

  # Keep SSH reachable before enabling ufw.
  ufw allow OpenSSH >/dev/null || ufw allow 22/tcp >/dev/null
  ufw allow 80/tcp >/dev/null
  ufw allow 443/tcp >/dev/null
  ufw --force enable >/dev/null

  iptables_allow_tcp 80
  iptables_allow_tcp 443
  if command -v ip6tables >/dev/null 2>&1; then
    ip6tables -C INPUT -p tcp --dport 80 -j ACCEPT >/dev/null 2>&1 \
      || ip6tables -I INPUT 1 -p tcp --dport 80 -j ACCEPT
    ip6tables -C INPUT -p tcp --dport 443 -j ACCEPT >/dev/null 2>&1 \
      || ip6tables -I INPUT 1 -p tcp --dport 443 -j ACCEPT
  fi

  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null
  elif [[ -d /etc/iptables ]]; then
    iptables-save > /etc/iptables/rules.v4
    ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true
  fi
}

sync_repo() {
  apt_install git ca-certificates
  if [[ -d "${APP_DIR}/.git" ]]; then
    log "Updating existing checkout at ${APP_DIR}"
    git -C "${APP_DIR}" fetch origin "${BRANCH}"
    git -C "${APP_DIR}" checkout "${BRANCH}"
    git -C "${APP_DIR}" pull --ff-only origin "${BRANCH}"
  else
    # If the operator already cloned the repo and ran this script from it,
    # copy that tree instead of cloning a second time.
    local script_root=""
    local here
    here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [[ -f "${here}/../../rag_backend/Dockerfile" ]]; then
      script_root="$(cd "${here}/../.." && pwd)"
    fi
    mkdir -p "$(dirname "${APP_DIR}")"
    if [[ -n "${script_root}" && "${script_root}" != "${APP_DIR}" ]]; then
      log "Copying ${script_root} → ${APP_DIR}"
      mkdir -p "${APP_DIR}"
      # Preserve any secrets the operator already dropped into the clone.
      cp -a "${script_root}/." "${APP_DIR}/"
    else
      log "Cloning ${REPO_URL} (${BRANCH}) into ${APP_DIR}"
      git clone --branch "${BRANCH}" --single-branch "${REPO_URL}" "${APP_DIR}"
    fi
  fi

  local owner="ubuntu"
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    owner="${SUDO_USER}"
  fi
  if id "${owner}" >/dev/null 2>&1; then
    chown -R "${owner}:${owner}" "${APP_DIR}"
  fi
}

prepare_env() {
  local compose_dir="${APP_DIR}/${COMPOSE_DIR_REL}"
  mkdir -p "${compose_dir}/secrets"
  chmod 700 "${compose_dir}/secrets"

  if [[ ! -f "${compose_dir}/.env" ]]; then
    cp "${compose_dir}/.env.example" "${compose_dir}/.env"
    warn "wrote ${compose_dir}/.env from the example — edit it before the stack can serve chat"
  fi

  local json_path="${compose_dir}/secrets/${FIREBASE_JSON_NAME}"
  if [[ ! -f "${json_path}" ]]; then
    warn "missing ${json_path}"
    warn "copy the Firebase Admin SDK JSON there, then re-run this script"
    return 1
  fi
  chmod 600 "${json_path}" "${compose_dir}/.env" || true

  if grep -qE '^GEMINI_API_KEY=(your_gemini_api_key_here)?$' "${compose_dir}/.env"; then
    warn "GEMINI_API_KEY is still the placeholder in ${compose_dir}/.env"
    return 1
  fi
  return 0
}

start_stack() {
  local compose_dir="${APP_DIR}/${COMPOSE_DIR_REL}"
  log "Building and starting rag_backend + Caddy"
  (
    cd "${compose_dir}"
    docker compose up -d --build
  )
  log "Waiting for /health"
  local i
  for i in $(seq 1 40); do
    if curl -fsS --max-time 5 http://127.0.0.1/health >/dev/null 2>&1 \
      || curl -fsSk --max-time 5 https://127.0.0.1/health >/dev/null 2>&1; then
      log "health check passed"
      curl -fsS --max-time 5 http://127.0.0.1/health 2>/dev/null \
        || curl -fsSk --max-time 5 https://127.0.0.1/health
      printf '\n'
      return 0
    fi
    sleep 3
  done
  docker compose -f "${compose_dir}/docker-compose.yml" --project-directory "${compose_dir}" ps || true
  die "stack started but /health did not become ready"
}

main() {
  need_root
  detect_ubuntu
  install_docker
  open_firewall
  sync_repo

  if prepare_env; then
    start_stack
    log "Done. Point the Flutter app at this VM (see deploy/oracle-free/README.md)."
  else
    cat <<EOF

Bootstrap installed Docker, opened ports 80/443, and prepared ${APP_DIR}.
Finish configuration, then start the stack:

  sudo nano ${APP_DIR}/${COMPOSE_DIR_REL}/.env
  sudo cp /path/to/firebase-adminsdk.json \\
    ${APP_DIR}/${COMPOSE_DIR_REL}/secrets/${FIREBASE_JSON_NAME}
  sudo bash ${APP_DIR}/${COMPOSE_DIR_REL}/bootstrap-vm.sh

EOF
  fi
}

main "$@"
