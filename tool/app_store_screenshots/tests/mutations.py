#!/usr/bin/env python3
"""Watch every check go red.

A check that has never been seen to fail is not a check. This script breaks
one thing at a time — silences a refusal, bends a caption, renames a label
in the app — and requires the test named beside it to fail, by name.

    python3 tool/app_store_screenshots/tests/mutations.py           # all, ~12 min
    python3 tool/app_store_screenshots/tests/mutations.py compose   # one group
    python3 tool/app_store_screenshots/tests/mutations.py --list

Groups: compose (the composer), check (check_frames.py's rules), reader
(the Swift reader; macOS), captions (the Dart guard in the mobile suite).

It only runs on a clean, committed tree: every mutation is undone by writing
the file's committed text back, which would erase uncommitted work. A
mutation whose anchor is not in the source exactly as written here, as many
times as said, is an ERROR, not a pass. Every refusal of compose.py is
counted and silenced in turn, so one added there without a test is an error
too.

What this cannot see. A guard added to check_frames.py or to the Dart test
is watched only if someone adds a line here. Known to be unwatched today:
check_frames.py's « cannot compile the text reader » (no file was found
that makes a correct source fail to compile), and everything a picture
holds that is not text.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import NamedTuple

TOOL = Path(__file__).resolve().parent.parent
ROOT = TOOL.parents[1]
MOBILE = ROOT / "mobile"

T = "tool/app_store_screenshots/"
COMPOSE, CHECK, SWIFT = T + "compose.py", T + "check_frames.py", T + "swift/ReadText.swift"
CLIENT, PRO = T + "screens-client.json", T + "screens.json"
SPEC = "docs/design/consumer-app-store-screenshots.md"
FORMS = "docs/design/app-store-forms-client.md"
LIB = "mobile/lib/"
DART_TEST = "test/infra/app_store_screenshots_client_test.dart"


class M(NamedTuple):
    group: str
    what: str    # the defect, in words
    file: str    # from the repository's root
    old: str
    new: str
    watch: str   # a unittest id, or « dart: » and the test's full name
    count: int = 1   # how many times `old` must be in the file
    nth: int = 0     # which of them is replaced


C = "tests.test_compose."
K = "tests.test_check_frames."
R = "tests.test_reader."

MANUAL = [
    # ---- the composer -------------------------------------------------------
    M("compose", "the prefix of the screens file is ignored", COMPOSE,
      'prefix = book.get("prefix", "pro")', 'prefix = "pro"',
      C + "Names.test_the_client_set_takes_its_prefix_from_its_file"),
    M("compose", "a file without a prefix is no longer Pro's", COMPOSE,
      'book.get("prefix", "pro")', 'book.get("prefix", "client")',
      C + "Names.test_pro_names_are_the_ones_that_were_uploaded"),
    M("compose", "one of Pro's frames is renamed in its file", PRO,
      '"name": "agenda"', '"name": "planning"',
      C + "Names.test_pro_names_are_the_ones_that_were_uploaded"),
    M("compose", "any prefix is accepted", COMPOSE,
      're.fullmatch(r"[a-z][a-z0-9]*", prefix)', 're.fullmatch(r".*", prefix)',
      C + "Names.test_a_prefix_that_is_not_one_plain_word_is_refused"),
    M("compose", "twins are compared as files, not as pixels", COMPOSE,
      'hashlib.sha256(im.convert("RGB").tobytes())', "hashlib.sha256(path.read_bytes())",
      C + "Twins.test_the_same_pixels_saved_another_way_are_still_twins"),
    M("compose", "twins are looked for among the frames asked for only", COMPOSE,
      '    for sc in screens:\n        path = a.raw / sc["raw"]\n',
      '    for sc in [x for x in screens if not a.only or x["id"] == a.only]:\n        path = a.raw / sc["raw"]\n',
      C + "Twins.test_a_twin_is_found_even_when_one_frame_is_asked_for"),
    M("compose", "a mask is not painted", COMPOSE,
      "    for x, y, w, h in masks:\n", "    for x, y, w, h in []:\n",
      C + "Output.test_a_mask_is_painted_over_the_capture"),
    M("compose", "--only composes every frame", COMPOSE,
      'screens = [x for x in screens if x["id"] == a.only] or die(', "screens = screens or die(",
      C + "Output.test_one_frame_asked_for_is_the_only_one_made_and_there_is_no_overview"),
    M("compose", "a caption of the client set fits only when made smaller", CLIENT,
      '"Trouvez votre salon"', '"Trouvez votre salon préféré"',
      C + "TheClientFile.test_every_caption_fits_at_the_full_size_in_both_outputs"),
    M("compose", "a frame of the client set gains a mask", CLIENT,
      '"raw": "client-02-salon.png",', '"raw": "client-02-salon.png", "masks": [[0, 0, 10, 10]],',
      C + "TheClientFile.test_it_has_no_mask"),

    # ---- check_frames.py's rules ---------------------------------------------
    M("check", "a forbidden string is never a finding", CHECK,
      'if has(everything, item["text"]):', "if False:",
      K + "Never.test_every_forbidden_string_is_found_alone"),
    M("check", "a sample salon is never a finding", CHECK,
      "if has(everything, salon):", "if False:",
      K + "Never.test_every_sample_or_seeded_salon_is_found"),
    M("check", "case hides a word", CHECK,
      'return re.sub(r"\\s+", " ", text).strip().lower()', 'return re.sub(r"\\s+", " ", text).strip()',
      K + "Never.test_a_reader_that_drops_accents_or_changes_case_hides_nothing"),
    M("check", "a phone number is never a finding", CHECK,
      'm = re.search(pattern["regex"], text)', "m = None",
      K + "Never.test_a_phone_number_is_found_in_both_forms"),
    M("check", "what is above the capture is not searched", CHECK,
      "forbidden(caption + capture, book)", "forbidden(capture, book)",
      K + "Never.test_a_forbidden_string_above_the_capture_is_found_too"),
    M("check", "accents hide a word", CHECK,
      '    text = "".join(ch for ch in text if not unicodedata.combining(ch))\n', "",
      K + "Reading.test_an_accent_does_not_count_whichever_side_has_it"),
    M("check", "the clock is not asked for", CHECK,
      '        if not has(inside, text):\n', "        if False:\n",
      K + "AlwaysAndLabels.test_a_frame_without_the_clock"),
    M("check", "the labels are not asked for", CHECK,
      'if not has(inside, label["text"]):', "if False:",
      K + "AlwaysAndLabels.test_a_frame_that_does_not_show_one_of_its_labels"),
    M("check", "a label read in the caption counts as in the capture", CHECK,
      "expected(screen, capture, book) + forbidden(caption + capture, book)",
      "expected(screen, caption + capture, book) + forbidden(caption + capture, book)",
      K + "AlwaysAndLabels.test_a_label_read_only_in_the_caption_is_not_in_the_capture"),
    M("check", "the reader is not asked to read the caption", CHECK,
      "if not has(above, line):", "if False:",
      K + "Control.test_a_reader_that_cannot_read_the_caption_proves_nothing"),
    M("check", "a capture is not judged", CHECK,
      "lambda page, sc=sc: judge_capture(sc, page, book)))", "lambda page, sc=sc: []))",
      K + "Cli.test_what_is_read_in_the_capture_alone_is_red"),
    M("check", "a capture's forbidden strings are not looked for", CHECK,
      "return expected(screen, lines, book) + forbidden(lines, book)", "return expected(screen, lines, book)",
      K + "Capture.test_a_forbidden_string_a_salon_and_a_number_are_found"),
    M("check", "a capture's clock and labels are not asked for", CHECK,
      "return expected(screen, lines, book) + forbidden(lines, book)", "return forbidden(lines, book)",
      K + "Capture.test_no_clock_and_no_label"),
    M("check", "the capture is read without its masks", CHECK,
      'compose.raw_card(src, sc.get("masks", []), colours)', "compose.raw_card(src, [], colours)",
      K + "Cli.test_the_capture_is_read_as_the_composer_will_use_it"),
    M("check", "a missing image is not said", CHECK,
      "    if missing:\n", "    if False:\n",
      K + "Cli.test_a_missing_composed_frame_is_red_before_anything_is_read"),
    M("check", "the captures are not looked for", CHECK,
      "missing = [str(p) for _, p in captures if not p.exists()] + ", "missing = ",
      K + "Cli.test_a_missing_capture_is_red_before_anything_is_read"),
    M("check", "findings do not change the exit code", CHECK,
      "sys.exit(1 if bad else 0)", "sys.exit(0)",
      K + "Cli.test_one_finding_in_one_composed_size_is_red"),
    M("check", "an image the reader gave nothing for is green", CHECK,
      'findings = ["the reader gave nothing for this file"] if page is None else judged(page)',
      "findings = [] if page is None else judged(page)",
      K + "Cli.test_an_image_the_reader_gave_nothing_for_is_red"),
    M("check", "a word is found inside a longer word", CHECK,
      'pattern = r"(?<![a-z0-9])" + " ?".join(parts) + r"(?![a-z0-9])"', 'pattern = " ?".join(parts)',
      K + "Reading.test_a_word_is_a_whole_word"),
    M("check", "a dropped space hides a string", CHECK,
      '" ?".join(parts)', '" ".join(parts)',
      K + "Reading.test_a_space_the_reader_dropped_is_forgiven_inside_not_around"),
    M("check", "a string with no word in it is never found", CHECK,
      "return fold(needle) in fold(haystack)", "return False",
      K + "Reading.test_what_has_no_word_in_it_is_looked_for_as_it_is"),
    M("check", "the record is not written", CHECK,
      "    if a.json:\n", "    if False:\n",
      K + "Cli.test_the_record_names_every_image"),

    # ---- the real reader (macOS) ---------------------------------------------
    M("reader", "the reader reads nothing", SWIFT,
      "for observation in observations {", "for observation in observations.prefix(0) {",
      R + "Trial.test_images_with_nothing_wrong_are_green"),
    M("reader", "the reader's failure is not a failure", CHECK,
      '        die(f"the text reader failed: {r.stderr.strip() or r.stdout.strip()}")\n',
      '        return {}\n',
      R + "Trial.test_a_file_the_reader_cannot_open_stops_the_check"),
    M("reader", "the reader opens a file it cannot read as an empty page", SWIFT,
      'else { fail("cannot open \\(path)", 2) }', 'else { continue }',
      R + "Trial.test_a_file_the_reader_cannot_open_stops_the_check"),
    M("reader", "phone numbers are not looked for, from end to end", CLIENT,
      '"patterns": [', '"patterns_off": [',
      R + "WholeSet.test_one_forbidden_string_in_one_capture_is_red_from_end_to_end"),
    M("reader", "frame 04 no longer has to show its screen's title", CLIENT,
      '        {\n          "text": "Mes rendez-vous",\n          "file": "lib/screens/appointments/my_bookings_screen.dart",\n'
      '          "code": "title: const ScreenTitle(\'Mes rendez-vous\'),"\n        },\n', "",
      R + "WholeSet.test_a_capture_that_is_not_its_frame_s_screen_is_red"),

    # ---- the captions (the Dart guard, in the mobile suite) ------------------
    M("captions", "the file says it is Pro's", CLIENT, '"prefix": "client"', '"prefix": "pro"',
      "dart:the file is the client app's"),
    M("captions", "an id is out of order", CLIENT, '"id": "02"', '"id": "07"',
      "dart:the file ids run 01, 02, … in upload order, and each capture is named after its frame"),
    M("captions", "a capture is not named after its frame", CLIENT,
      '"raw": "client-03-reserver.png"', '"raw": "client-03-booking.png"',
      "dart:the file ids run 01, 02, … in upload order, and each capture is named after its frame"),
    M("captions", "a caption is not the approved one (the file moves)", CLIENT,
      '"Comparez avant"', '"Comparez vite"',
      "dart:the captions are the ones the owner approved, word for word (spec §6)"),
    M("captions", "a caption is not the approved one (the spec moves)", SPEC,
      "| 02 | Comparez avant / de choisir. |", "| 02 | Comparez bien / de choisir. |",
      "dart:the captions are the ones the owner approved, word for word (spec §6)"),
    M("captions", "the spec gains a frame the file does not have", SPEC,
      "| 06 | Les salons d’Abidjan, / sur la carte. |",
      "| 06 | Les salons d’Abidjan, / sur la carte. | Ouvrez la page d’un salon / ou lancez l’itinéraire. | x |\n"
      "| 07 | Les salons d’Abidjan, / sur la carte. |",
      "dart:the captions are the ones the owner approved, word for word (spec §6)"),
    M("captions", "a headline of three lines", CLIENT,
      '"Comparez avant",\n        "de choisir."', '"Comparez",\n        "avant",\n        "de choisir."',
      "dart:the captions are two hand-set lines each"),
    M("captions", "a figure in a caption", CLIENT, '"spa et massage."', '"spa et massage, 24 h."',
      "dart:the captions carry nothing a store image may not"),
    M("captions", "« gratuit » in a caption", CLIENT, '"quand vous voulez."', '"quand vous voulez, gratuit."',
      "dart:the captions carry nothing a store image may not"),
    M("captions", "a straight apostrophe", CLIENT, '"l’état de chaque demande."', '"l\'état de chaque demande."',
      "dart:the captions are set as French is"),
    M("captions", "a line ends on « de »", CLIENT,
      '"Trouvez votre salon",\n        "de beauté à Abidjan."', '"Trouvez votre salon de",\n        "beauté à Abidjan."',
      "dart:the captions are set as French is"),
    M("captions", "« : » without its space", CLIENT,
      '"À venir, passés ou annulés :"', '"À venir, passés ou annulés:"',
      "dart:the captions are set as French is"),
    M("captions", "the listing's description is reworded", FORMS,
      "Reportez ou annulez selon les règles du salon.", "Déplacez ou annulez selon les règles du salon.",
      "dart:what each frame rests on a sentence of the listing's description, word for word"),
    M("captions", "a frame supports nothing", CLIENT,
      '"supports": [\n        "Reportez ou annulez selon les règles du salon."\n      ]', '"supports": []',
      "dart:what each frame rests on a sentence of the listing's description, word for word"),
    M("captions", "a frame rests on three words", CLIENT,
      '"Reportez ou annulez selon les règles du salon."', '"Reportez ou annulez"',
      "dart:what each frame rests on a sentence of the listing's description, word for word"),
    M("captions", "the app renames a tab of frame 04", LIB + "screens/appointments/my_bookings_screen.dart",
      "Tab(text: 'Annulés'),", "Tab(text: 'Annulations'),",
      "dart:what each frame rests on labels its screen shows, where the code draws them"),
    M("captions", "a label of frame 06 survives only in a comment", LIB + "screens/map/map_screen.dart",
      "label: const Text('Y aller'),", "// label: const Text('Y aller'),\n label: const Text('Itinéraire'),",
      "dart:what each frame rests on labels its screen shows, where the code draws them"),
    M("captions", "a label is tied to code that draws something else", CLIENT,
      '"code": "LabelValueRow( label: \'Total\',"', '"code": "title: \'Date et heure\',"',
      "dart:what each frame rests on labels its screen shows, where the code draws them"),
    M("captions", "a frame shows no label", CLIENT,
      '"labels": [\n        {\n          "text": "Reporter",\n          "file": "lib/screens/appointments/appointment_detail_screen.dart",\n'
      '          "code": "AppButton( text: \'Reporter\',"\n        },\n        {\n          "text": "Annuler le rendez-vous",\n'
      '          "file": "lib/screens/appointments/appointment_detail_screen.dart",\n'
      '          "code": "AppButton( text: \'Annuler le rendez-vous\',"\n        }\n      ]', '"labels": []',
      "dart:what each frame rests on labels its screen shows, where the code draws them"),
    M("captions", "a forbidden string leaves the list", CLIENT,
      '"text": "API KEY REQUIRED"', '"text": "API KEY NEEDED"',
      "dart:what must never be in frame still lists everything the spec forbids (§7, §11)"),
    M("captions", "the app rewords a line the reader looks for", LIB + "widgets/common/salon_time_hint.dart",
      "'Heures affichées : heure du salon (", "'Horaires affichés : heure du salon (",
      "dart:what must never be in frame is still what the app would show"),
    M("captions", "the app gains a sample salon", LIB + "services/mock/mock_data.dart",
      "      name: 'Spa Relax',\n", "      name: 'Spa Zen',\n",
      "dart:what must never be in frame names every sample salon of the app"),
    M("captions", "a sample salon is written so that its name is not read", LIB + "services/mock/mock_data.dart",
      "      name: 'Spa Relax',\n", '      name: "Spa Zen",\n',
      "dart:what must never be in frame names every sample salon of the app"),
    M("captions", "the development server seeds another salon", "backend/lib/src/providers_repository.dart",
      "    'name': 'Barber King',\n", "    'name': 'Barber Roi',\n",
      "dart:what must never be in frame names every salon the development server seeds"),
    M("captions", "a short international number is no longer found", CLIENT,
      "){8,}", "){12,}",
      "dart:what must never be in frame finds a phone number, and nothing else a frame shows"),
    M("captions", "the local form finds a row of slots", CLIENT,
      '(?<!\\\\d)0\\\\d(?:[\\\\s.]?\\\\d{2}){4}(?!\\\\d)', '\\\\d\\\\d(?:[\\\\s.:]\\\\d{2}){2}',
      "dart:what must never be in frame finds a phone number, and nothing else a frame shows"),
    M("captions", "another clock is asked for", CLIENT, '"always": [\n    "9:41"\n  ]', '"always": [\n    "9:42"\n  ]',
      "dart:what must never be in frame the simulator's clock is asked of every frame"),
]

# Every refusal of compose.py, silenced in turn: `die(` becomes `str(`.
DIE = r"(?<!def )(?<![\w.])die\("
DIES_IN_COMPOSE = 16


def sh(cmd: list[str], cwd: Path) -> tuple[int, str]:
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def git(*args: str) -> str:
    r = subprocess.run(["git", *args], cwd=ROOT, capture_output=True)
    if r.returncode != 0:
        sys.exit(f"mutations: git {' '.join(args)} failed: {r.stderr.decode().strip()}")
    return r.stdout.decode("utf-8")


def committed(file: str) -> bytes:
    r = subprocess.run(["git", "show", f"HEAD:{file}"], cwd=ROOT, capture_output=True)
    if r.returncode != 0:
        sys.exit(f"mutations: {file} is not committed")
    return r.stdout


def watched(watch: str) -> tuple[bool, str]:
    """Run the watching test. True only if THAT test failed: a file that no
    longer loads, or another test's failure, is not the check going red."""
    if watch.startswith("dart:"):
        name = watch[5:]
        code, out = sh(["flutter", "test", DART_TEST, "--plain-name", name], MOBILE)
        loaded = "Failed to load" not in out and "Compilation failed" not in out
        return code != 0 and loaded and f"{name} [E]" in out and "Some tests failed" in out, out
    code, out = sh([sys.executable, "-m", "unittest", watch], TOOL)
    method = watch.rsplit(".", 1)[1]
    failed = re.search(rf"^(FAIL|ERROR): {re.escape(method)} \(", out, re.M) is not None
    return code != 0 and failed and "ImportError" not in out and "SyntaxError" not in out, out


