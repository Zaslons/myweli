"""The composer on synthetic captures (docs/design/consumer-app-store-
screenshots.md §11, G2 and G3): the file names come from the screens file,
MyWeli Pro's do not move, and every refusal still refuses.

    cd tool/app_store_screenshots && python3 -m unittest discover -s tests -t .

Needs Pillow and `rsvg-convert` (the brand mark is an SVG). Not run by CI:
no workflow runs the Python tools. tests/mutations.py watches each check
fail.
"""

from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image

import compose
from tests.support import (CLIENT, PRO, capture, captures_for, composed, dies, one_frame,
                           screens_file, screens_of)

# The eight names uploaded to App Store Connect on 2026-10-13
# (docs/design/app-store-forms.md §13.1). They are written here, not read
# from screens.json: a rename there must turn this red.
PRO_NAMES = ["pro-01-agenda.png", "pro-02-apercu.png", "pro-03-accueil.png",
             "pro-04-reservation.png", "pro-05-client.png", "pro-06-prestations.png",
             "pro-07-disponibilite.png", "pro-08-revenus.png"]

CLIENT_NAMES = ["client-01-accueil.png", "client-02-salon.png", "client-03-reserver.png",
                "client-04-mes-rendez-vous.png", "client-05-rendez-vous.png",
                "client-06-carte.png"]


def both_sizes(names: list[str]) -> list[str]:
    return sorted(["overview.png"] + [f"{d}/{n}" for d in ("1206x2622", "1320x2868") for n in names])


class Names(unittest.TestCase):
    def test_the_client_set_takes_its_prefix_from_its_file(self):
        with composed(CLIENT, captures_for(CLIENT)) as run:
            self.assertEqual(run.code, 0, run.stderr)
            self.assertEqual(run.files(), both_sizes(CLIENT_NAMES))

    def test_pro_names_are_the_ones_that_were_uploaded(self):
        with composed(PRO, captures_for(PRO)) as run:
            self.assertEqual(run.code, 0, run.stderr)
            self.assertEqual(run.files(), both_sizes(PRO_NAMES))

    def test_a_file_without_a_prefix_is_pros(self):
        with screens_file(one_frame()) as screens, composed(screens, {"essai.png": capture(0)}) as run:
            self.assertEqual(run.code, 0, run.stderr)
            self.assertEqual(run.files(), both_sizes(["pro-01-essai.png"]))

    def test_another_prefix_names_the_files(self):
        book = one_frame() | {"prefix": "autre"}
        with screens_file(book) as screens, composed(screens, {"essai.png": capture(0)}) as run:
            self.assertEqual(run.code, 0, run.stderr)
            self.assertEqual(run.files(), both_sizes(["autre-01-essai.png"]))

    def test_a_prefix_that_is_not_one_plain_word_is_refused(self):
        for bad in ("Client", "client app", "../client", "", "client-", 7):
            with self.subTest(prefix=bad):
                book = one_frame() | {"prefix": bad}
                with screens_file(book) as screens, composed(screens, {"essai.png": capture(0)}) as run:
                    self.assertEqual(run.code, 1)
                    self.assertIn('"prefix"', run.stderr)
                    self.assertEqual(run.files(), [])


class Twins(unittest.TestCase):
    """One screen shot twice under two names."""

    def two(self) -> dict:
        a = one_frame()["screens"][0]
        b = dict(a, id="02", name="autre", raw="autre.png")
        return {"screens": [a, b]}

    def test_two_frames_from_the_same_pixels_are_refused(self):
        with screens_file(self.two()) as screens, \
                composed(screens, {"essai.png": capture(3), "autre.png": capture(3)}) as run:
            self.assertEqual(run.code, 1)
            self.assertIn("essai.png", run.stderr)
            self.assertIn("autre.png", run.stderr)
            self.assertIn("same capture", run.stderr)
            self.assertEqual(run.files(), [], "nothing is written once a twin is found")

    def test_the_same_pixels_saved_another_way_are_still_twins(self):
        # The simulator writes RGBA; a copy re-saved as RGB has other bytes.
        with screens_file(self.two()) as screens, \
                composed(screens, {"essai.png": capture(3), "autre.png": capture(3, mode="RGBA")}) as run:
            self.assertEqual(run.code, 1)
            self.assertIn("same capture", run.stderr)

    def test_a_twin_is_found_even_when_one_frame_is_asked_for(self):
        with screens_file(self.two()) as screens, \
                composed(screens, {"essai.png": capture(3), "autre.png": capture(3)}, "--only", "02") as run:
            self.assertEqual(run.code, 1)
            self.assertIn("same capture", run.stderr)

    def test_two_different_captures_pass(self):
        with screens_file(self.two()) as screens, \
                composed(screens, {"essai.png": capture(3), "autre.png": capture(4)}) as run:
            self.assertEqual(run.code, 0, run.stderr)


