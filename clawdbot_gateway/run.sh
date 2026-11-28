#!/usr/bin/env bash
set -euo pipefail

log() {
  printf "[addon] %s\n" "$*"
}

log "run.sh version=2026-03-03-package-default"

BASE_DIR=/config/openclaw
STATE_DIR="${BASE_DIR}/.openclaw"
CONFIG_PATH="${STATE_DIR}/openclaw.json"
REPO_DIR="${BASE_DIR}/openclaw-src"
WORKSPACE_DIR="${BASE_DIR}/workspace"
SSH_AUTH_DIR="${BASE_DIR}/.ssh"
PNPM_HOME="${BASE_DIR}/.local/share/pnpm"

if [ -x /migrate.sh ]; then
  /migrate.sh
fi

mkdir -p "${BASE_DIR}"
if [ -d /root/workspace ] && [ ! -d "${WORKSPACE_DIR}" ]; then
  mv /root/workspace "${WORKSPACE_DIR}"
fi
mkdir -p "${STATE_DIR}" "${WORKSPACE_DIR}" "${SSH_AUTH_DIR}" "${PNPM_HOME}"

# Create persistent directories
mkdir -p "${BASE_DIR}/.config/gh" "${BASE_DIR}/.local" "${BASE_DIR}/.cache" "${BASE_DIR}/.npm" "${BASE_DIR}/bin"

# Symlink /root dirs to persistent storage (needed because some tools ignore $HOME for root)
for dir in .ssh .config .local .cache .npm; do
  target="${BASE_DIR}/${dir}"
  link="/root/${dir}"
  if [ -L "${link}" ]; then
    :
  elif [ -d "${link}" ]; then
    cp -rn "${link}/." "${target}/" 2>/dev/null || true
    rm -rf "${link}"
    ln -s "${target}" "${link}"
  else
    rm -f "${link}" 2>/dev/null || true
    ln -s "${target}" "${link}"
  fi
done
log "persistent home symlinks configured"

export HOME="${BASE_DIR}"
export PNPM_HOME="${PNPM_HOME}"
export PATH="${BASE_DIR}/bin:${PNPM_HOME}:${PATH}"
export CI=true
export OPENCLAW_STATE_DIR="${STATE_DIR}"
export OPENCLAW_CONFIG_PATH="${CONFIG_PATH}"

log "config path=${CONFIG_PATH}"

cat > /etc/profile.d/openclaw.sh <<EOF
export HOME="${BASE_DIR}"
export GH_CONFIG_DIR="${BASE_DIR}/.config/gh"
export PNPM_HOME="${PNPM_HOME}"
export PATH="${BASE_DIR}/bin:${PNPM_HOME}:\${PATH}"
if [ -n "\${SSH_CONNECTION:-}" ]; then
  export OPENCLAW_STATE_DIR="${STATE_DIR}"
  export OPENCLAW_CONFIG_PATH="${CONFIG_PATH}"
  cd "${REPO_DIR}" 2>/dev/null || true
fi
EOF

auth_from_opts() {
  local val
  val="$(jq -r .ssh_authorized_keys /data/options.json 2>/dev/null || true)"
  if [ -n "${val}" ] && [ "${val}" != "null" ]; then
    printf "%s" "${val}"
  fi
}

INSTALL_MODE="$(jq -r '.install_mode // "package"' /data/options.json 2>/dev/null || true)"
if [ -z "${INSTALL_MODE}" ] || [ "${INSTALL_MODE}" = "null" ]; then
  INSTALL_MODE="package"
fi
case "${INSTALL_MODE}" in
  package|source)
    ;;
  *)
    log "invalid install_mode=${INSTALL_MODE}; falling back to package"
    INSTALL_MODE="package"
    ;;
esac
log "install_mode=${INSTALL_MODE}"

REPO_URL="$(jq -r '.repo_url // empty' /data/options.json 2>/dev/null || true)"
BRANCH="$(jq -r '.branch // ""' /data/options.json 2>/dev/null || true)"
TOKEN_OPT="$(jq -r '.github_token // ""' /data/options.json 2>/dev/null || true)"

