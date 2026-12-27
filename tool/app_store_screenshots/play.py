"""What Google Play's images need to know of each app.

`play_screenshots.py` (the phone screenshots and the store icon) and
`feature_graphic.py` (the banner) take `--app pro` or `--app client`, and read
the rest here. The frames themselves, their captions and their masks stay in
the App Store's screens files: the two stores show one product.

Specs: docs/design/play-store-forms.md §1.2, §1.3 (MyWeli Pro) and §8.1
(MyWeli, the client app).
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import NamedTuple

import compose as c

ICONS = c.ROOT / "mobile/ios/Runner/Assets.xcassets"


class App(NamedTuple):
    screens: Path        # the App Store's frames: captures, captions, masks
    icon: Path           # the app's own 1024 icon, scaled down for Play
    banner_frame: str    # the frame whose capture is on the banner
    title: str           # the banner's two texts
    subline: list[str]


APPS = {
    "pro": App(
        screens=c.HERE / "screens.json",
        icon=ICONS / "AppIcon-pro.appiconset/Icon-1024.png",
        banner_frame="01",  # « Ma journée », the agenda, the app's first screen
        title="MyWeli Pro",
        subline=["L’agenda, la clientèle et les", "réservations de votre salon."],
    ),
    "client": App(
        screens=c.HERE / "screens-client.json",
        icon=ICONS / "AppIcon.appiconset/Icon-1024.png",
        banner_frame="01",  # « Accueil »
        title="MyWeli",
        subline=["Réservez votre salon de beauté", "à Abidjan, sans appel."],
    ),
}


def arguments(doc: str) -> tuple[str, App, argparse.Namespace]:
    """The command line the two tools share. MyWeli Pro is the default: the
    commands written before the client app had images keep their meaning."""
    ap = argparse.ArgumentParser(description=doc.split("\n\n")[0])
    ap.add_argument("--app", choices=sorted(APPS), default="pro")
    ap.add_argument("--raw", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args()
    for f in (c.POPPINS, c.INTER, c.MARK_SVG):
        if not f.exists():
            c.die(f"missing {f}")
    return a.app, APPS[a.app], a


def frames_of(name: str, app: App) -> list[dict]:
    """The app's frames. The screens file says whose it is (no "prefix" is
    Pro's, as in compose.py): one app's frames never go out as the other's."""
    book = json.loads(app.screens.read_text(encoding="utf-8"))
    prefix = book.get("prefix", "pro")
    if prefix != name:
        c.die(f'{app.screens.name} is « {prefix} »\'s file, not « {name} »\'s')
    return book["screens"]
