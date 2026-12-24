"""The seeding tool of the shoot, shoot/seed.py (spec §19.8, guard G3).

What is tried here is what the tool refuses and what it writes, against a
stand-in for the development server. The stand-in answers as the real one
did on 2026-12-24, when the tool was run against it on this Mac (spec
§19.10): the routes, the statuses and the fields the tool reads. It proves
the tool, not the server: a route the server changes is seen by the next
dry run, and by the Dart guard that looks for each route's file.

The pictures are made here. The set's own photographs are not in the
repository, and no test opens them.
"""

from __future__ import annotations

import contextlib
import copy
import functools
import hashlib
import http.server
import io
import json
import os
import re
import socket
import sys
import tempfile
import threading
import unittest
import urllib.parse
from pathlib import Path
from unittest import mock

from PIL import Image

from shoot import seed

BOOK = json.loads(seed.SALONS.read_text(encoding="utf-8"))
MANIFEST = json.loads(seed.MANIFEST.read_text(encoding="utf-8"))
CODE, TOKEN = "731942", "tok-"   # what must never be printed
ADMIN = {"SHOOT_ADMIN_EMAIL": "admin@shoot.myweli.test", "SHOOT_ADMIN_PASSWORD": "local-only"}
SAMPLE_NAMES = ["Beauté Divine", "Élégance Coiffure", "Barber King", "Nails & Co"]


# ---- a net under every test ---------------------------------------------------

CONNECT = socket.create_connection
OWN: set[str] = set()


def only_this_mac(address, *a, **k):
    """No test reaches another machine, even when the tool is broken on
    purpose (tests/mutations.py silences each refusal in turn, and one of the
    addresses tried is production's). This Mac's own network addresses are
    let through: the tool asks them whether the server answers there."""
    if address[0] not in {"127.0.0.1", "::1", "localhost"} | OWN:
        raise AssertionError(f"a test tried to reach {address[0]}")
    return CONNECT(address, *a, **k)


def setUpModule():
    OWN.update(seed.network_addresses())
    socket.create_connection = only_this_mac


def tearDownModule():
    socket.create_connection = CONNECT


# ---- a stand-in for the development server -----------------------------------

