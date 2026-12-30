#!/usr/bin/env python3
"""
Find a file in Visual Studio channel payloads, not just .vsix files.

Scans payloads from the VS channel manifest. Supported containers:
  ZIP-based: .vsix, .zip, .nupkg, .msix, .appx, and ZIP files with any suffix
  Windows Installer: .msi (administrative extraction with msiexec; external
                     CABs are downloaded beside the MSI)
  Cabinet: .cab (expand.exe)
  Self-extracting/archive EXE: 7z.exe / 7za.exe, if available
  MSI patches: .msp (attempts 7-Zip extraction when available)

Examples:
  py find-vs-file-all.py --insiders --pattern "vcvarsall\\.bat"
  py find-vs-file-all.py --insiders --all-packages --first
  py find-vs-file-all.py --insiders --package-regex "vcvars|msbuild|visualstudio\\.vc"

This is a diagnostic scanner. It does not install Visual Studio and does not
execute downloaded EXE installers. For MSI payloads it invokes msiexec in
administrative-image mode (/a), not an installation.
"""
import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile
from pathlib import Path, PurePosixPath

CHANNELS = {
    "2026": ("https://aka.ms/vs/18/stable/channel",
             "https://aka.ms/vs/18/insiders/channel"),
    "2022": ("https://aka.ms/vs/17/release/channel",
             "https://aka.ms/vs/17/pre/channel"),
    "2019": ("https://aka.ms/vs/16/release/channel",
             "https://aka.ms/vs/16/pre/channel"),
}

DEFAULT_PACKAGE_RE = (
    r"(?:microsoft\.visualstudio\.vc\.|microsoft\.vc\.|"
    r"microsoft\.visualcpp\.|microsoft\.build|"
    r"microsoft\.visualstudio\.component\.vc\.|"
    r"microsoft\.visualstudio\.vsdevcmd|microsoft\.visualstudio\.vcvars)"
)
ARCHIVE_SUFFIXES = {
    ".vsix", ".zip", ".nupkg", ".msix", ".appx", ".cab",
    ".msi", ".msp", ".exe", ".7z", ".rar", ".tar", ".gz"
}
CHUNK = 1024 * 1024


def get_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=180) as response:
        return json.loads(response.read().decode("utf-8-sig"))


def safe_name(value):
    return re.sub(r"[^A-Za-z0-9_.-]+", "_", value)


