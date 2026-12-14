#!/usr/bin/env python3
"""Generate the full-text search index from chapter HTML, with no dependencies."""
import json
import re
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[1]
CATEGORIES = ("Cloud", "Backend", "Frontend", "General")
VOID = {"area","base","br","col","embed","hr","img","input","link","meta","param","source","track","wbr"}
HEADINGS = {"h1","h2","h3","h4","h5","h6"}
SKIP = {"script","style","nav","footer","noscript","dialog"}

def clean(parts):
    return re.sub(r"\s+", " ", " ".join(parts)).strip()

class ChapterParser(HTMLParser):
    def __init__(self, path):
        super().__init__(convert_charrefs=True)
        self.path = path
        self.stack = []
        self.category = ""
        self.chapter = ""
        self.entries = []
        self.heading_parts = []
        self.body_parts = []
        self.anchor = ""
        self.in_heading = False
        self.current_heading = False

    def inside_main(self):
        return any(t == "main" for t, _, _ in self.stack)

    def ignored(self):
        return any(skip for _, _, skip in self.stack)

    def flush(self):
        if not self.current_heading:
            return
        heading = clean(self.heading_parts)
        if heading:
            url = self.path.name + ("#" + quote(self.anchor, safe="-_.:") if self.anchor else "")
            self.entries.append({"heading": heading, "url": url, "text": clean(self.body_parts)})
        self.heading_parts, self.body_parts = [], []
        self.current_heading = False

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        ident = attrs.get("id") or ""
        if tag == "meta" and attrs.get("name") == "kb-category":
            self.category = attrs.get("content") or ""
        skip = tag in SKIP or "toplinks" in (attrs.get("class") or "").split()
        if self.inside_main() and not self.ignored() and not skip and tag in HEADINGS:
            self.flush()
            self.current_heading = self.in_heading = True
            self.anchor = ident or next(
                (i for t, i, _ in reversed(self.stack) if t in ("section", "article") and i), ""
            )
        if tag not in VOID:
            self.stack.append((tag, ident, skip))

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        if tag not in VOID:
            self.handle_endtag(tag)

    def handle_endtag(self, tag):
        if tag in HEADINGS and self.in_heading and self.inside_main() and not self.ignored():
            if tag == "h1" and not self.chapter:
                self.chapter = clean(self.heading_parts)
            self.in_heading = False
        if tag == "main":
            self.flush()
        for i in range(len(self.stack)-1, -1, -1):
            if self.stack[i][0] == tag:
                del self.stack[i:]
                break

    def handle_data(self, data):
        if not self.inside_main() or self.ignored() or not self.current_heading:
            return
        (self.heading_parts if self.in_heading else self.body_parts).append(data)

def build():
    entries = []
    chapters = 0
    for path in sorted(ROOT.glob("*.html")):
        if path.name == "index.html":
            continue
        parser = ChapterParser(path)
        parser.feed(path.read_text(encoding="utf-8"))
        parser.close()
        parser.flush()
        if parser.category not in CATEGORIES or not parser.chapter or not parser.entries:
            raise SystemExit(f"Cannot index {path.name}: missing kb-category, h1 or content")
        for entry in parser.entries:
            entry["category"] = parser.category
            entry["chapter"] = parser.chapter
            entries.append(entry)
        chapters += 1
    if not chapters or not entries or not any(e["text"] for e in entries):
        raise SystemExit("Empty search index")
    output = ROOT / "search-index.json"
    payload = {"version":1,"chapters":chapters,"entries":entries}
    output.write_text(json.dumps(payload,ensure_ascii=False,separators=(",",":"))+"\n",encoding="utf-8")
    print(f"Indexed {chapters} chapters, {len(entries)} headings, {output.stat().st_size} bytes")

if __name__ == "__main__":
    build()
