"""The judgment of check_frames.py, on what a reader would have read (spec
§11, G4). No text recognition here: the pages are written by hand, so every
rule is tried on every machine. tests/test_reader.py is the real reader.
"""

from __future__ import annotations

import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from PIL import Image

import check_frames
import compose
from tests.support import CLIENT, capture

BOOK = json.loads(CLIENT.read_text(encoding="utf-8"))
W, H = 1320, 2868


def page(caption: list[str], capture: list[str]) -> dict:
    """What a reader would give for a composed frame: `caption` lines above
    the card, `capture` lines inside it."""
    lines, h = [], 40
    for i, text in enumerate(caption):
        top = 180 + 90 * i
        lines.append({"text": text, "confidence": 1.0, "box": [0.1, 1 - (top + h) / H, 0.5, h / H]})
    for i, text in enumerate(capture):
        top = compose.L["card_top"] + 60 + 70 * i
        lines.append({"text": text, "confidence": 1.0, "box": [0.2, 1 - (top + h) / H, 0.5, h / H]})
    return {"width": W, "height": H, "lines": lines}


def clean(screen: dict, *more: str) -> dict:
    """A frame with nothing wrong: its caption, the clock, its labels, and
    the salon it is taken on."""
    return page(screen["headline"] + screen["subline"],
                ["9:41", *[label["text"] for label in screen["labels"]], *screen.get("salons", []), *more])


def raw_page(screen: dict, *more: str) -> dict:
    """A capture with nothing wrong, read at its full size."""
    lines = [{"text": t, "confidence": 1.0, "box": [0.1, 0.9 - 0.03 * i, 0.5, 0.02]}
             for i, t in enumerate(["9:41", *[label["text"] for label in screen["labels"]],
                                    *screen.get("salons", []), *more])]
    return {"width": 1206, "height": 2622, "lines": lines}


class Clean(unittest.TestCase):
    def test_every_frame_of_the_client_set_can_be_green(self):
        for screen in BOOK["screens"]:
            with self.subTest(frame=screen["id"]):
                self.assertEqual(check_frames.judge(screen, clean(screen), BOOK), [])

    def test_what_a_frame_normally_shows_is_not_a_finding(self):
        screen = BOOK["screens"][3]
        harmless = ["15 000 FCFA", "5 000 – 10 000 FCFA", "mardi 29 décembre 2026 à 10:00",
                    "29/12/2026", "1 h 30", "09:00 10:30 11:00", "Malia Hair", "Bingerville",
                    "Nouveau", "© CARTO, © OpenStreetMap contributors"]
        self.assertEqual(check_frames.judge(screen, clean(screen, *harmless), BOOK), [])


class Never(unittest.TestCase):
    screen = BOOK["screens"][0]

    def findings(self, *planted: str) -> list[str]:
        return check_frames.judge(self.screen, clean(self.screen, *planted), BOOK)

    def test_every_forbidden_string_is_found_alone(self):
        for item in BOOK["never"]["text"]:
            with self.subTest(text=item["text"]):
                found = self.findings(f"… {item['text']} …")
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"« {item['text']} »", found[0])
                self.assertIn(item["why"], found[0])

    def test_every_sample_or_seeded_salon_is_found(self):
        for salon in BOOK["never"]["salons"]:
            with self.subTest(salon=salon):
                found = self.findings(salon)
                self.assertEqual(len(found), 1, found)
                self.assertIn(f"« {salon} »", found[0])

    def test_a_reader_that_drops_accents_or_changes_case_hides_nothing(self):
        for read in ("BEAUTE DIVINE", "Elegance Coiffure", "Reessayer", "heures affichees : heure du salon",
                     "TEST MYWELI", "Une nouvelle version  est disponible"):
            with self.subTest(read=read):
                self.assertEqual(len(self.findings(read)), 1)

    def test_a_phone_number_is_found_in_both_forms(self):
        for number in ("+225 07 00 00 01 01", "+2250700000101", "Appeler le 07 00 00 01 01", "+1 202 555 0123",
                       "Tél. 0700000101"):
            with self.subTest(number=number):
                found = self.findings(number)
                self.assertEqual(len(found), 1, found)
                self.assertIn("a phone number", found[0])

    def test_a_forbidden_string_above_the_capture_is_found_too(self):
        p = page(self.screen["headline"] + self.screen["subline"] + ["Bienvenue"],
                 ["9:41", *[label["text"] for label in self.screen["labels"]]])
        found = check_frames.judge(self.screen, p, BOOK)
        self.assertEqual(len(found), 1, found)
        self.assertIn("« Bienvenue »", found[0])


