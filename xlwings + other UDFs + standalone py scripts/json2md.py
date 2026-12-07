#!/usr/bin/env python3
"""
Convert a Claude chat JSON export to clean, readable Markdown.
Usage: python json_to_md.py input.json output.md
"""
import json
import sys
import re
from datetime import datetime, timezone


def fmt_time(ts: str) -> str:
    try:
        dt = datetime.fromisoformat(ts.replace("Z", "+00:00"))
        return dt.strftime("%Y-%m-%d %H:%M UTC")
    except Exception:
        return ts


def clean_text(text: str) -> str:
    # Normalise Windows line endings
    return text.replace("\r\n", "\n").strip()


def convert(json_path: str, md_path: str):
    with open(json_path, encoding="utf-8") as f:
        data = json.load(f)

    title = data.get("name", "Claude Chat Export")
    model = data.get("model", "")
    created = fmt_time(data.get("created_at", ""))
    updated = fmt_time(data.get("updated_at", ""))
    messages = data.get("chat_messages", [])

    # Sort by index to get conversation order
    messages.sort(key=lambda m: m.get("index", 0))

    lines = []
    lines.append(f"# {title}\n")
    lines.append(f"**Model:** {model}  ")
    lines.append(f"**Created:** {created}  ")
    lines.append(f"**Updated:** {updated}\n")
    lines.append("---\n")

    for msg in messages:
        sender = msg.get("sender", "unknown")
        ts = fmt_time(msg.get("created_at", ""))
        label = "👤 User" if sender == "human" else "🤖 Claude"

        lines.append(f"## {label}")
        lines.append(f"*{ts}*\n")

        # Attachments (pasted code / files)
        for att in msg.get("attachments", []):
            content = att.get("extracted_content", "").strip()
            fname = att.get("file_name", "")
            if content:
                header = f"**Attached file: {fname}**\n" if fname else ""
                lines.append(header + f"```\n{content}\n```\n")

        # Main content blocks
        for block in msg.get("content", []):
            if block.get("type") == "text":
                text = clean_text(block.get("text", ""))
                if text:
                    lines.append(text + "\n")

        lines.append("\n---\n")

    with open(md_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))

    print(f"Written: {md_path}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("Usage: python json_to_md.py input.json output.md")
        sys.exit(1)
    convert(sys.argv[1], sys.argv[2])