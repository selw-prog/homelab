#!/usr/bin/env bash
# Deploy agent-project/ to /srv/traffic-lab on lab-agent.
# Runtime state (state/*.jsonl) on the host is preserved; inventory.yaml is
# only seeded if absent (the agents own it after first deploy).
# usage: ./deploy.sh [ssh-target]   (default sean@192.168.30.20)
set -euo pipefail
TARGET="${1:-sean@192.168.30.20}"
SRC="$(cd "$(dirname "$0")/agent-project" && pwd)"

tar -C "$SRC" --exclude='state/*.jsonl' --exclude='.claude/settings.local.json' -czf - . \
  | ssh -o BatchMode=yes "$TARGET" 'set -euo pipefail
      sudo install -d -m 2775 -o root -g claude-agents /srv/traffic-lab /srv/traffic-lab/state
      sudo install -d -m 2770 -o root -g claude-agents /var/log/traffic-lab
      tmp=$(mktemp -d); tar -C "$tmp" -xzf -
      [ -f /srv/traffic-lab/state/inventory.yaml ] && rm -f "$tmp/state/inventory.yaml"
      sudo cp -a "$tmp"/. /srv/traffic-lab/
      rm -rf "$tmp"
      sudo chown -R root:claude-agents /srv/traffic-lab
      sudo find /srv/traffic-lab -type d -exec chmod 2775 {} +
      sudo find /srv/traffic-lab -type f -exec chmod g+rw,o-w {} +
      echo "deployed to $(hostname):/srv/traffic-lab"'
