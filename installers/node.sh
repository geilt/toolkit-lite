#!/usr/bin/env bash
# node — install nvm (if missing) + Node.js LTS, set as default.
# The agentic CLIs that install via npm (codex, opencode) need this first.
# Re-running upgrades npm itself and ensures the LTS is current.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

export NVM_DIR="$HOME/.nvm"

# 1. nvm
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
  log "node: installing nvm"
  NVM_TAG="$(curl -fsSL https://api.github.com/repos/nvm-sh/nvm/releases/latest 2>/dev/null \
    | grep -m1 '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/')"
  [ -n "$NVM_TAG" ] || NVM_TAG="v0.40.1"
  curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_TAG}/install.sh" | bash \
    || die "node: nvm install failed"
else
  log "node: nvm present"
fi

# shellcheck disable=SC1091
. "$NVM_DIR/nvm.sh"

# Determine current default node version (if any)
current_default=""
ver="$(nvm version default 2>/dev/null || true)"
if [ -n "$ver" ] && [ "$ver" != "N/A" ]; then
  current_default="$(echo "$ver" | tr -d 'v' | cut -d. -f1)"
fi

# Determine default node version to offer (Node 26 Active LTS; never default to EOL 25)
NODE_DEFAULT="26"
if [ -n "${current_default:-}" ] && [ "$current_default" != "25" ]; then
  NODE_DEFAULT="$current_default"
fi

CHOSEN_VERSION=""
if [ -t 0 ]; then
  while :; do
    printf '\n'
    log "Node.js Version Selection"
    echo "Please choose the default Node.js major version to install/update:"
    echo "  - 26 (Recommended Active LTS, >= 26.15.1)"
    echo "  - 24 (Maintenance LTS)"
    echo "  (or enter any other valid major version number)"
    printf 'Enter version [default %s]: ' "$NODE_DEFAULT"
    read -r ans
    ans="${ans:-$NODE_DEFAULT}"

    case "$ans" in
      *[!0-9]*)
        warn "Invalid version number: '$ans'. Please enter a valid positive integer."
        ;;
      "")
        warn "Version cannot be empty."
        ;;
      *)
        if [ "$ans" -gt 0 ] 2>/dev/null; then
          CHOSEN_VERSION="$ans"
          break
        else
          warn "Invalid version number: '$ans'. Please enter a valid positive integer."
        fi
        ;;
    esac
  done
else
  # Non-interactive fallback
  CHOSEN_VERSION="$NODE_DEFAULT"
fi

# 2. Node install/update (resolve concrete patch version, e.g. 26 -> 26.15.1)
log "node: installing/updating Node.js version $CHOSEN_VERSION"
nvm install "$CHOSEN_VERSION"
RESOLVED_VERSION="$(nvm version "$CHOSEN_VERSION" | tr -d 'v')"
nvm alias default "${RESOLVED_VERSION:-$CHOSEN_VERSION}" >/dev/null
nvm use "${RESOLVED_VERSION:-$CHOSEN_VERSION}" >/dev/null

# 3. Optimize NVM shell startup if present in shell profiles
optimize_nvm_in_file() {
  local file="$1"
  [ -f "$file" ] || return 0

  if grep -q "nvm.sh" "$file"; then
    if grep -q "toolkit-lite: nvm" "$file" || grep -q "triur: nvm" "$file"; then
      return 0
    fi

    log "node: optimizing NVM startup in $(basename "$file") for faster shell loading"
    local temp; temp="$(mktemp)"
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in
        *NVM_DIR=*|*nvm.sh*|*bash_completion*)
          # Skip standard slow loading lines
          ;;
        *)
          printf '%s\n' "$line" >> "$temp"
          ;;
      esac
    done < "$file"
    cat "$temp" > "$file"
    rm -f "$temp"

    cat <<'EOF' >> "$file"

# >>> toolkit-lite: nvm >>>
export NVM_DIR="$HOME/.nvm"
if [ -z "${NVM_BIN:-}" ] && [ -f "$NVM_DIR/alias/default" ]; then
  DEFAULT_NODE_VER=$(cat "$NVM_DIR/alias/default" 2>/dev/null || true)
  if [ -n "$DEFAULT_NODE_VER" ]; then
    export PATH="$NVM_DIR/versions/node/v$DEFAULT_NODE_VER/bin:$PATH"
    export NVM_BIN="$NVM_DIR/versions/node/v$DEFAULT_NODE_VER/bin"
  fi
fi

if ! type nvm >/dev/null 2>&1; then
  nvm() {
    unset -f nvm node npm npx
    [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
    nvm "$@"
  }
fi
# <<< toolkit-lite: nvm <<<
EOF
  fi
}

for f in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
  optimize_nvm_in_file "$f"
done

# 4. npm itself
npm install -g npm@latest >/dev/null 2>&1 || warn "node: npm self-update skipped"

ok "node ready: $(node -v) / npm $(npm -v)"