SSH_PORT="$(jq -r .ssh_port /data/options.json 2>/dev/null || true)"
SSH_KEYS="$(auth_from_opts || true)"
SSH_PORT_FILE="${STATE_DIR}/ssh_port"
SSH_KEYS_FILE="${STATE_DIR}/ssh_authorized_keys"

if [ -z "${SSH_PORT}" ] || [ "${SSH_PORT}" = "null" ]; then
  if [ -f "${SSH_PORT_FILE}" ]; then
    SSH_PORT="$(cat "${SSH_PORT_FILE}")"
  else
    SSH_PORT="2222"
  fi
fi

if [ -z "${SSH_KEYS}" ] || [ "${SSH_KEYS}" = "null" ]; then
  if [ -f "${SSH_KEYS_FILE}" ]; then
    SSH_KEYS="$(cat "${SSH_KEYS_FILE}")"
  fi
fi

if [ -n "${SSH_KEYS}" ] && [ "${SSH_KEYS}" != "null" ]; then
  printf "%s\n" "${SSH_PORT}" > "${SSH_PORT_FILE}"
  printf "%s\n" "${SSH_KEYS}" > "${SSH_KEYS_FILE}"
  chmod 700 "${SSH_AUTH_DIR}"
  printf "%s\n" "${SSH_KEYS}" > "${SSH_AUTH_DIR}/authorized_keys"
  chmod 600 "${SSH_AUTH_DIR}/authorized_keys"

  SSH_HOST_KEYS_DIR="${STATE_DIR}/ssh_host_keys"
  mkdir -p "${SSH_HOST_KEYS_DIR}" /var/run/sshd
  chmod 700 "${SSH_HOST_KEYS_DIR}"
  for key_type in rsa ecdsa ed25519; do
    key_file="${SSH_HOST_KEYS_DIR}/ssh_host_${key_type}_key"
    if [ ! -f "${key_file}" ]; then
      ssh-keygen -q -t "${key_type}" -N "" -f "${key_file}"
    fi
  done

  cat > /etc/ssh/sshd_config <<EOF_SSH
Port ${SSH_PORT}
Protocol 2
HostKey ${SSH_HOST_KEYS_DIR}/ssh_host_rsa_key
HostKey ${SSH_HOST_KEYS_DIR}/ssh_host_ecdsa_key
HostKey ${SSH_HOST_KEYS_DIR}/ssh_host_ed25519_key
PermitRootLogin prohibit-password
PasswordAuthentication no
PubkeyAuthentication yes
AuthorizedKeysFile ${SSH_AUTH_DIR}/authorized_keys
KbdInteractiveAuthentication no
ClientAliveInterval 30
ClientAliveCountMax 3
EOF_SSH

  /usr/sbin/sshd -e -f /etc/ssh/sshd_config
  log "sshd listening on ${SSH_PORT}"
else
  log "sshd disabled (no authorized keys)"
fi

require_openclaw_repo() {
  local name
  if [ ! -f "${REPO_DIR}/package.json" ]; then
    log "missing package.json in repo; update repo_url/branch to OpenClaw"
    exit 1
  fi
  name="$(node -e "const fs=require('fs');const p='${REPO_DIR}/package.json';const data=JSON.parse(fs.readFileSync(p,'utf8'));process.stdout.write(data.name||'');")"
  if [ "${name}" != "openclaw" ]; then
    log "unsupported repo (${name}); only OpenClaw is supported"
    log "update repo_url/branch to https://github.com/openclaw/openclaw.git and restart the add-on"
    exit 1
  fi
  if [ ! -f "${REPO_DIR}/openclaw.mjs" ]; then
    log "openclaw.mjs missing; update repo_url/branch to a recent OpenClaw revision"
    exit 1
  fi
}

ensure_openclaw_wrapper() {
  cat > "${BASE_DIR}/bin/openclaw" <<'EOF_WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
REPO_DIR="/config/openclaw/openclaw-src"
exec node "${REPO_DIR}/openclaw.mjs" "$@"
EOF_WRAPPER
  chmod +x "${BASE_DIR}/bin/openclaw"
}

remove_openclaw_wrapper() {
  rm -f "${BASE_DIR}/bin/openclaw"
}