class Refusals(unittest.TestCase):
    """The run-time refusals the composer already had."""

    def refused(self, book: dict, im: Image.Image, containing: str):
        with screens_file(book) as screens, composed(screens, {"essai.png": im}) as run:
            self.assertEqual(run.code, 1, "the composer accepted it")
            self.assertIn(containing, run.stderr)
            self.assertEqual(run.files(), [])

    def test_a_capture_of_another_size(self):
        self.refused(one_frame(), capture(0, size=(1320, 2868)), "expected 1206×2622")

    def test_a_capture_with_transparent_pixels(self):
        im = capture(0, mode="RGBA")
        im.putpixel((10, 10), (0, 0, 0, 0))
        self.refused(one_frame(), im, "transparent pixels")

    def test_a_headline_too_wide_at_its_smallest_size(self):
        self.refused(one_frame(headline=["Un titre beaucoup trop long pour tenir sur la ligne", "du haut."]),
                     capture(0), "headline does not fit")

    def test_a_headline_of_three_lines(self):
        self.refused(one_frame(headline=["Un", "deux", "trois"]), capture(0), "1 or 2 hand-set lines")

    def test_a_hand_set_subline_too_wide(self):
        self.refused(one_frame(subline=["Une ligne bien trop longue pour la colonne du sous-titre, vraiment", "fin."]),
                     capture(0), "subline line wider")

    def test_a_subline_of_three_lines(self):
        self.refused(one_frame(subline=["Un", "deux", "trois"]), capture(0), "1 or 2 lines")

    def test_an_id_that_is_not_in_the_file(self):
        with screens_file(one_frame()) as screens, composed(screens, {"essai.png": capture(0)}, "--only", "09") as run:
            self.assertEqual(run.code, 1)
            self.assertIn("no screen 09", run.stderr)


class RefusalsBelowTheCommand(unittest.TestCase):
    """The refusals no screens file reaches from the command line."""

    def colours(self, text: str):
        tmp = tempfile.NamedTemporaryFile("w", suffix=".dart", encoding="utf-8")
        tmp.write(text)
        tmp.flush()
        self.addCleanup(tmp.close)
        return mock.patch.object(compose, "COLORS_DART", Path(tmp.name))

    def test_a_colour_token_the_app_no_longer_has(self):
        with self.colours("static const Color surface = Color(0xFFFAFAFA);"), dies(self, "`textPrimary` not found"):
            compose.tokens()

    def test_a_colour_token_that_is_not_opaque(self):
        with self.colours("static const Color surface = Color(0x80FAFAFA);"), dies(self, "`surface` is not opaque"):
            compose.tokens(("surface",))

    def test_a_subline_given_as_one_string_with_a_word_wider_than_the_column(self):
        with dies(self, "subline word wider than the column"):
            compose.wrap_subline("Anticonstitutionnellement", compose.inter(40), 200)

    def test_a_subline_given_as_one_string_that_needs_more_than_two_lines(self):
        with dies(self, "subline needs 4 lines, max 2"):
            compose.wrap_subline("un deux trois quatre cinq six", compose.inter(40), 200)

    def test_a_layout_whose_card_leaves_the_canvas(self):
        frame = one_frame()["screens"][0]
        with mock.patch.dict(compose.L, {"card_top": 900}), dies(self, "card overflows the canvas at 1320×2868"):
            compose.frame(frame, capture(0), (1320, 2868), compose.tokens())

    def test_a_file_that_did_not_come_back_as_it_was_asked(self):
        with tempfile.TemporaryDirectory() as tmp:
            with dies(self, "came back (10, 10) RGB"):
                compose.save_checked(Image.new("RGB", (10, 10)), Path(tmp) / "size.png", (20, 20))
            with dies(self, "came back (10, 10) RGBA"):
                compose.save_checked(Image.new("RGBA", (10, 10)), Path(tmp) / "mode.png", (10, 10))

    def test_a_font_that_is_not_there(self):
        with mock.patch.object(compose, "POPPINS", Path("/nowhere/Poppins-Medium.ttf")), \
                screens_file(one_frame()) as screens, composed(screens, {"essai.png": capture(0)}) as run:
            self.assertEqual(run.code, 1)
            self.assertIn("missing /nowhere/Poppins-Medium.ttf", run.stderr)
            self.assertEqual(run.files(), [])


