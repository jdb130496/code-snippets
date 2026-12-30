#!/usr/bin/env python3
"""Exhaustively locate vcvarsall.bat (and related VS environment scripts)
inside a Visual Studio channel manifest's payloads.

Windows / PowerShell:
    py .\find-vcvarsall-insiders.py --insiders
    py .\find-vcvarsall-insiders.py --insiders --first
    py .\find-vcvarsall-insiders.py --insiders --inventory-only

The scanner inventories ALL manifest package records (language/chip/arch variants
included), range-scans ZIP-compatible payloads without downloading them, and uses
7-Zip for other payload/container types. Non-ZIP payloads are downloaded to a cache
before 7-Zip inspection. MSI also gets a Windows Installer administrative-extract
fallback if 7-Zip cannot open it. Nested archives are inspected recursively.
"""
from __future__ import annotations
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
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path, PurePosixPath

CHANNELS = {
    "2026": ("https://aka.ms/vs/18/stable/channel", "https://aka.ms/vs/18/insiders/channel"),
    "2022": ("https://aka.ms/vs/17/release/channel", "https://aka.ms/vs/17/pre/channel"),
    "2019": ("https://aka.ms/vs/16/release/channel", "https://aka.ms/vs/16/pre/channel"),
}
SEVEN_ZIP_CANDIDATES = (
    Path(r"D:\Programs\7-zip\7z.exe"),
    Path(r"D:\Programs\7-zip\7za.exe"),
    Path(r"D:\Programs\7-zip\7zz.exe"),
)
ARCHIVE_SUFFIXES = {
    ".vsix", ".zip", ".nupkg", ".msi", ".msp", ".cab", ".exe", ".7z",
    ".rar", ".tar", ".gz", ".bz2", ".xz", ".wim", ".iso", ".appx",
    ".msix", ".vsi", ".vslangpack",
}
TARGET_RE = re.compile(r"(^|[/\\])vswhere\.exe$", re.I)
RELATED_RE = re.compile(r"(?!)")
CHUNK = 1024 * 1024
_tls = threading.local()
print_lock = threading.Lock()


def say(*args, **kwargs):
    with print_lock:
        print(*args, **kwargs, flush=kwargs.get("flush", True))


def get_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "VS-Payload-Inspector/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.loads(r.read().decode("utf-8-sig"))


def get_7zip(explicit=None):
    candidates = ([Path(explicit)] if explicit else []) + list(SEVEN_ZIP_CANDIDATES)
    for p in candidates:
        if p.is_file():
            return str(p)
    for name in ("7z.exe", "7za.exe", "7zz.exe", "7z"):
        found = shutil.which(name)
        if found:
            return found
    raise FileNotFoundError(
        "7-Zip not found. Checked D:\\Programs\\7-zip and PATH. "
        "Pass --7z PATH\\TO\\7z.exe."
    )


def request_range(url, start=None, end=None, suffix=None):
    if suffix is not None:
        value = f"bytes=-{suffix}"
    else:
        value = f"bytes={start}-{end - 1}"
    req = urllib.request.Request(url, headers={"Range": value, "User-Agent": "VS-Payload-Inspector/1.0"})
    with urllib.request.urlopen(req, timeout=90) as r:
        data = r.read()
        if r.status == 206:
            cr = r.headers.get("Content-Range", "")
            m = re.match(r"bytes\s+(\d+)-(\d+)/(\d+|\*)", cr, re.I)
            if not m:
                raise OSError(f"206 response without valid Content-Range: {cr!r}")
            return int(m.group(1)), data, int(m.group(3)) if m.group(3) != "*" else None
        if r.status == 200:
            # Server ignored Range; response is the complete object.
            return 0, data, len(data)
        raise OSError(f"Unexpected HTTP status {r.status}")


