# Traffic Lab Management Agents — Plan

**Status:** decisions settled 2026-12-16. Build not started.
**Host:** `lab-agent` (VM 103, `192.168.30.20`, VLAN 30), reached over SSH + tmux from Eero WiFi and WireGuard.

---

## 1. Goal

Run the traffic lab through a small set of Claude Code subagents on `lab-agent`. They provision guests, configure services, generate traffic and audit state. They must not be able to reach anything outside the lab, even if prompted to.

**Out of scope for this phase:** the RevealX sensor, the OVS mirror, and the physical SPAN. The agents are designed so these can be added later as new capabilities, without changing the design.

## 1a. How the lab is used (request model)

You describe an analysis need in plain language, and the agents produce the traffic end to end:

> "I need to analyze SNMPv2 and SNMPv3 traffic. Generate this traffic."

1. **Orchestrator** interprets the request and picks or composes a **traffic profile** (§7a). It states what it will generate: protocols, versions, security modes, rate, duration and endpoints.
2. **lab-auditor** checks that the required target services exist (for example `snmpd` with v2c and v3 users on `lab-target`).
3. **lab-configurator** fills any gaps: it installs or configures the services and creates the v3 users.
4. **traffic-operator** runs the profile from the generator over `vmbrlab` and records the run in `runs.jsonl`.
5. **Orchestrator** reports the run ID, time window, 5-tuples and expected packet and byte counts, so you can find the traffic in RevealX.

**Scope for this phase:** standard protocol traffic only, covering normal, edge-case and misconfiguration variants. No exploit traffic.

## 2. What already exists (foundation)

| Capability | Mechanism | Boundary |
|---|---|---|
| Model access | Shared Anthropic key, `/etc/claude-agent/anthropic.env` | Readable only by the `claude-agents` group |
| Proxmox control | `proxmox-mcp-server` 1.4.2 → server name `proxmox-lab` (`/etc/claude-code/managed-mcp.json`) | Token `lab-agent@pve!mcp` → pool `traffic-lab` plus lab storage and SDN only. Verified: k3s, mgmt and lab-agent itself are invisible to it. |
| Guest shell | SSH key `agents@lab-agent` in `sean`'s home → root on 101 and 102 (D3) | VLAN 30 only. The guests have no internet access. |
| Network egress | MikroTik: `.20` may use 443, 80 and 123 to the WAN, plus `10.10.200.4:8006`. Everything else is dropped and logged. | `LABAGENT-DROP` log entries |

## 3. Architecture

```
 user (tmux on lab-agent)
        │
        ▼
 main Claude session  ── project: /srv/traffic-lab  (CLAUDE.md + .claude/)
   (orchestrator: plans, delegates, reports)
        │
        ├── lab-provisioner   → proxmox-lab MCP only
        ├── lab-configurator  → SSH to lab guests only
        ├── traffic-operator  → SSH to generators only, runs profiles
        └── lab-auditor       → read-only MCP + read-only SSH
```

- **Format:** Claude Code subagents (`.claude/agents/*.md`, each with its own `tools:` allowlist), inside a shared project directory, `/srv/traffic-lab`. Group `claude-agents`, setgid. Everyone works from the same definitions.
- **Source of truth:** a git repo. It's authored here, in `~/Code/lab-agent/traffic-lab/`, and deployed to `/srv/traffic-lab` with one sync script. It isn't edited in place on the VM.
- **Lab conventions live in `CLAUDE.md`,** so every agent inherits them: the IP plan, naming, tags, and the "pool=traffic-lab on create" rule.

## 4. Agent roster

| Agent | Purpose | Tools allowed | Explicitly denied |
|---|---|---|---|
| **lab-provisioner** | Guest lifecycle: create, clone, start, snapshot and destroy guests in `traffic-lab`. Enforces the conventions in §5. | `mcp__proxmox-lab__*` (lifecycle subset), `Read` | `Bash`, SSH, file writes outside `state/` |
| **lab-configurator** | Installs and configures services inside guests (nginx with self-signed TLS, snmpd, Python dependencies). Must be idempotent. | `Bash(ssh root@192.168.30.*:*)`, `Bash(scp … 192.168.30.*:*)`, `Read`, `Write` (in `roles/` only) | All Proxmox MCP tools; SSH to anything outside `192.168.30.0/24` |
| **traffic-operator** | Starts and stops traffic profiles on generators (protocol mix, rate, duration). Records every run in `state/runs.jsonl`. | `Bash(ssh root@<generator>:*)` limited to the `labtraffic` CLI on the generator, `Read` | All Proxmox MCP tools; package installs |
| **lab-auditor** | Read-only health checks, drift checks and isolation checks. Produces a state summary. | `mcp__proxmox-lab__` get/list tools only; `Bash(ssh … <read-only commands>)` | Every mutating tool |

The **orchestrator** (the main session) never calls mutating tools directly. It delegates to the agent that owns the action.

## 5. Lab conventions (encoded in `CLAUDE.md`, checked by `lab-auditor`)

- **VMIDs:** 101–199 are reserved for the lab. `lab-agent` (103) is not in the pool and must never be targeted.
- **Every new guest gets:** `pool=traffic-lab`, tag `traffic-lab`, plus a role tag (`target`, `generator` or `sensor`).
- **NICs:** `eth0` = `labvnet` (`192.168.30.0/24`, control and SSH). `eth1` = `vmbrlab` (`10.99.99.0/24`, data plane, mirrored).
- **IP plan:**
  - `192.168.30.10–19`: targets
  - `.30.20`: lab-agent
  - `.30.21–29`: generators
  - `.30.30–39`: sensors
  - The last octet on `vmbrlab` matches the last octet on `labvnet`.
