#!/usr/bin/env python3
"""
pip_fast_update.py — Fast parallel pip package updater
Usage:
    python pip_fast_update.py            # check + prompt before upgrading
    python pip_fast_update.py --auto     # upgrade all without prompting
    python pip_fast_update.py --dry-run  # only show what would be upgraded
    python pip_fast_update.py --exclude requests,boto3   # skip specific packages
    python pip_fast_update.py --workers 20               # tune parallelism
"""

import argparse
import subprocess
import sys
import json
from concurrent.futures import ThreadPoolExecutor, as_completed
from typing import Optional

# ── ANSI colours ────────────────────────────────────────────────────────────
GREEN  = "\033[92m"
YELLOW = "\033[93m"
RED    = "\033[91m"
CYAN   = "\033[96m"
BOLD   = "\033[1m"
RESET  = "\033[0m"

def print_banner():
    print(f"\n{BOLD}{CYAN}╔══════════════════════════════════╗")
    print(f"║   pip Fast Updater               ║")
    print(f"╚══════════════════════════════════╝{RESET}\n")

# ── Fetch outdated packages in one shot ─────────────────────────────────────
def get_outdated_packages(exclude: set[str]) -> list[dict]:
    """
    Uses `pip list --outdated --format json` — a single network pass that
    pip already optimises internally (much faster than pip-review's loop).
    """
    print(f"{CYAN}→ Fetching outdated packages (this is the slow bit — please wait)…{RESET}")
    result = subprocess.run(
        [sys.executable, "-m", "pip", "list", "--outdated", "--format", "json"],
        capture_output=True, text=True
    )
    if result.returncode != 0:
        print(f"{RED}Error running pip list:{RESET}\n{result.stderr}")
        sys.exit(1)

    packages = json.loads(result.stdout)
    if exclude:
        packages = [p for p in packages if p["name"].lower() not in exclude]
    return packages

# ── Upgrade one package ──────────────────────────────────────────────────────
def upgrade_package(pkg: dict) -> tuple[str, bool, str]:
    name    = pkg["name"]
    old_ver = pkg["version"]
    new_ver = pkg["latest_version"]
    result  = subprocess.run(
        [sys.executable, "-m", "pip", "install", "--upgrade", name],
        capture_output=True, text=True
    )
    success = result.returncode == 0
    detail  = result.stderr.strip() if not success else ""
    return name, success, detail, old_ver, new_ver

# ── Upgrade packages in parallel ─────────────────────────────────────────────
def upgrade_all(packages: list[dict], workers: int) -> None:
    total   = len(packages)
    done    = 0
    failed  = []

    print(f"\n{BOLD}Upgrading {total} package(s) with {workers} parallel workers…{RESET}\n")

    with ThreadPoolExecutor(max_workers=workers) as executor:
        futures = {executor.submit(upgrade_package, pkg): pkg for pkg in packages}
        for future in as_completed(futures):
            name, success, detail, old_ver, new_ver = future.result()
            done += 1
            if success:
                print(f"  {GREEN}✔{RESET} [{done}/{total}] {BOLD}{name}{RESET}  "
                      f"{YELLOW}{old_ver}{RESET} → {GREEN}{new_ver}{RESET}")
            else:
                print(f"  {RED}✘{RESET} [{done}/{total}] {BOLD}{name}{RESET}  FAILED")
                failed.append((name, detail))

    # Summary
    print(f"\n{BOLD}{'─'*45}{RESET}")
    print(f"{GREEN}✔ Upgraded: {total - len(failed)}{RESET}  "
          f"{RED}✘ Failed: {len(failed)}{RESET}")
    if failed:
        print(f"\n{RED}Failed packages:{RESET}")
        for name, detail in failed:
            print(f"  • {name}: {detail[:120] or '(no detail)'}")

# ── Main ─────────────────────────────────────────────────────────────────────
def main():
    parser = argparse.ArgumentParser(description="Fast parallel pip updater")
    parser.add_argument("--auto",    action="store_true",
                        help="Upgrade all without prompting")
    parser.add_argument("--dry-run", action="store_true",
                        help="Show what would be upgraded, do nothing")
    parser.add_argument("--exclude", default="",
                        help="Comma-separated package names to skip")
    parser.add_argument("--workers", type=int, default=10,
                        help="Parallel upgrade workers (default: 10)")
    args = parser.parse_args()

    exclude = {p.strip().lower() for p in args.exclude.split(",") if p.strip()}

    print_banner()

    packages = get_outdated_packages(exclude)

    if not packages:
        print(f"{GREEN}All packages are up to date!{RESET}\n")
        return

    # Print the outdated table
    col = max(len(p["name"]) for p in packages) + 2
    print(f"\n{BOLD}{'Package':<{col}} {'Current':<15} {'Latest'}{RESET}")
    print("─" * (col + 30))
    for p in packages:
        print(f"{YELLOW}{p['name']:<{col}}{RESET} "
              f"{p['version']:<15} "
              f"{GREEN}{p['latest_version']}{RESET}")
    print(f"\n{len(packages)} package(s) can be upgraded.\n")

    if args.dry_run:
        print(f"{CYAN}Dry-run mode — nothing was changed.{RESET}\n")
        return

    if not args.auto:
        try:
            answer = input(f"Upgrade all {len(packages)} package(s)? [y/N] ").strip().lower()
        except KeyboardInterrupt:
            print("\nAborted.")
            return
        if answer not in ("y", "yes"):
            print("Aborted.")
            return

    upgrade_all(packages, workers=min(args.workers, len(packages)))

if __name__ == "__main__":
    main()