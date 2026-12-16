#!/usr/bin/env bash
# lab-agent bootstrap — shared Claude Code agent host (traffic lab, VLAN 30)
# Idempotent. Run as root on Debian 13: sudo bash bootstrap.sh
set -euo pipefail

AGENT_GROUP="claude-agents"
ENV_FILE="/etc/claude-agent/anthropic.env"
NODE_MAJOR="22"

log() { printf '[bootstrap] %s\n' "$*"; }

# --- Base packages ---------------------------------------------------------
log "Installing base packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq \
  qemu-guest-agent tmux git curl ca-certificates gnupg jq python3 python3-venv \
  unattended-upgrades fail2ban nftables
systemctl enable --now qemu-guest-agent

# --- Node.js (NodeSource) for Claude Code ----------------------------------
if ! command -v node >/dev/null || [[ "$(node -v)" != v${NODE_MAJOR}.* ]]; then
  log "Installing Node.js ${NODE_MAJOR}.x"
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key \
    | gpg --dearmor --yes -o /etc/apt/keyrings/nodesource.gpg
  echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" \
    > /etc/apt/sources.list.d/nodesource.list
  apt-get update -qq && apt-get install -y -qq nodejs
fi

# --- Claude Code (system-wide) ---------------------------------------------
log "Installing Claude Code"
npm install -g --no-fund --no-audit @anthropic-ai/claude-code

# --- Shared API key plumbing ----------------------------------------------
# Key lives in a root:claude-agents 0640 env file. Only members of the group
# can read it; the key is NEVER placed in cloud-init, the PVE config, or git.
getent group "$AGENT_GROUP" >/dev/null || groupadd --system "$AGENT_GROUP"
install -d -m 0750 -o root -g "$AGENT_GROUP" /etc/claude-agent
if [[ ! -f "$ENV_FILE" ]]; then
  echo "# ANTHROPIC_API_KEY=sk-ant-..." > "$ENV_FILE"
  log "Created empty $ENV_FILE — populate it with: sudoedit $ENV_FILE"
fi
# Enforce ownership/mode on every run (also repairs drift).
chown root:"$AGENT_GROUP" "$ENV_FILE"
chmod 0640 "$ENV_FILE"

# Login shells of group members export the key automatically.
cat > /etc/profile.d/claude-agent.sh <<'EOF'
if id -nG "$USER" 2>/dev/null | grep -qw claude-agents && [ -r /etc/claude-agent/anthropic.env ]; then
  set -a; . /etc/claude-agent/anthropic.env; set +a
fi
EOF
chmod 0644 /etc/profile.d/claude-agent.sh

# --- Shared tmux defaults ---------------------------------------------------
cat > /etc/tmux.conf <<'EOF'
set -g history-limit 100000
set -g mouse on
set -g default-terminal "tmux-256color"
set -g status-right "#H | #(whoami) | %H:%M"
EOF

# `agent` helper: attach-or-create a named tmux session running claude.
cat > /usr/local/bin/agent <<'EOF'
#!/usr/bin/env bash
# usage: agent [session-name]   (default: <user>-main)
set -euo pipefail
name="${1:-${USER}-main}"
if tmux has-session -t "$name" 2>/dev/null; then
  exec tmux attach -t "$name"
fi
exec tmux new-session -s "$name" -c "$HOME" claude
EOF
chmod 0755 /usr/local/bin/agent

# --- SSH hardening ---------------------------------------------------------
# Add the invoking admin to the group BEFORE AllowGroups takes effect (lockout guard).
if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != root ]]; then
  usermod -aG "$AGENT_GROUP" "$SUDO_USER"
else
  echo "Run via sudo from the admin account so it is added to $AGENT_GROUP" >&2; exit 1
fi
log "Hardening sshd"
cat > /etc/ssh/sshd_config.d/10-lab-agent.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
AllowGroups claude-agents
ClientAliveInterval 60
ClientAliveCountMax 10
LogLevel VERBOSE
EOF
sshd -t && systemctl reload ssh

# --- Host firewall (defence in depth behind MikroTik) -----------------------
log "Configuring nftables"
cat > /etc/nftables.conf <<'EOF'
#!/usr/sbin/nft -f
flush ruleset
table inet filter {
  set ssh_clients {
    type ipv4_addr; flags interval
    elements = { 192.168.100.0/24, 192.168.30.0/24, 10.89.0.0/24 }
    # 10.89.0.0/24 = WireGuard (wg0 on hEX)
  }
  chain input {
    type filter hook input priority 0; policy drop;
    ct state established,related accept
    ct state invalid drop
    iif lo accept
    icmp type echo-request limit rate 5/second accept
    tcp dport 22 ip saddr @ssh_clients accept
    # Vector metrics exporter, scraped from mgmt/monitoring only
    tcp dport 9598 ip saddr 192.168.30.0/24 accept
  }
  chain forward { type filter hook forward priority 0; policy drop; }
  chain output  { type filter hook output priority 0; policy accept; }
}
EOF
systemctl enable --now nftables
nft -f /etc/nftables.conf

# --- Vector (host + sshd journal telemetry) ---------------------------------
if ! command -v vector >/dev/null; then
  log "Installing Vector"
  curl -1sLf https://setup.vector.dev | bash
  apt-get install -y -qq vector
fi
cat > /etc/vector/vector.yaml <<'EOF'
sources:
  host:
    type: host_metrics
    collectors: [cpu, memory, disk, filesystem, load, network]
    scrape_interval_secs: 15
  sshd_journal:
    type: journald
    include_units: [ssh.service]
transforms:
  tag_host:
    type: remap
    inputs: [host]
    source: |
      .tags.role = "lab-agent"
      .tags.lab = "traffic-lab"
sinks:
  prom:
    type: prometheus_exporter
    inputs: [tag_host]
    address: 0.0.0.0:9598
EOF
systemctl enable --now vector
systemctl restart vector

log "Done. Next: sudoedit ${ENV_FILE}; then add users with add-agent-user."
