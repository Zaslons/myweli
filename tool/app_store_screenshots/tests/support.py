"""Shared by the tests: synthetic captures and a way to run the composer."""

from __future__ import annotations

import contextlib
import io
import json
import sys
import tempfile
from pathlib import Path
from unittest import mock

from PIL import Image, ImageDraw

import compose

TOOL = Path(__file__).resolve().parent.parent
PRO = TOOL / "screens.json"
CLIENT = TOOL / "screens-client.json"


def capture(seed: int, mode: str = "RGB", size: tuple[int, int] = compose.RAW_SIZE) -> Image.Image:
    """A stand-in for a simulator capture. Two seeds never give the same
    pixels: the composer refuses two frames made from one capture."""
    im = Image.new(mode, size, (250, 250, 250) if mode == "RGB" else (250, 250, 250, 255))
    d = ImageDraw.Draw(im)
    d.rectangle((60, 200 + 37 * seed, size[0] - 60, 520 + 37 * seed), fill=(30 + 20 * seed, 90, 160))
    d.rectangle((60, 1400, 400 + 50 * seed, 1500), fill=(20, 20, 20))
    return im


def screens_of(path: Path) -> list[dict]:
    return json.loads(path.read_text(encoding="utf-8"))["screens"]


class Run:
    """One run of `compose.py`: what it wrote, printed, and how it ended."""

    def __init__(self, out: Path, stdout: str, stderr: str, code: int):
        self.out, self.stdout, self.stderr, self.code = out, stdout, stderr, code

    def files(self) -> list[str]:
        return sorted(str(p.relative_to(self.out)) for p in self.out.rglob("*.png"))


@contextlib.contextmanager
def composed(screens: Path, captures: dict[str, Image.Image], *extra: str):
    """Run the composer on `captures` (file name → image) and yield the Run.
    A refusal (`die`) is not raised: it is `code == 1` and `stderr`."""
    with tempfile.TemporaryDirectory() as tmp:
        raw, out = Path(tmp) / "raw", Path(tmp) / "out"
        raw.mkdir()
        for name, im in captures.items():
            im.save(raw / name, "PNG")
        argv = ["compose.py", "--screens", str(screens), "--raw", str(raw), "--out", str(out), *extra]
        so, se, code = io.StringIO(), io.StringIO(), 0
        with mock.patch.object(sys, "argv", argv), \
                contextlib.redirect_stdout(so), contextlib.redirect_stderr(se):
            try:
                compose.main()
            except SystemExit as e:
                code = e.code
        yield Run(out, so.getvalue(), se.getvalue(), code)


@contextlib.contextmanager
def dies(test, containing: str, code: int = 1):
    """The block must end the program with `code` and say `containing`."""
    se = io.StringIO()
    with contextlib.redirect_stderr(se), test.assertRaises(SystemExit) as cm:
        yield
    test.assertEqual(cm.exception.code, code, se.getvalue())
    test.assertIn(containing, se.getvalue())


def captures_for(screens: Path) -> dict[str, Image.Image]:
    """One distinct synthetic capture for every frame of a screens file."""
    return {sc["raw"]: capture(i) for i, sc in enumerate(screens_of(screens))}


@contextlib.contextmanager
def screens_file(book: dict):
    """A screens file written for one test."""
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp) / "screens-test.json"
        p.write_text(json.dumps(book, ensure_ascii=False), encoding="utf-8")
        yield p


def one_frame(**changes) -> dict:
    """A one-frame screens file, as a dict, with `changes` laid over the frame."""
    frame = {"id": "01", "name": "essai", "raw": "essai.png",
             "headline": ["Un titre,", "sur deux lignes."], "subline": ["Une ligne,", "puis une autre."]}
    frame.update(changes)
    return {"screens": [frame]}