def watched_module(module: str) -> tuple[bool, str]:
    """For a silenced refusal: any test of the module failing is the watch."""
    code, out = sh([sys.executable, "-m", "unittest", module], TOOL)
    return code != 0 and re.search(r"^(FAIL|ERROR): test_", out, re.M) is not None, out


def still_loads(file: str, text: str) -> str | None:
    """Why the mutated file would not even load — a mutation that breaks the
    file proves nothing about the check."""
    try:
        if file.endswith(".py"):
            compile(text, file, "exec")
        elif file.endswith(".json"):
            json.loads(text)
    except (SyntaxError, ValueError) as e:
        return str(e)
    return None


def attempt(m: M) -> tuple[str, str]:
    path = ROOT / m.file
    original = committed(m.file)
    text = original.decode("utf-8")
    if text.count(m.old) != m.count:
        return "ERROR", f"the anchor is in {m.file} {text.count(m.old)} times, not {m.count}"
    at = -1
    for _ in range(m.nth + 1):
        at = text.index(m.old, at + 1)
    mutated = text[:at] + m.new + text[at + len(m.old):]
    if mutated == text:
        return "ERROR", "the mutation changes nothing"
    broken = still_loads(m.file, mutated)
    if broken:
        return "ERROR", f"the mutated file does not load: {broken}"
    try:
        path.write_bytes(mutated.encode("utf-8"))
        # A silenced refusal is watched by its whole module: any test failing.
        red, out = watched_module(m.watch) if m.watch == "tests.test_compose" else watched(m.watch)
    finally:
        path.write_bytes(original)
    if git("status", "--porcelain").strip():
        sys.exit(f"mutations: {m.file} was not restored — stop and look")
    return ("RED", "") if red else ("GREEN", out[-1500:])