class AlwaysAndLabels(unittest.TestCase):
    def test_a_frame_without_the_clock(self):
        screen = BOOK["screens"][1]
        p = page(screen["headline"] + screen["subline"],
                 [*[label["text"] for label in screen["labels"]], *screen["salons"]])
        self.assertEqual(check_frames.judge(screen, p, BOOK), ["« 9:41 » is not read in the capture"])

    def test_a_frame_that_does_not_show_one_of_its_labels(self):
        screen = BOOK["screens"][4]  # « Reporter » and « Annuler le rendez-vous »
        p = page(screen["headline"] + screen["subline"], ["9:41", "Reporter", "Maison Nala"])
        self.assertEqual(check_frames.judge(screen, p, BOOK),
                         ["the label « Annuler le rendez-vous » is not read in the capture"])

    def test_a_frame_taken_on_another_salon_than_the_one_meant(self):
        # Frames 02 and 05 are Maison Nala's (spec §19.3). The page of
        # another of the six has every label of the frame, and is not it.
        for i in (1, 4):
            screen = BOOK["screens"][i]
            with self.subTest(frame=screen["id"]):
                self.assertEqual(screen["salons"], ["Maison Nala"])
                labels = [label["text"] for label in screen["labels"]]
                p = page(screen["headline"] + screen["subline"], ["9:41", *labels, "Atelier Tilé"])
                self.assertEqual(check_frames.judge(screen, p, BOOK),
                                 ["the salon « Maison Nala » is not read in the capture"])
                raw = {"width": 1206, "height": 2622, "lines": [
                    {"text": t, "confidence": 1.0, "box": [0.1, 0.9 - 0.03 * n, 0.5, 0.02]}
                    for n, t in enumerate(["9:41", *labels, "Atelier Tilé"])]}
                self.assertEqual(check_frames.judge_capture(screen, raw, BOOK),
                                 ["the salon « Maison Nala » is not read in the capture"])

    def test_a_salon_s_name_read_only_in_the_caption_is_not_in_the_capture(self):
        screen = BOOK["screens"][1]
        p = page(screen["headline"] + screen["subline"] + ["Maison Nala"],
                 ["9:41", *[label["text"] for label in screen["labels"]]])
        self.assertEqual(check_frames.judge(screen, p, BOOK),
                         ["the salon « Maison Nala » is not read in the capture"])

    def test_a_label_read_only_in_the_caption_is_not_in_the_capture(self):
        # Frame 04's subline says « À venir, passés ou annulés » itself. The
        # tabs must be read in the capture, not in our own words above it.
        screen = BOOK["screens"][3]
        self.assertIn("annulés", " ".join(screen["subline"]))
        p = page(screen["headline"] + screen["subline"], ["9:41", "Mes rendez-vous", "Confirmé", "En attente"])
        found = check_frames.judge(screen, p, BOOK)
        self.assertEqual(sorted(found), sorted(f"the label « {t} » is not read in the capture"
                                               for t in ("À venir", "Passés", "Annulés")))


