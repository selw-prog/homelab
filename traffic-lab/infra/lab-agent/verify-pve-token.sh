#!/usr/bin/env bash
# Verify lab-agent@pve!mcp scoping. Reads the secret from /etc/claude-agent/pve.env
# (root:claude-agents 0640) — the secret is never printed.
#   PVE_TOKEN_ID=lab-agent@pve!mcp
#   PVE_TOKEN_SECRET=<uuid>
set -euo pipefail
# shellcheck disable=SC1091
set -a; . /etc/claude-agent/pve.env; set +a
API="https://10.10.200.4:8006/api2/json"
H="Authorization: PVEAPIToken=${PVE_TOKEN_ID}=${PVE_TOKEN_SECRET}"
check() { # expect path label
  local code; code=$(curl -sk -o /dev/null -w '%{http_code}' -H "$H" "$API$2")
  local verdict=FAIL; [[ "$code" == "$1" ]] && verdict=ok
  printf '%-4s %-46s expect %s got %s\n' "$verdict" "$3" "$1" "$code"
}
check 200 /nodes/pve/lxc/101/status/current "lab-target (pool) status"
check 200 /nodes/pve/lxc/102/config         "lab-generator (pool) config"
check 200 /pools/traffic-lab                "traffic-lab pool"
check 403 /nodes/pve/qemu/100/status/current "k3s (100) — must be denied"
check 403 /nodes/pve/qemu/110/status/current "mgmt (110) — must be denied"
check 403 /nodes/pve/qemu/103/status/current "lab-agent itself (103) — must be denied"
# /access/acl returns 200 for everyone but filters to entries the caller may see:
n=$(curl -sk -H "$H" "$API/access/acl" | jq '.data | length')
verdict=FAIL; [[ "$n" == "0" ]] && verdict=ok
printf '%-4s %-46s expect %s got %s\n' "$verdict" "ACL entries visible — must be none" 0 "$n"
