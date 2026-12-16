# traffic-lab — Status

**Last updated:** 2026-12-16 · Phase 1 of 6 complete (see [PLAN.md](PLAN.md) §10)

## Done

### lab-agent (VM 103) — shared Claude Code host
- Debian 13 cloud image (pinned dated build, checksum verified). 2 vCPU, 4 GB fixed, 32 GB on `data-vms`.
- `labvnet` / VLAN 30 only, at `192.168.30.20`. Deliberately **not** on `vmbrlab`, so its own traffic stays out of the mirror.
- Bootstrapped: Node 22, Claude Code, tmux (`agent` helper), Vector (local exporter on `:9598`), fail2ban.
- sshd accepts keys only, for the `claude-agents` group only. nftables allows SSH only from WiFi, WireGuard and VLAN 30.
- Anthropic API key in `/etc/claude-agent/anthropic.env`, readable only by the `claude-agents` group. Verified end to end with `claude -p` and a tool call.
- Kept as a VM rather than an LXC: better isolation for model-run commands, and the guest agent gives a way in that doesn't depend on SSH.

### Router (MikroTik)
- Internet access for `.20` only: 443, 80 and NTP, plus DNS to the router. All other outbound traffic is logged and dropped.
- Fixed the egress drop rule (`connection-state=new`), which had been dropping mid-connection packets.
- SSH to `.20` allowed from the `agent-clients` list (WiFi plus WireGuard).
- `.20` may reach the Proxmox API (`8006`) and nothing else on the management VLAN.
- Reviewed the router's own services. Winbox access was left as it is, by choice.

### Proxmox scoping
- Pool `traffic-lab` contains 101 and 102. lab-agent (103) is deliberately excluded.
- User `lab-agent@pve` has role `TrafficLabAgent` on the pool, plus datastore use on lab storage and SDN use on `labvnet` and `vmbrlab` only.
- Token `lab-agent@pve!mcp`. `verify-pve-token.sh` passes 7 of 7: pool guests are visible; k3s, mgmt, lab-agent itself and the ACLs are not.
- `proxmox-mcp-server` 1.4.2 (same version as mgmt) installed on lab-agent as the `proxmox-lab` server for all users. Tested end to end: k3s and mgmt are invisible to it.

### Lab guests
- `lab-target` (101): `.10` / `10.99.99.10`, tagged `traffic-lab;target`.
- `lab-generator` (102): **moved to `.21` / `10.99.99.21`**, tagged `traffic-lab;generator`.
- lab-agent can SSH as root to both, using the `agents@lab-agent` key.

### Agent project (Phase 1)
- `agent-project/` holds `CLAUDE.md` (lab rules: VMID range, never 103, the two networks, address plan, guest creation conventions, standard-protocol scope) and the `state/inventory.yaml` baseline.
- `deploy.sh` copies it to `/srv/traffic-lab` on lab-agent. Verified: Claude there loads the rules and the `proxmox-lab` tools.
- A repo-wide pre-commit secret scan (`tools/secret-scan.py`) is installed. The repo is public.

### Decisions
D1 all four agents (assumed) · D2 autonomous within the pool, no approval prompts · D3 keep the agents' key in `sean`'s account (single user, several PCs) · D4 apt-cacher-ng + devpi on lab-agent · D6 Opus for orchestrator and provisioner, Sonnet for the rest · D7 done.

## Next

1. **Phase 2: guardrails** (no agents yet)
   - `.claude/settings.json` deny rules: SSH outside `192.168.30.0/24` or to `.20`, and MCP tools outside each role.
   - `PreToolUse` hook (Python): refuse any VMID outside 101–199, VMID 103, and non-lab SSH targets.
   - `PostToolUse` hook: write JSON audit lines to `/var/log/traffic-lab/audit.jsonl`, with secrets redacted.
   - Tests proving that out-of-scope calls are refused.
2. **Phase 3: `lab-auditor`.** Read-only. Compares Proxmox with the inventory, checks drift and isolation.
3. **Phase 4: `lab-provisioner`.** Tested by creating and destroying a throwaway CT 150.
4. **Phase 5: `lab-configurator`.** apt-cacher-ng and devpi on lab-agent, then the target role (nginx with self-signed TLS, snmpd v2c and v3).
5. **Phase 6: `traffic-operator`.** `labtraffic` CLI and the profile catalog. First runs: SNMP v2c and v3, HTTP, TLS.

## Parked
- RevealX sensor VM (three NICs) and the OVS mirror on `vmbrlab`, which needs a shell on the Proxmox host.
- Physical SPAN path through the new NIC (the NIC isn't detected yet, and the port negotiates at 10 Mbps).
- Optional router service hardening (bandwidth-test server, unused HTTPS services).
- Optional cleanup of duplicate `PVEAdmin` ACL entries on `/nodes/pve`.
