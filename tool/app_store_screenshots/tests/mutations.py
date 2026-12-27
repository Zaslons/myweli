#!/usr/bin/env python3
"""Watch every check go red.

A check that has never been seen to fail is not a check. This script breaks
one thing at a time — silences a refusal, bends a caption, renames a label
in the app — and requires the test named beside it to fail, by name.

    python3 tool/app_store_screenshots/tests/mutations.py           # all, ~35 min
    python3 tool/app_store_screenshots/tests/mutations.py compose   # one group
    python3 tool/app_store_screenshots/tests/mutations.py --list

Groups: compose (the composer), play (Google Play's images, for the two
apps), check (check_frames.py's rules), reader
(the Swift reader; macOS), captions (the Dart guard in the mobile suite),
seed (shoot/seed.py, the tool that fills the local server), salons (the Dart
guard's group on the six salons of the shoot).

It only runs on a clean, committed tree: every mutation is undone by writing
the file's committed text back, which would erase uncommitted work. A
mutation whose anchor is not in the source exactly as written here, as many
times as said, is an ERROR, not a pass. Every refusal of compose.py,
of the three Play files and of shoot/seed.py is counted and silenced in turn,
so one added there without a test is an error too.

What this cannot see. A guard added to check_frames.py or to the Dart test
is watched only if someone adds a line here. The rules of check_frames.py
are also tried on one real reading, the dry run's of 2026-12-25
(tests/fixtures/): a fault there is seen only if that day's screens show it. Known to be unwatched today:
check_frames.py's « cannot compile the text reader » (no file was found
that makes a correct source fail to compile), and everything a picture
holds that is not text. For the shoot: that no picture file is kept in the
repository (the Dart guard lists the folder; a file cannot be added by a
text mutation, so it was seen red by hand), and the order in which seed.py
checks before it writes (a test asserts that nothing was written, and no
mutation moves a block of code).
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
PLAY, FRAMES, BANNER = T + "play.py", T + "play_screenshots.py", T + "feature_graphic.py"
COMPOSE, CHECK, SWIFT = T + "compose.py", T + "check_frames.py", T + "swift/ReadText.swift"
CLIENT, PRO = T + "screens-client.json", T + "screens.json"
SEED, SALONS, PHOTOS = T + "shoot/seed.py", T + "shoot/salons.json", T + "shoot/photos.json"
BACKEND = "backend/"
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
P = "tests.test_play."
K = "tests.test_check_frames."
R = "tests.test_reader."
S = "tests.test_seed."
D = "dart:the six salons of the shoot (spec §19) "
TAKES = S + "Files.test_a_salon_the_server_would_not_take_or_put_live_is_a_problem"
READ_BACK = S + "Written.test_what_the_server_holds_at_the_end_is_read_back_and_refused_if_it_is_not_the_set"
OTHER_SERVICES = S + "Refusals.test_a_salon_already_there_with_other_services_stops_the_run"
NOT_LOCAL = S + "Local.test_an_address_that_is_not_this_mac_s_is_refused_and_nothing_is_sent"
RECORDED = S + "Files.test_a_picture_without_a_checksum_a_source_or_a_description_is_a_problem"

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

    # ---- Google Play's images, for the two apps -------------------------------
    M("play", "the client app gets Pro's icon", PLAY, 'ICONS / "AppIcon.appiconset/', 'ICONS / "AppIcon-pro.appiconset/',
      P + "Screenshots.test_the_client_app_has_its_six_frames_and_its_own_icon"),
    M("play", "Pro gets the client app's icon", PLAY, 'ICONS / "AppIcon-pro.appiconset/', 'ICONS / "AppIcon.appiconset/',
      P + "Screenshots.test_pro_has_its_eight_frames_and_its_own_icon"),
    M("play", "the client app is the default", PLAY, 'default="pro"', 'default="client"',
      P + "Screenshots.test_no_app_named_is_pro_as_the_written_commands_say"),
    M("play", "every file is named after Pro", FRAMES, 'f"{name}-{sc', 'f"pro-{sc',
      P + "Screenshots.test_the_client_app_has_its_six_frames_and_its_own_icon"),
    M("play", "the iPhone's status bar stays on the screenshots", FRAMES,
      "raw.crop((0, STATUS_BAR_PX, raw", "raw.crop((0, 0, raw",
      P + "Screenshots.test_the_client_app_has_its_six_frames_and_its_own_icon"),
    M("play", "the iPhone's status bar stays on the banner", BANNER,
      "raw.crop((0, STATUS_BAR_PX, raw", "raw.crop((0, 0, raw",
      P + "Banner.test_the_client_app_s_banner_says_what_the_owner_approved"),
    M("play", "the client app's banner says another sentence", PLAY, '"à Abidjan, sans appel."', '"à Abidjan."',
      P + "Banner.test_the_client_app_s_banner_says_what_the_owner_approved"),
    M("play", "Pro's banner says another title", PLAY, 'title="MyWeli Pro"', 'title="MyWeli"',
      P + "Banner.test_pro_s_banner_is_the_one_online"),
    M("play", "the banner shows another frame", PLAY, 'banner_frame="01",  # « Accueil »', 'banner_frame="02",  # « Accueil »',
      P + "Banner.test_the_picture_is_the_first_frame_s_capture"),
    M("play", "the frames are not Play's size", FRAMES, "SIZE = (1080, 1920)", "SIZE = (1080, 2160)",
      P + "Screenshots.test_pro_has_its_eight_frames_and_its_own_icon"),
    M("play", "the icon is not Play's size", FRAMES, "ICON_SIZE = (512, 512)", "ICON_SIZE = (256, 256)",
      P + "Screenshots.test_pro_has_its_eight_frames_and_its_own_icon"),
    M("play", "a file without a prefix belongs to nobody", PLAY, 'book.get("prefix", "pro")', 'book.get("prefix", "")',
      P + "Screenshots.test_pro_has_its_eight_frames_and_its_own_icon"),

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
    M("check", "an ended session's line is no longer refused", CLIENT,
      '"text": "Votre session a expiré"', '"text": "Votre séance a expiré"',
      K + "Never.test_a_session_the_server_ended_is_not_a_frame"),
    M("check", "the bar's own button is refused, not its sentence", CLIENT,
      '"text": "Votre session a expiré"', '"text": "Se connecter"',
      K + "Never.test_the_bar_s_own_button_is_not_a_finding"),
    M("check", "the address a frame is known by is looked for across lines", CHECK,
      "if not any(has(line, address) for line in capture):", "if not has(inside, address):",
      K + "Lines.test_an_address_made_of_two_lines_is_not_the_salon_s"),
    M("check", "an address asked for must be the whole of its line: the seeded line no longer passes for it", CHECK,
      "if not any(has(line, address) for line in capture):", "if not any(line == address for line in capture):",
      K + "Lines.test_a_booking_at_the_seeded_salon_whose_address_begins_like_maison_nala_s"),
    M("check", "the lines refused whole are not looked for", CHECK,
      'for item in never.get("lines", []):', "for item in []:",
      K + "Lines.test_a_booking_at_the_seeded_salon_whose_address_begins_like_maison_nala_s"),
    M("check", "the seeded salon's whole line is refused under another address", CLIENT,
      '"text": "Zone 4, Marcory, Abidjan"', '"text": "Zone 9, Marcory, Abidjan"',
      K + "Lines.test_a_booking_at_the_seeded_salon_whose_address_begins_like_maison_nala_s"),
    M("check", "a line refused whole is looked for across lines: « Abidjan » under Maison Nala's address", CHECK,
      'if any(has(text, item["text"]) for text in lines):', 'if has(everything, item["text"]):',
      K + "Lines.test_maison_nala_s_own_address_is_not_it_even_with_abidjan_under_it"),
    M("check", "a line refused whole is looked for across lines: three place names on the map", CHECK,
      'if any(has(text, item["text"]) for text in lines):', 'if has(everything, item["text"]):',
      K + "Lines.test_place_names_read_one_under_the_other_on_the_map_are_not_an_address"),
    M("check", "a comma the reader dropped hides a line refused whole", CHECK,
      'if any(has(text, item["text"]) for text in lines):', 'if any(item["text"] in text for text in lines):',
      K + "Lines.test_a_reader_that_drops_the_commas_or_changes_case_hides_nothing"),
    # The same line twice in the reader: the first is the strings', the
    # second the whole lines'. Aimed at the first by mistake, the second
    # fault was green on its first run (2026-12-25): each has its own now.
    M("check", "a forbidden string no longer says why", CHECK,
      '''found.append(f"« {item['text']} » is read ({item['why']})")''',
      '''found.append(f"« {item['text']} » is read")''',
      K + "Never.test_every_forbidden_string_is_found_alone", count=2, nth=0),
    M("check", "a line refused whole no longer says why", CHECK,
      '''found.append(f"« {item['text']} » is read ({item['why']})")''',
      '''found.append(f"« {item['text']} » is read")''',
      K + "Lines.test_every_refused_line_is_found_alone_and_says_why", count=2, nth=1),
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
    M("reader", "the ended session's bar is not looked for, from end to end", CLIENT,
      '"text": "Votre session a expiré"', '"text": "Votre séance a expiré"',
      R + "Trial.test_the_ended_session_s_bar_is_found_however_its_sentence_wraps"),
    M("reader", "a forbidden string is looked for in one line at a time: a wrapped sentence is missed", CHECK,
      'if has(everything, item["text"]):', 'if any(has(text, item["text"]) for text in lines):',
      R + "Trial.test_the_ended_session_s_bar_is_found_however_its_sentence_wraps"),
    M("reader", "a line refused whole is not looked for, from end to end", CHECK,
      'for item in never.get("lines", []):', "for item in []:",
      R + "Trial.test_a_refused_line_is_found_whole_and_is_not_made_of_its_words"),
    M("reader", "a line refused whole is made of place names read one under the other", CHECK,
      'if any(has(text, item["text"]) for text in lines):', 'if has(everything, item["text"]):',
      R + "Trial.test_a_refused_line_is_found_whole_and_is_not_made_of_its_words"),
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
    M("captions", "the ended session's line leaves the list", CLIENT,
      '"text": "Votre session a expiré"', '"text": "Votre séance a expiré"',
      "dart:what must never be in frame still lists everything the spec forbids (§7, §11)"),
    M("captions", "the app rewords the ended session's line", LIB + "core/constants/failure_messages.dart",
      "'Votre session a expiré. Reconnectez-vous.'", "'Votre session est terminée. Reconnectez-vous.'",
      "dart:what must never be in frame is still what the app would show"),
    M("captions", "the line refused whole leaves the list", CLIENT,
      '"text": "Zone 4, Marcory, Abidjan"', '"text": "Zone 9, Marcory, Abidjan"',
      "dart:what must never be in frame still lists everything the spec forbids (§7, §11)"),
    M("captions", "the screens file no longer quotes the server's line as its source writes it", CLIENT,
      '''"code": "'address': 'Zone 4, Marcory, Abidjan',"''', '''"code": "'adresse': 'Zone 4, Marcory, Abidjan',"''',
      "dart:what must never be in frame is still what the app would show"),
    M("captions", "the line refused whole loses its tie to the server's source", CLIENT,
      ',\n        "file": "../backend/lib/src/providers_repository.dart",\n'
      '''        "code": "'address': 'Zone 4, Marcory, Abidjan',"''',
      "",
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
    M("captions", "another clock is asked for", CLIENT, '"always": [\n    "09:41"\n  ]', '"always": [\n    "09:42"\n  ]',
      "dart:what must never be in frame the simulator's clock is asked of every frame"),
    M("captions", "the clock is asked as a phone in English prints it (the defect of 2026-12-25)", CLIENT,
      '"always": [\n    "09:41"\n  ]', '"always": [\n    "9:41"\n  ]',
      "dart:what must never be in frame the simulator's clock is asked of every frame"),

    # ---- the salon a frame is taken on (G4) ----------------------------------
    M("check", "the salon's name is not asked for", CHECK,
      'for salon in screen.get("salons", []):', "for salon in []:",
      K + "AlwaysAndLabels.test_a_frame_taken_on_another_salon_than_the_one_meant"),
    M("check", "a salon's name read in the caption counts as in the capture", CHECK,
      "expected(screen, capture, book) + forbidden(caption + capture, book)",
      "expected(screen, caption + capture, book) + forbidden(caption + capture, book)",
      K + "AlwaysAndLabels.test_a_salon_s_name_read_only_in_the_caption_is_not_in_the_capture"),
    M("check", "frame 03 no longer says which salon it is taken on", CLIENT,
      '      "salons": [\n        "Maison Nala"\n      ],\n', "",
      K + "AlwaysAndLabels.test_a_frame_taken_on_another_salon_than_the_one_meant", count=3, nth=2),
    M("check", "frame 04 asks for one of its two bookings only", CLIENT,
      '        "Maison Nala",\n        "Onglerie Zaïa"\n', '        "Maison Nala"\n',
      K + "AlwaysAndLabels.test_one_of_two_bookings_missing_is_said"),
    M("check", "the salon's address is not asked for", CHECK,
      'for address in screen.get("addresses", []):', "for address in []:",
      K + "AlwaysAndLabels.test_the_frame_that_shows_no_name_is_known_by_its_salon_s_address"),
    M("check", "frame 05 no longer says whose booking it is", CLIENT,
      '      "addresses": [\n        "Zone 4, Marcory"\n      ],\n', "",
      K + "AlwaysAndLabels.test_the_frame_that_shows_no_name_is_known_by_its_salon_s_address"),
    M("check", "frame 05 is asked for the salon's name too, the address kept", CLIENT,
      '      "addresses": [\n        "Zone 4, Marcory"\n      ],\n',
      '      "salons": [\n        "Maison Nala"\n      ],\n      "addresses": [\n        "Zone 4, Marcory"\n      ],\n',
      K + "AlwaysAndLabels.test_the_frame_that_shows_no_name_is_known_by_its_salon_s_address"),

    # ---- the rules against what was really read (the dry run of 2026-12-25) --
    M("check", "the clock is asked as « 9:41 », which no capture of the dry run holds", CLIENT,
      '"always": [\n    "09:41"\n  ]', '"always": [\n    "9:41"\n  ]',
      K + "DryRun.test_the_clock_asked_for_is_the_one_the_simulator_printed"),
    M("check", "frame 05 is asked for the salon's name again, which is above the frame", CLIENT,
      '      "addresses": [\n        "Zone 4, Marcory"\n      ],\n', '      "salons": [\n        "Maison Nala"\n      ],\n',
      K + "DryRun.test_a_frame_asks_for_a_salon_only_where_the_dry_run_read_it"),
    M("check", "the map is asked for a salon the dry run did not tap", CLIENT,
      '      "raw": "client-06-carte.png",\n', '      "raw": "client-06-carte.png",\n      "salons": [\n        "Maison Nala"\n      ],\n',
      K + "DryRun.test_a_frame_asks_for_a_salon_only_where_the_dry_run_read_it"),
    M("check", "a word three of the dry run's frames show is forbidden", CLIENT,
      '"text": "Bienvenue"', '"text": "Nouveau"',
      K + "DryRun.test_nothing_forbidden_is_read_but_the_map_s_missing_key"),
    M("check", "the map's missing key is no longer looked for", CLIENT,
      '"text": "API KEY REQUIRED"', '"text": "API KEY MISSING"',
      K + "DryRun.test_nothing_forbidden_is_read_but_the_map_s_missing_key"),
    M("check", "a line both booking pages of the dry run show is refused whole", CLIENT,
      '"text": "Zone 4, Marcory, Abidjan"', '"text": "Zone 4, Marcory"',
      K + "DryRun.test_nothing_forbidden_is_read_but_the_map_s_missing_key"),
    M("check", "one image of the dry run reads its clock on one digit", T + "tests/fixtures/dry-run-2026-12-25.json",
      '"text": "09:41"', '"text": "9:41"',
      K + "DryRun.test_the_clock_asked_for_is_the_one_the_simulator_printed", count=18),
    M("check", "the dry run's reading loses an image", T + "tests/fixtures/dry-run-2026-12-25.json",
      '"raw/client-05-rendez-vous.png"', '"raw/client-05-somewhere.png"',
      K + "DryRun.test_the_reading_is_the_whole_set_and_its_captions_were_read"),

    # ---- the tool that fills the local server: this Mac, or nothing ----------
    M("seed", "the address of every interface counts as this Mac's", SEED,
      'LOCAL = ("127.0.0.1", "::1", "localhost")', 'LOCAL = ("127.0.0.1", "::1", "localhost", "0.0.0.0")', NOT_LOCAL),
    M("seed", "an https address is taken", SEED,
      'port and parts.scheme == "http" and', 'port and parts.scheme in ("http", "https") and', NOT_LOCAL),
    M("seed", "an address with a user name before the host is taken", SEED,
      " and not parts.username\n               and not parts.password and", " and", NOT_LOCAL),
    M("seed", "an address with a path is taken", SEED,
      'and parts.path in ("", "/") and not parts.query and not parts.fragment)', "and not parts.fragment)", NOT_LOCAL),
    M("seed", "an address without a port is taken", SEED,
      "host in LOCAL and port and parts.scheme", "host in LOCAL and parts.scheme", NOT_LOCAL),
    M("seed", "« localhost » is taken wherever it leads", SEED,
      "plainly = all(ipaddress.ip_address(x[4][0]).is_loopback for x in socket.getaddrinfo(host, port))",
      "plainly = bool(socket.getaddrinfo(host, port))",
      S + "Local.test_localhost_is_refused_when_it_does_not_lead_to_this_mac"),
    M("seed", "a proxy named in the environment is used", SEED,
      "return urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)",
      "return urllib.request.build_opener(NoRedirect)",
      S + "Local.test_a_proxy_named_in_the_environment_is_not_used"),
    M("seed", "a redirect is followed", SEED,
      "return urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)",
      "return urllib.request.build_opener(urllib.request.ProxyHandler({}))",
      S + "Local.test_a_redirect_is_not_followed"),
    M("seed", "the server's network address is not tried before seeding", SEED,
      'closed(api.base, "/health", is_myweli, "the server")', "pass",
      S + "Local.test_a_server_that_also_answers_from_the_network_is_refused", count=2, nth=0),
    M("seed", "the server's network address is not tried before accepting", SEED,
      'closed(api.base, "/health", is_myweli, "the server")', "pass",
      S + "Accept.test_it_refuses_the_same_servers_as_the_seeding", count=2, nth=1),
    M("seed", "the pictures' network address is not tried", SEED,
      'closed(photos, f"/{first}", lambda status, body: status == 200 and refused(first, body, book, manifest) is None,\n'
      '           "the pictures\' server")', "pass",
      S + "Local.test_pictures_that_are_also_served_to_the_network_are_refused"),
    M("seed", "any answer on the network address is taken for the server's", SEED,
      "                if not same(r.status, r.read()):\n                    continue\n", "                r.read()\n",
      S + "Local.test_something_else_on_the_network_address_is_not_this_server"),
    M("seed", "this Mac's loopback is tried as a network address", SEED,
      "return sorted({ip for ip in found if not ipaddress.ip_address(ip).is_loopback})", "return sorted(set(found))",
      S + "TheRealNetwork.test_this_mac_s_loopback_is_never_one_of_its_network_addresses"),
    M("seed", "the system's list of addresses is not read", SEED,
      'found += re.findall(r"^\\s*inet (\\d+\\.\\d+\\.\\d+\\.\\d+)", listing, re.M)', "pass",
      S + "TheRealNetwork.test_the_addresses_are_those_the_system_lists_and_the_one_it_would_leave_from"),
    M("seed", "the address this Mac would leave from is not read", SEED,
      "        found.append(s.getsockname()[0])\n", "        pass\n",
      S + "TheRealNetwork.test_the_addresses_are_those_the_system_lists_and_the_one_it_would_leave_from"),
    M("seed", "the pictures are served on every interface", SEED,
      'return http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)',
      'return http.server.ThreadingHTTPServer(("", port), handler)',
      S + "Pictures.test_the_pictures_are_served_to_this_mac_only"),
    M("seed", "a folder is served without being checked", SEED,
      "    found = folder_refused(folder, book, manifest)\n", "    found = []\n",
      S + "Pictures.test_a_folder_with_anything_but_checked_pictures_is_not_served"),

    # ---- … a development server, or nothing ----------------------------------
    M("seed", "only a server that says « prod » is refused", SEED,
      'if doc.get("env") != "dev":', 'if doc.get("env") == "prod":',
      S + "NotDevelopment.test_a_server_that_does_not_say_dev_is_refused"),
    M("seed", "anything that answers 200 on /health is taken for the server", SEED,
      'if status != 200 or doc.get("service") != "myweli-api":', "if status != 200:",
      S + "NotDevelopment.test_something_that_is_not_a_myweli_server_is_refused"),
    M("seed", "the sign-in code is printed", SEED,
      '    code = asked.get("devCode")\n', '    code = asked.get("devCode")\n    say(f"{email}: {code}")\n',
      S + "Written.test_no_code_and_no_token_is_ever_printed"),
    M("seed", "the owner's token is printed", SEED,
      "say(f\"{name:14} {' · '.join(done)}\")", "say(f\"{name:14} {' · '.join(done)} {token}\")",
      S + "Written.test_no_code_and_no_token_is_ever_printed"),

    # ---- … the recorded pictures, or nothing ----------------------------------
    M("seed", "a photograph's bytes are not compared with the record", SEED,
      'return None if hashlib.sha256(data).hexdigest() == p["sha256"] else \\', "return None if data else \\",
      S + "Pictures.test_a_photograph_is_its_recorded_bytes"),
    M("seed", "a plain image may be any picture of the right size", SEED,
      'if im.size != (p["width"], p["height"]) or im.convert("RGB").getextrema() != flat:',
      'if im.size != (p["width"], p["height"]):',
      S + "Pictures.test_a_plain_image_is_its_recorded_colour_and_size_whatever_wrote_it"),
    M("seed", "a plain image may be of any size", SEED,
      'if im.size != (p["width"], p["height"]) or im.convert("RGB").getextrema() != flat:',
      'if im.convert("RGB").getextrema() != flat:',
      S + "Pictures.test_a_plain_image_is_its_recorded_colour_and_size_whatever_wrote_it"),
    M("seed", "a file the manifest does not name is taken", SEED,
      'return "it is not in the manifest"', "return None",
      S + "Pictures.test_a_name_the_manifest_does_not_have_is_refused"),
    M("seed", "the pictures the app will get are not compared with the record", SEED,
      'else refused(name, data, book, manifest)\n            if why:\n                die(f"{salon[\'name\']}',
      'else None\n            if why:\n                die(f"{salon[\'name\']}',
      S + "Refusals.test_a_picture_that_is_not_the_recorded_one_stops_the_run_before_anything_is_written"),
    M("seed", "a picture the pictures' server does not have is not noticed", SEED,
      'why = f"the photos\' server answered {status}" if status != 200 else refused(name, data, book, manifest)',
      "why = refused(name, data, book, manifest) if status == 200 else None",
      S + "Refusals.test_a_picture_the_server_of_pictures_does_not_have_stops_the_run"),
    M("seed", "the cover is the last photo, not the first", SEED,
      'return [salon["cover"], *plain_names(salon["key"])]', 'return [*plain_names(salon["key"]), salon["cover"]]',
      S + "Pictures.test_the_folder_to_serve_gets_the_checked_pictures_and_the_plain_ones_and_nothing_else"),

    # ---- … the shoot's own database, or nothing -------------------------------
    M("seed", "a salon the tool does not know does not stop the run", SEED,
      'strangers = [x for x in live if x.get("id") not in SAMPLES and x.get("name") not in names]', "strangers = []",
      S + "Refusals.test_a_salon_the_tool_does_not_know_stops_the_run_before_anyone_signs_in"),
    M("seed", "the sample salons are known by their names, not their ids", SEED,
      'strangers = [x for x in live if x.get("id") not in SAMPLES and x.get("name") not in names]',
      'strangers = [x for x in live if x.get("name") not in names | '
      '{"Beauté Divine", "Élégance Coiffure", "Barber King", "Nails & Co"}]',
      S + "Refusals.test_a_sample_salon_under_another_id_is_not_hidden_it_stops_the_run"),
    M("seed", "one of the server's sample salons is not known", SEED,
      'SAMPLES = ("provider1", "provider2", "provider3", "provider4")', 'SAMPLES = ("provider1", "provider2", "provider3")',
      S + "Written.test_the_sample_salons_are_hidden_by_their_ids_and_nothing_else_is"),
    M("seed", "every live salon is hidden, the six too", SEED,
      '        if x.get("id") in SAMPLES:\n', "        if True:\n",
      S + "Written.test_a_second_run_adds_nothing"),
    M("seed", "a service whose price changed does not stop the run", SEED,
      "if extra or changed:", "if extra:", OTHER_SERVICES),
    M("seed", "a service the file does not have does not stop the run", SEED,
      "if extra or changed:", "if changed:", OTHER_SERVICES),
    M("seed", "a service whose duration changed is the same service", SEED,
      ' and int(have.get("durationMinutes", -1)) == want["minutes"]', "", OTHER_SERVICES),
    M("seed", "a service whose top price changed is the same service", SEED,
      '\n            and (None if have.get("priceMax") is None else float(have["priceMax"])) == want.get("priceMax"))', ")",
      OTHER_SERVICES),
    M("seed", "a team member the file does not have does not stop the run", SEED,
      'if team - set(salon["team"]):', "if False:",
      S + "Refusals.test_a_salon_already_there_with_another_team_stops_the_run"),

    # ---- … and what the server holds at the end is read back ------------------
    M("seed", "the list's order and length are not compared", SEED,
      'if [x.get("id") for x in live] != ids:', "if len(live) < len(ids):",
      S + "Written.test_a_list_in_another_order_or_with_one_more_is_refused_at_the_end"),
    M("seed", "a rating is not looked for", SEED,
      'if (x.get("rating") or 0) != 0 or (x.get("reviewCount") or 0) != 0:', 'if (x.get("reviewCount") or 0) != 0:', READ_BACK),
    M("seed", "a review is not looked for", SEED,
      'if (x.get("rating") or 0) != 0 or (x.get("reviewCount") or 0) != 0:', 'if (x.get("rating") or 0) != 0:', READ_BACK),
    M("seed", "the badge is not looked for", SEED,
      'if x.get("isVerified") or x.get("verified"):', 'if x.get("isVerified"):', READ_BACK),
    M("seed", "a deposit is not looked for", SEED,
      'if x.get("depositRequired"):', 'if x.get("depositAmount"):', READ_BACK),
    M("seed", "the first photo may be any", SEED,
      "if (x.get(\"imageUrls\") or [None])[0] != f\"{photos}/{salon['cover']}\":", 'if not x.get("imageUrls"):', READ_BACK),
    M("seed", "nothing is read back", SEED,
      "    check(api, book, ids, photos)\n", '    say("read back")\n', READ_BACK),

    # ---- accepting the one booking --------------------------------------------
    M("seed", "with several bookings waiting, the first is accepted", SEED,
      "if len(waiting) != 1:", "if not waiting:",
      S + "Accept.test_with_none_or_with_several_nothing_is_accepted"),
    M("seed", "a booking of another salon is accepted", SEED,
      'if x.get("providerId") == sid and x.get("status") == "pending"]', 'if x.get("status") == "pending"]',
      S + "Accept.test_a_booking_of_another_salon_is_not_accepted_even_if_the_server_hands_it_over"),
    M("seed", "a booking already confirmed counts as waiting", SEED,
      'if x.get("providerId") == sid and x.get("status") == "pending"]', 'if x.get("providerId") == sid]',
      S + "Accept.test_the_one_booking_that_waits_is_accepted_and_no_other"),
    M("seed", "accepting creates the salon when it is not there", SEED,
      "token, sid, _ = owner(api, salon, create=False)", "token, sid, _ = owner(api, salon, create=True)",
      S + "Accept.test_a_salon_that_is_not_on_the_server_is_not_created_to_accept_for_it"),

    # ---- the two files ---------------------------------------------------------
    M("seed", "five salons will do", SEED, "if len(salons) != 6:", "if not salons:",
      S + "Files.test_there_are_six_salons"),
    M("seed", "a salon without a cover is not said so", SEED, "if cover is None:", "if cover is None and False:",
      S + "Files.test_a_salon_without_a_cover_is_a_problem"),
    M("seed", "a cover may be another salon's picture", SEED,
      'elif pictures[cover].get("cover_of") != s.get("key"):', "elif False:",
      S + "Files.test_a_cover_is_a_recorded_picture_given_to_that_salon"),
    M("seed", "a picture given to a salon that does not use it is not said", SEED,
      'if owner is not None and (owner not in keys or next(s for s in salons if s["key"] == owner).get("cover") != p["file"]):',
      "if False:", S + "Files.test_a_cover_is_a_recorded_picture_given_to_that_salon"),
    M("seed", "a picture needs no checksum", SEED,
      'if not re.fullmatch(r"[0-9a-f]{64}", str(p.get("sha256", ""))):', "if False:", RECORDED),
    M("seed", "a picture needs no source", SEED, "if kind(p) is None:", "if False:", RECORDED),
    M("seed", "a picture needs no description", SEED, 'if not p.get("shows"):', "if False:", RECORDED),
    M("seed", "an author alone is a source", SEED,
      'if all(entry.get(k) for k in ("author", "page", "page_says", "page_read")):',
      'if any(entry.get(k) for k in ("author", "page", "page_says", "page_read")):',
      S + "Files.test_a_source_is_a_page_read_on_a_day_or_a_tool_and_its_prompt"),
    M("seed", "a tool's name alone is a source", SEED,
      'if all(entry.get(k) for k in ("tool", "prompt", "made")):', 'if any(entry.get(k) for k in ("tool", "prompt", "made")):',
      S + "Files.test_a_source_is_a_page_read_on_a_day_or_a_tool_and_its_prompt"),
    M("seed", "two services are enough", SEED, 'if len(services) < GATE["services"]:', "if not services:", TAKES),
    M("seed", "a chip may be another kind's", SEED, 'elif s.get("chip") != CHIP[s["type"]]:', "elif False:", TAKES),
    M("seed", "any commune will do", SEED, 'if s.get("commune") not in COMMUNES:', "if False:", TAKES),
    M("seed", "a blank address will do", SEED,
      'if not str(s.get("address", "")).strip():', 'if s.get("address") is None:', TAKES),
    M("seed", "a description may be several sentences", SEED,
      'if not text or text.count(".") != 1 or not text.endswith("."):', "if not text:", TAKES),
    M("seed", "a pin may be anywhere", SEED,
      "\n                and BOX[0][0] <= pin[0] <= BOX[0][1] and BOX[1][0] <= pin[1] <= BOX[1][1]):", "):", TAKES),
    M("seed", "any Ivorian number will do", SEED,
      'if s.get("phone") != PHONE.format(i + 1):', 'if not str(s.get("phone", "")).startswith("+225"):', TAKES),
    M("seed", "an owner may have any address", SEED,
      'if not re.fullmatch(r"[a-z-]+" + re.escape(OWNERS), str(s.get("owner", ""))):',
      'if "@" not in str(s.get("owner", "")):', TAKES),
    M("seed", "a service may cost nothing", SEED, "isinstance(price, int) and price > 0\n", "isinstance(price, int)\n", TAKES),
    M("seed", "a service may last no time", SEED, "isinstance(minutes, int) and minutes > 0\n", "isinstance(minutes, int)\n", TAKES),
    M("seed", "a price range may be upside down", SEED, "isinstance(top, int) and top > price", "isinstance(top, int)", TAKES),
    M("seed", "a team may name someone twice", SEED, "and len(set(team)) == len(team)", "and True", TAKES),
    M("seed", "two salons may share a name", SEED, "if s.get(k) in seen[k]:", "if False:",
      S + "Files.test_two_salons_cannot_share_a_name_a_number_or_an_owner"),
    M("seed", "a featured salon may come after one that is not", SEED,
      'elif s["featured"] and plain_since:', "elif False:", S + "Files.test_the_file_s_order_must_be_the_list_s"),
    M("seed", "a salon may close before it opens", SEED,
      '\n            and hours["open"] < hours["close"]):', "):", S + "Files.test_hours_that_cannot_be_are_a_problem"),
    M("seed", "a week may have an eighth day", SEED,
      'set(hours["days"]) <= set(range(7))', "True", S + "Files.test_hours_that_cannot_be_are_a_problem"),

    # ---- the six salons (the Dart guard, in the mobile suite) -----------------
    M("salons", "a price is not the approved one (the file moves)", SALONS,
      '{"name": "Barbe", "price": 2000, "minutes": 20}', '{"name": "Barbe", "price": 2500, "minutes": 20}',
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "a price is not the approved one (the spec moves)", SPEC,
      "Coupe + barbe 4 500", "Coupe + barbe 5 000", D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "a salon is renamed", SALONS, '"name": "Atelier Tilé"', '"name": "Atelier Tila"',
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "a salon changes chip", SALONS, '"chip": "Spa"', '"chip": "Massage"',
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "a salon changes commune", SALONS, '"commune": "treichville"', '"commune": "marcory"',
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "Maison Nala's address is not the approved one", SALONS,
      '"address": "Zone 4, Marcory"', '"address": "Zone 3, Marcory"',
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "a number is not one of the six of §19.3", SALONS, '"phone": "+2250000000103"', '"phone": "+2250700000103"',
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "a duration the table gives is changed", SALONS,
      '{"name": "Massage relaxant", "price": 20000, "minutes": 60}', '{"name": "Massage relaxant", "price": 20000, "minutes": 45}',
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "a service is dropped", SALONS, '    {"name": "Brushing", "price": 7000, "minutes": 45},\n', "",
      D + "are the ones the owner approved, word for word (§19.3)"),
    M("salons", "another salon gains a team", SALONS, '"team": [],', '"team": ["Awa"],',
      D + "are the ones the owner approved, word for word (§19.3)", count=5, nth=0),
    M("salons", "the server lists a nail salon under another category", BACKEND + "lib/src/salon_provisioning_service.dart",
      "'nailSalon' => 'nails',", "'nailSalon' => 'salon',",
      D + "are each of a kind the server takes, under the chip the app gives it"),
    M("salons", "the server no longer registers a massage studio", BACKEND + "lib/src/salon_provisioning_service.dart",
      "    'nailSalon',\n    'massage',\n    'other',\n", "    'nailSalon',\n    'other',\n",
      D + "are each of a kind the server takes, under the chip the app gives it"),
    M("salons", "the app renames a chip", LIB + "core/constants/salon_categories.dart",
      "chipLabel: 'Onglerie',", "chipLabel: 'Ongles',",
      D + "are each of a kind the server takes, under the chip the app gives it"),
    M("salons", "the tool's chip for a spa is not the app's", SEED, '"spa": "Spa"', '"spa": "Bien-être"',
      D + "are each of a kind the server takes, under the chip the app gives it"),
    M("salons", "the server renames a commune", BACKEND + "lib/src/localities/localities_repository.dart",
      "id: 'treichville',", "id: 'treichville-sud',", D + "are each in a commune the server knows"),
    M("salons", "the tool no longer knows a commune a salon is in", SEED,
      'COMMUNES = ("cocody", "marcory", "plateau", "treichville")', 'COMMUNES = ("cocody", "marcory", "plateau")',
      D + "are each in a commune the server knows"),
    M("salons", "the server asks for four services", BACKEND + "lib/src/salon_provisioning_service.dart",
      "if (services < 3) missing.add('services');", "if (services < 4) missing.add('services');",
      D + "have each what the server asks before a salon goes live"),
    M("salons", "the server asks for four photos", BACKEND + "lib/src/salon_provisioning_service.dart",
      "if (photos < 3) missing.add('photos');", "if (photos < 4) missing.add('photos');",
      D + "have each what the server asks before a salon goes live"),
    M("salons", "the server counts eight digits in an Ivorian number", BACKEND + "lib/src/localities/phone_numbering.dart",
      "{'225': 10}", "{'225': 8}", D + "have each what the server asks before a salon goes live"),
    M("salons", "the tool gives a salon two photos", SEED,
      'return [f"plain-{key}-2.png", f"plain-{key}-3.png"]', 'return [f"plain-{key}-2.png"]',
      D + "have each what the server asks before a salon goes live"),
    M("salons", "the tool believes two services are enough", SEED,
      'GATE = {"description": 1, "services": 3, "photos": 3}', 'GATE = {"description": 1, "services": 2, "photos": 3}',
      D + "have each what the server asks before a salon goes live"),
    M("salons", "a salon is given a rating in the file", SALONS, '"featured": true,', '"featured": true,\n   "rating": 4.8,',
      D + "carry nothing invented beside them: no rating, no review, no badge, no deposit (§19.4)", count=3, nth=0),
    M("salons", "a service is given a deposit in the file", SALONS,
      '{"name": "Coupe femme", "price": 10000, "minutes": 60}', '{"name": "Coupe femme", "price": 10000, "minutes": 60, "deposit": 2000}',
      D + "carry nothing invented beside them: no rating, no review, no badge, no deposit (§19.4)"),
    M("salons", "an owner has a real-looking address", SALONS,
      '"owner": "maison-nala@shoot.myweli.test"', '"owner": "maison-nala@example.com"',
      D + "carry nothing invented beside them: no rating, no review, no badge, no deposit (§19.4)"),
    M("salons", "the frame reader no longer refuses the owners' addresses", CLIENT,
      '"text": "myweli.test"', '"text": "myweli.example"',
      D + "carry nothing invented beside them: no rating, no review, no badge, no deposit (§19.4)"),
    M("salons", "a salon takes a sample salon's name", SALONS, '"name": "Barbier Mivo"', '"name": "Barber King"',
      D + "have names the frame reader does not refuse, and are the salons of the frames that name one"),
    M("salons", "frame 02 no longer says which salon it is taken on", CLIENT,
      '      "salons": [\n        "Maison Nala"\n      ],\n', "",
      D + "have names the frame reader does not refuse, and are the salons of the frames that name one", count=3, nth=1),
    M("salons", "frame 01 no longer says which salon it shows", CLIENT,
      '      "salons": [\n        "Maison Nala"\n      ],\n', "",
      D + "have names the frame reader does not refuse, and are the salons of the frames that name one", count=3, nth=0),
    M("salons", "a frame names a salon that is not one of the six", CLIENT, '"Maison Nala"', '"Maison Lala"',
      D + "have names the frame reader does not refuse, and are the salons of the frames that name one", count=4, nth=1),
    M("salons", "frame 04 names another salon for its pending booking", CLIENT, '"Onglerie Zaïa"', '"Studio Yafa"',
      D + "have names the frame reader does not refuse, and are the salons of the frames that name one"),
    M("salons", "frame 05 carries another salon's address", CLIENT, '"Zone 4, Marcory"', '"Angré, Cocody"',
      D + "the frame that shows no name is known by its salon's address"),
    M("salons", "frame 05 no longer says whose booking it is", CLIENT,
      '      "addresses": [\n        "Zone 4, Marcory"\n      ],\n', "",
      D + "the frame that shows no name is known by its salon's address"),
    M("salons", "frame 05 is asked for the salon's name again", CLIENT,
      '      "addresses": [\n        "Zone 4, Marcory"\n      ],\n', '      "salons": [\n        "Maison Nala"\n      ],\n',
      D + "the frame that shows no name is known by its salon's address"),
    M("salons", "frame 05 is asked for the salon's name too, the address kept", CLIENT,
      '      "addresses": [\n        "Zone 4, Marcory"\n      ],\n',
      '      "salons": [\n        "Maison Nala"\n      ],\n      "addresses": [\n        "Zone 4, Marcory"\n      ],\n',
      D + "the frame that shows no name is known by its salon's address"),
    M("salons", "another of the six salons takes Maison Nala's address", SALONS,
      '"address": "Quartier France-Amérique, Treichville"', '"address": "Zone 4, Marcory"',
      D + "the frame that shows no name is known by its salon's address"),
    M("salons", "the seeded salon moves to another address that still begins like Maison Nala's",
      BACKEND + "lib/src/providers_repository.dart",
      "'address': 'Zone 4, Marcory, Abidjan',", "'address': 'Zone 4, Marcory, Abidjan Sud',",
      D + "a seeded or sample salon whose address would pass for a frame's own has its whole line refused"),
    # The same address twice in the samples: a sample account's first, then
    # the sample salon « Beauté Divine »'s. The second is the one changed.
    M("salons", "a sample salon of the app moves to an address that begins like Maison Nala's",
      LIB + "services/mock/mock_data.dart",
      "address: 'Marcory, Zone 4',", "address: 'Zone 4, Marcory, Koumassi',",
      D + "a seeded or sample salon whose address would pass for a frame's own has its whole line refused",
      count=2, nth=1),
    M("salons", "a seeded address is written in a way the guard does not read",
      BACKEND + "lib/src/providers_repository.dart",
      "    'address': 'Rue des Jardins, Cocody, Abidjan',", """    'address': "Rue des Jardins, Cocody, Abidjan",""",
      D + "a seeded or sample salon whose address would pass for a frame's own has its whole line refused"),
    M("salons", "a sample address is written in a way the guard does not read",
      LIB + "services/mock/mock_data.dart",
      "address: 'Yopougon, Sicogi',", 'address: "Yopougon, Sicogi",',
      D + "a seeded or sample salon whose address would pass for a frame's own has its whole line refused"),
    M("salons", "the seeded salon's whole line is no longer refused", CLIENT,
      '"text": "Zone 4, Marcory, Abidjan"', '"text": "Zone 9, Marcory, Abidjan"',
      D + "a seeded or sample salon whose address would pass for a frame's own has its whole line refused"),
    M("salons", "one of the six salons is at an address the reader refuses", SALONS,
      '"address": "Angré, Cocody"', '"address": "Zone 4, Marcory, Abidjan"',
      D + "a seeded or sample salon whose address would pass for a frame's own has its whole line refused"),
    M("salons", "Maison Nala's address moves in the file and frame 05 does not follow", SALONS,
      '"address": "Zone 4, Marcory"', '"address": "Zone 3, Marcory"',
      D + "the frame that shows no name is known by its salon's address"),
    M("salons", "a checksum is cut short", PHOTOS,
      '"sha256": "3bc39e06eabfd299ad1db56cd9ce9344aaaca53ec18524c8543535747af15801"',
      '"sha256": "3bc39e06eabfd299ad1db56cd9ce9344aaaca53ec18524c8543535747af1580"',
      D + "have each a recorded picture for a cover, or are named as still without one"),
    M("salons", "a photograph's page says another licence", PHOTOS,
      '"page_says": "Free to use under the Unsplash License"', '"page_says": "Unsplash+ License"',
      D + "have each a recorded picture for a cover, or are named as still without one", count=7, nth=0),
    M("salons", "a photograph loses its author", PHOTOS, '"author": "Salah Regouane"', '"author": ""',
      D + "have each a recorded picture for a cover, or are named as still without one"),
    M("salons", "a cover is a file the manifest does not have", SALONS,
      '"cover": "daniel-W2IZ8ZA4w7I-unsplash.jpg"', '"cover": "found-online.jpg"',
      D + "have each a recorded picture for a cover, or are named as still without one"),
    M("salons", "a salon takes the spare picture without the manifest saying so", SALONS,
      '"cover": "iwaria-inc-DzMmp0uewcg-unsplash.jpg"', '"cover": "giorgio-trovato-gI9rvJK61L8-unsplash.jpg"',
      D + "have each a recorded picture for a cover, or are named as still without one"),
    M("salons", "a salon loses its cover and the manifest does not name it", SALONS,
      '"cover": "engin-akyurt-SMwCQZWayj0-unsplash.jpg"', '"cover": null',
      D + "have each a recorded picture for a cover, or are named as still without one"),
    M("salons", "the manifest names as missing a cover that is there", PHOTOS,
      ' "missing": [],', ' "missing": [{"cover_of": "studio-yafa", "why": "none"}],',
      D + "have each a recorded picture for a cover, or are named as still without one"),
    M("seed", "the manifest no longer gives the nail photograph to its salon", PHOTOS,
      '"cover_of": "onglerie-zaia"', '"cover_of": null',
      S + "Files.test_the_committed_files_have_no_problem_and_a_cover_for_each_salon"),
    M("salons", "the manifest gives a picture to another salon", PHOTOS, '"cover_of": "barbier-mivo"', '"cover_of": "atelier-tile"',
      D + "have each a recorded picture for a cover, or are named as still without one"),
    M("salons", "the tool takes the address of every interface", SEED,
      'LOCAL = ("127.0.0.1", "::1", "localhost")', 'LOCAL = ("127.0.0.1", "::1", "localhost", "0.0.0.0")',
      D + "are written by a tool that speaks to this Mac only, through routes the server has"),
    M("salons", "the tool serves the pictures on every interface", SEED,
      'return http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)',
      'return http.server.ThreadingHTTPServer(("", port), handler)',
      D + "are written by a tool that speaks to this Mac only, through routes the server has"),
    M("salons", "the server seeds a sample salon the tool does not know", BACKEND + "lib/src/providers_repository.dart",
      "    'id': 'provider4',\n", "    'id': 'provider5',\n",
      D + "are written by a tool that speaks to this Mac only, through routes the server has"),
    M("salons", "the tool calls a route the server does not have", SEED,
      'api.call("POST", f"/providers/{sid}/publish", token)', 'api.call("POST", f"/providers/{sid}/golive", token)',
      D + "are written by a tool that speaks to this Mac only, through routes the server has"),
    M("salons", "a route the tool calls no longer takes its verb", BACKEND + "routes/providers/[id]/publish.dart",
      "HttpMethod.post", "HttpMethod.put",
      D + "are written by a tool that speaks to this Mac only, through routes the server has"),
]

# Every refusal of those files, silenced in turn: `die(`
# becomes `str(` (the Play files say `c.die(`, compose's). The watch is the
# file's whole test module.
DIE = r"(?<!def )(?<![\w.])(?:c\.)?die\("
DIES = [(COMPOSE, 16, "compose", "tests.test_compose"), (PLAY, 2, "play", "tests.test_play"),
        (FRAMES, 2, "play", "tests.test_play"), (BANNER, 2, "play", "tests.test_play"), (SEED, 32, "seed", "tests.test_seed")]
MODULES = {d[3] for d in DIES}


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
        # --no-pub: the control before the first mutation has fetched the
        # packages. Asked again for each mutation, the fetch twice waited
        # minutes on a stalled connection (2026-12-25), holding Flutter's lock
        # against every other test run on this Mac.
        code, out = sh(["flutter", "test", "--no-pub", DART_TEST, "--plain-name", name], MOBILE)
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
        red, out = watched_module(m.watch) if m.watch in MODULES else watched(m.watch)
    finally:
        path.write_bytes(original)
    if git("status", "--porcelain").strip():
        sys.exit(f"mutations: {m.file} was not restored — stop and look")
    return ("RED", "") if red else ("GREEN", out[-1500:])


def dies() -> list[M]:
    out = []
    for file, watched_count, group, module in DIES:
        text, name = committed(file).decode("utf-8"), file.rsplit("/", 1)[1]
        calls = list(re.finditer(DIE, text))
        found = [x.start() for x in calls]
        if len(found) != watched_count:
            sys.exit(f"mutations: {name} has {len(found)} refusals, {watched_count} are watched. "
                     "Write a test for the new one, then change the number here.")
        for at, die in ((x.start(), x.group()) for x in calls):
            line = text.count("\n", 0, at) + 1
            said = re.search(r'f?[\'"]([^\'"]{0,46})', text[at:]).group(1)
            out.append(M(group, f"{name}:{line} no longer refuses « {said}… »", file,
                         die, "str(", module, count=text.count(die), nth=text[:at].count(die)))
    return out


def main() -> None:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    todo = dies() + MANUAL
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