class Output(unittest.TestCase):
    def test_an_opaque_rgba_capture_gives_rgb_at_the_two_exact_sizes(self):
        # What `simctl io screenshot` writes: RGBA, every pixel opaque.
        with screens_file(one_frame()) as screens, \
                composed(screens, {"essai.png": capture(0, mode="RGBA")}) as run:
            self.assertEqual(run.code, 0, run.stderr)
            for folder, size in (("1206x2622", (1206, 2622)), ("1320x2868", (1320, 2868))):
                with Image.open(run.out / folder / "pro-01-essai.png") as im:
                    self.assertEqual(im.size, size)
                    self.assertEqual(im.mode, "RGB")
                    self.assertNotIn("transparency", im.info)

    def test_one_frame_asked_for_is_the_only_one_made_and_there_is_no_overview(self):
        with composed(CLIENT, captures_for(CLIENT), "--only", "03") as run:
            self.assertEqual(run.code, 0, run.stderr)
            self.assertEqual(run.files(), ["1206x2622/client-03-reserver.png", "1320x2868/client-03-reserver.png"])

    def test_a_mask_is_painted_over_the_capture(self):
        # Pro's client card masks a number: [x, y, w, h] in capture pixels.
        book = one_frame(masks=[[100, 1420, 200, 60]])
        c = compose.tokens()
        with screens_file(book) as screens, composed(screens, {"essai.png": capture(0)}) as run:
            self.assertEqual(run.code, 0, run.stderr)
            with Image.open(run.out / "1206x2622" / "pro-01-essai.png") as im:
                s = 1206 / 1320
                cw = round(compose.L["card_w"] * s)
                cx, cy = (1206 - cw) // 2, round(compose.L["card_top"] * s)
                k = cw / 1206
                inside = im.getpixel((cx + round(200 * k), cy + round(1450 * k)))
                beside = im.getpixel((cx + round(380 * k), cy + round(1450 * k)))
        self.assertEqual(inside, c["divider"], "the masked digits are still there")
        self.assertEqual(beside, (20, 20, 20), "the capture beside the mask is not the capture")


class TheClientFile(unittest.TestCase):
    def test_every_caption_fits_at_the_full_size_in_both_outputs(self):
        # The spec's §6 measured them once; this measures them at every run.
        for sc in screens_of(CLIENT):
            for label, (w, _) in compose.OUTPUTS.items():
                with self.subTest(frame=sc["id"], size=label):
                    s = w / 1320
                    font = compose.fit_headline(sc["headline"], s)
                    self.assertEqual(font.size, round(compose.L["head_px"] * s),
                                     "the headline only fits when made smaller")
                    compose.wrap_subline(sc["subline"], compose.inter(round(compose.L["sub_px"] * s)),
                                         compose.L["sub_col"] * s)

    def test_it_has_no_mask(self):
        # A mask hides something the frame should not have shown at all.
        # One added here is a decision, read with docs/design/…screenshots.md §7.
        self.assertEqual([sc["id"] for sc in screens_of(CLIENT) if sc.get("masks")], [])


if __name__ == "__main__":
    unittest.main()
