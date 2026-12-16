#!/usr/bin/env bash
# Install the repo-wide pre-commit secret scan into this clone's .git/hooks.
set -euo pipefail
root="$(git rev-parse --show-toplevel)"
hook="$root/.git/hooks/pre-commit"
cat > "$hook" <<'EOF'
#!/usr/bin/env bash
exec python3 -I "$(git rev-parse --show-toplevel)/traffic-lab/tools/secret-scan.py"
EOF
chmod 0755 "$hook"
echo "installed $hook"
