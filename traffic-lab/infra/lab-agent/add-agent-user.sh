#!/usr/bin/env bash
# Add a person/workstation to lab-agent.
# usage: sudo add-agent-user <username> '<ssh-public-key>'
set -euo pipefail
[[ $# -eq 2 ]] || { echo "usage: $0 <username> '<ssh-pubkey>'" >&2; exit 2; }
user="$1"; key="$2"
[[ "$user" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || { echo "invalid username" >&2; exit 2; }
[[ "$key" =~ ^(ssh-ed25519|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh.com)\  ]] \
  || { echo "only ed25519/ecdsa/sk keys accepted" >&2; exit 2; }

id "$user" &>/dev/null || useradd -m -s /bin/bash "$user"
usermod -aG claude-agents "$user"
install -d -m 0700 -o "$user" -g "$user" "/home/$user/.ssh"
ak="/home/$user/.ssh/authorized_keys"
touch "$ak"; chown "$user:$user" "$ak"; chmod 0600 "$ak"
grep -qxF "$key" "$ak" || echo "$key" >> "$ak"
echo "added $user (group claude-agents)"
