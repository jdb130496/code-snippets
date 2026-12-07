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
import time
from concurrent.futures import ThreadPoolExecutor, as_completed

# ── ANSI colours ────────────────────────────────────────────────────────────
GREEN  = "\033[92m"
YELLOW = "\033[93m"
RED    = "\033[91m"
CYAN   = "\033[96m"
BOLD   = "\033[1m"
RESET  = "\033[0m"

IS_WINDOWS = sys.platform == "win32"

# Packages that must be upgraded last, in a fresh serial subprocess, because
# upgrading them while pip is running can cause file-lock errors on Windows.
DEFERRED_PACKAGES = {"pip", "setuptools", "wheel", "cython", "distlib", "packaging"}

def print_banner():
    print(f"\n{BOLD}{CYAN}╔══════════════════════════════════╗")
    print(f"║   pip Fast Updater               ║")
    print(f"╚══════════════════════════════════╝{RESET}\n")


# ── Fetch outdated packages in one shot ─────────────────────────────────────
def get_outdated_packages(exclude: set) -> list:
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


# ── Build dependency graph so we know what depends on what ──────────────────
def get_dependents(pkg_names: set) -> dict:
    """
    Returns a dict mapping each package name (lower) to the set of packages
    (lower) in our upgrade list that depend on it.  Used to serialise upgrades
    on Windows where file-locking prevents concurrent uninstalls of a package
    that is currently imported by a sibling pip process.
    """
    dependents: dict = {n.lower(): set() for n in pkg_names}
    lower_names = {n.lower() for n in pkg_names}

    result = subprocess.run(
        [sys.executable, "-m", "pip", "show", *pkg_names],
        capture_output=True, text=True
    )
    # pip show outputs one block per package separated by "---"
    current_name = None
    for line in result.stdout.splitlines():
        if line.startswith("Name:"):
            current_name = line.split(":", 1)[1].strip().lower()
        elif line.startswith("Requires:") and current_name in lower_names:
            deps = {d.strip().lower() for d in line.split(":", 1)[1].split(",") if d.strip()}
            for dep in deps:
                if dep in lower_names:
                    # current_name requires dep → dep must finish before current_name
                    dependents[dep].add(current_name)
    return dependents


# ── Upgrade one package ──────────────────────────────────────────────────────
def upgrade_package(pkg: dict, retries: int = 2, retry_delay: float = 2.0) -> tuple:
    name    = pkg["name"]
    old_ver = pkg["version"]
    new_ver = pkg["latest_version"]

    for attempt in range(retries + 1):
        result = subprocess.run(
            [sys.executable, "-m", "pip", "install", "--upgrade", name],
            capture_output=True, text=True
        )
        if result.returncode == 0:
            return name, True, "", old_ver, new_ver

        stderr = result.stderr.strip()
        # Windows file-lock: "Could not restore … from …" or "Access is denied"
        is_lock_error = (
            "Could not restore" in stderr or
            "Access is denied" in stderr or
            "WinError 5" in stderr or
            "being used by another process" in stderr
        )
        if is_lock_error and attempt < retries:
            time.sleep(retry_delay * (attempt + 1))   # back off a bit
            continue
        return name, False, stderr, old_ver, new_ver

    return name, False, "(retry limit reached)", old_ver, new_ver  # unreachable but satisfies type