ensure_gateway_auth_token() {
  local token
  local tmp_file

  if [ ! -f "${OPENCLAW_CONFIG_PATH}" ]; then
    echo "missing"
    return 0
  fi

  if jq -e '(.gateway.auth.token // "") | tostring | gsub("^\\s+|\\s+$"; "") | length > 0' "${OPENCLAW_CONFIG_PATH}" >/dev/null 2>&1; then
    echo "unchanged"
    return 0
  fi

  token="$(node -e "const crypto=require('crypto');process.stdout.write(crypto.randomBytes(24).toString('hex'));")"
  tmp_file="$(mktemp)"
  if jq --arg token "${token}" '.gateway = (.gateway // {}) | .gateway.auth = (.gateway.auth // {}) | .gateway.auth.token = $token | .gateway.auth.mode = (.gateway.auth.mode // "token")' "${OPENCLAW_CONFIG_PATH}" > "${tmp_file}" 2>/dev/null; then
    mv "${tmp_file}" "${OPENCLAW_CONFIG_PATH}"
    echo "updated"
  else
    rm -f "${tmp_file}"
    echo "invalid"
  fi
}

strip_url_credentials() {
  printf '%s' "$1" | sed -E 's#^(https?://)[^/@]+@#\1#'
}

run_git_with_token() {
  local token="$1"
  shift
  if [ -n "${token}" ] && [ "${token}" != "null" ]; then
    local askpass_dir askpass_script status
    askpass_dir="$(mktemp -d)"
    chmod 700 "${askpass_dir}"
    askpass_script="${askpass_dir}/askpass.sh"
    cat > "${askpass_script}" <<'EOF_ASKPASS'
#!/usr/bin/env bash
case "${1:-}" in
  *Username*|*username*) printf '%s\n' "x-access-token" ;;
  *) printf '%s\n' "${OPENCLAW_GIT_TOKEN:-}" ;;
esac
EOF_ASKPASS
    chmod 700 "${askpass_script}"
    status=0
    OPENCLAW_GIT_TOKEN="${token}" GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="${askpass_script}" \
      git -c credential.helper= "$@" || status=$?
    rm -rf "${askpass_dir}"
    return "${status}"
  else
    GIT_TERMINAL_PROMPT=0 git "$@"
  fi
}

if [ "${INSTALL_MODE}" = "source" ]; then
  needs_build="true"

  if [ -z "${REPO_URL}" ] || [ "${REPO_URL}" = "null" ]; then
    log "repo_url is empty; set it in add-on options"
    exit 1
  fi

  LOG_REPO_URL="$(strip_url_credentials "${REPO_URL}")"
  if [ -n "${TOKEN_OPT}" ] && [ "${TOKEN_OPT}" != "null" ]; then
    GIT_REPO_URL="${LOG_REPO_URL}"
  else
    GIT_REPO_URL="${REPO_URL}"
  fi

  if [ -n "${BRANCH}" ]; then
    log "branch=${BRANCH}"
  fi

  if [ ! -d "${REPO_DIR}/.git" ]; then
    log "cloning repo ${LOG_REPO_URL} -> ${REPO_DIR}"
    rm -rf "${REPO_DIR}"
    if [ -n "${BRANCH}" ]; then
      run_git_with_token "${TOKEN_OPT}" clone --branch "${BRANCH}" "${GIT_REPO_URL}" "${REPO_DIR}"
    else
      run_git_with_token "${TOKEN_OPT}" clone "${GIT_REPO_URL}" "${REPO_DIR}"
    fi
  else
    log "updating repo in ${REPO_DIR}"
    git -C "${REPO_DIR}" remote set-url origin "${GIT_REPO_URL}"
    run_git_with_token "${TOKEN_OPT}" -C "${REPO_DIR}" fetch --prune
    current_head="$(git -C "${REPO_DIR}" rev-parse HEAD)"
    if [ -n "${BRANCH}" ]; then
      target_branch="${BRANCH}"
    else
      target_branch="$(git -C "${REPO_DIR}" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##' || true)"
      if [ -z "${target_branch}" ]; then
        target_branch="$(run_git_with_token "${TOKEN_OPT}" -C "${REPO_DIR}" remote show origin | sed -n '/HEAD branch/s/.*: //p')"
      fi
    fi
    if [ -z "${target_branch}" ]; then
      log "failed to determine default branch"
      exit 1
    fi
    target_ref="origin/${target_branch}"
    target_head="$(git -C "${REPO_DIR}" rev-parse "${target_ref}")"
    if [ "${current_head}" = "${target_head}" ]; then
      needs_build="false"
    fi
    git -C "${REPO_DIR}" checkout -B "${target_branch}" "${target_ref}"
    git -C "${REPO_DIR}" reset --hard "${target_ref}"
    git -C "${REPO_DIR}" clean -fd
  fi

  cd "${REPO_DIR}"

  require_openclaw_repo
  ensure_openclaw_wrapper

  if [ ! -d "${REPO_DIR}/node_modules" ]; then
    needs_build="true"
  fi

  needs_ui_build="${needs_build}"
  if [ ! -d "${REPO_DIR}/ui/node_modules" ]; then
    needs_ui_build="true"
  fi

  if [ "${needs_build}" = "true" ] || [ "${needs_ui_build}" = "true" ]; then
    pnpm config set confirmModulesPurge false >/dev/null 2>&1 || true
    pnpm config set global-bin-dir "${PNPM_HOME}" >/dev/null 2>&1 || true
    pnpm config set global-dir "${BASE_DIR}/.local/share/pnpm/global" >/dev/null 2>&1 || true
  fi

  if [ "${needs_build}" = "true" ]; then
    log "installing dependencies"
    pnpm install --no-frozen-lockfile --prefer-frozen-lockfile --prod=false
    log "building gateway"
    pnpm build
  else
    log "repo unchanged; skipping dependency install/build"
  fi

  if [ "${needs_ui_build}" = "true" ]; then
    if [ ! -d "${REPO_DIR}/ui/node_modules" ]; then
      log "installing UI dependencies"
      pnpm ui:install
    fi
    log "building control UI"
    pnpm ui:build
  else
    log "repo unchanged; skipping UI build"
  fi
