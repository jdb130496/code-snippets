/**
 * brave-to-firefox-bookmarks.js
 *
 * Finds bookmarks that exist in Brave but NOT already in Firefox, and
 * writes them to a Netscape Bookmark HTML file for import into Firefox
 * (Bookmarks -> Manage Bookmarks -> Import and Backup -> Import Bookmarks
 * from HTML). This avoids writing directly to places.sqlite (risky to
 * hand-edit) while still giving you a "new bookmarks only" sync.
 *
 * How de-duplication works:
 *   1. Runs a READ-ONLY query against Firefox's places.sqlite (via the
 *      sqlite3.exe CLI) to get the full set of URLs already bookmarked
 *      in Firefox.
 *   2. Walks Brave's bookmarks JSON and keeps only entries whose URL is
 *      NOT in that set (compared after normalizing trailing slashes and
 *      stripping a default "http://" vs "https://" mismatch is NOT done
 *      automatically -- see NORMALIZE_URL below if you want that).
 *   3. Writes only the new ones, preserving Brave's folder structure, to
 *      an HTML file you import into Firefox.
 *
 * Reading places.sqlite while Firefox is open is normally fine (Firefox
 * uses WAL mode, so reads don't block on the write lock). If the read
 * step fails, close Firefox and re-run.
 *
 * Usage:
 *   node brave-to-firefox-bookmarks.js
 *
 * Edit the CONFIG paths below if your install moves.
 */

const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

// ---- CONFIG ----
const BRAVE_BOOKMARKS_PATH =
  "D:\\Programs\\brave\\UserData\\Default\\Bookmarks";
const FIREFOX_PLACES_SQLITE = "D:\\Programs\\firefox-userdata\\places.sqlite";
const SQLITE3_EXE = "D:\\Programs\\sqlite\\sqlite3.exe";
const OUTPUT_HTML_PATH = path.join(
  __dirname,
  "brave-to-firefox-new-bookmarks.html"
);
// If true, "https://x.com/" and "http://x.com" (trailing slash / scheme)
// are treated as the same URL for duplicate detection. Keep this on;
// it's the single biggest source of false "new" bookmarks.
const NORMALIZE_URL = true;
// ----------------

function chromeTimeToUnixSeconds(chromeTimestamp) {
  const WEBKIT_EPOCH_DIFF_SECONDS = 11644473600;
  const micro = Number(chromeTimestamp);
  if (!micro) return Math.floor(Date.now() / 1000);
  return Math.floor(micro / 1000000) - WEBKIT_EPOCH_DIFF_SECONDS;
}

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function normalizeUrl(url) {
  if (!NORMALIZE_URL) return url;
  try {
    const u = new URL(url);
    // Drop scheme (http/https treated the same), lowercase host,
    // strip trailing slash on bare paths, drop default ports.
    let host = u.hostname.toLowerCase();
    let p = u.pathname.replace(/\/$/, "");
    return `${host}${p}${u.search}`;
  } catch (e) {
    // Not a standard http(s) URL (e.g. chrome://, about:, javascript:) --
    // compare as-is.
    return url;
  }
}

function getExistingFirefoxUrls() {
  if (!fs.existsSync(FIREFOX_PLACES_SQLITE)) {
    console.error(`places.sqlite not found at: ${FIREFOX_PLACES_SQLITE}`);
    process.exit(1);
  }
  if (!fs.existsSync(SQLITE3_EXE)) {
    console.error(`sqlite3.exe not found at: ${SQLITE3_EXE}`);
    process.exit(1);
  }

  const query =
    "SELECT p.url FROM moz_bookmarks b JOIN moz_places p ON b.fk = p.id WHERE b.type = 1;";

  let output;
  try {
    // -readonly: never takes a write lock, safe to run with Firefox open.
    output = execFileSync(
      SQLITE3_EXE,
      ["-readonly", FIREFOX_PLACES_SQLITE, query],
      { encoding: "utf8", maxBuffer: 1024 * 1024 * 64 }
    );
  } catch (err) {
    console.error("Failed to read places.sqlite. If Firefox is open, try closing it and re-running.");
    console.error(err.message);
    process.exit(1);
  }

  const urls = new Set();
  for (const line of output.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (trimmed) urls.add(normalizeUrl(trimmed));
  }
  return urls;
}

