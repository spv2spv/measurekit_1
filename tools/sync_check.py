#!/usr/bin/env python3
"""Check that the workspace is safe to continue on another machine.

The project can live in Nextcloud, but two machines must not write the same
`.git` directory at the same time. Run this before switching:

    python tools/sync_check.py
    python tools/sync_check.py --no-fetch   # offline

Exit codes:
    0  clean and in sync with origin
    1  uncommitted or unresolved changes
    2  Nextcloud conflict copies inside .git
    3  local commits not pushed
    4  behind origin (pull before working)
    5  not a git repository / git is unavailable
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def run(args: list[str], timeout: int = 60) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        cwd=ROOT,
        text=True,
        capture_output=True,
        timeout=timeout,
    )


def git(*args: str, timeout: int = 60) -> subprocess.CompletedProcess[str]:
    return run(["git", *args], timeout=timeout)


def conflict_copies() -> list[Path]:
    git_dir = ROOT / ".git"
    if not git_dir.is_dir():
        return []
    result: list[Path] = []
    for path in git_dir.rglob("*"):
        name = path.name.lower()
        if "conflicted copy" in name or "sync-conflict" in name:
            result.append(path)
    return result


def main() -> int:
    if not (ROOT / ".git").exists():
        print(f"not a git repository: {ROOT}")
        return 5

    try:
        version = git("--version")
    except (OSError, subprocess.TimeoutExpired) as exc:
        print(f"git is unavailable: {exc}")
        return 5
    if version.returncode != 0:
        print(version.stderr.strip() or "git is unavailable")
        return 5

    conflicts = conflict_copies()
    if conflicts:
        print("Nextcloud conflict copies inside .git:")
        for path in conflicts[:20]:
            print(f"  {path.relative_to(ROOT)}")
        print("Do not edit .git by hand. Clone the project again from GitHub.")
        return 2

    status = git("status", "--porcelain")
    dirty = [line for line in status.stdout.splitlines() if line.strip()]
    if dirty:
        print("Uncommitted or unresolved changes:")
        for line in dirty[:40]:
            print(f"  {line}")
        print("Commit or stash them before switching machines.")
        return 1

    if "--no-fetch" not in sys.argv:
        fetched = git("fetch", "origin")
        if fetched.returncode != 0:
            print("warning: git fetch origin failed:")
            print((fetched.stderr or fetched.stdout).strip())
            print("Continuing with the last known origin/refs.")

    branch = git("rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    remote = f"origin/{branch}"
    has_remote = git("rev-parse", "--verify", "--quiet", remote).returncode == 0
    if not has_remote:
        print(f"branch {branch} has no remote counterpart {remote}")
        print("Push it or check the branch name.")
        return 3

    ahead = int(git("rev-list", "--count", f"{remote}..HEAD").stdout.strip() or 0)
    behind = int(git("rev-list", "--count", f"HEAD..{remote}").stdout.strip() or 0)

    print(f"branch: {branch}")
    print(f"ahead:  {ahead}")
    print(f"behind: {behind}")

    if ahead:
        print("push before switching: git push")
        return 3
    if behind:
        print("pull before working: git pull --rebase")
        return 4

    print("ready: clean and in sync with origin")
    return 0


if __name__ == "__main__":
    sys.exit(main())