def dies_of_compose() -> list[M]:
    text = committed(COMPOSE).decode("utf-8")
    found = [x.group(0) for x in re.finditer(DIE, text)]
    if len(found) != DIES_IN_COMPOSE:
        sys.exit(f"mutations: compose.py has {len(found)} refusals, {DIES_IN_COMPOSE} are watched. "
                 "Write a test for the new one, then change the number here.")
    out = []
    for i in range(len(found)):
        at = [x.start() for x in re.finditer(DIE, text)][i]
        line = text.count("\n", 0, at) + 1
        said = re.search(r'f?[\'"]([^\'"]{0,46})', text[at:]).group(1)
        out.append(M("compose", f"compose.py:{line} no longer refuses « {said}… »", COMPOSE,
                     "die(", "str(", "tests.test_compose", count=text.count("die("), nth=text[:at].count("die(")))
    return out


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    todo = dies_of_compose() + MANUAL
    if args:
        todo = [m for m in todo if m.group in args]
    if sys.platform != "darwin":
        skipped = [m for m in todo if m.group == "reader"]
        todo = [m for m in todo if m.group != "reader"]
        print(f"NOT WATCHED on this machine: {len(skipped)} mutations of the reader (macOS only)")
    if "--list" in sys.argv:
        for m in todo:
            print(f"{m.group:9} {m.what}  →  {m.watch}")
        print(f"{len(todo)} mutations")
        return
    if git("status", "--porcelain").strip():
        sys.exit("mutations: the tree is not clean. Commit first: each mutation is undone by writing "
                 "the committed text back.")

    # The control: everything is green before anything is broken.
    print("before: every watching test must be green …", flush=True)
    code, out = sh([sys.executable, "-m", "unittest", "discover", "-s", "tests", "-t", "."], TOOL)
    if code != 0:
        sys.exit("mutations: the tool's tests are not green before any mutation:\n" + out[-2000:])
    if any(m.watch.startswith("dart:") for m in todo):
        code, out = sh(["flutter", "test", DART_TEST], MOBILE)
        if code != 0 or "All tests passed!" not in out:
            sys.exit("mutations: the Dart guard is not green before any mutation:\n" + out[-2000:])

    start, bad = time.time(), 0
    for m in todo:
        verdict, why = attempt(m)
        bad += verdict != "RED"
        print(f"{verdict:5} {m.group:9} {m.what}", flush=True)
        if verdict != "RED":
            print("      watched by " + m.watch)
            print("      " + why.replace("\n", "\n      "))
    print(f"\n{len(todo) - bad} of {len(todo)} mutations watched red, in {time.time() - start:.0f} s.")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