function collectBraveBookmarks(node, folderPath, out) {
  if (node.type === "folder") {
    const childPath = [...folderPath, node.name];
    for (const child of node.children || []) {
      collectBraveBookmarks(child, childPath, out);
    }
  } else if (node.type === "url") {
    out.push({
      name: node.name,
      url: node.url,
      dateAdded: node.date_added,
      folderPath,
    });
  }
}

function buildFolderTree(bookmarks) {
  // Build a nested object tree keyed by folder path so we can emit
  // nested <DL> blocks that mirror Brave's structure.
  const root = { __items: [], __children: {} };
  for (const bm of bookmarks) {
    let cursor = root;
    for (const folderName of bm.folderPath) {
      if (!cursor.__children[folderName]) {
        cursor.__children[folderName] = { __items: [], __children: {} };
      }
      cursor = cursor.__children[folderName];
    }
    cursor.__items.push(bm);
  }
  return root;
}

function renderTree(node, depth) {
  const indent = "    ".repeat(depth);
  let out = "";

  for (const bm of node.__items) {
    const addDate = chromeTimeToUnixSeconds(bm.dateAdded);
    out += `${indent}<DT><A HREF="${escapeHtml(
      bm.url
    )}" ADD_DATE="${addDate}">${escapeHtml(bm.name)}</A>\n`;
  }

  for (const folderName of Object.keys(node.__children)) {
    const child = node.__children[folderName];
    const addDate = Math.floor(Date.now() / 1000);
    out += `${indent}<DT><H3 ADD_DATE="${addDate}">${escapeHtml(
      folderName
    )}</H3>\n`;
    out += `${indent}<DL><p>\n`;
    out += renderTree(child, depth + 1);
    out += `${indent}</DL><p>\n`;
  }

  return out;
}

function main() {
  if (!fs.existsSync(BRAVE_BOOKMARKS_PATH)) {
    console.error(`Brave bookmarks file not found at: ${BRAVE_BOOKMARKS_PATH}`);
    process.exit(1);
  }

  console.log("Reading existing Firefox bookmark URLs...");
  const existingUrls = getExistingFirefoxUrls();
  console.log(`  Found ${existingUrls.size} existing Firefox bookmark URLs.`);

  console.log("Reading Brave bookmarks...");
  const raw = fs.readFileSync(BRAVE_BOOKMARKS_PATH, "utf8");
  const data = JSON.parse(raw);
  const roots = data.roots || {};

  const allBrave = [];
  if (roots.bookmark_bar) {
    collectBraveBookmarks(roots.bookmark_bar, [], allBrave);
  }
  if (roots.other && roots.other.children && roots.other.children.length) {
    collectBraveBookmarks(roots.other, ["Brave - Other Bookmarks"], allBrave);
  }
  if (roots.synced && roots.synced.children && roots.synced.children.length) {
    collectBraveBookmarks(roots.synced, ["Brave - Synced Bookmarks"], allBrave);
  }
  console.log(`  Found ${allBrave.length} total Brave bookmarks.`);

  const seenInThisRun = new Set();
  const newOnes = allBrave.filter((bm) => {
    const key = normalizeUrl(bm.url);
    if (existingUrls.has(key)) return false;
    if (seenInThisRun.has(key)) return false; // de-dupe within Brave itself too
    seenInThisRun.add(key);
    return true;
  });

  console.log(`  ${newOnes.length} bookmarks are new (not already in Firefox).`);

  if (newOnes.length === 0) {
    console.log("Nothing to export -- Firefox already has all of these bookmarks.");
    return;
  }

  const tree = buildFolderTree(newOnes);
  const body = renderTree(tree, 1);

  const html = `<!DOCTYPE NETSCAPE-Bookmark-file-1>
<!-- This is an automatically generated file.
     It will be read and overwritten.
     DO NOT EDIT! -->
<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
<TITLE>Bookmarks</TITLE>
<H1>Bookmarks Menu</H1>

<DL><p>
${body}</DL><p>
`;

  fs.writeFileSync(OUTPUT_HTML_PATH, html, "utf8");
  console.log(`\nWrote ${newOnes.length} new bookmarks to: ${OUTPUT_HTML_PATH}`);
  console.log("Next: in Firefox, go to");
  console.log("  Bookmarks -> Manage Bookmarks -> Import and Backup -> Import Bookmarks from HTML...");
  console.log("and select this file.");
}

main();