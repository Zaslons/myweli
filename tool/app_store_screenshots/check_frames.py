#!/usr/bin/env python3
"""Read the screenshots and say what must not be in them.

Guard G4 of docs/design/consumer-app-store-screenshots.md (§11). The
system's text recognition reads every capture and every composed frame, and
each image is judged against its screens file:

  never   a string of "never" (an address, the review account's name, a
          sign-in or error screen, a sample salon…) or a phone number.
          A string of its "lines" is looked for in one line at a time: a
          seeded salon's whole address, which place names read one under
          the other on the map must not make;
  always  the simulator's clock. The status bar is set to 9:41, and a phone
          in French prints the hour on two digits: « 09:41 » is what is in
          the picture, and « 9:41 » is not found in it (seen on 2026-12-25);
  labels  the frame's own labels: the screen is the one its caption is for;
  salons  the salon a frame is taken on, where its name is in frame: the
          screen shows the salon that was meant, and not another one;
  addresses  that salon's address, on a frame that shows the address and
          not the name: on « Rendez-vous », with both buttons in view, the
          name is above the frame (seen the same day). It is read in one
          line: two lines of another salon's page can end and begin like it;
  caption on a composed frame, its own caption, as a control: a reader that
          cannot read the caption it was given proves nothing by finding
          nothing.

    python3 tool/app_store_screenshots/check_frames.py \\
        --raw build/app-store/client/raw --frames build/app-store/client \\
        [--json build/app-store/client/read.json]

Exit 0: nothing found. Exit 1: findings, one per line; an image missing; a
capture the composer would refuse. Exit 2: the reader could not be built or
run.

Why the captures too. A composed frame shows its capture at about three
quarters of its size, under rounded corners. Tried by hand on 2026-12-23,
the reader missed there, in one size or in both, text of 18 and 24 px, text
cut by a corner, and white text over a photo — and read every one of them
in the capture itself. So each capture is read as the composer will use it
(its masks painted), and the composed frames are read as well: they are
what is uploaded.

What this cannot see. It is text recognition: it reads no face and no logo,
and it can still miss text. tests/test_reader.py plants each forbidden
string and requires it to be found. A red here means « look »; a green
never replaces looking at the picture. macOS only (the Vision framework),
with the Xcode command-line tools.

A rule here is only as good as what the app really draws. Two of them could
not hold on a real capture, and nothing said so until the dry run of
2026-12-25: every test then built its page from the rule itself.
tests/fixtures/ keeps what was read that day, and the rules are tried on it.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
import unicodedata
from pathlib import Path

import compose

HERE = Path(__file__).resolve().parent
SWIFT = HERE / "swift" / "ReadText.swift"
BIN = HERE / "build" / "bin"


def die(msg: str) -> None:
    print(f"check_frames: {msg}", file=sys.stderr)
    sys.exit(2)


def fold(text: str) -> str:
    """Lower case, no accents, single spaces."""
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    return re.sub(r"\s+", " ", text).strip().lower()


def words(text: str) -> str:
    """Text as it is compared: its words, folded, with single spaces between
    and around them. Recognition drops an accent, a final full stop or the
    space before « : » from one size to the other (seen on our own captions);
    none of that should hide a word, or fail to find one."""
    return " " + " ".join(re.findall(r"[a-z0-9]+", fold(text))) + " "


def has(haystack: str, needle: str) -> bool:
    """Whether `needle` is read in `haystack`: its words, in order, whole at
    both ends. A space the reader dropped between two of them is forgiven
    (« APIKEY REQUIRED », read on a capture on 2026-12-23); a letter it got
    wrong is not. What has no word in it (« @ ») is looked for as it is."""
    parts = re.findall(r"[a-z0-9]+", fold(needle))
    if not parts:
        return fold(needle) in fold(haystack)
    pattern = r"(?<![a-z0-9])" + " ?".join(parts) + r"(?![a-z0-9])"
    return re.search(pattern, words(haystack)) is not None


def reader() -> Path:
    """The compiled helper. Its name carries a hash of its source, so a stale
    binary is never run."""
    digest = hashlib.sha256(SWIFT.read_bytes()).hexdigest()[:12]
    out = BIN / f"readtext-{digest}"
    if not out.exists():
        BIN.mkdir(parents=True, exist_ok=True)
        for old in BIN.glob("readtext-*"):
            old.unlink()
        r = subprocess.run(["xcrun", "swiftc", "-O", "-parse-as-library", str(SWIFT), "-o", str(out)],
                           capture_output=True, text=True)
        if r.returncode != 0 or not out.exists():
            die(f"cannot compile the text reader:\n{r.stderr.strip()}")
    return out


def read(paths: list[Path]) -> dict[str, dict]:
    """What the system reads in each image: {path: {width, height, lines}}."""
    r = subprocess.run([str(reader()), *map(str, paths)], capture_output=True, text=True)
    if r.returncode != 0:
        die(f"the text reader failed: {r.stderr.strip() or r.stdout.strip()}")
    return {f["file"]: f for f in json.loads(r.stdout)}


def zones(page: dict) -> tuple[list[str], list[str]]:
    """The lines read above the capture (the mark and the caption) and those
    read in it. The capture's card starts at the layout's `card_top`."""
    s = page["width"] / 1320
    card_top = compose.L["card_top"] * s
    caption, capture = [], []
    for line in page["lines"]:
        _, y, _, h = line["box"]
        top = (1 - (y + h)) * page["height"]  # Vision counts from the bottom
        (capture if top + h * page["height"] / 2 >= card_top else caption).append(line["text"])
    return caption, capture


def expected(screen: dict, capture: list[str], book: dict) -> list[str]:
    """What a capture must show and does not: the clock, the frame's labels,
    and the name or the address of the salon it is taken on."""
    inside, found = " ".join(capture), []
    for text in book.get("always", []):
        if not has(inside, text):
            found.append(f"« {text} » is not read in the capture")
    for label in screen.get("labels", []):
        if not has(inside, label["text"]):
            found.append(f"the label « {label['text']} » is not read in the capture")
    for salon in screen.get("salons", []):
        if not has(inside, salon):
            found.append(f"the salon « {salon} » is not read in the capture")
    for address in screen.get("addresses", []):
        # In one line. The app draws the address, then « commune, ville »
        # under it when the address does not name the commune: read across
        # lines, « Rue du Canal, Zone 4 » over « Marcory, Abidjan » would
        # be another salon passing for the one at « Zone 4, Marcory ».
        if not any(has(line, address) for line in capture):
            found.append(f"the salon's address « {address} » is not read in the capture")
    return found


def forbidden(lines: list[str], book: dict) -> list[str]:
    """What is read and must never be in frame."""
    never, everything, found = book.get("never", {}), " ".join(lines), []
    for item in never.get("text", []):
        if has(everything, item["text"]):
            found.append(f"« {item['text']} » is read ({item['why']})")
    for item in never.get("lines", []):
        # In one line at a time. Looked for across lines, « Zone 4 »,
        # « Marcory » and « Abidjan » read one under the other on the map
        # would make an address that is in no line of the picture.
        if any(has(text, item["text"]) for text in lines):
            found.append(f"« {item['text']} » is read ({item['why']})")
    for salon in never.get("salons", []):
        if has(everything, salon):
            found.append(f"« {salon} » is read (a sample or seeded salon)")
    for text in lines:
        # One finding for one line: an international number also ends like a
        # local one, and saying it twice hides how many numbers there are.
        for pattern in never.get("patterns", []):
            m = re.search(pattern["regex"], text)
            if m:
                found.append(f"« {m.group(0).strip()} » is read ({pattern['why']})")
                break
    return found


def judge(screen: dict, page: dict, book: dict) -> list[str]:
    """Everything wrong with one composed frame, as sentences."""
    caption, capture = zones(page)
    above, found = " ".join(caption), []
    # The control first: the reader must read what we know is there.
    for line in screen["headline"] + screen["subline"]:
        if not has(above, line):
            found.append(f"the reader did not read the frame's own caption (« {line} »): "
                         "its silence about the rest proves nothing")
    return found + expected(screen, capture, book) + forbidden(caption + capture, book)


def judge_capture(screen: dict, page: dict, book: dict) -> list[str]:
    """Everything wrong with one capture, read at its full size. Its control
    is the clock and the labels: a reader that read nothing is red on both."""
    lines = [line["text"] for line in page["lines"]]
    return expected(screen, lines, book) + forbidden(lines, book)


def frames_of(book: dict, folder: Path) -> list[tuple[dict, str, Path]]:
    """Every (screen, size, file) the set must hold."""
    prefix = book.get("prefix", "pro")
    return [(sc, f"{w}x{h}", folder / f"{w}x{h}" / f"{prefix}-{sc['id']}-{sc['name']}.png")
            for sc in book["screens"] for (w, h) in compose.OUTPUTS.values()]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--raw", type=Path, required=True, help="the captures' folder (the composer's --raw)")
    ap.add_argument("--frames", type=Path, required=True, help="the composer's --out folder")
    ap.add_argument("--screens", type=Path, default=HERE / "screens-client.json")
    ap.add_argument("--json", type=Path, help="also write everything that was read, for the record")
    a = ap.parse_args()

    book = json.loads(a.screens.read_text(encoding="utf-8"))
    composed = frames_of(book, a.frames)
    captures = [(sc, a.raw / sc["raw"]) for sc in book["screens"]]
    missing = [str(p) for _, p in captures if not p.exists()] + [str(p) for _, _, p in composed if not p.exists()]
    if missing:
        print("check_frames: missing " + ", ".join(missing), file=sys.stderr)
        sys.exit(1)

    # (what it is called, the file that is read, how it is judged)
    todo: list[tuple[str, Path, object]] = []
    with tempfile.TemporaryDirectory() as tmp:
        colours = compose.tokens()
        for sc, src in captures:
            # The capture as the composer will use it: checked, its masks painted.
            as_used = Path(tmp) / sc["raw"]
            compose.raw_card(src, sc.get("masks", []), colours).save(as_used, "PNG")
            todo.append((f"raw/{sc['raw']}", as_used, lambda page, sc=sc: judge_capture(sc, page, book)))
        for sc, size, path in composed:
            todo.append((f"{size}/{path.name}", path, lambda page, sc=sc: judge(sc, page, book)))
        pages = read([path for _, path, _ in todo])

    if a.json:
        record = {name: pages.get(str(path)) for name, path, _ in todo}
        a.json.write_text(json.dumps(record, ensure_ascii=False, indent=1), encoding="utf-8")

    bad = 0
    for name, path, judged in todo:
        page = pages.get(str(path))
        findings = ["the reader gave nothing for this file"] if page is None else judged(page)
        bad += bool(findings)
        print(f"{'RED  ' if findings else 'green'} {name}"
              + ("" if page is None else f"  ({len(page['lines'])} lines read)"))
        for f in findings:
            print(f"        {f}")
    print(f"{len(todo) - bad} of {len(todo)} images green. A green is not a look at the picture.")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