class RemoteRangeFile:
    """Seekable read-only object consumed by zipfile.ZipFile."""
    def __init__(self, url):
        self.url, self.pos = url, 0
        self.start, self.buf, self.size = request_range(url, suffix=CHUNK)
        if self.size is None:
            raise OSError("Server did not provide total object size")
    def seekable(self): return True
    def tell(self): return self.pos
    def seek(self, offset, whence=0):
        if whence == 0: new = offset
        elif whence == 1: new = self.pos + offset
        elif whence == 2: new = self.size + offset
        else: raise ValueError("invalid whence")
        if new < 0: raise ValueError("negative seek")
        self.pos = new
        return new
    def read(self, n=-1):
        if n is None or n < 0:
            n = self.size - self.pos
        n = max(0, min(n, self.size - self.pos))
        if not n: return b""
        if not (self.start <= self.pos and self.pos + n <= self.start + len(self.buf)):
            end = min(self.size, max(self.pos + n, self.pos + CHUNK))
            self.start, self.buf, total = request_range(self.url, self.pos, end)
            if total is not None and total != self.size:
                raise OSError(f"Object size changed during range scan ({self.size} -> {total})")
            if not (self.start <= self.pos and self.pos + n <= self.start + len(self.buf)):
                raise OSError("Server returned an incomplete byte range")
        a = self.pos - self.start
        out = self.buf[a:a+n]
        self.pos += len(out)
        return out


def channel_manifest_url(channel, insiders):
    manifest_name = (
        "Microsoft.VisualStudio.Manifests.VisualStudioPreview" if insiders
        else "Microsoft.VisualStudio.Manifests.VisualStudio"
    )
    item = next((x for x in channel.get("channelItems", []) if x.get("id") == manifest_name), None)
    if not item or not item.get("payloads"):
        raise RuntimeError(f"Could not find {manifest_name} in channel manifest")
    return item["payloads"][0]["url"]


def package_records(manifest, package_regex=None, include_resources=True):
    rx = re.compile(package_regex, re.I) if package_regex else None
    records = []
    for p in manifest.get("packages", []):
        pid = str(p.get("id") or "<no-id>")
        if not include_resources and pid.lower().endswith(".resources"):
            continue
        if rx and not rx.search(pid):
            continue
        for rec_index, rec in enumerate(p.get("payloads") and [p] or [p]):
            # Keep the package's entire record; payloads can be architecture/language-specific.
            payloads = rec.get("payloads") or []
            for payload_index, pl in enumerate(payloads):
                if not pl.get("url") or not pl.get("fileName"):
                    continue
                records.append({
                    "package": pid,
                    "language": rec.get("language") or "neutral",
                    "chip": rec.get("chip") or "neutral",
                    "productArch": rec.get("productArch") or "neutral",
                    "payload_index": payload_index,
                    "filename": str(pl["fileName"]),
                    "url": pl["url"],
                    "size": pl.get("size"),
                    "sha256": pl.get("sha256"),
                })
    # URLs can be repeated across records. Preserve all package/variant owners.
    merged = {}
    for item in records:
        key = item["url"]
        if key not in merged:
            merged[key] = dict(item, owners=[])
        merged[key]["owners"].append({k: item[k] for k in ("package", "language", "chip", "productArch")})
    return list(merged.values())


def display_owner(item):
    owners = item.get("owners") or [item]
    return "; ".join(
        f"{o['package']} [lang={o['language']}, chip={o['chip']}, arch={o['productArch']}]"
        for o in owners[:5]
    ) + (f" (+{len(owners)-5} owners)" if len(owners) > 5 else "")


def safe_name(name):
    return re.sub(r"[^A-Za-z0-9._-]+", "_", name)[:150] or "payload.bin"


def download_payload(item, cache):
    cache.mkdir(parents=True, exist_ok=True)
    digest = hashlib.sha256(item["url"].encode("utf-8")).hexdigest()[:16]
    path = cache / f"{digest}-{safe_name(Path(item['filename'].replace('\\\\','/')).name)}"
    expected = str(item.get("sha256") or "").lower()
    if path.is_file() and expected:
        h = hashlib.sha256(path.read_bytes()).hexdigest()
        if h == expected: return path
        path.unlink()
    if not path.is_file():
        req = urllib.request.Request(item["url"], headers={"User-Agent": "VS-Payload-Inspector/1.0"})
        tmp = path.with_suffix(path.suffix + ".part")
        with urllib.request.urlopen(req, timeout=180) as r, open(tmp, "wb") as f:
            shutil.copyfileobj(r, f, 1024 * 1024)
        if expected:
            h = hashlib.sha256(tmp.read_bytes()).hexdigest()
            if h != expected:
                tmp.unlink(missing_ok=True)
                raise ValueError(f"SHA256 mismatch: expected {expected}, got {h}")
        tmp.replace(path)
    return path


