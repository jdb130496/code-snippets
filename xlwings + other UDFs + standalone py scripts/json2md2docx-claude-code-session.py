import json, sys, os, subprocess

def esc(s):
    return s

def render_content(content):
    out = []
    if isinstance(content, str):
        out.append(content)
    elif isinstance(content, list):
        for block in content:
            if not isinstance(block, dict):
                out.append(str(block))
                continue
            t = block.get("type")
            if t == "text":
                out.append(block.get("text", ""))
            elif t == "tool_use":
                name = block.get("name", "tool")
                inp = block.get("input", {})
                try:
                    inp_s = json.dumps(inp, indent=2, ensure_ascii=False)
                except Exception:
                    inp_s = str(inp)
                out.append(f"\n**Tool call: `{name}`**\n\n```json\n{inp_s}\n```\n")
            elif t == "tool_result":
                c = block.get("content", "")
                if isinstance(c, list):
                    parts = []
                    for cc in c:
                        if isinstance(cc, dict) and cc.get("type") == "text":
                            parts.append(cc.get("text", ""))
                        else:
                            parts.append(str(cc))
                    c = "\n".join(parts)
                c = str(c)
                if len(c) > 3000:
                    c = c[:3000] + "\n... [truncated]"
                out.append(f"\n**Tool result:**\n\n```\n{c}\n```\n")
            elif t == "thinking":
                th = block.get("thinking", "")
                out.append(f"\n*[thinking]* {th}\n")
            else:
                out.append(json.dumps(block, ensure_ascii=False)[:1000])
    else:
        out.append(str(content))
    return "\n".join(out)

def main(in_path, out_path):
    lines_out = []
    lines_out.append("# Claude Code Session Transcript\n")
    with open(in_path, "r", encoding="utf-8") as f:
        for lineno, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            t = obj.get("type")
            if t not in ("user", "assistant"):
                continue
            msg = obj.get("message", {})
            role = msg.get("role", t)
            content = msg.get("content", "")
            ts = obj.get("timestamp", "")
            is_meta = obj.get("isMeta", False)
            rendered = render_content(content)
            if not rendered.strip():
                continue
            header = f"## {role.capitalize()}"
            if ts:
                header += f"  _{ts}_"
            if is_meta:
                header += "  (meta)"
            lines_out.append(header + "\n")
            lines_out.append(rendered + "\n")
            lines_out.append("\n---\n")
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines_out))

if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python3 jsonl_to_md.py <input.jsonl> [output.md] [output.docx]")
        sys.exit(1)

    in_path = sys.argv[1]
    base = os.path.splitext(in_path)[0]
    out_md = sys.argv[2] if len(sys.argv) > 2 else base + ".md"
    out_docx = sys.argv[3] if len(sys.argv) > 3 else os.path.splitext(out_md)[0] + ".docx"

    main(in_path, out_md)
    print(f"Wrote Markdown: {out_md}")

    try:
        subprocess.run(["pandoc", out_md, "-o", out_docx, "--standalone"], check=True)
        print(f"Wrote DOCX: {out_docx}")
    except FileNotFoundError:
        print("pandoc not found; install it to generate the .docx (e.g. apt-get install pandoc).")
    except subprocess.CalledProcessError as e:
        print(f"pandoc failed: {e}")