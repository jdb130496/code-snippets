
#!/usr/bin/env python3
"""
Find files inside Visual Studio channel packages, especially vcvarsall.bat.

Fast path:
  VSIX/ZIP/NuGet/MSIX packages are inspected remotely using HTTP Range
  requests. Only ZIP directory information is fetched when supported.

Fallback:
  If remote ZIP inspection fails, download and extract the package.
  Other payload formats are downloaded and inspected locally.

Supported extraction:
  ZIP, VSIX, NUPKG, MSIX, APPX, MSI, CAB,
  EXE, MSP, 7Z, RAR, TAR, GZ.

MSI packages are administratively extracted with msiexec /a.
External CAB files belonging to the same manifest record are kept
beside the MSI during extraction.

Downloaded EXE files are NEVER executed.

Examples:
  py find-vs-file-fast.py --insiders --first
  py find-vs-file-fast.py --insiders --workers 64 --first
  py find-vs-file-fast.py --insiders --all-packages
  py find-vs-file-fast.py --insiders --list-packages
  py find-vs-file-fast.py --insiders --package-regex "vcvars"

Requires:
  Python 3.9+
  7-Zip on PATH for EXE/MSP/7Z/RAR/TAR/GZ extraction.
  Windows expand.exe and msiexec.exe for CAB/MSI extraction.
"""

import argparse
import concurrent.futures as cf
import hashlib
import http.client
import json
import os
import re
import shutil
import subprocess
import threading
import time
import urllib.parse
import urllib.request
import zipfile

from pathlib import Path


CHANNELS = {
    "2026": (
        "https://aka.ms/vs/18/stable/channel",
        "https://aka.ms/vs/18/insiders/channel",
    ),
    "2022": (
        "https://aka.ms/vs/17/release/channel",
        "https://aka.ms/vs/17/pre/channel",
    ),
    "2019": (
        "https://aka.ms/vs/16/release/channel",
        "https://aka.ms/vs/16/pre/channel",
    ),
}

# Lower rank means earlier scanning.
PRIORITY = (
    "microsoft.visualstudio.vc.vcvars",
    "microsoft.visualstudio.vc.",
    "microsoft.vc.",
    "microsoft.visualcpp.",
    "microsoft.visualstudio.component.vc.",
    "microsoft.visualstudio.vsdevcmd",
    "microsoft.build",
    "microsoft.visualstudio.component.",
    "microsoft.visualstudio.",
)

CHUNK = 1024 * 1024

ZIP_SUFFIXES = {
    ".vsix", ".zip", ".nupkg", ".msix", ".appx"
}

ARCHIVE_SUFFIXES = ZIP_SUFFIXES | {
    ".cab", ".msi", ".msp", ".exe",
    ".7z", ".rar", ".tar", ".gz"
}

_local = threading.local()


# ------------------------------------------------------------
# HTTP / manifest
# ------------------------------------------------------------

def get_json(url):
    request = urllib.request.Request(
        url,
        headers={"User-Agent": "Mozilla/5.0"},
    )

    with urllib.request.urlopen(request, timeout=180) as response:
        return json.loads(response.read().decode("utf-8-sig"))


def get_connection(scheme, netloc):
    cache = _local.__dict__.setdefault("connections", {})
    key = (scheme, netloc)

    if key not in cache:
        cls = (
            http.client.HTTPSConnection
            if scheme == "https"
            else http.client.HTTPConnection
        )

        cache[key] = cls(netloc, timeout=90)

    return key, cache[key]


