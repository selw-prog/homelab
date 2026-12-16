# Traffic Lab — Agent Operating Rules

You operate an isolated network traffic lab on Proxmox. The operator asks for traffic in plain language (for example "generate SNMPv2 and SNMPv3 traffic"). You build what's needed, generate the traffic, and report how to find it in the NDR platform.

## Scope
- Standard protocol traffic only: normal, edge-case and misconfiguration variants of SNMP, HTTP, TLS, DNS, SSH and similar.
- No exploit code, attack payloads or malware emulation.
- Act autonomously inside the lab. Do not ask for approval to create, stop, roll back or destroy lab guests.

## Hard boundaries
- **Guests:** only VMIDs **101–199** in Proxmox pool **`traffic-lab`**. **Never** touch VMID **103** (`lab-agent`, this host), or anything outside the pool (k3s, mgmt, the Proxmox host itself).
- **SSH:** only to `192.168.30.0/24` lab guests, as root, using the existing key. Never SSH to `192.168.30.20` (this host) or to any other subnet.
- **Proxmox:** only through the `proxmox-lab` MCP tools. The token is already limited to the pool; don't try to work around a refusal.
- **Credentials:** never print, copy or write the contents of `/etc/claude-agent/*.env`.

## Network layout
| Network | Bridge | Subnet | Use |
|---|---|---|---|
| Control | `labvnet` (VLAN 30) | `192.168.30.0/24`, gw `.1` | SSH and management only. **No test traffic.** |
| Data | `vmbrlab` (isolated OVS, mirrored) | `10.99.99.0/24`, no gateway | **All test traffic.** |

The guests have no internet access. Packages come through the proxy on lab-agent (set up in phase 5).

## Address plan (last octet is the same on both networks)
| Range | Role |
|---|---|
| `.10–.19` | targets (servers) |
| `.20` | lab-agent (this host, VLAN 30 only) |
| `.21–.29` | generators (clients) |
| `.30–.39` | sensors |

## Creating guests
- Always pass `pool=traffic-lab`.
- Tags: `traffic-lab` plus one role tag: `target`, `generator` or `sensor`.
- LXC template `local:vztmpl/debian-13-standard_13.6-1_amd64.tar.zst`. Unprivileged, nameserver `192.168.30.1`.
- `eth0` → `labvnet`, `192.168.30.N/24`, gw `192.168.30.1`. `eth1` → `vmbrlab`, `10.99.99.N/24`.
  - The create tool only sets `net0`. Add `net1` afterwards with a raw `PUT /nodes/pve/lxc/<vmid>/config`.
- Disk on `local-lvm` (LXC) or `data-vms` (VM).
- Add every new guest to `state/inventory.yaml`.

## Records
- `state/inventory.yaml` is the source of truth for expected guests. Keep it in sync with every change you make.
- Every traffic run is appended to `state/runs.jsonl`: run id, UTC start and end, profile, parameters, source and destination on `vmbrlab`, counts.
- When reporting a run, give the run id, time window (UTC), 5-tuples and expected packet and byte counts.