class Fake:
    """The routes seed.py calls, kept in memory. `calls` is every request,
    `writes` every one that is not a read."""

    def __init__(self, env: str = "dev", code: bool = True, service: str = "myweli-api", samples: bool = True):
        self.env, self.code, self.service = env, code, service
        self.salons: dict[str, dict] = {}
        self.accounts: dict[str, str] = {}      # owner's e-mail → salon's id
        self.pending: set[str] = set()          # salons that asked to go live
        self.bookings: list[dict] = []
        self.calls: list[tuple[str, str]] = []
        self.redirect: str | None = None
        self.tamper = lambda doc: doc           # what the list says of a salon
        self.bend = lambda method, path, status, doc: (status, doc)   # an answer the real server never gave
        self.leak = False                       # hand every salon's bookings to any owner
        self.clock = 1798113616000000
        if samples:
            for i, name in enumerate(SAMPLE_NAMES):
                self.salons[f"provider{i + 1}"] = self.blank(f"provider{i + 1}", name, status="active", rating=4.5 + i / 10,
                                                             reviewCount=80 + i)
        fake = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def answer(self, status: int, doc: dict, headers: dict | None = None):
                raw = json.dumps(doc).encode("utf-8")
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                for k, v in (headers or {}).items():
                    self.send_header(k, v)
                self.end_headers()
                self.wfile.write(raw)

            def handle_any(self):
                length = int(self.headers.get("Content-Length") or 0)
                body = json.loads(self.rfile.read(length)) if length else {}
                token = (self.headers.get("Authorization") or "").removeprefix("Bearer ")
                parts = urllib.parse.urlsplit(self.path)
                fake.calls.append((self.command, parts.path))
                if fake.redirect:
                    return self.answer(302, {}, {"Location": fake.redirect + parts.path})
                status, doc = fake.route(self.command, parts.path, urllib.parse.parse_qs(parts.query), token, body)
                self.answer(*fake.bend(self.command, parts.path, status, doc))

            do_GET = do_POST = do_PUT = do_PATCH = handle_any

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.base = f"http://127.0.0.1:{self.server.server_address[1]}"
        threading.Thread(target=lambda: self.server.serve_forever(poll_interval=0.02), daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()

    @property
    def writes(self) -> list[tuple[str, str]]:
        return [c for c in self.calls if c[0] != "GET"]

    def blank(self, sid: str, name: str, **more) -> dict:
        doc = {"id": sid, "name": name, "description": "", "address": "", "commune": None, "areaId": None,
               "latitude": None, "longitude": None, "phoneNumber": "", "category": "salon", "imageUrls": [],
               "services": [], "artists": [], "availability": {"weeklySchedule": {}}, "status": "draft",
               "rating": 0, "reviewCount": 0, "verified": False, "featured": False, "depositRequired": False}
        doc.update(more)
        return doc

    def new_id(self, prefix: str) -> str:
        self.clock += 4000
        return f"{prefix}_{self.clock}"

    def listed(self) -> list[dict]:
        live = [s for s in self.salons.values() if s["status"] not in ("suspended", "draft")]
        live.sort(key=lambda s: s["id"])
        live.sort(key=lambda s: (s["featured"], s["rating"]), reverse=True)
        return [self.tamper(copy.deepcopy(s)) for s in live]

    def route(self, method: str, path: str, query: dict, token: str, body: dict) -> tuple[int, dict]:
        if (method, path) == ("GET", "/health"):
            return 200, {"status": "ok", "service": self.service, "env": self.env}
        if (method, path) == ("GET", "/providers"):
            page, size = int(query.get("page", ["1"])[0]), int(query.get("pageSize", ["20"])[0])
            every = self.listed()
            return 200, {"items": every[(page - 1) * size:page * size], "page": page, "pageSize": size, "total": len(every)}
        if (method, path) == ("POST", "/auth/provider/email/otp/request"):
            return 202, ({"devCode": CODE, "expiresInSeconds": 600} if self.code else {"expiresInSeconds": 600})
        if (method, path) == ("POST", "/auth/provider/email/otp/verify"):
            if body.get("code") != CODE:
                return 401, {"error": "invalid_code"}
            sid = self.accounts.get(body.get("email"))
            if sid is None:
                return 404, {"error": "provider_not_found"}
            return 200, {"accessToken": TOKEN + body["email"], "provider": {"id": "account", "providerId": sid}}
        if (method, path) == ("POST", "/auth/provider/register"):
            if body.get("code") != CODE or not re.fullmatch(r"\+225\d{10}", body.get("phoneNumber", "")):
                return 400, {"error": "invalid_input"}
            if body.get("businessType") not in ("salon", "barber", "spa", "nailSalon", "massage", "other"):
                return 400, {"error": "invalid_business_type"}
            if body.get("areaId") not in ("cocody", "marcory", "plateau", "yopougon", "treichville"):
                return 400, {"error": "invalid_area"}
            sid = self.new_id("provider")
            category = {"barber": "barber", "spa": "spa", "nailSalon": "nails", "massage": "massage"}.get(body["businessType"], "salon")
            self.salons[sid] = self.blank(sid, body["businessName"], address=body.get("address") or "", areaId=body["areaId"],
                                          commune=body["areaId"].capitalize(), phoneNumber=body["phoneNumber"], category=category)
            self.accounts[body["email"]] = sid
            return 201, {"accessToken": TOKEN + body["email"], "provider": {"id": "account", "providerId": sid}}
        if (method, path) == ("POST", "/admin/auth/login"):
            good = (body.get("email"), body.get("password")) == tuple(ADMIN.values())
            return (200, {"accessToken": TOKEN + "admin"}) if good else (401, {"error": "invalid_credentials"})

        m = re.fullmatch(r"/admin/(providers|salons)/([^/]+)/(suspend|feature|validation/approve)", path)
        if m and method == "POST":
            if token != TOKEN + "admin":
                return 401, {"error": "unauthorized"}
            salon = self.salons.get(m.group(2))
            if salon is None:
                return 404, {"error": "not_found"}
            if m.group(3) == "suspend":
                salon["status"] = "suspended"
            elif m.group(3) == "feature":
                if not isinstance(body.get("featured"), bool):
                    return 400, {"error": "invalid_input"}
                salon["featured"] = body["featured"]
            else:
                if salon["id"] not in self.pending or body.get("from") != "pending":
                    return 409, {"error": "validation_not_pending"}
                self.pending.discard(salon["id"])
                salon["status"] = "active"
                return 200, {"salonStatus": "active", "validation": {"state": "approved", "wentLive": True}}
            return 200, copy.deepcopy(salon)

        sid = self.accounts.get(token.removeprefix(TOKEN))
        mine = self.salons.get(sid) if sid else None
        if mine is None:
            return 401, {"error": "unauthorized"}
        if (method, path) == ("GET", "/me/provider"):
            state = "pending" if sid in self.pending else ("approved" if mine["status"] == "active" else None)
            return 200, {"provider": copy.deepcopy(mine), "validation": {"state": state} if state else None}
        if (method, path) == ("GET", "/appointments"):
            return 200, {"items": [b for b in self.bookings if self.leak or b["providerId"] == sid], "page": 1,
                         "pageSize": 20, "total": len(self.bookings)}
        m = re.fullmatch(r"/appointments/([^/]+)/accept", path)
        if m and method == "POST":
            booking = next((b for b in self.bookings if b["id"] == m.group(1) and b["providerId"] == sid), None)
            if booking is None or booking["status"] != "pending":
                return 409, {"error": "invalid_transition"}
            booking["status"] = "confirmed"
            return 200, dict(booking)
        m = re.fullmatch(r"/providers/([^/]+)(/[a-z]+)?", path)
        if not m or m.group(1) != sid:
            return 403, {"error": "forbidden"}
        what = m.group(2)
        if method == "PATCH" and what is None:
            mine.update({k: v for k, v in body.items() if k in ("name", "description", "address", "phoneNumber",
                                                                 "latitude", "longitude")})
            return 200, copy.deepcopy(mine)
        if (method, what) == ("POST", "/services"):
            made = {"id": self.new_id("service"), "name": body["name"], "price": float(body["price"]),
                    "priceMax": None if body.get("priceMax") is None else float(body["priceMax"]),
                    "durationMinutes": int(body["durationMinutes"]), "active": True}
            mine["services"].append(made)
            return 201, made
        if (method, what) == ("POST", "/artists"):
            made = {"id": self.new_id("artist"), "name": body["name"], "imageUrl": None}
            mine["artists"].append(made)
            return 201, made
        if (method, what) == ("PUT", "/gallery"):
            mine["imageUrls"] = list(body["imageUrls"])
            return 200, {"imageUrls": mine["imageUrls"]}
        if (method, what) == ("PUT", "/availability"):
            mine["availability"] = {"weeklySchedule": {k: v for k, v in body["weeklySchedule"].items() if v}}
            return 200, mine["availability"]
        if (method, what) == ("POST", "/publish"):
            missing = [k for k, short in (
                ("profile", not (mine["description"] and mine["address"] and mine["commune"])),
                ("location", mine["latitude"] is None),
                ("services", len(mine["services"]) < 3),
                ("photos", len(mine["imageUrls"]) < 3),
                ("availability", not mine["availability"]["weeklySchedule"])) if short]
            if missing:
                return 409, {"error": "incomplete", "missing": missing}
            self.pending.add(sid)
            return 202, {"validation": {"state": "pending", "wentLive": False}}
        return 404, {"error": "not_found"}


# ---- the files and the pictures of one test -----------------------------------

class Kit:
    """A folder for one test: the committed salons with a cover for each, a
    manifest of pictures made here, the pictures, and a server for them."""

    def __init__(self, tmp: str):
        self.tmp = Path(tmp)
        self.book, self.manifest = copy.deepcopy(BOOK), copy.deepcopy(MANIFEST)
        self.source, self.served = self.tmp / "source", self.tmp / "served"
        self.source.mkdir()
        self.manifest["photographs"] = []
        for i, salon in enumerate(self.book["salons"]):
            name = f"cover-{salon['key']}.png"
            Image.new("RGB", (64, 48), (40 + 30 * i, 90, 120)).save(self.source / name, "PNG")
            self.manifest["photographs"].append({
                "file": name, "sha256": hashlib.sha256((self.source / name).read_bytes()).hexdigest(),
                "tool": "PIL, in a test", "prompt": "none: a flat colour", "made": "2026-12-24",
                "shows": "A flat colour.", "cover_of": salon["key"]})
            salon["cover"] = name
        self.write()
        self.shelf = None

    def write(self) -> None:
        (self.tmp / "salons.json").write_text(json.dumps(self.book, ensure_ascii=False), encoding="utf-8")
        (self.tmp / "photos.json").write_text(json.dumps(self.manifest, ensure_ascii=False), encoding="utf-8")

    @property
    def files(self) -> list[str]:
        return ["--salons", str(self.tmp / "salons.json"), "--manifest", str(self.tmp / "photos.json")]

    def serve(self) -> str:
        """Prepare the folder with the tool itself, and serve it."""
        code, _, err = run(*self.files, "photos", "--from", str(self.source), "--to", str(self.served))
        assert code == 0, err
        handler = functools.partial(Quiet, directory=str(self.served))
        self.shelf = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=lambda: self.shelf.serve_forever(poll_interval=0.02), daemon=True).start()
        return f"http://127.0.0.1:{self.shelf.server_address[1]}"

    def close(self) -> None:
        if self.shelf:
            self.shelf.shutdown()
            self.shelf.server_close()


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a):
        pass