else
  remove_openclaw_wrapper
  if ! command -v openclaw >/dev/null 2>&1; then
    log "openclaw CLI not found in image; cannot continue"
    exit 1
  fi
  log "using preinstalled OpenClaw package from image"
fi

if [ ! -f "${OPENCLAW_CONFIG_PATH}" ]; then
  setup_help="$(openclaw setup --help 2>&1 || true)"
  case "${setup_help}" in
    *--baseline*)
      openclaw setup --baseline --workspace "${WORKSPACE_DIR}"
      ;;
    *)
      openclaw setup --workspace "${WORKSPACE_DIR}"
      ;;
  esac
else
  log "config exists; skipping openclaw setup"
fi

if [ -f "${OPENCLAW_CONFIG_PATH}" ]; then
  auth_status="$(ensure_gateway_auth_token || true)"
  if [ "${auth_status}" = "updated" ]; then
    log "gateway.auth.token set (missing)"
  elif [ "${auth_status}" = "unchanged" ]; then
    log "gateway.auth.token already set"
  elif [ "${auth_status}" = "missing" ]; then
    log "config missing; token bootstrap skipped"
  else
    log "failed to normalize gateway.auth.token (invalid config?)"
  fi
fi

PORT="$(jq -r .port /data/options.json)"
VERBOSE="$(jq -r .verbose /data/options.json)"
if [ -z "${PORT}" ] || [ "${PORT}" = "null" ]; then
  PORT="18789"
fi

ALLOW_UNCONFIGURED=()
if [ ! -f "${OPENCLAW_CONFIG_PATH}" ]; then
  log "config missing; allowing unconfigured gateway start"
  ALLOW_UNCONFIGURED=(--allow-unconfigured)
elif ! jq -e '(.gateway.mode // "") | tostring | gsub("^\\s+|\\s+$"; "") | length > 0' "${OPENCLAW_CONFIG_PATH}" >/dev/null 2>&1; then
  log "gateway.mode missing; allowing unconfigured gateway start"
  ALLOW_UNCONFIGURED=(--allow-unconfigured)
fi

ARGS=(gateway "${ALLOW_UNCONFIGURED[@]}" --port "${PORT}")
if [ "${VERBOSE}" = "true" ]; then
  ARGS+=(--verbose)
fi

# Disable respawn: container binary cannot self-update, respawn just kills PID 1
export OPENCLAW_NO_RESPAWN=1

exec openclaw "${ARGS[@]}"
