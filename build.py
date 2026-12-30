"""Puts the faces and voices into src/game.html and writes the finished game to index.html.

Run from anywhere:  python3 build.py
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent
page = (ROOT / "src/game.html").read_text(encoding="utf-8")
for name, file in (("FACES", "faces.json"), ("VOX", "voices.json")):
    slot = f"/*{name}*/{{}}"
    if page.count(slot) != 1:
        raise SystemExit(f"src/game.html should contain {slot} exactly once")
    page = page.replace(slot, (ROOT / "src" / file).read_text(encoding="utf-8"))
(ROOT / "index.html").write_text(page, encoding="utf-8")
print(f"index.html written ({len(page) // 1024} KB)")
