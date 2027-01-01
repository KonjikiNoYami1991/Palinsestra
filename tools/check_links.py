#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
"""Checks the links between the project's Markdown pages: files and headings, without a network.
It also checks that every guide exists in both languages and links the other one.

    python3 tools/check_links.py          # prints only what is wrong
    python3 tools/check_links.py --fix    # also corrects headings that differ only in invisible characters
"""
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parent.parent
BLOB = "https://github.com/KonjikiNoYami1991/Palinsestra/blob/main/"
LINK = re.compile(r"(?<=\]\()[^)\s]+(?=\))|(?<=href=\")[^\"]+(?=\")|(?<=src=\")[^\"]+(?=\")")


def prose(text):
    """The text without code, where the line numbers stay the same."""
    text = re.sub(r"^( *)(```|~~~).*?^ *\2", lambda m: "\n" * m[0].count("\n"), text, flags=re.M | re.S)
    return re.sub(r"`[^`\n]*`", lambda m: " " * len(m[0]), text)


def anchors(path):
    """The anchors GitHub gives the headings of a page."""
    text, seen, out = path.read_text(encoding="utf-8"), {}, set()
    text = re.sub(r"^( *)(```|~~~).*?^ *\2", "", text, flags=re.M | re.S)
    out.update(re.findall(r"(?:id|name)=\"([^\"]+)\"", text))
    for title in re.findall(r"^#{1,6} +(.+?)(?: +#+)?$", text, re.M):
        title = re.sub(r"<[^>]+>", "", re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", title)).replace("`", "")
        slug = re.sub(r"[^\w\- \ufe0f\u200d]", "", title.replace("*", "").strip().lower()).replace(" ", "-")
        count = seen.get(slug, 0)
        seen[slug] = count + 1
        out.add(f"{slug}-{count}" if count else slug)
    return out


def plain(anchor):
    return re.sub("[\ufe0f\u200d]", "", anchor)


def main():
    fix, wrong, known = "--fix" in sys.argv, [], {}
    files = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "*.md"], cwd=ROOT, capture_output=True, text=True, check=True)
    pages = [ROOT / f for f in files.stdout.splitlines()]
    for page in pages:
        original = page.read_text(encoding="utf-8")
        text, repairs = prose(original), {}
        for found in LINK.finditer(text):
            link = found[0]
            where = f"{page.relative_to(ROOT)}:{text.count(chr(10), 0, found.start()) + 1}"
            if link.startswith(BLOB):
                file, _, anchor = link[len(BLOB) :].partition("#")
                target = ROOT / unquote(file)
            elif re.match(r"[a-z][a-z0-9+.-]*:", link, re.I):
                continue
            else:
                file, _, anchor = link.partition("#")
                target = (page.parent / unquote(file)).resolve() if file else page
            if not target.exists():
                wrong.append(f"{where}: {link}: the file does not exist")
                continue
            if not anchor or target.suffix != ".md":
                continue
            have = known.setdefault(target, anchors(target))
            anchor = unquote(anchor)
            if anchor in have:
                continue
            near = [a for a in have if plain(a) == plain(anchor)]
            if len(near) == 1 and fix:
                repairs[link] = link.partition("#")[0] + "#" + near[0]
            else:
                wrong.append(f"{where}: {link}: no such heading" + (" (--fix corrects it)" if near else ""))
        for old, new in repairs.items():
            for before, after in (("](", ")"), ('"', '"')):
                original = original.replace(before + old + after, before + new + after)
        if repairs:
            page.write_text(original, encoding="utf-8")
            print(f"{page.relative_to(ROOT)}: {len(repairs)} links corrected")
    guides = ROOT / "docs/guide"
    linked = set()
    for page in sorted(guides.glob("*.md")):
        if page.name.startswith("README"):
            continue
        other = re.search(r"\]\((en/[a-z-]+\.md)\)", page.read_text(encoding="utf-8")[:600])
        if not other or not (guides / other[1]).exists():
            wrong.append(f"docs/guide/{page.name}: no link to the English guide at the top")
            continue
        linked.add(other[1])
        if f"](../{page.name})" not in (guides / other[1]).read_text(encoding="utf-8")[:600]:
            wrong.append(f"docs/guide/{other[1]}: no link to the Italian guide at the top")
    for page in sorted((guides / "en").glob("*.md")):
        if f"en/{page.name}" not in linked:
            wrong.append(f"docs/guide/en/{page.name}: no Italian guide links it")
    print("\n".join(wrong) if wrong else f"links ok ({len(pages)} pages)")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