class Control(unittest.TestCase):
    def test_a_reader_that_cannot_read_the_caption_proves_nothing(self):
        screen = BOOK["screens"][0]
        p = page([], ["9:41", *[label["text"] for label in screen["labels"]]])
        found = check_frames.judge(screen, p, BOOK)
        self.assertEqual(len(found), 4, found)  # two headline lines, two subline lines
        for f in found:
            self.assertIn("its silence about the rest proves nothing", f)

    def test_a_reader_that_read_nothing_is_red_on_everything_it_was_asked(self):
        screen = BOOK["screens"][0]
        found = check_frames.judge(screen, {"width": W, "height": H, "lines": []}, BOOK)
        self.assertEqual(len(found), 4 + 1 + len(screen["labels"]), found)


class Capture(unittest.TestCase):
    """A capture read at its full size, before it is composed."""

    screen = BOOK["screens"][5]

    def test_every_capture_of_the_client_set_can_be_green(self):
        for screen in BOOK["screens"]:
            with self.subTest(frame=screen["id"]):
                self.assertEqual(check_frames.judge_capture(screen, raw_page(screen), BOOK), [])

    def test_a_forbidden_string_a_salon_and_a_number_are_found(self):
        found = check_frames.judge_capture(
            self.screen, raw_page(self.screen, "Voir les salons autour de vous ?", "Barber King", "07 00 00 01 01"), BOOK)
        self.assertEqual(len(found), 3, found)
        self.assertIn("the map's question about the position", found[0])
        self.assertIn("« Barber King »", found[1])
        self.assertIn("a phone number in local form", found[2])

    def test_no_clock_and_no_label(self):
        page = {"width": 1206, "height": 2622, "lines": [{"text": "Voir le salon", "confidence": 1.0, "box": [0, 0, 1, 1]}]}
        self.assertEqual(check_frames.judge_capture(self.screen, page, BOOK),
                         ["« 9:41 » is not read in the capture", "the label « Y aller » is not read in the capture"])

    def test_a_reader_that_read_nothing_is_red(self):
        found = check_frames.judge_capture(self.screen, {"width": 1206, "height": 2622, "lines": []}, BOOK)
        self.assertEqual(len(found), 1 + len(self.screen["labels"]) + len(self.screen.get("salons", [])), found)


