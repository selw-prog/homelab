#!/usr/bin/env python3
"""Pre-commit secret scan for the homelab repo (public on GitHub).

Scans the STAGED content of every staged file. Exits non-zero (blocking the
commit) on any finding. Install: tools/install-hooks.sh
"""
from __future__ import annotations

import re
import subprocess
import sys

PATTERNS: dict[str, re.Pattern[str]] = {
    "Anthropic API key": re.compile(r"sk-ant-[A-Za-z0-9_\-]{20,}"),
    "Proxmox API token header": re.compile(r"PVEAPIToken=[^=\s]+=[0-9a-f]{8}-[0-9a-f]{4}-"),
    "Proxmox token secret assignment": re.compile(
        r"(PVE_TOKEN_SECRET|PROXMOX_TOKEN_VALUE)\s*[=:]\s*['\"]?[0-9a-f]{8}-[0-9a-f]{4}-", re.I),
    "Private key block": re.compile(r"-----BEGIN (?:[A-Z ]+ )?PRIVATE KEY-----"),
    "GitHub token": re.compile(r"\b(?:ghp|gho|ghs|ghu|github_pat)_[A-Za-z0-9_]{20,}"),
    "AWS access key": re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
    "Cloudflare tunnel token": re.compile(r"\beyJh[A-Za-z0-9_\-]{60,}"),
    "Generic password assignment": re.compile(
        r"(?i)\b(password|passwd|api[_-]?key|secret)\b\s*[=:]\s*['\"][^'\"\s$<{]{8,}['\"]"),
    "Kubernetes Secret data": re.compile(r"^kind:\s*Secret\b", re.M),
    "WireGuard private key": re.compile(r"(?i)private[-_ ]?key\s*[=:]\s*[A-Za-z0-9+/]{42}[A=]=?"),
}
ALLOW_MARKER = "secret-scan: allow"  # put on a line to suppress a vetted false positive


def staged_files() -> list[str]:
    out = subprocess.run(
        ["git", "diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z"],
        check=True, capture_output=True,
    ).stdout
    return [p for p in out.decode().split("\0") if p]


def staged_blob(path: str) -> str | None:
    res = subprocess.run(["git", "show", f":{path}"], capture_output=True)
    if res.returncode != 0:
        return None
    try:
        return res.stdout.decode("utf-8")
    except UnicodeDecodeError:
        return None  # binary


def main() -> int:
    findings: list[str] = []
    for path in staged_files():
        text = staged_blob(path)
        if text is None:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            if ALLOW_MARKER in line:
                continue
            for label, pat in PATTERNS.items():
                if pat.search(line):
                    findings.append(f"{path}:{lineno}: {label}")
    if findings:
        print("secret-scan: commit blocked\n  " + "\n  ".join(findings), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