# ── Upgrade packages — parallel on non-Windows, Windows-safe otherwise ───────
def upgrade_all(packages: list, workers: int) -> list:
    """
    Returns list of (name, detail) for failed packages.

    Strategy
    --------
    On Linux/macOS: pure parallel — no file-locking issues.
    On Windows:     build a simple dependency graph so that if package B
                    requires package A, A is fully upgraded (and its old
                    version uninstalled) before B starts.  Packages with no
                    inter-dependencies among the upgrade set still run in
                    parallel with each other.
    """
    total  = len(packages)
    done   = 0
    failed = []

    print(f"\n{BOLD}Upgrading {total} package(s) with up to {workers} parallel workers…{RESET}")
    if IS_WINDOWS:
        print(f"{YELLOW}  (Windows mode: dependency-aware ordering to avoid file-lock errors){RESET}")
    print()

    def _run_one(pkg):
        nonlocal done
        name, success, detail, old_ver, new_ver = upgrade_package(pkg)
        done += 1
        if success:
            print(f"  {GREEN}✔{RESET} [{done}/{total}] {BOLD}{name}{RESET}  "
                  f"{YELLOW}{old_ver}{RESET} → {GREEN}{new_ver}{RESET}")
        else:
            print(f"  {RED}✘{RESET} [{done}/{total}] {BOLD}{name}{RESET}  FAILED")
            failed.append((name, detail))
        return name, success

    if not IS_WINDOWS:
        # Simple parallel path — identical to original behaviour on Unix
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
        return failed

    # ── Windows: topological batching ────────────────────────────────────────
    pkg_map   = {p["name"].lower(): p for p in packages}
    dependents = get_dependents(list(pkg_map.keys()))   # dep → {packages that need it}

    # Count how many upgrade-set packages each package is waiting on
    in_degree: dict = {n: 0 for n in pkg_map}
    for dep, consumers in dependents.items():
        for consumer in consumers:
            if consumer in in_degree:
                in_degree[consumer] += 1

    # Packages with in_degree == 0 are ready to go immediately
    ready = [pkg_map[n] for n, deg in in_degree.items() if deg == 0]
    completed: set = set()

    with ThreadPoolExecutor(max_workers=workers) as executor:
        while len(completed) < total:
            if not ready:
                # Shouldn't happen with a valid graph, but guard against cycles
                remaining = [pkg_map[n] for n in pkg_map if n not in completed]
                ready = remaining
            futures = {executor.submit(upgrade_package, pkg): pkg for pkg in ready}
            ready = []

            for future in as_completed(futures):
                name, success, detail, old_ver, new_ver = future.result()
                name_l = name.lower()
                done += 1
                if success:
                    print(f"  {GREEN}✔{RESET} [{done}/{total}] {BOLD}{name}{RESET}  "
                          f"{YELLOW}{old_ver}{RESET} → {GREEN}{new_ver}{RESET}")
                else:
                    print(f"  {RED}✘{RESET} [{done}/{total}] {BOLD}{name}{RESET}  FAILED")
                    failed.append((name, detail))

                completed.add(name_l)
                # Unlock any packages that were waiting on this one
                for consumer in dependents.get(name_l, []):
                    if consumer in in_degree:
                        in_degree[consumer] -= 1
                        if in_degree[consumer] == 0:
                            ready.append(pkg_map[consumer])

    return failed


# ── Second-pass retry for packages missed due to pip race conditions ──────────
def retry_missed(exclude: set, workers: int) -> None:
    """
    After the main upgrade loop, re-query pip for any packages that are still
    outdated.  This catches the rare case where parallel pip processes caused
    an internal cache inconsistency and a package was silently skipped.
    """
    print(f"\n{CYAN}→ Verifying — checking for any packages still outdated…{RESET}")
    still_outdated = get_outdated_packages(exclude)
    if not still_outdated:
        print(f"{GREEN}  All packages are now up to date.{RESET}")
        return

    print(f"{YELLOW}  {len(still_outdated)} package(s) still outdated (pip cache race). Re-running…{RESET}\n")
    failed = upgrade_all(still_outdated, min(workers, len(still_outdated)))
    _print_summary(len(still_outdated), failed)


def _print_summary(total: int, failed: list) -> None:
    print(f"\n{BOLD}{'─'*45}{RESET}")
    print(f"{GREEN}✔ Upgraded: {total - len(failed)}{RESET}  "
          f"{RED}✘ Failed: {len(failed)}{RESET}")
    if failed:
        print(f"\n{RED}Failed packages:{RESET}")
        for name, detail in failed:
            print(f"  • {name}: {detail[:200] or '(no detail)'}")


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

    # Split into normal packages and ones that must be upgraded last
    deferred = [p for p in packages if p["name"].lower() in DEFERRED_PACKAGES]
    normal   = [p for p in packages if p["name"].lower() not in DEFERRED_PACKAGES]

    workers = min(args.workers, len(packages))

    if normal:
        failed = upgrade_all(normal, min(workers, len(normal)))
        _print_summary(len(normal), failed)
        # Second pass — catches pip race-condition misses and retries lock failures
        retry_missed(exclude | DEFERRED_PACKAGES, workers)
    else:
        print(f"{CYAN}No regular packages to upgrade.{RESET}")

    # Upgrade deferred (build-tool) packages last, serially, in a fresh process
    if deferred:
        print(f"\n{BOLD}{CYAN}── Upgrading build/base tools (deferred) ──{RESET}")
        print(f"{YELLOW}  These run last and serially to avoid file-lock issues.{RESET}\n")
        d_failed = []
        for pkg in deferred:
            print(f"  {CYAN}↑{RESET} {BOLD}{pkg['name']}{RESET}  "
                  f"{YELLOW}{pkg['version']}{RESET} → {GREEN}{pkg['latest_version']}{RESET}  ", end="", flush=True)
            result = subprocess.run(
                [sys.executable, "-m", "pip", "install", "--upgrade", pkg["name"]],
                capture_output=True, text=True
            )
            if result.returncode == 0:
                print(f"{GREEN}✔{RESET}")
            else:
                print(f"{RED}✘ FAILED{RESET}")
                d_failed.append((pkg["name"], result.stderr.strip()))
        _print_summary(len(deferred), d_failed)


if __name__ == "__main__":
    main()