class Cli(unittest.TestCase):
    SIZES = ("1206x2622", "1320x2868")

    def the_set(self, tmp: str, book: dict = BOOK) -> tuple[Path, Path]:
        """A raw folder of real PNG captures and a frames folder of empty
        files: the composed frames are only looked for, never opened here."""
        raw, frames = Path(tmp) / "raw", Path(tmp) / "out"
        raw.mkdir()
        for i, sc in enumerate(book["screens"]):
            capture(i).save(raw / sc["raw"], "PNG")
        for _, _, p in check_frames.frames_of(book, frames):
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(b"")
        return raw, frames

    def reader(self, book: dict = BOOK, changed: dict | None = None, dropped: tuple = (), seen: list | None = None):
        """A reader that reads every image clean, except `changed` (name →
        page) and `dropped` (names it gives nothing for)."""
        prefix = book.get("prefix", "pro")
        by_raw = {sc["raw"]: sc for sc in book["screens"]}
        by_out = {f"{prefix}-{sc['id']}-{sc['name']}.png": sc for sc in book["screens"]}

        def read(paths):
            pages = {}
            for p in paths:
                sized = p.parent.name in self.SIZES
                name = f"{p.parent.name}/{p.name}" if sized else f"raw/{p.name}"
                if seen is not None:
                    seen.append((name, p))
                if name in dropped:
                    continue
                sc = by_out[p.name] if sized else by_raw[p.name]
                pages[str(p)] = (changed or {}).get(name) or (clean(sc) if sized else raw_page(sc))
            return pages
        return read

    def run_cli(self, raw: Path, frames: Path, read, *extra: str) -> tuple[int, str, str]:
        so, se = io.StringIO(), io.StringIO()
        argv = ["check_frames.py", "--raw", str(raw), "--frames", str(frames), *extra]
        with mock.patch.object(sys, "argv", argv), mock.patch.object(check_frames, "read", side_effect=read), \
                contextlib.redirect_stdout(so), contextlib.redirect_stderr(se), \
                self.assertRaises(SystemExit) as cm:
            check_frames.main()
        return cm.exception.code, so.getvalue(), se.getvalue()

    def never_read(self, paths):
        self.fail("the reader ran")

    def test_the_files_it_looks_for_are_the_composer_s(self):
        names = sorted(str(p.relative_to("x")) for _, _, p in check_frames.frames_of(BOOK, Path("x")))
        self.assertEqual(len(names), 12)
        self.assertEqual(names[0], "1206x2622/client-01-accueil.png")
        self.assertEqual(names[-1], "1320x2868/client-06-carte.png")

    def test_a_missing_composed_frame_is_red_before_anything_is_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp)
            (frames / "1320x2868" / "client-03-reserver.png").unlink()
            code, _, err = self.run_cli(raw, frames, self.never_read)
        self.assertEqual(code, 1)
        self.assertIn("1320x2868/client-03-reserver.png", err)

    def test_a_missing_capture_is_red_before_anything_is_read(self):
        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp)
            (raw / "client-06-carte.png").unlink()
            code, _, err = self.run_cli(raw, frames, self.never_read)
        self.assertEqual(code, 1)
        self.assertIn("raw/client-06-carte.png", err)

    def test_a_capture_the_composer_would_refuse_is_refused_here_too(self):
        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp)
            capture(0, size=(1320, 2868)).save(raw / "client-02-salon.png", "PNG")
            code, _, err = self.run_cli(raw, frames, self.never_read)
        self.assertEqual(code, 1)
        self.assertIn("client-02-salon.png is 1320×2868, expected 1206×2622", err)

    def test_a_clean_set_is_green_and_says_what_green_is_worth(self):
        seen: list = []
        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp)
            code, out, _ = self.run_cli(raw, frames, self.reader(seen=seen))
        self.assertEqual(code, 0, out)
        self.assertEqual(len(seen), 6 + 12, "every capture and every composed frame is read, once")
        self.assertEqual(len({name for name, _ in seen}), 18)
        self.assertIn("18 of 18 images green", out)
        self.assertIn("not a look at the picture", out)

    def test_one_finding_in_one_composed_size_is_red(self):
        screen = BOOK["screens"][3]
        name = "1320x2868/client-04-mes-rendez-vous.png"
        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp)
            code, out, _ = self.run_cli(raw, frames, self.reader(changed={name: clean(screen, "+225 07 00 00 01 01")}))
        self.assertEqual(code, 1)
        self.assertIn(f"RED   {name}", out)
        self.assertIn("17 of 18 images green", out)

    def test_what_is_read_in_the_capture_alone_is_red(self):
        # The case the captures are read for: the composed frame shows the
        # same text smaller, and the reader missed it there.
        screen = BOOK["screens"][1]
        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp)
            changed = {"raw/client-02-salon.png": raw_page(screen, "Test MyWeli")}
            code, out, _ = self.run_cli(raw, frames, self.reader(changed=changed))
        self.assertEqual(code, 1)
        self.assertIn("RED   raw/client-02-salon.png", out)
        self.assertIn("« Test MyWeli » is read (the review account's name)", out)
        self.assertIn("green 1206x2622/client-02-salon.png", out)
        self.assertIn("17 of 18 images green", out)

    def test_an_image_the_reader_gave_nothing_for_is_red(self):
        for name in ("raw/client-01-accueil.png", "1206x2622/client-01-accueil.png"):
            with self.subTest(name=name), tempfile.TemporaryDirectory() as tmp:
                raw, frames = self.the_set(tmp)
                code, out, _ = self.run_cli(raw, frames, self.reader(dropped=(name,)))
                self.assertEqual(code, 1)
                self.assertIn(f"RED   {name}\n        the reader gave nothing for this file", out)

    def test_the_capture_is_read_as_the_composer_will_use_it(self):
        # A mask hides digits in the composed frame; the capture is read with
        # the same bar on it, or it would be red on what nobody will see.
        book = {"screens": [{"id": "01", "name": "essai", "raw": "essai.png", "headline": ["Un titre,", "deux lignes."],
                             "subline": ["Une ligne,", "une autre."], "labels": [], "masks": [[100, 1420, 200, 60]]}]}
        seen: list = []
        divider = compose.tokens()["divider"]

        def read(paths):
            for p in paths:
                if p.parent.name not in self.SIZES:
                    with Image.open(p) as im:
                        seen.append((im.getpixel((200, 1450)), im.getpixel((380, 1450))))
            return self.reader(book)(paths)

        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp, book)
            screens = Path(tmp) / "screens.json"
            screens.write_text(json.dumps(book), encoding="utf-8")
            code, out, _ = self.run_cli(raw, frames, read, "--screens", str(screens))
        self.assertEqual(code, 0, out)
        self.assertEqual(seen, [(divider, (20, 20, 20))], "the mask is not on the capture the reader was given")

    def test_the_record_names_every_image(self):
        with tempfile.TemporaryDirectory() as tmp:
            raw, frames = self.the_set(tmp)
            record = Path(tmp) / "read.json"
            code, _, _ = self.run_cli(raw, frames, self.reader(), "--json", str(record))
            written = json.loads(record.read_text(encoding="utf-8"))
        self.assertEqual(code, 0)
        self.assertEqual(len(written), 18)
        self.assertIn("raw/client-01-accueil.png", written)
        self.assertEqual(written["1320x2868/client-06-carte.png"]["width"], W)


