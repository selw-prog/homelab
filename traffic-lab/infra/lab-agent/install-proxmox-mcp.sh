#!/usr/bin/env bash
# Install proxmox-mcp-server (same version as mgmt) on lab-agent, scoped to lab-agent@pve!mcp.
# Run as root. Token lives only in /etc/claude-agent/pve.env (root:claude-agents 0640).
set -euo pipefail
VER="1.4.2"
PREFIX="/opt/mcp/proxmox-mcp-server"

python3 -m venv "$PREFIX"
"$PREFIX/bin/pip" install -q --disable-pip-version-check "proxmox-mcp-server==${VER}"
chown -R root:root "$PREFIX"; chmod -R go-w "$PREFIX"

# Wrapper: map pve.env -> the PROXMOX_* names the server expects, then exec (stdio).
cat > /usr/local/bin/proxmox-mcp-lab <<'WRAP'
#!/usr/bin/env bash
set -euo pipefail
set -a; . /etc/claude-agent/pve.env; set +a
export PROXMOX_HOST=10.10.200.4 PROXMOX_PORT=8006
export PROXMOX_USER="${PVE_TOKEN_ID%%!*}"        # lab-agent@pve
export PROXMOX_TOKEN_NAME="${PVE_TOKEN_ID##*!}"   # mcp
export PROXMOX_TOKEN_VALUE="$PVE_TOKEN_SECRET"
export PROXMOX_VERIFY_SSL=false PROXMOX_TIMEOUT=30 PROXMOX_READ_ONLY=false
# Raw API stays enabled: the token's ACLs are the boundary, and raw calls are
# needed for e.g. adding net1 to LXCs.
export PROXMOX_DISABLE_RAW_API=false
unset PVE_TOKEN_SECRET ANTHROPIC_API_KEY
exec /opt/mcp/proxmox-mcp-server/bin/proxmox-mcp-server
WRAP
chmod 0755 /usr/local/bin/proxmox-mcp-lab

# Register for every user on the host (admin-managed config).
install -d -m 0755 /etc/claude-code
cat > /etc/claude-code/managed-mcp.json <<'JSON'
{
  "mcpServers": {
    "proxmox-lab": {
      "type": "stdio",
      "command": "/usr/local/bin/proxmox-mcp-lab",
      "args": []
    }
  }
}
JSON
chmod 0644 /etc/claude-code/managed-mcp.json
echo "installed proxmox-mcp-server ${VER}"