def match_names(names):
    exact, related = [], []
    for name in names:
        normalized = str(name).replace("\\", "/")
        if TARGET_RE.search(normalized): exact.append(normalized)
        elif RELATED_RE.search(normalized): related.append(normalized)
    return exact, related


def seven_zip_list(sevenz, archive):
    p = subprocess.run([sevenz, "l", "-slt", "--", str(archive)],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, errors="replace", timeout=180)
    if p.returncode not in (0, 1):
        raise RuntimeError(f"7-Zip list exit {p.returncode}: {p.stdout[-1200:]}")
    names = []
    for line in p.stdout.splitlines():
        if line.startswith("Path = "):
            value = line[7:].strip()
            if value and value != str(archive): names.append(value)
    return names, p.returncode, p.stdout[-1200:]


def extract_with_7zip(sevenz, archive, dest):
    dest.mkdir(parents=True, exist_ok=True)
    p = subprocess.run([sevenz, "x", "-y", "-aoa", f"-o{dest}", "--", str(archive)],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, errors="replace", timeout=600)
    if p.returncode not in (0, 1):
        raise RuntimeError(f"7-Zip extract exit {p.returncode}: {p.stdout[-1600:]}")
    return p.returncode, p.stdout[-1600:]


def inspect_nested(sevenz, root, max_depth=5):
    """Walk extracted content and try every recognized nested container."""
    found_exact, found_related, errors = [], [], []
    visited = set()
    for depth in range(max_depth + 1):
        files = [p for p in root.rglob("*") if p.is_file()]
        e, r = match_names([str(p.relative_to(root)) for p in files])
        found_exact.extend(e); found_related.extend(r)
        if depth >= max_depth: break
        archives = [p for p in files if p.suffix.lower() in ARCHIVE_SUFFIXES]
        new_archives = []
        for a in archives:
            try:
                st = a.stat()
                key = (str(a.resolve()), st.st_size, st.st_mtime_ns)
            except OSError:
                continue
            if key not in visited:
                visited.add(key); new_archives.append(a)
        if not new_archives: break
        for index, archive in enumerate(new_archives):
            dest = archive.parent / (archive.name + ".contents")
            try:
                extract_with_7zip(sevenz, archive, dest)
            except Exception as ex:
                errors.append(f"nested {archive.relative_to(root)}: {ex}")
    return sorted(set(found_exact)), sorted(set(found_related)), errors


def scan_zip_remote(item, pattern):
    rf = RemoteRangeFile(item["url"])
    with zipfile.ZipFile(rf) as z:
        names = z.namelist()
    normalized = [n.replace("\\", "/") for n in names]
    hits = [n for n in normalized if pattern.search(n)]
    # A remote central-directory scan cannot see inside an archive member.
    # Tell the caller to download this ZIP only when it contains nested containers.
    has_nested = any(Path(n).suffix.lower() in ARCHIVE_SUFFIXES for n in normalized)
    return hits, len(names), rf.size, has_nested