def fetch_range(url, start=None, end=None, suffix=None):
    """
    Fetch a byte range.

    Returns:
        actual_start, data, total_file_size

    If the server ignores Range and returns HTTP 200, the complete
    response is returned.
    """

    if suffix is not None:
        range_header = f"bytes=-{suffix}"
    else:
        range_header = f"bytes={start}-{end - 1}"

    last_error = None

    for attempt in range(4):
        key = None
        current = url

        try:
            for _ in range(8):
                parsed = urllib.parse.urlsplit(current)

                key, conn = get_connection(
                    parsed.scheme,
                    parsed.netloc,
                )

                path = parsed.path

                if parsed.query:
                    path += "?" + parsed.query

                conn.request(
                    "GET",
                    path,
                    headers={
                        "Range": range_header,
                        "User-Agent": "Mozilla/5.0",
                        "Accept-Encoding": "identity",
                    },
                )

                response = conn.getresponse()
                body = response.read()

                if response.status in (301, 302, 303, 307, 308):
                    current = urllib.parse.urljoin(
                        current,
                        response.getheader("Location"),
                    )
                    continue

                if response.status == 206:
                    header = response.getheader("Content-Range") or ""

                    match = re.match(
                        r"bytes\s+(\d+)-(\d+)/(\d+|\*)",
                        header,
                        re.I,
                    )

                    if not match:
                        raise OSError(
                            "HTTP 206 without valid Content-Range"
                        )

                    total = (
                        None
                        if match.group(3) == "*"
                        else int(match.group(3))
                    )

                    return int(match.group(1)), body, total

                if response.status == 200:
                    return 0, body, len(body)

                raise OSError(f"HTTP {response.status}")

            raise OSError("Too many HTTP redirects")

        except Exception as exc:
            last_error = exc

            if key is not None:
                _local.__dict__.get(
                    "connections", {}
                ).pop(key, None)

            time.sleep(0.25 * (attempt + 1))

    raise last_error


class RemoteZip:
    """
    Seekable ZIP file backed by HTTP Range requests.

    The initial request reads the end of the remote file, where the
    ZIP end-of-central-directory record is located.
    """

    def __init__(self, url, size_hint=None):
        self.url = url
        self.pos = 0

        self.start, self.buf, self.size = fetch_range(
            url,
            suffix=CHUNK,
        )

        if self.size is None:
            self.size = size_hint

        if self.size is None:
            raise OSError("Server did not disclose file size")

        self.full = (
            self.buf
            if self.start == 0 and len(self.buf) == self.size
            else None
        )

    def seekable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=0):
        if whence == 0:
            self.pos = offset
        elif whence == 1:
            self.pos += offset
        elif whence == 2:
            self.pos = self.size + offset
        else:
            raise ValueError("Invalid seek mode")

        return self.pos

    def read(self, n=-1):
        if n is None or n < 0:
            n = self.size - self.pos

        n = max(0, min(n, self.size - self.pos))

        if n == 0:
            return b""

        if self.full is not None:
            result = self.full[self.pos:self.pos + n]
            self.pos += len(result)
            return result

        if not (
            self.start <= self.pos
            and self.pos + n <= self.start + len(self.buf)
        ):
            stop = min(
                self.size,
                max(self.pos + n, self.pos + CHUNK),
            )

            self.start, self.buf, _ = fetch_range(
                self.url,
                self.pos,
                stop,
            )

            if not (
                self.start <= self.pos
                and self.pos + n <= self.start + len(self.buf)
            ):
                raise OSError(
                    "Server returned an incomplete byte range"
                )

        offset = self.pos - self.start
        result = self.buf[offset:offset + n]

        self.pos += len(result)

        return result


# ------------------------------------------------------------
# Local downloads and extraction
# ------------------------------------------------------------

def safe_name(value):
    return re.sub(r"[^A-Za-z0-9_.-]+", "_", str(value))


def file_sha256(path):
    digest = hashlib.sha256()

    with Path(path).open("rb") as stream:
        while True:
            block = stream.read(CHUNK)

            if not block:
                break

            digest.update(block)

    return digest.hexdigest()


def download(payload, destination):
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)

    expected = str(payload.get("sha256") or "").lower()

    if destination.is_file():
        if not expected or file_sha256(destination) == expected:
            return destination

        destination.unlink()

    temporary = destination.with_suffix(
        destination.suffix + ".part"
    )

    digest = hashlib.sha256()

    request = urllib.request.Request(
        payload["url"],
        headers={"User-Agent": "Mozilla/5.0"},
    )

    with urllib.request.urlopen(request, timeout=300) as response:
        with temporary.open("wb") as output:
            while True:
                block = response.read(CHUNK)

                if not block:
                    break

                output.write(block)
                digest.update(block)

    if expected and digest.hexdigest() != expected:
        temporary.unlink(missing_ok=True)

        raise ValueError(
            f"SHA256 mismatch: {payload.get('fileName')}"
        )

    temporary.replace(destination)

    return destination


def find_7zip():
    for name in (
        "7z.exe",
        "7za.exe",
        "7zz.exe",
        "7z",
        "7za",
    ):
        found = shutil.which(name)

        if found:
            return found

    return None


def run_command(command):
    return subprocess.run(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        errors="replace",
        timeout=900,
    )