class Reading(unittest.TestCase):
    def test_what_the_reader_changes_does_not_hide_a_word(self):
        # Each pair was seen on our own captions, from one size to the other.
        for shown, read in (("Photos, prestations et tarifs en FCFA :", "Photos, prestations et tarifs en FCFA:"),
                            ("Reportez ou annulez.", "Reportez ou annulez"),
                            ("Rechercher un salon…", "Rechercher un salon..."),
                            ("l’état de chaque demande.", "l'etat de chaque demande"),
                            ("À venir", "A VENIR")):
            with self.subTest(shown=shown):
                self.assertTrue(check_frames.has(read, shown))

    def test_an_accent_does_not_count_whichever_side_has_it(self):
        # The list has the accent and the reader dropped it; or the reader
        # put one where the list has none. Seen red only on the second: the
        # first is also forgiven as a dropped space (« e le gance »).
        self.assertTrue(check_frames.has("Elegance Coiffure", "Élégance Coiffure"))
        self.assertTrue(check_frames.has("Élégance Coiffure", "Elegance Coiffure"))
        self.assertTrue(check_frames.has("BIÉNVENUE", "Bienvenue"))

    def test_a_word_is_a_whole_word(self):
        self.assertFalse(check_frames.has("Totalement", "Total"))
        self.assertFalse(check_frames.has("09:41", "9:41"))
        self.assertFalse(check_frames.has("le salon confirme votre demande", "Confirmer"))
        self.assertTrue(check_frames.has("Ne pas autoriser", "Autoriser"))

    def test_a_space_the_reader_dropped_is_forgiven_inside_not_around(self):
        self.assertTrue(check_frames.has("APIKEY REQUIRED", "API KEY REQUIRED"))
        self.assertTrue(check_frames.has("Avenir Passés Annulés", "À venir"))
        self.assertFalse(check_frames.has("Spa relaxant", "Spa Relax"))
        self.assertFalse(check_frames.has("XAPIKEY REQUIRED", "API KEY REQUIRED"))

    def test_a_letter_the_reader_got_wrong_is_not_forgiven(self):
        # Read at a capture's bottom-right corner on 2026-12-23. Written down
        # in the spec (§18.3): this check does not guess at near-misses.
        self.assertFalse(check_frames.has("Barber Kino", "Barber King"))

    def test_what_has_no_word_in_it_is_looked_for_as_it_is(self):
        self.assertTrue(check_frames.has("quelquun@exemple.fr", "@"))
        self.assertFalse(check_frames.has("quelquun exemple fr", "@"))


if __name__ == "__main__":
    unittest.main()