def scan_payload(item, args, sevenz, cache, pattern):
    filename = item["filename"]
    suffix = Path(filename).suffix.lower()
    # ZIP-compatible payloads (including VSIX and NuGet) are cheapest to inspect
    # using only the remote central directory. If they contain nested archives,
    # download them and inspect those nested containers too.
    range_error = None
    if suffix in {".vsix", ".zip", ".nupkg"}:
        try:
            names, count, size, has_nested = scan_zip_remote(item, pattern)
            if not has_nested:
                return {"status": "range-ok", "exact": names, "related": [],
                        "entries": count, "bytes": size, "errors": []}
            # Continue below with a full download so archives embedded in the ZIP
            # (for example CAB/MSI payloads) are not silently missed.
            remote_zip_hits = names
            remote_zip_count = count
            remote_zip_size = size
        except Exception as ex:
            range_error = f"remote ZIP directory scan: {type(ex).__name__}: {ex}"
    else:
        range_error = None

    local = download_payload(item, cache)
    names, code, output = seven_zip_list(sevenz, local)
    exact, related = match_names(names)
    #errors = [range_error] if range_error else []
    errors = []
    warnings = [range_error] if range_error else []
    if suffix in {".vsix", ".zip", ".nupkg"} and "remote_zip_hits" in locals():
        exact.extend(remote_zip_hits)
    # Extract archives to find archives nested inside MSI/CAB/EXE/MSP/etc.
    # Even a direct match is extracted unless --first is being used by caller.
    with tempfile.TemporaryDirectory(prefix="vs-payload-") as td:
        root = Path(td) / "root"
        try:
            extract_with_7zip(sevenz, local, root)
            nested_exact, nested_related, nested_errors = inspect_nested(
                sevenz, root, max_depth=args.nested_depth)
            exact.extend(nested_exact); related.extend(nested_related); errors.extend(nested_errors)
        except Exception as ex:
            errors.append(f"7-Zip extraction: {type(ex).__name__}: {ex}")
            # MSI administrative extraction is a second independent route.
            if suffix == ".msi":
                try:
                    msi_root = Path(td) / "msi-admin"
                    cmd = ["msiexec.exe", "/a", str(local.resolve()), "/qn", f"TARGETDIR={msi_root}"]
                    p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                       text=True, errors="replace", timeout=900)
                    if p.returncode not in (0, 3010):
                        raise RuntimeError(f"msiexec exit {p.returncode}: {p.stdout[-1200:]}")
                    e, r, es = inspect_nested(sevenz, msi_root, max_depth=args.nested_depth)
                    exact.extend(e); related.extend(r); errors.extend(es)
                except Exception as msi_ex:
                    errors.append(f"MSI administrative extraction: {msi_ex}")
    return {"status": "downloaded+nested", "exact": sorted(set(exact)),
            "related": sorted(set(related)), "entries": len(names),
            "bytes": local.stat().st_size, "errors": errors}