def safe_extract_zip(archive, destination):
    """
    Extract ZIP members while preventing path traversal.
    """

    destination = Path(destination)
    destination.mkdir(parents=True, exist_ok=True)

    root = destination.resolve()

    with zipfile.ZipFile(archive) as z:
        for member in z.infolist():
            target = (destination / member.filename).resolve()

            if target == root or root in target.parents:
                z.extract(member, destination)


def walk_matches(root, pattern):
    found = []

    for base, _, filenames in os.walk(root):
        for filename in filenames:
            path = Path(base) / filename

            relative = str(
                path.relative_to(root)
            ).replace("\\", "/")

            if pattern.search(filename) or pattern.search(relative):
                found.append(relative)

    return found


def extract_payload(path, destination, pattern, sevenzip, depth=0):
    """
    Extract a local payload and inspect nested archives.

    Returns paths matching the requested regular expression.
    """

    path = Path(path)
    destination = Path(destination)

    destination.mkdir(parents=True, exist_ok=True)

    if depth > 4:
        return []

    suffix = path.suffix.lower()
    found = []

    if suffix in ZIP_SUFFIXES or zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as archive:
            for name in archive.namelist():
                if pattern.search(name.replace("\\", "/")):
                    found.append(name)

        safe_extract_zip(path, destination)

    elif suffix == ".cab":
        output = destination / "cab"
        output.mkdir(exist_ok=True)

        result = run_command([
            "expand.exe",
            "-F:*",
            str(path.resolve()),
            str(output.resolve()),
        ])

        if result.returncode:
            raise RuntimeError(
                "expand.exe failed: " + result.stdout[-1500:]
            )

    elif suffix == ".msi":
        output = destination / "admin"
        output.mkdir(exist_ok=True)

        log = destination / "msiexec-admin.log"

        result = run_command([
            "msiexec.exe",
            "/a",
            str(path.resolve()),
            "/qn",
            f"TARGETDIR={output.resolve()}",
            "/l*v",
            str(log.resolve()),
        ])

        if result.returncode not in (0, 3010):
            raise RuntimeError(
                f"msiexec /a exit code {result.returncode}: "
                + result.stdout[-1500:]
            )

    elif suffix in (
        ".exe", ".msp", ".7z", ".rar", ".tar", ".gz"
    ):
        if not sevenzip:
            raise RuntimeError(
                f"7-Zip is required to inspect {suffix}"
            )

        output = destination / "7zip"
        output.mkdir(exist_ok=True)

        result = run_command([
            sevenzip,
            "x",
            "-y",
            f"-o{output.resolve()}",
            str(path.resolve()),
        ])

        if result.returncode:
            raise RuntimeError(
                "7-Zip extraction failed: " + result.stdout[-1500:]
            )

    else:
        # Check whether the payload itself has the requested filename.
        if pattern.search(path.name):
            found.append(path.name)

        return found

    found.extend(walk_matches(destination, pattern))

    # Inspect nested archives.
    if depth < 4:
        for nested in list(destination.rglob("*")):
            if not nested.is_file():
                continue

            if nested.suffix.lower() not in ARCHIVE_SUFFIXES:
                continue

            nested_output = nested.parent / (
                nested.name + ".unpacked"
            )

            try:
                found.extend(
                    extract_payload(
                        nested,
                        nested_output,
                        pattern,
                        sevenzip,
                        depth + 1,
                    )
                )
            except Exception:
                pass

    return sorted(set(found))


# ------------------------------------------------------------
# Manifest worklist
# ------------------------------------------------------------

def make_worklist(manifest, package_regex=None, all_packages=False):
    """
    A work item is one manifest package record and all its payloads.

    Keeping payloads together is important for MSI/CAB combinations.
    """

    records = []
    seen = set()

    for record in manifest.get("packages", []):
        package = str(record.get("id") or "")

        if package.lower().endswith(".resources"):
            continue

        if package_regex and not package_regex.search(package):
            continue

        language = str(
            record.get("language") or "neutral"
        ).lower()

        if not all_packages and language not in ("neutral", "en-us"):
            continue

        payloads = record.get("payloads") or []

        if not payloads:
            continue

        signature = tuple(sorted(
            str(p.get("sha256") or p.get("url"))
            for p in payloads
        ))

        key = (package.lower(), language, signature)

        if key in seen:
            continue

        seen.add(key)

        records.append((package, payloads))

    def rank(item):
        package = item[0].lower()

        return next(
            (
                index
                for index, prefix in enumerate(PRIORITY)
                if package.startswith(prefix)
            ),
            len(PRIORITY),
        )

    records.sort(key=rank)

    return records


