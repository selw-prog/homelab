# traffic-lab

An isolated Proxmox lab that generates standard protocol traffic on request for NDR analysis, run by Claude Code agents on a dedicated VM (`lab-agent`).

See [PLAN.md](PLAN.md) for the design, decisions and rollout phases, and [STATUS.md](STATUS.md) for current progress.

## Layout
| Path | What it is | Where it runs |
|---|---|---|
| `agent-project/` | Claude Code project: `CLAUDE.md` rules, subagents, hooks, traffic profiles, role scripts, inventory | Deployed to `/srv/traffic-lab` on lab-agent with `deploy.sh` |
| `infra/lab-agent/` | VM bootstrap, Proxmox MCP install, token scope test | lab-agent (as root) |
| `infra/proxmox/` | Role, ACLs and token for `lab-agent@pve` | Proxmox host (as root) |
| `infra/mikrotik/` | Firewall rules for lab-agent egress and SSH | Router CLI |
| `tools/` | Repo-wide pre-commit secret scan | This clone (`tools/install-hooks.sh`) |

## Secrets
Credentials only ever live on lab-agent, in `/etc/claude-agent/*.env` (`root:claude-agents 0640`). Nothing in this repo holds one, and the pre-commit scan blocks API keys, Proxmox tokens, private keys and Kubernetes Secrets. Install it in each clone:

```bash
traffic-lab/tools/install-hooks.sh
```