def download_payload(payload, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    expected = str(payload.get("sha256") or "").lower()
    if dest.is_file():
        if not expected or sha256_file(dest) == expected:
            return
        dest.unlink()

    req = urllib.request.Request(
        payload["url"], headers={"User-Agent": "Mozilla/5.0"})
    h = hashlib.sha256()
    with urllib.request.urlopen(req, timeout=300) as response, dest.open("wb") as out:
        while True:
            block = response.read(CHUNK)
            if not block:
                break
            out.write(block)
            h.update(block)

    actual = h.hexdigest()
    if expected and actual != expected:
        dest.unlink(missing_ok=True)
        raise ValueError(f"SHA256 mismatch: expected {expected}, got {actual}")
    return dest


def sha256_file(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(CHUNK), b""):
            h.update(block)
    return h.hexdigest()


def is_zip(path):
    try:
        return zipfile.is_zipfile(path)
    except OSError:
        return False


def find_7z():
    for name in ("7z.exe", "7za.exe", "7zz.exe", "7z", "7za"):
        found = shutil.which(name)
        if found:
            return found
    return None


def record_hits(paths, pattern, package, payload_name, hits):
    for path in paths:
        if pattern.search(str(path).replace("\\", "/")):
            hits.append((package, payload_name, str(path)))


def scan_extracted_tree(root, pattern, package, payload_name, hits):
    for base, dirs, files in os.walk(root):
        for name in files:
            p = Path(base) / name
            if pattern.search(name) or pattern.search(str(p.relative_to(root)).replace("\\", "/")):
                hits.append((package, payload_name, str(p)))


def extract_zip(path, dest, pattern, package, payload_name, hits):
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        record_hits(names, pattern, package, payload_name, hits)
        # Extract only if there are candidate names or nested archives to inspect.
        archive.extractall(dest)
    scan_extracted_tree(dest, pattern, package, payload_name, hits)


def run_capture(command):
    return subprocess.run(command, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True,
                          errors="replace", timeout=600)


def extract_payload(path, dest, pattern, package, payload_name, hits, seven_zip):
    """Extract one payload; recurse into nested recognized containers."""
    path = Path(path)
    dest.mkdir(parents=True, exist_ok=True)

    # Detect ZIP by signature, not extension. VSIX/NuGet/MSIX are ZIP containers.
    if is_zip(path):
        extract_zip(path, dest, pattern, package, payload_name, hits)
        for nested in list(dest.rglob("*")):
            if nested.is_file() and nested.suffix.lower() in ARCHIVE_SUFFIXES:
                nested_out = nested.parent / (nested.name + ".unpacked")
                try:
                    extract_payload(nested, nested_out, pattern, package,
                                    nested.name, hits, seven_zip)
                except Exception as exc:
                    print(f"    nested archive skipped: {nested.name}: {exc}")
        return

    suffix = path.suffix.lower()

    if suffix == ".msi":
        # The MSI and any external CABs must remain together in the same folder.
        target = dest / "admin"
        target.mkdir(parents=True, exist_ok=True)
        log = dest / "msiexec-admin.log"
        command = [
            "msiexec.exe", "/a", str(path.resolve()), "/qn",
            f"TARGETDIR={target.resolve()}", "/l*v", str(log.resolve())
        ]
        result = run_capture(command)
        if result.returncode not in (0, 3010):
            raise RuntimeError(
                f"msiexec /a exit={result.returncode}; log={log}\n"
                + result.stdout[-2500:])
        scan_extracted_tree(target, pattern, package, payload_name, hits)
        return

    if suffix == ".cab":
        target = dest / "cab"
        target.mkdir(parents=True, exist_ok=True)
        result = run_capture(["expand.exe", "-F:*", str(path.resolve()),
                              str(target.resolve())])
        if result.returncode != 0:
            raise RuntimeError(f"expand.exe failed: {result.stdout[-1500:]}")
        scan_extracted_tree(target, pattern, package, payload_name, hits)
        return

    if suffix in (".exe", ".msp", ".7z", ".rar", ".tar", ".gz") and seven_zip:
        listing = run_capture([seven_zip, "l", str(path.resolve())])
        if listing.returncode == 0:
            target = dest / "7z"
            target.mkdir(parents=True, exist_ok=True)
            result = run_capture([seven_zip, "x", "-y",
                                  f"-o{target.resolve()}",
                                  str(path.resolve())])
            if result.returncode == 0:
                scan_extracted_tree(target, pattern, package, payload_name, hits)
                for nested in list(target.rglob("*")):
                    if nested.is_file() and nested.suffix.lower() in ARCHIVE_SUFFIXES:
                        nested_out = nested.parent / (nested.name + ".unpacked")
                        try:
                            extract_payload(nested, nested_out, pattern, package,
                                            nested.name, hits, seven_zip)
                        except Exception as exc:
                            print(f"    nested archive skipped: {nested.name}: {exc}")
                return
            raise RuntimeError(f"7-Zip extraction failed: {result.stdout[-1500:]}")
        raise RuntimeError("7-Zip could not read this payload as an archive")

    if suffix in (".exe", ".msp"):
        raise RuntimeError(
            f"{suffix} is not a directly supported archive here; "
            "install 7-Zip and rerun to inspect it safely")

    raise RuntimeError(f"unsupported payload type: {path.name}")


def build_worklist(manifest, package_re, all_packages):
    work = []
    seen_records = set()
    for record in manifest.get("packages", []):
        package = str(record.get("id", ""))
        if not all_packages and not package_re.search(package):
            continue
        lang = str(record.get("language") or "neutral").lower()
        if lang not in ("neutral", "en-us"):
            continue
        payloads = record.get("payloads") or []
        if not payloads:
            continue
        # Keep all payloads from one manifest record together. In particular,
        # MSI external CABs must be downloaded beside their parent MSI.
        signature = tuple(sorted(
            str(item.get("sha256") or item.get("url")) for item in payloads))
        key = (package.lower(), lang, signature)
        if key in seen_records:
            continue
        seen_records.add(key)
        work.append((package, payloads))
    return work

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--vs", choices=CHANNELS, default="2026")
    ap.add_argument("--insiders", action="store_true")
    ap.add_argument("--pattern", default=r"(^|[/\\])vcvarsall\.bat$",
                    help="regex matched against archive paths and extracted filenames")
    ap.add_argument("--package-regex", default=DEFAULT_PACKAGE_RE)
    ap.add_argument("--all-packages", action="store_true",
                    help="scan every manifest package (potentially very large)")
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--first", action="store_true")
    ap.add_argument("--downloads", default="vs-file-scan-downloads")
    ap.add_argument("--keep-extracted", action="store_true")
    args = ap.parse_args()

    pattern = re.compile(args.pattern, re.I)
    package_re = re.compile(args.package_regex, re.I)
    channel_url = CHANNELS[args.vs][1 if args.insiders else 0]
    print(f"Channel: {channel_url}")
    channel = get_json(channel_url)
    manifest_name = ("Microsoft.VisualStudio.Manifests.VisualStudioPreview"
                     if args.insiders else
                     "Microsoft.VisualStudio.Manifests.VisualStudio")
    channel_item = next(x for x in channel["channelItems"]
                        if x["id"] == manifest_name)
    manifest_url = channel_item["payloads"][0]["url"]
    print("Fetching package manifest...")
    manifest = get_json(manifest_url)

    work = build_worklist(manifest, package_re, args.all_packages)
    print(f"Selected {len(work)} payloads from "
          f"{'all' if args.all_packages else 'matching'} packages.")
    print("Payload suffix counts:")
    counts = {}
    for package, payloads in work:
        for payload in payloads:
            suffix = Path(str(payload.get("fileName", "")).replace("\\", "/")).suffix.lower()
            counts[suffix or "<none>"] = counts.get(suffix or "<none>", 0) + 1
    for suffix, count in sorted(counts.items()):
        print(f"  {suffix:12s} {count}")

    seven_zip = find_7z()
    if not seven_zip:
        print("7-Zip not found: EXE/MSP self-extracting payloads cannot be inspected.")
        print("Install portable 7-Zip or add 7z.exe to PATH for wider coverage.")

    download_root = Path(args.downloads)
    hits = []
    errors = []
    t0 = time.time()

    def worker(item):
        package, payloads = item
        record_key = hashlib.sha256(
            "|".join(sorted(str(x.get("sha256") or x.get("url")) for x in payloads)).encode()
        ).hexdigest()[:16]
        pkg_dir = download_root / safe_name(package) / record_key
        pkg_dir.mkdir(parents=True, exist_ok=True)
        downloaded = []
        for payload in payloads:
            filename = str(payload.get("fileName") or "payload.bin")
            local = pkg_dir / (Path(filename.replace("\\", "/")).name or "payload.bin")
            download_payload(payload, local)
            downloaded.append((filename, local))

        out = pkg_dir / "extracted"
        local_hits = []
        # All MSI/CAB files from this manifest record are now colocated.
        for filename, local in downloaded:
            extract_payload(local, out / safe_name(local.name), pattern,
                            package, filename, local_hits, seven_zip)
        return package, ", ".join(x[0] for x in downloaded), local_hits

    with cf.ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futures = {pool.submit(worker, item): item for item in work}
        for index, future in enumerate(cf.as_completed(futures), 1):
            package, payloads = futures[future]
            try:
                pid, filename, found = future.result()
                if found:
                    hits.extend(found)
                    print(f"\nMATCH in {pid}\n  payload: {filename}")
                    for _, _, path in found[:30]:
                        print(f"  {path}")
                    if args.first:
                        for pending in futures:
                            pending.cancel()
                        break
            except Exception as exc:
                errors.append((package, str(exc)))
            if index % 25 == 0:
                print(f"  scanned {index}/{len(work)} payloads; "
                      f"{len(hits)} match(es); {len(errors)} error(s)",
                      flush=True)

    print(f"\nFinished in {time.time()-t0:.1f}s")
    print(f"Matches: {len(hits)}")
    print(f"Unreadable/unsupported: {len(errors)}")
    for package, error in errors[:30]:
        print(f"  ERROR {package}: {error}")
    if errors:
        print("Errors are not proof that a package lacks the requested file.")
    if not args.keep_extracted:
        print(f"Extracted payload cache retained at: {download_root}")
        print("Use --keep-extracted to explicitly retain this cache (default is retained "
              "for diagnosis and repeat scans).")


if __name__ == "__main__":
    main()