def run(*argv: str, env: dict | None = None) -> tuple[int, str, str]:
    """One run of seed.py: how it ended, what it printed, what it said."""
    so, se, code = io.StringIO(), io.StringIO(), 0
    with mock.patch.object(sys, "argv", ["seed.py", *argv]), mock.patch.dict(os.environ, env or {}), \
            contextlib.redirect_stdout(so), contextlib.redirect_stderr(se):
        try:
            seed.main()
        except SystemExit as e:
            code = e.code or 0
    return code, so.getvalue(), se.getvalue()


class WithServer(unittest.TestCase):
    """A stand-in server, a kit, and the pictures served. This Mac's network
    addresses are not asked for, except by the tests that are about them:
    on this Mac each one costs seconds of waiting for an answer that does
    not come."""

    fake_options: dict = {}
    network: list[str] | None = []

    def setUp(self):
        if self.network is not None:
            patcher = mock.patch.object(seed, "network_addresses", return_value=self.network)
            patcher.start()
            self.addCleanup(patcher.stop)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.kit = Kit(tmp.name)
        self.addCleanup(self.kit.close)
        self.fake = Fake(**self.fake_options)
        self.addCleanup(self.fake.close)
        self.photos = self.kit.serve()

    def seed(self, api: str | None = None, photos: str | None = None, env: dict | None = ADMIN):
        return run(*self.kit.files, "seed", "--api", self.fake.base if api is None else api,
                   "--photos", self.photos if photos is None else photos, env=env)

    def names(self) -> list[str]:
        return [s["name"] for s in self.fake.listed()]


# ---- the two files ----------------------------------------------------------------

class Files(unittest.TestCase):
    def found(self, change) -> list[str]:
        """The problems of the committed salons, with pictures made here for
        covers, once `change` is made to that copy."""
        with tempfile.TemporaryDirectory() as tmp:
            kit = Kit(tmp)
            change(kit.book, kit.manifest)
            return seed.problems(kit.book, kit.manifest)

    def test_the_committed_files_have_no_problem_and_a_cover_for_each_salon(self):
        # Decision 425: the last two covers were picked on 2026-12-24.
        self.assertEqual(seed.problems(BOOK, MANIFEST), [])
        self.assertEqual(MANIFEST["missing"], [])
        given = {p["cover_of"]: p["file"] for p in MANIFEST["photographs"] if p["cover_of"]}
        self.assertEqual({s["key"]: s["cover"] for s in BOOK["salons"]}, given)
        self.assertEqual(len(given), 6)
        # One photograph is the spare: it is recorded and given to no salon.
        self.assertEqual([p["file"] for p in MANIFEST["photographs"] if p["cover_of"] is None],
                         ["giorgio-trovato-gI9rvJK61L8-unsplash.jpg"])

    def test_a_salon_without_a_cover_is_a_problem(self):
        def none(book, manifest):
            book["salons"][5]["cover"] = None
            manifest["photographs"][5]["cover_of"] = None
        self.assertEqual(self.found(none), [
            "Studio Yafa: no cover yet (decision 425: the picture is still to be chosen)"])

    def test_with_a_cover_for_each_the_files_have_no_problem(self):
        self.assertEqual(self.found(lambda book, manifest: None), [])

    def test_nothing_is_done_with_files_that_have_a_problem(self):
        with tempfile.TemporaryDirectory() as tmp:
            kit = Kit(tmp)
            kit.book["salons"][5]["cover"] = None
            kit.manifest["photographs"][5]["cover_of"] = None
            kit.write()
            for command in (["check"], ["photos", "--from", "/nowhere", "--to", "/nowhere"], ["serve", "--dir", "/nowhere"],
                            ["seed", "--api", "http://127.0.0.1:1", "--photos", "http://127.0.0.1:2"],
                            ["accept", "--api", "http://127.0.0.1:1", "--salon", "maison-nala"]):
                with self.subTest(command=command[0]):
                    code, out, err = run(*kit.files, *command, env=ADMIN)
                    self.assertEqual(code, 1)
                    self.assertIn("the files are not ready", err)
                    self.assertIn("Studio Yafa: no cover yet", err)

    def test_the_committed_files_pass_the_tool_s_own_check(self):
        code, out, err = run("check")
        self.assertEqual((code, err), (0, ""))
        self.assertIn("6 salons and 7 pictures: nothing to say", out)

    def test_a_cover_is_a_recorded_picture_given_to_that_salon(self):
        def other(book, manifest):
            book["salons"][0]["cover"] = "from-somewhere.jpg"
        self.assertEqual(self.found(other), [
            "Maison Nala: its cover « from-somewhere.jpg » is not in the manifest",
            "cover-maison-nala.png: the manifest makes it the cover of « maison-nala », and salons.json does not"])

        def swapped(book, manifest):
            book["salons"][0]["cover"] = book["salons"][1]["cover"]
        found = self.found(swapped)
        self.assertIn("Maison Nala: the manifest does not give « cover-atelier-tile.png » to this salon", found)

    def test_a_picture_without_a_checksum_a_source_or_a_description_is_a_problem(self):
        def bare(book, manifest):
            manifest["photographs"][2] = {"file": "cover-barbier-mivo.png", "cover_of": "barbier-mivo"}
        self.assertEqual(self.found(bare), [
            "cover-barbier-mivo.png: no SHA-256",
            "cover-barbier-mivo.png: no source (an author and a page read on a day, or a tool and its prompt)",
            "cover-barbier-mivo.png: nothing says what it shows"])

    def test_a_source_is_a_page_read_on_a_day_or_a_tool_and_its_prompt(self):
        page = {"author": "A", "page": "https://example.org/p", "page_says": "Free to use", "page_read": "2026-12-24"}
        made = {"tool": "T", "prompt": "a prompt", "made": "2026-12-24"}
        self.assertEqual(seed.kind(page), "photograph")
        self.assertEqual(seed.kind(made), "generated")
        for missing in page:
            self.assertIsNone(seed.kind({k: v for k, v in page.items() if k != missing}), missing)
        for missing in made:
            self.assertIsNone(seed.kind({k: v for k, v in made.items() if k != missing}), missing)
        for entry in MANIFEST["photographs"]:
            self.assertEqual(seed.kind(entry), "photograph", entry["file"])

    def test_a_salon_the_server_would_not_take_or_put_live_is_a_problem(self):
        cases = {
            "two services": (lambda s: s["services"].pop(), "2 services, and the server asks for 3"),
            "a kind the server does not know": (lambda s: s.update(type="hammam"), "is not a kind of salon the server takes"),
            "a chip that is not its kind's": (lambda s: s.update(chip="Spa"), "is listed under « Coiffure »"),
            "a commune the server does not know": (lambda s: s.update(commune="bingerville"), "is not a commune the server knows"),
            "no address": (lambda s: s.update(address=" "), "no address"),
            "two sentences": (lambda s: s.update(description="Un salon. Sur rendez-vous."), "is not one sentence"),
            "a pin in the sea": (lambda s: s.update(pin=[4.9, -3.99]), "is not a point of Abidjan"),
            "a real-looking number": (lambda s: s.update(phone="+2250700000101"), "its number is not +2250000000102"),
            "an owner at a real domain": (lambda s: s.update(owner="atelier-tile@example.com"), "does not end with @shoot.myweli.test"),
            "a price of nothing": (lambda s: s["services"][0].update(price=0), "has no name, price or duration"),
            "a range upside down": (lambda s: s["services"][0].update(priceMax=1000), "has no name, price or duration"),
            "no duration": (lambda s: s["services"][0].update(minutes=0), "has no name, price or duration"),
            "a team of one name twice": (lambda s: s.update(team=["Awa", "Awa"]), "is not a list of different first names"),
        }
        for what, (change, said) in cases.items():
            with self.subTest(what):
                found = self.found(lambda book, manifest: change(book["salons"][1]))
                self.assertEqual(len(found), 1, found)
                self.assertIn("Atelier Tilé", found[0])
                self.assertIn(said, found[0])

    def test_two_salons_cannot_share_a_name_a_number_or_an_owner(self):
        def twin(book, manifest):
            book["salons"][4].update(name="Maison Nala", owner="maison-nala@shoot.myweli.test")
        found = self.found(twin)
        self.assertIn("Maison Nala: its name is another salon's too", found)
        self.assertIn("Maison Nala: its owner is another salon's too", found)

    def test_the_file_s_order_must_be_the_list_s(self):
        def late(book, manifest):
            book["salons"][4]["featured"] = True
        self.assertEqual(self.found(late), [
            "Institut Kéwa: it is featured and comes after Onglerie Zaïa, which is not: "
            "the file's order would not be the list's"])

    def test_there_are_six_salons(self):
        found = self.found(lambda book, manifest: book["salons"].pop())
        self.assertIn("there are 5 salons, not six", found)

    def test_hours_that_cannot_be_are_a_problem(self):
        for change in (dict(days=[]), dict(days=[7]), dict(open="18:00", close="09:00"), dict(open="9h")):
            with self.subTest(change):
                found = self.found(lambda book, manifest: book["hours"].update(change))
                self.assertEqual(len(found), 1, found)
                self.assertIn("the opening hours", found[0])


