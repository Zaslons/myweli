"""Google Play's images, for the two apps, on synthetic captures
(docs/design/client-android-play-release.md §3).

    cd tool/app_store_screenshots && python3 -m unittest tests.test_play

What this cannot see: whether the captures are the approved ones, and whether
an image is any good. The checksums are compared by hand, and the owner looks
at every image before it is uploaded.
"""

from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image, ImageChops

import compose
import feature_graphic
import play
import play_screenshots
from tests.support import CLIENT, PRO, TOOL, Run, capture, captures_for, dies

ICONS = TOOL.parents[1] / "mobile/ios/Runner/Assets.xcassets"

# Written here, not read from the screens files: these are the names sent.
PRO_NAMES = ["01-agenda", "02-apercu", "03-accueil", "04-reservation", "05-client",
             "06-prestations", "07-disponibilite", "08-revenus"]
CLIENT_NAMES = ["01-accueil", "02-salon", "03-reserver", "04-mes-rendez-vous",
                "05-rendez-vous", "06-carte"]

STATUS_BAR = (255, 0, 0)  # no token of the app is this red


def with_status_bar(im: Image.Image) -> Image.Image:
    """The capture with its status bar painted red, to look for afterwards."""
    im.paste(STATUS_BAR, (0, 0, im.width, 150))
    return im


def reddish(im: Image.Image) -> bool:
    """Is any of the status bar left, resized and smoothed as it may be?"""
    r, g, b = im.convert("RGB").split()
    others = ImageChops.lighter(g, b)
    return ImageChops.subtract(r, others).getextrema()[1] > 200


@contextlib.contextmanager
def ran(tool, captures: dict[str, Image.Image], *args: str):
    with tempfile.TemporaryDirectory() as tmp:
        raw, out = Path(tmp) / "raw", Path(tmp) / "out"
        raw.mkdir()
        for name, im in captures.items():
            im.save(raw / name, "PNG")
        argv = [tool.__name__, *args, "--raw", str(raw), "--out", str(out)]
        so, se, code = io.StringIO(), io.StringIO(), 0
        with mock.patch.object(sys, "argv", argv), \
                mock.patch.object(compose, "L", dict(compose.L)), \
                contextlib.redirect_stdout(so), contextlib.redirect_stderr(se):
            try:
                tool.main()
            except SystemExit as e:
                code = e.code
        yield Run(out, so.getvalue(), se.getvalue(), code)


class Screenshots(unittest.TestCase):
    def check(self, screens: Path, names: list[str], icon: str, *args: str):
        captures = {n: with_status_bar(im) for n, im in captures_for(screens).items()}
        with ran(play_screenshots, captures, *args) as run:
            self.assertEqual(run.code, 0, run.stderr)
            self.assertEqual(run.files(), sorted(
                [f"1080x1920/{n}.png" for n in names] + ["icon-512.png", "overview-play.png"]))
            for n in names:
                with Image.open(run.out / "1080x1920" / f"{n}.png") as im:
                    self.assertEqual((im.size, im.mode), ((1080, 1920), "RGB"), n)
                    self.assertFalse(reddish(im), f"{n}: the iPhone's status bar is on it")
            with Image.open(run.out / "icon-512.png") as im, \
                    Image.open(ICONS / icon / "Icon-1024.png") as src:
                self.assertEqual((im.size, im.mode), ((512, 512), "RGBA"))
                self.assertEqual(im.getchannel("A").getextrema(), (255, 255))
                want = src.convert("RGB").resize((512, 512), Image.LANCZOS)
                self.assertIsNone(ImageChops.difference(im.convert("RGB"), want).getbbox(),
                                  f"the icon is not {icon}'s")

    def test_the_client_app_has_its_six_frames_and_its_own_icon(self):
        self.check(CLIENT, [f"client-{n}" for n in CLIENT_NAMES], "AppIcon.appiconset",
                   "--app", "client")

    def test_pro_has_its_eight_frames_and_its_own_icon(self):
        self.check(PRO, [f"pro-{n}" for n in PRO_NAMES], "AppIcon-pro.appiconset", "--app", "pro")

    def test_no_app_named_is_pro_as_the_written_commands_say(self):
        self.check(PRO, [f"pro-{n}" for n in PRO_NAMES], "AppIcon-pro.appiconset")

    def refused_icon(self, containing: str, icon: Path):
        app = play.APPS["client"]._replace(icon=icon)
        with mock.patch.dict(play.APPS, {"client": app}), \
                ran(play_screenshots, captures_for(CLIENT), "--app", "client") as run:
            self.assertEqual(run.code, 1)
            self.assertIn(containing, run.stderr)

    def test_an_icon_of_another_size_is_refused(self):
        self.refused_icon("expected 1024×1024", ICONS / "AppIcon.appiconset/Icon-180.png")

    def test_an_icon_that_is_not_opaque_is_refused(self):
        real = Image.Image.putalpha
        with mock.patch.object(Image.Image, "putalpha", lambda im, _: real(im, 254)):
            self.refused_icon("refusing it", ICONS / "AppIcon.appiconset/Icon-1024.png")

    def test_the_two_icons_are_not_the_same_picture(self):
        # Without this, the two checks above could pass on one icon.
        a, b = (Image.open(ICONS / d / "Icon-1024.png").convert("RGB")
                for d in ("AppIcon.appiconset", "AppIcon-pro.appiconset"))
        self.assertIsNotNone(ImageChops.difference(a, b).getbbox())