def main():
    ap = argparse.ArgumentParser(description="Search all VS channel payloads for vcvarsall.bat")
    ap.add_argument("--vs", default="2026", choices=CHANNELS)
    ap.add_argument("--insiders", action="store_true", help="use the Insiders/Preview channel")
    ap.add_argument("--first", action="store_true", help="stop scheduling after the first exact match")
    ap.add_argument("--workers", type=int, default=12)
    ap.add_argument("--7z", dest="seven_zip", help="explicit path to 7z.exe")
    ap.add_argument("--cache", default="vs-payload-cache")
    ap.add_argument("--report", default="vswhere-scan.jsonl")
    ap.add_argument("--package-regex", help="optional package-ID regex; default scans every package")
    ap.add_argument("--exclude-resources", action="store_true")
    #ap.add_argument("--inventory-only", action="store_true", help="write full payload inventory; do not download/scan")
    ap.add_argument("--metadata-search", action="store_true",
                help="search manifest package IDs and payload filenames only")
    ap.add_argument("--inventory-only", action="store_true",
                help="write full payload inventory; do not download/scan")
    ap.add_argument("--nested-depth", type=int, default=5)
    ap.add_argument("--related", action="store_true", help="also report vcvars variants and VsDevCmd.bat")
    args = ap.parse_args()
    if args.workers < 1: ap.error("--workers must be at least 1")
    sevenz = get_7zip(args.seven_zip)
    channel_url = CHANNELS[args.vs][1 if args.insiders else 0]
    say("Channel:", channel_url)
    channel = get_json(channel_url)
    manifest_url = channel_manifest_url(channel, args.insiders)
    say("Package manifest:", manifest_url)
    manifest = get_json(manifest_url)
    work = package_records(manifest, args.package_regex, not args.exclude_resources)
    if args.metadata_search:
        terms = (
            "vswhere",
            "visualstudio.installer",
            "visualstudio.setup",
            "setup.configuration",
            "setupengine",
            "setupbootstrapper",
        )

        matches = []

        for item in work:
            searchable = (
                item["package"] + " " +
                item["filename"]
            ).casefold()

            matched = [term for term in terms if term in searchable]

            if matched:
                matches.append((item, matched))

        say(f"\nMetadata matches: {len(matches)}")

        for item, matched in matches:
            say(f"\nPackage:  {item['package']}")
            say(f"Payload:  {item['filename']}")
            say(f"Matched:  {', '.join(matched)}")

        return
    work.sort(key=lambda x: (Path(x["filename"]).suffix.lower() in {".vsix", ".zip", ".nupkg"},
                             x["package"].lower(), x["filename"].lower()))
    suffixes = {}
    for x in work:
        s = Path(x["filename"]).suffix.lower() or "<none>"
        suffixes[s] = suffixes.get(s, 0) + 1
    say(f"Inventoried {len(work)} unique payload URLs from all matching package records.")
    say("7-Zip:", sevenz)
    say("Payload suffixes:")
    for s, n in sorted(suffixes.items()): say(f"  {s:12} {n}")
    if args.inventory_only:
        with open(args.report, "w", encoding="utf-8") as f:
            for x in work: f.write(json.dumps(x, ensure_ascii=False) + "\n")
        say("Inventory written:", Path(args.report).resolve())
        return

    cache = Path(args.cache)
    completed = errors = exact_count = related_count = 0
    start = time.time()
    pending_iter = iter(work)
    futures = {}
    stop = False
    with open(args.report, "w", encoding="utf-8") as report, cf.ThreadPoolExecutor(max_workers=args.workers) as pool:
        # Bounded queue: --first never launches thousands of tasks in advance.
        def submit_one():
            try: item = next(pending_iter)
            except StopIteration: return False
            fut = pool.submit(scan_payload, item, args, sevenz, cache, TARGET_RE)
            futures[fut] = item
            return True
        for _ in range(min(len(work), args.workers * 2)): submit_one()
        while futures:
            done_set, _ = cf.wait(futures, return_when=cf.FIRST_COMPLETED)
            for fut in done_set:
                item = futures.pop(fut)
                completed += 1
                try:
                    result = fut.result()
                except Exception as ex:
                    result = {"status": "error", "exact": [], "related": [],
                              "errors": [f"{type(ex).__name__}: {ex}"]}
                row = dict(item)
                row["owners_display"] = display_owner(item)
                row["result"] = result
                report.write(json.dumps(row, ensure_ascii=False) + "\n"); report.flush()
                if result["errors"]:
                    errors += 1
                    for err in result["errors"][:2]:
                        say(f"[WARN] {item['filename']} | {item['package']}: {err}")
                if result["exact"]:
                    exact_count += 1
                    say("\n*** EXACT MATCH ***")
                    say(display_owner(item))
                    say("Payload:", item["filename"])
                    for n in result["exact"]: say("  ", n)
                    say("URL:", item["url"])
                    if args.first: stop = True
                if args.related and result["related"]:
                    related_count += 1
                    say("\n[RELATED]", display_owner(item), "|", item["filename"])
                    for n in result["related"]: say("  ", n)
                if not stop:
                    submit_one()
            if completed % 25 == 0 or stop:
                say(f"Progress: {completed}/{len(work)} payloads; exact={exact_count}; "
                    f"related={related_count}; errors={errors}; "
                    f"{completed / max(time.time()-start, 0.01):.1f}/s")
            if stop:
                for f in futures: f.cancel()
                break
    say(f"\nFinished: {completed}/{len(work)} payloads inspected in {time.time()-start:.1f}s")
    say(f"Exact-match payloads: {exact_count}; related payloads: {related_count}; payload errors: {errors}")
    say("Detailed JSONL report:", Path(args.report).resolve())
    if not exact_count:
        say("No exact match found among successfully inspected payloads. Check the report's errors; "
            "a negative result is conclusive only if every payload was inspected successfully.")

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nInterrupted by user.", file=sys.stderr)
        raise SystemExit(130)