def list_payload_counts(work):
    counts = {}

    for _, payloads in work:
        for payload in payloads:
            filename = str(payload.get("fileName") or "")
            suffix = Path(filename.replace("\\", "/")).suffix.lower()

            counts[suffix or "<none>"] = (
                counts.get(suffix or "<none>", 0) + 1
            )

    return counts


# ------------------------------------------------------------
# Package inspection
# ------------------------------------------------------------

def inspect_package(item, pattern, cache, sevenzip, fallback_all=False):
    package, payloads = item

    signature = "|".join(sorted(
        str(p.get("sha256") or p.get("url"))
        for p in payloads
    ))

    package_hash = hashlib.sha256(
        signature.encode()
    ).hexdigest()[:16]

    folder = cache / safe_name(package) / package_hash
    folder.mkdir(parents=True, exist_ok=True)

    matches = []
    errors = []
    downloaded = []

    # --------------------------------------------------------
    # First pass: remote ZIP directory inspection.
    # --------------------------------------------------------

    for payload in payloads:
        filename = str(
            payload.get("fileName") or "payload.bin"
        )

        suffix = Path(
            filename.replace("\\", "/")
        ).suffix.lower()

        if suffix in ZIP_SUFFIXES and not fallback_all:
            try:
                remote = RemoteZip(
                    payload["url"],
                    payload.get("size"),
                )

                with zipfile.ZipFile(remote) as archive:
                    names = [
                        name
                        for name in archive.namelist()
                        if pattern.search(name.replace("\\", "/"))
                    ]

                matches.extend(
                    (filename, name)
                    for name in names
                )

                continue

            except Exception as exc:
                errors.append(
                    f"{filename}: remote ZIP inspection failed; "
                    f"using download fallback ({exc})"
                )

        # All non-ZIP payloads and failed ZIP scans are downloaded.
        try:
            local_name = Path(
                filename.replace("\\", "/")
            ).name

            local = download(
                payload,
                folder / local_name,
            )

            downloaded.append((filename, local))

        except Exception as exc:
            errors.append(
                f"{filename}: download failed: {exc}"
            )

    # --------------------------------------------------------
    # Second pass: local extraction.
    # All package payloads have been downloaded by this point.
    # This keeps MSI and its external CAB files together.
    # --------------------------------------------------------

    for filename, local in downloaded:
        try:
            result = extract_payload(
                local,
                folder / (safe_name(local.name) + ".out"),
                pattern,
                sevenzip,
            )

            matches.extend(
                (filename, name)
                for name in result
            )

        except Exception as exc:
            errors.append(
                f"{filename}: extraction failed: {exc}"
            )

    return package, matches, errors