class Banner(unittest.TestCase):
    def banner(self, screens: Path, *args: str) -> tuple[Image.Image, list[str]]:
        """The banner, and the texts drawn on it, in order."""
        said: list[str] = []
        real = feature_graphic.ImageDraw.ImageDraw.text

        def text(draw, xy, words, *a, **k):
            said.append(words)
            return real(draw, xy, words, *a, **k)

        captures = {n: with_status_bar(im) for n, im in captures_for(screens).items()}
        with mock.patch.object(feature_graphic.ImageDraw.ImageDraw, "text", text), \
                ran(feature_graphic, captures, *args) as run:
            self.assertEqual(run.code, 0, run.stderr)
            self.assertEqual(run.files(), ["feature-graphic-1024x500.png"])
            with Image.open(run.out / "feature-graphic-1024x500.png") as im:
                self.assertEqual((im.size, im.mode), ((1024, 500), "RGB"))
                self.assertFalse(reddish(im), "the iPhone's status bar is on it")
                return im.copy(), said

    def test_the_client_app_s_banner_says_what_the_owner_approved(self):
        _, said = self.banner(CLIENT, "--app", "client")
        self.assertEqual(said, ["MyWeli", "Réservez votre salon de beauté", "à Abidjan, sans appel."])

    def test_pro_s_banner_is_the_one_online(self):
        for args in ((), ("--app", "pro")):
            _, said = self.banner(PRO, *args)
            self.assertEqual(said, ["MyWeli Pro", "L’agenda, la clientèle et les",
                                    "réservations de votre salon."])

    def test_the_picture_is_the_first_frame_s_capture(self):
        # captures_for gives frame 01 the seed 0: its block starts 50 px under
        # the status bar, in seed 0's colour.
        im, _ = self.banner(CLIENT, "--app", "client")
        self.assertEqual(im.getpixel((800, 54 + 40)), (30, 90, 160))

    def test_a_text_wider_than_its_column_is_refused(self):
        app = play.APPS["client"]._replace(subline=["Réservez votre salon de beauté préféré à Abidjan"])
        with dies(self, "wider than the 470px column"):
            feature_graphic.compose_banner(app, capture(0), compose.tokens())


class WhoseFrames(unittest.TestCase):
    def test_one_app_s_file_is_refused_for_the_other(self):
        for name, screens in (("client", PRO), ("pro", CLIENT)):
            app = play.APPS[name]._replace(screens=screens)
            for tool in (play_screenshots, feature_graphic):
                with self.subTest(app=name, tool=tool.__name__), \
                        mock.patch.dict(play.APPS, {name: app}), \
                        ran(tool, captures_for(screens), "--app", name) as run:
                    self.assertEqual(run.code, 1)
                    self.assertIn(f"not « {name} »'s", run.stderr)
                    self.assertEqual(run.files(), [])

    def test_an_app_that_does_not_exist_is_refused(self):
        for tool in (play_screenshots, feature_graphic):
            with ran(tool, {}, "--app", "autre") as run:
                self.assertEqual(run.code, 2)
                self.assertIn("invalid choice", run.stderr)

    def test_a_banner_frame_that_is_not_in_the_file_is_refused(self):
        app = play.APPS["client"]._replace(banner_frame="09")
        with mock.patch.dict(play.APPS, {"client": app}), \
                ran(feature_graphic, captures_for(CLIENT), "--app", "client") as run:
            self.assertEqual(run.code, 1)
            self.assertIn("no screen 09 in screens-client.json", run.stderr)

    def test_a_font_that_is_not_there(self):
        with mock.patch.object(compose, "POPPINS", Path("/nowhere/Poppins-Medium.ttf")), \
                ran(play_screenshots, {}, "--app", "client") as run:
            self.assertEqual(run.code, 1)
            self.assertIn("missing /nowhere/Poppins-Medium.ttf", run.stderr)


if __name__ == "__main__":
    unittest.main()