# ---- the pictures -----------------------------------------------------------------

class Pictures(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.kit = Kit(tmp.name)
        self.addCleanup(self.kit.close)

    def refused(self, name: str, data: bytes) -> str | None:
        return seed.refused(name, data, self.kit.book, self.kit.manifest)

    def test_a_photograph_is_its_recorded_bytes(self):
        name = "cover-maison-nala.png"
        data = (self.kit.source / name).read_bytes()
        self.assertIsNone(self.refused(name, data))
        changed = bytearray(data)
        changed[-10] ^= 1
        self.assertEqual(self.refused(name, bytes(changed)), "its bytes are not the ones the manifest records (SHA-256)")
        # Another picture of the manifest under this name is not this picture.
        self.assertIsNotNone(self.refused(name, (self.kit.source / "cover-studio-yafa.png").read_bytes()))

    def test_a_plain_image_is_its_recorded_colour_and_size_whatever_wrote_it(self):
        p = self.kit.manifest["plain"]

        def png(size, colour, kind="PNG") -> bytes:
            out = io.BytesIO()
            Image.new("RGB", size, colour).save(out, kind)
            return out.getvalue()
        size, colour = (p["width"], p["height"]), seed.rgb(p["colour"])
        self.assertEqual(colour, (0xE8, 0xE2, 0xDA))
        self.assertIsNone(self.refused("plain-studio-yafa-2.png", seed.plain_image(self.kit.manifest)))
        self.assertIsNone(self.refused("plain-studio-yafa-3.png", png(size, colour)))
        wrong = "it is not the plain image the manifest describes"
        self.assertEqual(self.refused("plain-studio-yafa-2.png", png(size, (0xE8, 0xE2, 0xDB))), wrong)
        self.assertEqual(self.refused("plain-studio-yafa-2.png", png((p["width"], p["height"] + 1), colour)), wrong)
        dotted = Image.new("RGB", size, colour)
        dotted.putpixel((700, 500), (0, 0, 0))
        out = io.BytesIO()
        dotted.save(out, "PNG")
        self.assertEqual(self.refused("plain-studio-yafa-2.png", out.getvalue()), wrong)
        self.assertEqual(self.refused("plain-studio-yafa-2.png", b"not a picture"), "it is not an image")

    def test_a_name_the_manifest_does_not_have_is_refused(self):
        data = seed.plain_image(self.kit.manifest)
        for name in ("holiday.jpg", "plain-somewhere-2.png", "plain-maison-nala-4.png", "cover-maison-nala.PNG"):
            with self.subTest(name):
                self.assertEqual(self.refused(name, data), "it is not in the manifest")

    def test_the_folder_to_serve_gets_the_checked_pictures_and_the_plain_ones_and_nothing_else(self):
        (self.kit.source / "holiday.jpg").write_bytes(b"not for the shoot")
        before = {p.name: p.read_bytes() for p in self.kit.source.iterdir()}
        code, out, err = run(*self.kit.files, "photos", "--from", str(self.kit.source), "--to", str(self.kit.served))
        self.assertEqual(code, 0, err)
        self.assertEqual({p.name: p.read_bytes() for p in self.kit.source.iterdir()}, before, "the source is only read")
        made = sorted(p.name for p in self.kit.served.iterdir())
        self.assertEqual(len(made), 6 + 12)
        self.assertNotIn("holiday.jpg", made)
        self.assertIn("left     holiday.jpg: not in the manifest, not copied", out)
        self.assertEqual(seed.folder_refused(self.kit.served, self.kit.book, self.kit.manifest), [])
        for salon in self.kit.book["salons"]:
            self.assertEqual(seed.photos_of(salon)[0], salon["cover"], "the cover is the first photo")
            for name in seed.photos_of(salon):
                self.assertIn(name, made)

    def test_a_changed_picture_is_not_copied(self):
        (self.kit.source / "cover-barbier-mivo.png").write_bytes(b"another file under the same name")
        code, out, err = run(*self.kit.files, "photos", "--from", str(self.kit.source), "--to", str(self.kit.served))
        self.assertEqual(code, 1)
        self.assertIn("cover-barbier-mivo.png: its bytes are not the ones the manifest records", err)
        self.assertFalse((self.kit.served / "cover-barbier-mivo.png").exists())

    def test_a_picture_of_the_manifest_that_is_not_there_stops_it(self):
        (self.kit.source / "cover-studio-yafa.png").unlink()
        code, out, err = run(*self.kit.files, "photos", "--from", str(self.kit.source), "--to", str(self.kit.served))
        self.assertEqual(code, 1)
        self.assertIn("cover-studio-yafa.png is in the manifest and not in", err)

    def test_a_folder_that_holds_other_files_is_not_written_into(self):
        self.kit.served.mkdir()
        (self.kit.served / "notes.txt").write_text("someone's")
        code, out, err = run(*self.kit.files, "photos", "--from", str(self.kit.source), "--to", str(self.kit.served))
        self.assertEqual(code, 1)
        self.assertIn("holds files this tool did not put there (notes.txt)", err)
        self.assertEqual([p.name for p in self.kit.served.iterdir()], ["notes.txt"])

    def test_a_folder_with_anything_but_checked_pictures_is_not_served(self):
        self.kit.serve()
        (self.kit.served / "notes.txt").write_text("someone's")
        (self.kit.served / "cover-atelier-tile.png").write_bytes(b"changed")
        (self.kit.served / "more").mkdir()
        with mock.patch.object(seed, "listener", side_effect=AssertionError("it was served")):
            code, out, err = run(*self.kit.files, "serve", "--dir", str(self.kit.served))
        self.assertEqual(code, 1)
        self.assertIn("this folder is not served", err)
        self.assertIn("notes.txt: it is not in the manifest", err)
        self.assertIn("cover-atelier-tile.png: its bytes are not the ones the manifest records", err)
        self.assertIn("more: it is a folder", err)

    def test_the_pictures_are_served_to_this_mac_only(self):
        self.kit.serve()
        server = seed.listener(self.kit.served, 0)
        self.addCleanup(server.server_close)
        self.assertEqual(server.server_address[0], "127.0.0.1")
        # And there is no option to serve them wider.
        for option in ("--bind", "--host", "--address"):
            code, out, err = run(*self.kit.files, "serve", "--dir", str(self.kit.served), option, "0.0.0.0")
            self.assertEqual(code, 2, option)
            self.assertIn("unrecognized arguments", err)


# ---- this Mac, or nothing -------------------------------------------------------------

class Local(WithServer):
    def test_an_address_that_is_not_this_mac_s_is_refused_and_nothing_is_sent(self):
        port = self.fake.server.server_address[1]
        elsewhere = [f"http://192.168.1.20:{port}", "https://api.myweli.com", f"https://127.0.0.1:{port}",
                     f"http://127.0.0.1@api.myweli.com:{port}", f"http://user:pass@127.0.0.1:{port}",
                     f"http://localhost.myweli.com:{port}", f"http://0.0.0.0:{port}", "http://127.0.0.1",
                     f"http://127.0.0.1:{port}/somewhere", f"http://127.0.0.1:{port}?x=1", "not an address", ""]
        for url in elsewhere:
            with self.subTest(api=url):
                code, out, err = self.seed(api=url)
                self.assertEqual(code, 1)
                self.assertIn("--api must be an address of this Mac", err)
            with self.subTest(photos=url):
                code, out, err = self.seed(photos=url)
                self.assertEqual(code, 1)
                self.assertIn("--photos must be an address of this Mac", err)
        self.assertEqual(self.fake.calls, [], "something was sent")

    def test_this_mac_s_own_addresses_are_taken(self):
        self.assertEqual(seed.local("http://127.0.0.1:8911/", "x"), "http://127.0.0.1:8911")
        self.assertEqual(seed.local("http://[::1]:8911", "x"), "http://[::1]:8911")
        self.assertEqual(seed.local("http://localhost:8911", "x"), "http://localhost:8911")

    def test_localhost_is_refused_when_it_does_not_lead_to_this_mac(self):
        away = [(2, 1, 6, "", ("203.0.113.7", 8911))]
        with mock.patch.object(seed.socket, "getaddrinfo", return_value=away), \
                contextlib.redirect_stderr(io.StringIO()) as err, self.assertRaises(SystemExit):
            seed.local("http://localhost:8911", "--api")
        self.assertIn("must be an address of this Mac", err.getvalue())

    def test_a_proxy_named_in_the_environment_is_not_used(self):
        proxy = Fake(service="a proxy")
        self.addCleanup(proxy.close)
        with mock.patch.dict(os.environ, {"http_proxy": proxy.base, "HTTP_PROXY": proxy.base, "no_proxy": "", "NO_PROXY": ""}):
            status, doc = seed.Api(self.fake.base).call("GET", "/health")
        self.assertEqual((status, doc.get("service")), (200, "myweli-api"))
        self.assertEqual(proxy.calls, [], "the request went through the proxy")

    def test_a_redirect_is_not_followed(self):
        other = Fake()
        self.addCleanup(other.close)
        self.fake.redirect = other.base
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("does not answer as a MyWeli server", err)
        self.assertEqual(other.calls, [], "the tool went where the server sent it")

    def test_a_server_that_also_answers_from_the_network_is_refused(self):
        # The stand-in listens on 127.0.0.1 only. Told that 127.0.0.1 is one
        # of this Mac's network addresses, the tool finds the server there.
        with mock.patch.object(seed, "network_addresses", return_value=["127.0.0.1"]):
            code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("the server also answers on this Mac's network address", err)
        self.assertEqual(self.fake.writes, [])

    def test_pictures_that_are_also_served_to_the_network_are_refused(self):
        calls = iter([[], ["127.0.0.1"]])   # the server is closed, the pictures are not
        with mock.patch.object(seed, "network_addresses", side_effect=lambda: next(calls)):
            code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("the pictures' server also answers on this Mac's network address", err)
        self.assertEqual(self.fake.writes, [])

    def test_something_else_on_the_network_address_is_not_this_server(self):
        # On this Mac a network tool accepts every connection made to its
        # own address. An answer counts only if it is the server's own.
        other = Fake(service="something else")
        self.addCleanup(other.close)
        with mock.patch.object(seed, "network_addresses", return_value=["127.0.0.1"]):
            seed.closed(other.base, "/health", seed.is_myweli, "the server")       # no end
            seed.closed("http://127.0.0.1:9", "/health", seed.is_myweli, "the server")   # nothing listens: no end
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                seed.closed(self.fake.base, "/health", seed.is_myweli, "the server")



class TheRealNetwork(WithServer):
    """The same, with this Mac's real network addresses."""

    network = None

    def test_this_mac_s_loopback_is_never_one_of_its_network_addresses(self):
        for ip in seed.network_addresses():
            self.assertFalse(ip.startswith("127."), ip)

    def test_a_server_that_listens_on_this_mac_only_is_seeded(self):
        code, out, err = self.seed()
        self.assertEqual(code, 0, err)

    def test_the_addresses_are_those_the_system_lists_and_the_one_it_would_leave_from(self):
        listing = ("lo0: flags=8049<UP,LOOPBACK>\n\tinet 127.0.0.1 netmask 0xff000000\n"
                   "en0: flags=8863<UP>\n\tinet6 fe80::1%en0 prefixlen 64\n\tinet 10.9.8.7 netmask 0xffffff00\n"
                   "utun4: flags=8051<UP>\n\tinet 198.18.0.1 --> 198.18.0.1 netmask 0xffff0000\n")

        class Leaving:
            def __init__(self, *a):
                pass

            def connect(self, to):
                self.to = to

            def getsockname(self):
                return ("10.1.2.3", 50000)

            def close(self):
                pass
        with mock.patch.object(seed.subprocess, "run", return_value=mock.Mock(stdout=listing)), \
                mock.patch.object(seed.socket, "socket", Leaving):
            self.assertEqual(seed.network_addresses(), ["10.1.2.3", "10.9.8.7", "198.18.0.1"])
        # Without either source, the other still answers.
        with mock.patch.object(seed.subprocess, "run", side_effect=OSError("no ifconfig")), \
                mock.patch.object(seed.socket, "socket", Leaving):
            self.assertEqual(seed.network_addresses(), ["10.1.2.3"])


# ---- the server ---------------------------------------------------------------------

class NotDevelopment(WithServer):
    def test_a_server_that_does_not_say_dev_is_refused(self):
        for env in ("prod", "staging", "", None):
            self.fake.env = env
            self.fake.calls.clear()
            with self.subTest(env=env):
                code, out, err = self.seed()
                self.assertEqual(code, 1)
                self.assertIn("not « dev »: nothing is written", err)
                self.assertEqual(self.fake.calls, [("GET", "/health")])

    def test_something_that_is_not_a_myweli_server_is_refused(self):
        self.fake.service = "another-api"
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("does not answer as a MyWeli server on /health", err)
        self.assertEqual(self.fake.calls, [("GET", "/health")])

    def test_a_server_that_returns_no_sign_in_code_is_refused(self):
        # It says « dev » and behaves as production does: no code comes back.
        self.fake.code = False
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("returned no sign-in code. It is not in development mode: no salon is written", err)
        self.assertNotIn(("POST", "/auth/provider/register"), self.fake.calls)
        self.assertEqual(sorted(self.fake.salons), ["provider1", "provider2", "provider3", "provider4"])


class Refusals(WithServer):
    def test_a_picture_that_is_not_the_recorded_one_stops_the_run_before_anything_is_written(self):
        (self.kit.served / "cover-atelier-tile.png").write_bytes(b"another file under the same name")
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Atelier Tilé: cover-atelier-tile.png: its bytes are not the ones the manifest records", err)
        self.assertEqual(self.fake.writes, [])

    def test_a_plain_image_that_is_another_picture_stops_the_run_too(self):
        Image.new("RGB", (1600, 1200), (10, 10, 10)).save(self.kit.served / "plain-studio-yafa-3.png", "PNG")
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Studio Yafa: plain-studio-yafa-3.png: it is not the plain image the manifest describes", err)
        self.assertEqual(self.fake.writes, [])

    def test_a_picture_the_server_of_pictures_does_not_have_stops_the_run(self):
        (self.kit.served / "cover-maison-nala.png").unlink()
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: cover-maison-nala.png: the photos' server answered 404", err)
        self.assertEqual(self.fake.writes, [])

    def test_a_salon_the_tool_does_not_know_stops_the_run_before_anyone_signs_in(self):
        self.fake.salons["provider_9"] = self.fake.blank("provider_9", "Salon Réel", status="active")
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("this database holds a salon the tool does not know (« Salon Réel »)", err)
        self.assertEqual(self.fake.writes, [], "the admin signed in, or a salon was hidden")
        self.assertEqual(self.fake.salons["provider1"]["status"], "active")

    def test_a_sample_salon_under_another_id_is_not_hidden_it_stops_the_run(self):
        # Only the four ids the server seeds are hidden. The same name on
        # another id is a salon someone made.
        self.fake.salons["provider_9"] = self.fake.blank("provider_9", "Barber King", status="active")
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("(« Barber King »)", err)
        self.assertEqual(self.fake.writes, [])

    def test_without_the_local_admin_nothing_is_written(self):
        for env in ({}, {"SHOOT_ADMIN_EMAIL": ADMIN["SHOOT_ADMIN_EMAIL"]}):
            with mock.patch.dict(os.environ, clear=False) as live:
                live.pop("SHOOT_ADMIN_EMAIL", None)
                live.pop("SHOOT_ADMIN_PASSWORD", None)
                code, out, err = self.seed(env=env)
            self.assertEqual(code, 1)
            self.assertIn("SHOOT_ADMIN_EMAIL and SHOOT_ADMIN_PASSWORD are not set", err)
            self.assertEqual(self.fake.writes, [])

    def test_a_wrong_admin_password_stops_the_run(self):
        code, out, err = self.seed(env=dict(ADMIN, SHOOT_ADMIN_PASSWORD="wrong"))
        self.assertEqual(code, 1)
        self.assertIn("signing the local admin in: the server answered 401 « invalid_credentials »", err)
        self.assertEqual(self.fake.writes, [("POST", "/admin/auth/login")])

    def test_a_salon_already_there_with_other_services_stops_the_run(self):
        self.assertEqual(self.seed()[0], 0)
        mivo = next(s for s in self.fake.salons.values() if s["name"] == "Barbier Mivo")
        for change, named in ((lambda: mivo["services"][1].update(price=2500.0), "Barbe"),
                              (lambda: mivo["services"][1].update(price=2000.0, durationMinutes=25), "Barbe"),
                              (lambda: mivo["services"][1].update(durationMinutes=20, priceMax=9000.0), "Barbe"),
                              (lambda: mivo["services"][1].update(priceMax=None, name="Rasage"), "Rasage")):
            change()
            with self.subTest(named):
                code, out, err = self.seed()
                self.assertEqual(code, 1)
                self.assertIn(f"Barbier Mivo is already there with other services than the file's ({named})", err)
        self.assertEqual(len(mivo["services"]), 3, "a service was added to a salon that differs")

    def test_a_salon_already_there_with_another_team_stops_the_run(self):
        self.assertEqual(self.seed()[0], 0)
        nala = next(s for s in self.fake.salons.values() if s["name"] == "Maison Nala")
        nala["artists"].append({"id": "artist_x", "name": "Quelqu’un"})
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala is already there with other team members than the file's", err)

    def test_a_salon_that_was_suspended_is_not_brought_back(self):
        self.assertEqual(self.seed()[0], 0)
        next(s for s in self.fake.salons.values() if s["name"] == "Studio Yafa")["status"] = "suspended"
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Studio Yafa is « suspended » on this server", err)


class Unexpected(WithServer):
    """Answers the real server did not give on 2026-12-24. Each one ends the
    run with its own sentence, and none is taken for a success."""

    def bend(self, method: str, ending: str, change) -> None:
        self.fake.bend = lambda m, path, status, doc: (
            change(status, doc) if m == method and path.endswith(ending) else (status, doc))

    def test_a_server_that_does_not_answer_ends_the_run(self):
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            port = s.getsockname()[1]
        code, out, err = self.seed(api=f"http://127.0.0.1:{port}")
        self.assertEqual(code, 1)
        self.assertIn(f"no answer from http://127.0.0.1:{port}/health", err)

    def test_a_sign_in_the_server_refuses_ends_the_run(self):
        self.bend("POST", "/otp/verify", lambda status, doc: (500, {"error": "boom"}))
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: signing in: the server answered 500 « boom »", err)
        self.assertNotIn(("POST", "/auth/provider/register"), self.fake.calls)

    def test_a_sign_in_answer_without_a_token_or_a_salon_ends_the_run(self):
        for lost in ("accessToken", "provider"):
            self.bend("POST", "/register", lambda status, doc, lost=lost: (status, {k: v for k, v in doc.items() if k != lost}))
            code, out, err = self.seed()
            self.assertEqual(code, 1)
            self.assertIn("Maison Nala: the sign-in answer has no token or no salon", err)
            self.fake.accounts.clear()

    def test_an_owner_whose_salon_is_another_than_the_sign_in_named_ends_the_run(self):
        self.bend("GET", "/me/provider", lambda status, doc: (status, {"provider": dict(doc["provider"], id="provider1")}))
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: the owner's salon is not the one the sign-in named", err)
        self.assertEqual([p for m, p in self.fake.writes if m in ("PATCH", "PUT")], [])

    def test_photos_the_server_did_not_keep_as_given_end_the_run(self):
        self.bend("PUT", "/gallery", lambda status, doc: (status, {"imageUrls": doc["imageUrls"][::-1]}))
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: the server did not keep the three photos as given", err)

    def test_an_approval_that_does_not_put_the_salon_live_ends_the_run(self):
        self.bend("POST", "/validation/approve", lambda status, doc: (status, dict(doc, salonStatus="draft")))
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: approved, and the salon is « draft », not live", err)

    def test_an_admin_sign_in_without_a_token_ends_the_run(self):
        self.bend("POST", "/admin/auth/login", lambda status, doc: (status, {}))
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("the admin's sign-in answer has no token", err)
        self.assertEqual(self.fake.writes, [("POST", "/admin/auth/login")])

    def test_a_file_that_cannot_be_read_ends_the_run(self):
        code, out, err = run("--salons", str(self.kit.tmp / "nowhere.json"), "check")
        self.assertEqual(code, 1)
        self.assertIn("cannot read", err)
        (self.kit.tmp / "broken.json").write_text("{", encoding="utf-8")
        code, out, err = run("--manifest", str(self.kit.tmp / "broken.json"), "check")
        self.assertEqual(code, 1)
        self.assertIn("cannot read", err)

    def test_a_folder_that_is_not_one_ends_the_run(self):
        nowhere = str(self.kit.tmp / "nowhere")
        code, out, err = run(*self.kit.files, "photos", "--from", nowhere, "--to", str(self.kit.tmp / "out"))
        self.assertEqual(code, 1)
        self.assertIn("nowhere is not a folder", err)
        self.assertFalse((self.kit.tmp / "out").exists())
        with mock.patch.object(seed, "listener", side_effect=AssertionError("it was served")):
            code, out, err = run(*self.kit.files, "serve", "--dir", nowhere)
        self.assertEqual(code, 1)
        self.assertIn("nowhere is not a folder", err)


class Written(WithServer):
    def test_the_sample_salons_are_hidden_by_their_ids_and_nothing_else_is(self):
        self.assertEqual(sorted(self.names()), sorted(SAMPLE_NAMES))
        code, out, err = self.seed()
        self.assertEqual(code, 0, err)
        hidden = sorted(p for m, p in self.fake.calls if p.endswith("/suspend"))
        self.assertEqual(hidden, [f"/admin/providers/provider{i}/suspend" for i in (1, 2, 3, 4)])
        for i in (1, 2, 3, 4):
            self.assertEqual(self.fake.salons[f"provider{i}"]["status"], "suspended")

    def test_the_six_are_live_in_the_file_s_order_each_as_the_file_says(self):
        code, out, err = self.seed()
        self.assertEqual(code, 0, err)
        live = self.fake.listed()
        self.assertEqual([s["name"] for s in live], ["Maison Nala", "Atelier Tilé", "Barbier Mivo", "Onglerie Zaïa",
                                                     "Institut Kéwa", "Studio Yafa"])
        self.assertIn("read back      6 salons listed, the six, in order: Maison Nala, Atelier Tilé", out)
        for want, got in zip(self.kit.book["salons"], live):
            with self.subTest(want["name"]):
                self.assertEqual(got["status"], "active")
                self.assertEqual(got["featured"], want["featured"])
                self.assertEqual((got["description"], got["address"], got["phoneNumber"], got["areaId"]),
                                 (want["description"], want["address"], want["phone"], want["commune"]))
                self.assertEqual([got["latitude"], got["longitude"]], want["pin"])
                self.assertEqual([(s["name"], s["price"], s["priceMax"], s["durationMinutes"]) for s in got["services"]],
                                 [(s["name"], s["price"], s.get("priceMax"), s["minutes"]) for s in want["services"]])
                self.assertEqual([a["name"] for a in got["artists"]], want["team"])
                self.assertEqual(got["imageUrls"], [f"{self.photos}/{n}" for n in seed.photos_of(want)])
                self.assertEqual(got["imageUrls"][0], f"{self.photos}/{want['cover']}")
                days = got["availability"]["weeklySchedule"]
                self.assertEqual(sorted(days), ["0", "1", "2", "3", "4", "5"], "Monday to Saturday")
                self.assertEqual((days["0"][0]["startTime"], days["0"][0]["endTime"]),
                                 ("2024-01-01T09:00:00.000Z", "2024-01-01T18:00:00.000Z"))
                # §19.4: nothing invented beside the salon.
                self.assertEqual((got["rating"], got["reviewCount"], got["verified"], got["depositRequired"]),
                                 (0, 0, False, False))

    def test_nothing_is_ever_sent_that_writes_a_rating_a_review_a_badge_or_a_deposit(self):
        self.assertEqual(self.seed()[0], 0)
        allowed = re.compile(r"/auth/provider/(email/otp/(request|verify)|register)|/admin/auth/login"
                             r"|/admin/providers/[^/]+/(suspend|feature)|/admin/salons/[^/]+/validation/approve"
                             r"|/providers/[^/]+(/(services|artists|gallery|availability|publish))?")
        self.assertGreater(len(self.fake.writes), 60)
        for method, path in self.fake.writes:
            self.assertTrue(allowed.fullmatch(path), path)

    def test_a_second_run_adds_nothing(self):
        self.assertEqual(self.seed()[0], 0)
        before = copy.deepcopy(self.fake.listed())
        self.fake.calls.clear()
        code, out, err = self.seed()
        self.assertEqual(code, 0, err)
        self.assertEqual(self.fake.listed(), before)
        made = [c for c in self.fake.writes if c[1].endswith(("/register", "/services", "/artists", "/publish", "/suspend"))
                or "/validation/" in c[1]]
        self.assertEqual(made, [])
        self.assertEqual(out.count(" found · "), 6)

    def test_a_run_that_stopped_half_way_is_finished_by_the_next(self):
        # Two salons are not there, as after a run that stopped at the fifth.
        self.assertEqual(self.seed()[0], 0)
        for sid in [s["id"] for s in self.fake.salons.values() if s["name"] in ("Institut Kéwa", "Studio Yafa")]:
            email = next(e for e, x in self.fake.accounts.items() if x == sid)
            del self.fake.salons[sid], self.fake.accounts[email]
        self.assertEqual(len(self.names()), 4)
        code, out, err = self.seed()
        self.assertEqual(code, 0, err)
        self.assertEqual(self.names()[-2:], ["Institut Kéwa", "Studio Yafa"])
        self.assertEqual(out.count(" created · "), 2)

    def test_what_the_server_holds_at_the_end_is_read_back_and_refused_if_it_is_not_the_set(self):
        cases = {
            "a rating": (lambda d: d.update(rating=4.8) or d, "Barbier Mivo has a rating or a review"),
            "a review": (lambda d: d.update(reviewCount=3) or d, "Barbier Mivo has a rating or a review"),
            "a badge": (lambda d: d.update(verified=True) or d, "Barbier Mivo carries the « Vérifié » badge"),
            "a deposit": (lambda d: d.update(depositRequired=True) or d, "Barbier Mivo asks for a deposit"),
            "another first photo": (lambda d: d.update(imageUrls=d["imageUrls"][::-1]) or d,
                                    "Barbier Mivo: its first photo is not its cover"),
        }
        for what, (tamper, said) in cases.items():
            with self.subTest(what):
                self.fake.tamper = lambda d, t=tamper: t(d) if d["name"] == "Barbier Mivo" else d
                code, out, err = self.seed()
                self.assertEqual(code, 1)
                self.assertIn("the server does not hold what the shoot needs", err)
                self.assertIn(said, err)
                self.assertEqual(err.count("\n  - "), 1, err)
                self.assertNotIn("read back", out)
        self.fake.tamper = lambda d: d
        self.assertEqual(self.seed()[0], 0)

    def test_a_list_in_another_order_or_with_one_more_is_refused_at_the_end(self):
        self.assertEqual(self.seed()[0], 0)
        next(s for s in self.fake.salons.values() if s["name"] == "Studio Yafa")["rating"] = 5   # it now sorts fourth
        code, out, err = self.seed()
        self.assertEqual(code, 1)
        self.assertIn("not the six salons in the file's order", err)

    def test_no_code_and_no_token_is_ever_printed(self):
        for change in (lambda: None, lambda: setattr(self.fake, "tamper", lambda d: d.update(rating=4) or d),
                       lambda: self.fake.salons.update(x=self.fake.blank("x", "Salon Réel", status="active"))):
            change()
            code, out, err = self.seed()
            self.assertNotIn(CODE, out + err)
            self.assertNotIn(TOKEN, out + err)
            self.assertNotIn(ADMIN["SHOOT_ADMIN_PASSWORD"], out + err)


class Accept(WithServer):
    def accept(self, key: str):
        return run(*self.kit.files, "accept", "--api", self.fake.base, "--salon", key, env=ADMIN)

    def book(self, name: str, status: str = "pending") -> dict:
        sid = next(s["id"] for s in self.fake.salons.values() if s["name"] == name)
        booking = {"id": f"appt_{len(self.fake.bookings) + 1}", "providerId": sid, "status": status}
        self.fake.bookings.append(booking)
        return booking

    def test_the_one_booking_that_waits_is_accepted_and_no_other(self):
        self.assertEqual(self.seed()[0], 0)
        mine, other = self.book("Maison Nala"), self.book("Onglerie Zaïa")
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 0, err)
        self.assertIn("Maison Nala: the booking is confirmed", out)
        self.assertEqual((mine["status"], other["status"]), ("confirmed", "pending"))
        # A booking already confirmed does not wait: asked again, nothing is accepted.
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: 0 bookings wait, not one", err)

    def test_with_none_or_with_several_nothing_is_accepted(self):
        self.assertEqual(self.seed()[0], 0)
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: 0 bookings wait, not one: nothing is accepted", err)
        a, b = self.book("Maison Nala"), self.book("Maison Nala")
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("2 bookings wait, not one", err)
        self.assertEqual((a["status"], b["status"]), ("pending", "pending"))

    def test_a_booking_of_another_salon_is_not_accepted_even_if_the_server_hands_it_over(self):
        self.assertEqual(self.seed()[0], 0)
        other = self.book("Onglerie Zaïa")
        self.fake.leak = True
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: 0 bookings wait, not one", err)
        self.assertEqual(other["status"], "pending")
        self.assertEqual([c for c in self.fake.calls if c[1].endswith("/accept")], [])

    def test_an_acceptance_that_does_not_confirm_the_booking_ends_the_run(self):
        self.assertEqual(self.seed()[0], 0)
        self.book("Maison Nala")
        self.fake.bend = lambda m, path, status, doc: (status, dict(doc, status="pending")) if path.endswith("/accept") else (status, doc)
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala: accepted, and the booking is « pending »", err)
        self.assertNotIn("confirmed", out)

    def test_a_salon_that_is_not_on_the_server_is_not_created_to_accept_for_it(self):
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("Maison Nala is not on this server", err)
        self.assertNotIn(("POST", "/auth/provider/register"), self.fake.calls)

    def test_a_key_that_is_not_one_of_the_six_is_refused(self):
        code, out, err = self.accept("salon-reel")
        self.assertEqual(code, 1)
        self.assertIn("« salon-reel » is not one of the six salons", err)

    def test_it_refuses_the_same_servers_as_the_seeding(self):
        self.fake.env = "prod"
        code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("not « dev »", err)
        code, out, err = run(*self.kit.files, "accept", "--api", "https://api.myweli.com", "--salon", "maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("--api must be an address of this Mac", err)
        self.fake.env = "dev"
        with mock.patch.object(seed, "network_addresses", return_value=["127.0.0.1"]):
            code, out, err = self.accept("maison-nala")
        self.assertEqual(code, 1)
        self.assertIn("also answers on this Mac's network address", err)


if __name__ == "__main__":
    unittest.main()