- **Traffic must use `vmbrlab` addresses only.** VLAN 30 never carries test traffic.
- **Templates:** `debian-13-standard` LXC. Containers are unprivileged. SSH key only.

## 6. Guardrails (enforced, not just prompted)

| Layer | Enforcement |
|---|---|
| Proxmox | The token's ACLs (already in place and verified). This is the hard boundary. |
| Claude Code permissions | `/srv/traffic-lab/.claude/settings.json`: `deny` for non-lab SSH targets and for MCP tools outside each agent's role. Destructive tools inside the pool are allowed without prompts (D2). |
| Hooks | `PreToolUse` hook (Python): refuses any MCP call whose `vmid` isn't 101–199 or is 103, and refuses any SSH target outside `192.168.30.0/24`. This is a second check that doesn't depend on the model following instructions. |
| Audit | `PostToolUse` hook appends JSON lines (who, agent, tool, args with secrets redacted, result) to `/var/log/traffic-lab/audit.jsonl`. Vector ships them as logs. |
| Network | The router keeps the lab guests off the internet. `lab-agent` can reach only what §2 lists. |

## 7. State and inventory

- `state/inventory.yaml` lists the expected guests and their roles, IPs and services. `lab-auditor` compares it with what actually exists.
- `state/runs.jsonl` records every traffic run: start, end, profile, rate, initiating user. Later this lets RevealX detections be matched to the runs that caused them.
- `roles/` holds idempotent configuration scripts per role (target, generator), which `lab-configurator` applies.

## 7a. Traffic profile catalog (initial)

Profiles are declarative YAML files in `profiles/`. Each one lists the target services it needs and the client actions to run. `traffic-operator` runs them with the `labtraffic` CLI on the generator.

| Profile | Variants | Target service needed |
|---|---|---|
| `snmp` | v1 and v2c GET, GETNEXT, GETBULK and walks; v3 noAuthNoPriv, authNoPriv (SHA-256) and authPriv (SHA-256/AES-128); traps and informs; wrong community; wrong v3 credentials | `snmpd` with a v2c community, v3 users for each security level, and a trap receiver on the generator |
| `http` | GET and POST, a range of User-Agent strings, status code mix (2xx, 3xx, 4xx, 5xx), chunked transfer, keep-alive or not, large bodies | nginx on port 80 with test paths |
| `tls` | TLS 1.2 and 1.3, several cipher suites, SNI on and off, self-signed and expired certificates, ALPN h2 and http/1.1 | nginx on port 443 with several certificates |
| `dns` | A, AAAA, TXT, MX and NXDOMAIN lookups; UDP and TCP; long labels | `unbound` or `dnsmasq` on the target with a lab zone |
| `ssh` | Successful and failed logins, banner grabs | `sshd` on the target (already present) |
| `mixed-baseline` | Weighted mix of the above over a longer duration | All of the above |

Common parameters: `rate`, `duration`, `concurrency`, `jitter`, `seed` (for repeatable runs).

## 8. Telemetry

- Vector on `lab-agent`:
  - `file` source on `audit.jsonl` and `runs.jsonl` → structured logs
  - host metrics (already running) → local Prometheus exporter on `:9598`
- Each traffic run emits counters (requests sent, errors, bytes) on the local exporter.

## 9. Open decisions

| # | Decision | Options | Recommendation |
|---|---|---|---|
| D1 | Which agents to build | **Assumed: all four** (no objection raised). |
| D2 | Autonomy for destroy, rollback and stop | **Decided: fully autonomous inside the `traffic-lab` pool.** No approval prompts. The token scope and the `PreToolUse` hook are the boundary. |
| D3 | SSH identity | **Decided: keep the `agents@lab-agent` key in `sean`'s account.** Single user, several PCs: each PC connects to lab-agent as `sean`, so no shared-key wrapper is needed. |
| D4 | Getting packages onto the air-gapped guests | **Decided: apt-cacher-ng on lab-agent**, plus a small PyPI mirror (devpi) for Python packages. The guests stay off the internet permanently. |
| D6 | Model per agent | **Decided:** Opus for the orchestrator and lab-provisioner; Sonnet for lab-configurator, traffic-operator and lab-auditor. |
| D7 | `lab-generator` address | **Done 2026-12-16:** moved to `192.168.30.21` / `10.99.99.21`, tagged `traffic-lab;generator`. |

## 10. Phased rollout

1. **Scaffold:** repo layout, `CLAUDE.md` conventions, deploy script, `/srv/traffic-lab` with group permissions.
2. **Guardrails first:** permission rules and the `PreToolUse` and `PostToolUse` hooks, plus tests proving that out-of-scope calls are refused. No agents yet.
3. **lab-auditor:** read-only, so it carries no risk. It establishes the baseline inventory.
4. **lab-provisioner:** tested by creating and destroying a throwaway container, VMID 150.
5. **lab-configurator:** with the D4 package path. Builds the target role (nginx/TLS, snmpd) on 101.
6. **traffic-operator:** generator role plus the `labtraffic` CLI on 102, and the first HTTP, TLS and SNMP run.

## 11. Acceptance criteria

- [ ] An agent asked to touch VM 100, 103 or 110 is refused, by the hook as well as the token.
- [ ] `lab-configurator` can't SSH outside `192.168.30.0/24`, and `traffic-operator` can't install packages.
- [ ] Destroying a guest in the pool runs without prompting and appears in `audit.jsonl`.
- [ ] Every tool call appears in `audit.jsonl` with the user's name and no secrets.
- [ ] From a clean pool, "build the lab" produces a working target and generator, and an HTTP, TLS and SNMP run that is recorded in `runs.jsonl`.
- [ ] A second PC, after adding its key to `sean` on lab-agent, gets the same agents with no other setup.