# ------------------------------------------------------------
# Main
# ------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(
        description="Search Visual Studio packages for files."
    )

    parser.add_argument(
        "--vs",
        choices=CHANNELS,
        default="2026",
    )

    parser.add_argument(
        "--insiders",
        action="store_true",
    )

    parser.add_argument(
        "--pattern",
        default=r"(^|[/\\])vcvarsall\.bat$",
        help="Regular expression matched against archive paths.",
    )

    parser.add_argument(
        "--package-regex",
        default=None,
        help="Optional regex filtering package IDs.",
    )

    parser.add_argument(
        "--all-packages",
        action="store_true",
        help="Include all package languages, not just neutral/en-US.",
    )

    parser.add_argument(
        "--workers",
        type=int,
        default=48,
    )

    parser.add_argument(
        "--first",
        action="store_true",
        help="Stop scheduling new packages after the first match.",
    )

    parser.add_argument(
        "--fallback-all",
        action="store_true",
        help="Download and extract ZIP/VSIX payloads instead of remote scanning.",
    )

    parser.add_argument(
        "--list-packages",
        action="store_true",
        help="List selected package IDs and payload names without scanning.",
    )

    parser.add_argument(
        "--downloads",
        default="vs-file-scan-cache",
        help="Local download/extraction cache directory.",
    )

    args = parser.parse_args()

    if args.workers < 1:
        parser.error("--workers must be at least 1")

    pattern = re.compile(args.pattern, re.I)

    package_regex = (
        re.compile(args.package_regex, re.I)
        if args.package_regex
        else None
    )

    channel_url = CHANNELS[args.vs][
        1 if args.insiders else 0
    ]

    print("Channel:", channel_url, flush=True)

    channel = get_json(channel_url)

    manifest_id = (
        "Microsoft.VisualStudio.Manifests.VisualStudioPreview"
        if args.insiders
        else "Microsoft.VisualStudio.Manifests.VisualStudio"
    )

    channel_item = next(
        item
        for item in channel["channelItems"]
        if item["id"] == manifest_id
    )

    print("Fetching package manifest...", flush=True)

    manifest = get_json(
        channel_item["payloads"][0]["url"]
    )

    work = make_worklist(
        manifest,
        package_regex,
        args.all_packages,
    )

    counts = list_payload_counts(work)

    print(
        f"\nSelected {len(work)} manifest records "
        f"({sum(counts.values())} payload files)."
    )

    print("Payload suffix counts:")

    for suffix, count in sorted(counts.items()):
        print(f"  {suffix:12s} {count}")

    if args.list_packages:
        print("\nSelected package IDs and payloads:\n")

        for package, payloads in work:
            print(package)

            for payload in payloads:
                print("   ", payload.get("fileName"))

        return

    print(
        f"\nScanning for /{args.pattern}/ "
        f"using {args.workers} workers."
    )

    if args.first:
        print(
            "Early-stop mode: bounded task submission enabled."
        )

    sevenzip = find_7zip()

    if not sevenzip:
        print(
            "WARNING: 7-Zip not found. "
            "EXE/MSP/7Z/RAR/TAR/GZ fallback extraction "
            "will not be available."
        )

    cache = Path(args.downloads)
    cache.mkdir(parents=True, exist_ok=True)

    started = time.time()

    completed = 0
    matches = []
    errors = []

    iterator = iter(work)

    # --------------------------------------------------------
    # Bounded parallel scheduling.
    #
    # Unlike submit-all/as_completed, this keeps no more than
    # --workers records in flight.
    # --------------------------------------------------------

    with cf.ThreadPoolExecutor(
        max_workers=args.workers
    ) as pool:

        pending = {}

        def submit_next():
            try:
                item = next(iterator)
            except StopIteration:
                return False

            future = pool.submit(
                inspect_package,
                item,
                pattern,
                cache,
                sevenzip,
                args.fallback_all,
            )

            pending[future] = item

            return True

        for _ in range(min(args.workers, len(work))):
            if not submit_next():
                break

        stop = False

        while pending and not stop:
            done, _ = cf.wait(
                pending,
                return_when=cf.FIRST_COMPLETED,
            )

            for future in done:
                item = pending.pop(future)
                completed += 1

                try:
                    package, found, package_errors = future.result()

                    if found:
                        matches.extend(
                            (package, payload, name)
                            for payload, name in found
                        )

                        print(
                            f"\nMATCH: {package}",
                            flush=True,
                        )

                        for payload, name in found[:40]:
                            print(
                                f"  {payload}: {name}"
                            )

                        if len(found) > 40:
                            print(
                                f"  ... and {len(found)-40} more"
                            )

                    if package_errors:
                        errors.extend(
                            (package, error)
                            for error in package_errors
                        )

                except Exception as exc:
                    errors.append(
                        (item[0], str(exc))
                    )

                if args.first and matches:
                    stop = True
                    break

                submit_next()

            if completed and completed % 100 == 0:
                elapsed = max(time.time() - started, 0.001)

                print(
                    f"Progress: {completed}/{len(work)} "
                    f"records; {len(matches)} match(es); "
                    f"{len(errors)} issue(s); "
                    f"{completed/elapsed:.1f} records/s",
                    flush=True,
                )

        # Cancel tasks that have not started.
        if stop:
            for future in pending:
                future.cancel()

    elapsed = time.time() - started

    print("\n" + "=" * 65)
    print(f"Finished in {elapsed:.1f} seconds.")
    print(f"Records completed: {completed}/{len(work)}")
    print(f"Matches: {len(matches)}")
    print(f"Issues: {len(errors)}")

    if matches:
        print("\nMATCH SUMMARY:")

        for package, payload, name in matches:
            print(f"\nPackage: {package}")
            print(f"Payload: {payload}")
            print(f"Path:    {name}")

    if errors:
        print("\nFirst 30 issues:")

        for package, error in errors[:30]:
            print(f"\n{package}")
            print(" ", error)

        print(
            "\nWARNING: An issue means that payload may not have "
            "been fully inspected. It does not prove the file is absent."
        )

    print("\nDownload cache:", cache.resolve())


if __name__ == "__main__":
    main()
