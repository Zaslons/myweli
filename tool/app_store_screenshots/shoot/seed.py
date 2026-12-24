#!/usr/bin/env python3
"""Fill a development server on this Mac with the six salons of the shoot.

Route R3 of docs/design/consumer-app-store-screenshots.md (§19): the App
Store screenshots of the client app are shot on salons invented for the
shoot, on a server that runs on this Mac. This tool writes those salons
through the routes a salon's owner and an admin use. Nothing in the app and
nothing in the server is changed for it.

    seed.py check                            the two files, offline
    seed.py photos --from DIR --to DIR       check the pictures, make the plain images
    seed.py serve  --dir DIR [--port N]      serve that folder, to this Mac only
    seed.py seed   --api URL --photos URL    hide the sample salons, write the six
    seed.py accept --api URL --salon KEY     accept the one booking that waits there

The admin of the local server is read from SHOOT_ADMIN_EMAIL and
SHOOT_ADMIN_PASSWORD, never from the command line.

What it refuses (guard G3 of the spec, §19.10; each refusal has a test in
tests/test_seed.py and is watched red by tests/mutations.py):

  - an address that is not this Mac's own (127.0.0.1, ::1, localhost), a
    proxy, and a redirect: nothing this tool sends can leave the machine;
  - a server that does not answer « dev » on /health, or returns no sign-in
    code: production and staging do neither;
  - a server, or a pictures' server, that also answers on this Mac's
    network address: a development server hands a sign-in code to whoever
    asks, and the server's own start file listens on every interface;
  - a picture that is not in photos.json, or whose bytes are not the ones
    recorded there; a salon without a cover;
  - a database that holds a salon it does not know: only the server's own
    four sample salons are hidden, by their ids;
  - a salon that is already there with other services than the file's;
  - a list of salons that, at the end, is not exactly the six, in order,
    with no rating, no review, no badge and no deposit.

What this cannot see. That the app draws these salons as expected: that is
the dry run's work (§19.9). A green run here says what the server holds,
not what a screen shows.
"""

from __future__ import annotations

import argparse
import functools
import hashlib
import http.client
import http.server
import io
import ipaddress
import json
import os
import re
import socket
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
SALONS = HERE / "salons.json"
MANIFEST = HERE / "photos.json"

# This Mac, and nothing else.
LOCAL = ("127.0.0.1", "::1", "localhost")

# What the server takes. The guard G1 reads the server's source and fails if
# one of these is no longer true (mobile/test/infra/app_store_screenshots_client_test.dart).
CHIP = {"salon": "Coiffure", "barber": "Barbier", "nailSalon": "Onglerie", "spa": "Spa", "massage": "Massage"}
COMMUNES = ("cocody", "marcory", "plateau", "treichville")
SAMPLES = ("provider1", "provider2", "provider3", "provider4")
GATE = {"description": 1, "services": 3, "photos": 3}

# The six numbers of §19.3: « +225 00 00 00 01 01 » to « 06 ». Nobody's.
PHONE = "+22500000001{:02d}"
OWNERS = "@shoot.myweli.test"
# Abidjan, generously: a pin outside it is a typing mistake.
BOX = ((5.20, 5.45), (-4.12, -3.90))


def die(msg: str, code: int = 1) -> None:
    print(f"seed: {msg}", file=sys.stderr)
    sys.exit(code)


def say(msg: str) -> None:
    print(msg, flush=True)


# ---- the two files -----------------------------------------------------------

def load(path: Path) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        die(f"cannot read {path}: {e}")


def plain_names(key: str) -> list[str]:
    return [f"plain-{key}-2.png", f"plain-{key}-3.png"]


def photos_of(salon: dict) -> list[str]:
    """A salon's three photos, the cover first: the only one a screen draws."""
    return [salon["cover"], *plain_names(salon["key"])]


def kind(entry: dict) -> str | None:
    """A picture of the manifest is a photograph with its page, or a picture
    made with a tool and its prompt. Anything else has no record."""
    if all(entry.get(k) for k in ("author", "page", "page_says", "page_read")):
        return "photograph"
    if all(entry.get(k) for k in ("tool", "prompt", "made")):
        return "generated"
    return None


def problems(book: dict, manifest: dict) -> list[str]:
    """Everything wrong with the two files, as sentences. Nothing is read
    from the network or from the photos' folder."""
    found: list[str] = []
    salons = book.get("salons", [])
    if len(salons) != 6:
        found.append(f"there are {len(salons)} salons, not six")
    pictures = {p.get("file"): p for p in manifest.get("photographs", [])}
    if len(pictures) != len(manifest.get("photographs", [])):
        found.append("two pictures of the manifest have the same file name")
    for p in manifest.get("photographs", []):
        name = p.get("file")
        if not re.fullmatch(r"[0-9a-f]{64}", str(p.get("sha256", ""))):
            found.append(f"{name}: no SHA-256")
        if kind(p) is None:
            found.append(f"{name}: no source (an author and a page read on a day, or a tool and its prompt)")
        if not p.get("shows"):
            found.append(f"{name}: nothing says what it shows")
    plain = manifest.get("plain", {})
    if not (re.fullmatch(r"#[0-9A-Fa-f]{6}", str(plain.get("colour", "")))
            and isinstance(plain.get("width"), int) and isinstance(plain.get("height"), int)):
        found.append("the plain images have no colour or no size in the manifest")

    hours = book.get("hours", {})
    clock = r"([01]\d|2[0-3]):[0-5]\d"
    if not (hours.get("days") and set(hours["days"]) <= set(range(7))
            and re.fullmatch(clock, str(hours.get("open"))) and re.fullmatch(clock, str(hours.get("close")))
            and hours["open"] < hours["close"]):
        found.append("the opening hours are not days of 0 to 6 and two times, the first before the second")

    seen: dict[str, set] = {k: set() for k in ("key", "name", "phone", "owner", "cover")}
    plain_since = None
    for i, s in enumerate(salons):
        who = s.get("name") or f"salon {i + 1}"
        for k in ("key", "name", "phone", "owner"):
            if s.get(k) in seen[k]:
                found.append(f"{who}: its {k} is another salon's too")
            seen[k].add(s.get(k))
        if not re.fullmatch(r"[a-z]+(-[a-z]+)*", str(s.get("key", ""))):
            found.append(f"{who}: its key is not plain words joined by hyphens")
        if s.get("type") not in CHIP:
            found.append(f"{who}: « {s.get('type')} » is not a kind of salon the server takes")
        elif s.get("chip") != CHIP[s["type"]]:
            found.append(f"{who}: its chip is « {s.get('chip')} », and a « {s['type']} » is listed under « {CHIP[s['type']]} »")
        if s.get("commune") not in COMMUNES:
            found.append(f"{who}: « {s.get('commune')} » is not a commune the server knows")
        if not str(s.get("address", "")).strip():
            found.append(f"{who}: no address")
        text = str(s.get("description", "")).strip()
        if not text or text.count(".") != 1 or not text.endswith("."):
            found.append(f"{who}: its description is not one sentence")
        pin = s.get("pin")
        if not (isinstance(pin, list) and len(pin) == 2 and all(isinstance(x, (int, float)) for x in pin)
                and BOX[0][0] <= pin[0] <= BOX[0][1] and BOX[1][0] <= pin[1] <= BOX[1][1]):
            found.append(f"{who}: its pin is not a point of Abidjan")
        if s.get("phone") != PHONE.format(i + 1):
            found.append(f"{who}: its number is not {PHONE.format(i + 1)}, the one §19.3 gives it")
        if not re.fullmatch(r"[a-z-]+" + re.escape(OWNERS), str(s.get("owner", ""))):
            found.append(f"{who}: its owner's address does not end with {OWNERS}")
        if not isinstance(s.get("featured"), bool):
            found.append(f"{who}: « featured » is not true or false")
        elif s["featured"] and plain_since:
            found.append(f"{who}: it is featured and comes after {plain_since}, which is not: "
                         "the file's order would not be the list's")
        elif not s["featured"]:
            plain_since = plain_since or who

        services = s.get("services", [])
        if len(services) < GATE["services"]:
            found.append(f"{who}: {len(services)} services, and the server asks for {GATE['services']} before a salon goes live")
        if len({x.get("name") for x in services}) != len(services):
            found.append(f"{who}: two services have the same name")
        for x in services:
            price, top, minutes = x.get("price"), x.get("priceMax"), x.get("minutes")
            if not (str(x.get("name", "")).strip() and isinstance(price, int) and price > 0
                    and isinstance(minutes, int) and minutes > 0
                    and (top is None or (isinstance(top, int) and top > price))):
                found.append(f"{who}: the service « {x.get('name')} » has no name, price or duration that can be")
        team = s.get("team", [])
        if not (isinstance(team, list) and all(isinstance(n, str) and n.strip() for n in team)
                and len(set(team)) == len(team)):
            found.append(f"{who}: its team is not a list of different first names")

        cover = s.get("cover")
        if cover is None:
            found.append(f"{who}: no cover yet (decision 425: the picture is still to be chosen)")
        elif cover not in pictures:
            found.append(f"{who}: its cover « {cover} » is not in the manifest")
        elif pictures[cover].get("cover_of") != s.get("key"):
            found.append(f"{who}: the manifest does not give « {cover} » to this salon")
        elif cover in seen["cover"]:
            found.append(f"{who}: its cover is another salon's too")
        seen["cover"].add(cover)
    keys = {s.get("key") for s in salons}
    for p in manifest.get("photographs", []):
        owner = p.get("cover_of")
        if owner is not None and (owner not in keys or next(s for s in salons if s["key"] == owner).get("cover") != p["file"]):
            found.append(f"{p.get('file')}: the manifest makes it the cover of « {owner} », and salons.json does not")
    return found


def ready(a: argparse.Namespace) -> tuple[dict, dict]:
    """The two files, or the end: nothing is done with files that have a problem."""
    book, manifest = load(a.salons), load(a.manifest)
    found = problems(book, manifest)
    if found:
        die("the files are not ready:\n  - " + "\n  - ".join(found))
    return book, manifest


# ---- the pictures --------------------------------------------------------------

def rgb(colour: str) -> tuple[int, int, int]:
    return tuple(int(colour[i:i + 2], 16) for i in (1, 3, 5))


def plain_image(manifest: dict) -> bytes:
    """The one plain image: a flat colour, made here."""
    from PIL import Image
    p, out = manifest["plain"], io.BytesIO()
    Image.new("RGB", (p["width"], p["height"]), rgb(p["colour"])).save(out, "PNG")
    return out.getvalue()


def refused(name: str, data: bytes, book: dict, manifest: dict) -> str | None:
    """Why these bytes cannot be the picture of that name; None if they can.
    A photograph is its recorded SHA-256. A plain image is its recorded size
    and colour, whatever wrote the file."""
    for p in manifest["photographs"]:
        if p["file"] == name:
            return None if hashlib.sha256(data).hexdigest() == p["sha256"] else \
                "its bytes are not the ones the manifest records (SHA-256)"
    if any(name in plain_names(s["key"]) for s in book["salons"]):
        from PIL import Image
        try:
            im = Image.open(io.BytesIO(data))
            im.load()
        except Exception:
            return "it is not an image"
        p = manifest["plain"]
        flat = tuple((c, c) for c in rgb(p["colour"]))
        if im.size != (p["width"], p["height"]) or im.convert("RGB").getextrema() != flat:
            return "it is not the plain image the manifest describes"
        return None
    return "it is not in the manifest"


def cmd_photos(a: argparse.Namespace) -> None:
    """Copy the checked pictures into the folder that will be served, and
    make the plain images there. The source folder is only read."""
    book, manifest = ready(a)
    src, dst = a.source.expanduser(), a.to.expanduser()
    if not src.is_dir():
        die(f"{src} is not a folder")
    wanted = {p["file"] for p in manifest["photographs"]}
    plains = {n for s in book["salons"] for n in plain_names(s["key"])}
    if dst.exists():
        strangers = sorted(x.name for x in dst.iterdir() if x.name not in wanted | plains)
        if strangers:
            die(f"{dst} holds files this tool did not put there ({', '.join(strangers)}): give it a folder of its own")
    dst.mkdir(parents=True, exist_ok=True)
    for name in sorted(wanted):
        if not (src / name).is_file():
            die(f"{name} is in the manifest and not in {src}")
        data = (src / name).read_bytes()
        why = refused(name, data, book, manifest)
        if why:
            die(f"{name}: {why}")
        (dst / name).write_bytes(data)
        say(f"checked  {name}")
    flat = plain_image(manifest)
    for name in sorted(plains):
        (dst / name).write_bytes(flat)
    say(f"made     {len(plains)} plain images, {manifest['plain']['colour']}")
    others = sorted(x.name for x in src.iterdir()
                    if x.suffix.lower() in (".jpg", ".jpeg", ".png", ".webp", ".heic") and x.name not in wanted)
    for name in others:
        say(f"left     {name}: not in the manifest, not copied")
    say(f"{len(wanted) + len(plains)} files in {dst}")


def folder_refused(folder: Path, book: dict, manifest: dict) -> list[str]:
    """Why a folder cannot be served: a file that is not a checked picture."""
    found = []
    for x in sorted(folder.iterdir()):
        why = "it is a folder" if x.is_dir() else refused(x.name, x.read_bytes(), book, manifest)
        if why:
            found.append(f"{x.name}: {why}")
    return found


def listener(folder: Path, port: int) -> http.server.ThreadingHTTPServer:
    """A server for the folder that listens on this Mac only."""
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(folder))
    return http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)


def cmd_serve(a: argparse.Namespace) -> None:
    """Serve the folder to this Mac only. There is no option to serve it wider."""
    book, manifest = ready(a)
    folder = a.dir.expanduser()
    if not folder.is_dir():
        die(f"{folder} is not a folder")
    found = folder_refused(folder, book, manifest)
    if found:
        die("this folder is not served:\n  - " + "\n  - ".join(found))
    with listener(folder, a.port) as server:
        say(f"serving {folder} on http://127.0.0.1:{server.server_address[1]} (this Mac only); Ctrl-C to stop")
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


# ---- the network: this Mac, or nothing ------------------------------------------

class NoRedirect(urllib.request.HTTPRedirectHandler):
    """A local server that answers « go there » is not followed there."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, f"redirect to {newurl} refused", headers, fp)


def opener() -> urllib.request.OpenerDirector:
    """No proxy, whatever the environment says, and no redirect."""
    return urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)


def local(url: str, what: str) -> str:
    """The address, if it is this Mac's own. The name must be one of three,
    and « localhost » must resolve to this Mac, as a hosts file can say
    otherwise."""
    try:
        parts = urllib.parse.urlsplit(url)
        host, port = parts.hostname, parts.port
    except ValueError:
        host = port = None
    plainly = (host in LOCAL and port and parts.scheme == "http" and not parts.username
               and not parts.password and parts.path in ("", "/") and not parts.query and not parts.fragment)
    if plainly and host == "localhost":
        try:
            plainly = all(ipaddress.ip_address(x[4][0]).is_loopback for x in socket.getaddrinfo(host, port))
        except (OSError, ValueError):
            plainly = False
    if not plainly:
        die(f"{what} must be an address of this Mac, like http://127.0.0.1:8911, and « {url} » is not: nothing is sent")
    return url.rstrip("/")


def network_addresses() -> list[str]:
    """This Mac's addresses other than its own loopback: those the system
    lists, and the one it would leave from. For the second, nothing is sent:
    a datagram socket is only pointed at an address reserved for examples."""
    found: list[str] = []
    try:
        listing = subprocess.run(["ifconfig"], capture_output=True, text=True, timeout=5).stdout
        found += re.findall(r"^\s*inet (\d+\.\d+\.\d+\.\d+)", listing, re.M)
    except (OSError, subprocess.SubprocessError):
        pass
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.0.2.1", 9))
        found.append(s.getsockname()[0])
    except OSError:
        pass
    finally:
        s.close()
    return sorted({ip for ip in found if not ipaddress.ip_address(ip).is_loopback})


def closed(url: str, path: str, same, what: str) -> None:
    """The end, if what listens at `url` answers from the network too.
    Found on 2026-12-24: started as the README says, the server listens on
    every interface (build/bin/server.dart, « InternetAddress.anyIPv6 »).

    `same(status, body)` says whether an answer is that server's own. A bare
    connection proves nothing: on this Mac a network tool accepts any
    connection made to its own address, and then answers nothing."""
    port, direct = urllib.parse.urlsplit(url).port, opener()
    for ip in network_addresses():
        try:
            with direct.open(f"http://{ip}:{port}{path}", timeout=3) as r:
                if not same(r.status, r.read()):
                    continue
        except (OSError, http.client.HTTPException):
            continue
        die(f"{what} also answers on this Mac's network address ({ip}:{port}): any device on the same "
            "network can reach it. Start it on 127.0.0.1 only. Nothing is written")


class Api:
    """One server. Every answer comes back as (status, body); a body that is
    not JSON is an empty one."""

    def __init__(self, base: str):
        self.base, self.http = base, opener()

    def call(self, method: str, path: str, token: str | None = None, body: dict | None = None) -> tuple[int, dict]:
        status, raw = self.raw(method, path, token, body)
        try:
            doc = json.loads(raw) if raw else {}
        except ValueError:
            doc = {}
        return status, doc if isinstance(doc, dict) else {"items": doc}

    def raw(self, method: str, path: str, token: str | None = None, body: dict | None = None) -> tuple[int, bytes]:
        data = None if body is None else json.dumps(body).encode("utf-8")
        req = urllib.request.Request(self.base + path, data=data, method=method)
        req.add_header("Accept", "application/json")
        if data is not None:
            req.add_header("Content-Type", "application/json")
        if token:
            req.add_header("Authorization", f"Bearer {token}")
        try:
            with self.http.open(req, timeout=30) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            return e.code, e.read() if e.fp else b""
        except (urllib.error.URLError, OSError) as e:
            die(f"no answer from {self.base}{path}: {getattr(e, 'reason', e)}")


def need(answer: tuple[int, dict], status: int, what: str) -> dict:
    """The body, if the server answered as expected. The body is never
    printed whole: it can hold a code or a token."""
    got, doc = answer
    if got != status:
        extra = f", missing: {', '.join(map(str, doc['missing']))}" if isinstance(doc.get("missing"), list) else ""
        die(f"{what}: the server answered {got} « {doc.get('error', '')} »{extra}, not {status}")
    return doc


def is_myweli(status: int, body: bytes) -> bool:
    """Whether an answer to /health is a MyWeli server's."""
    try:
        return status == 200 and json.loads(body).get("service") == "myweli-api"
    except (ValueError, AttributeError):
        return False


def development(api: Api) -> None:
    """The server must say it is a development one. Production and staging
    do not, and neither returns a sign-in code."""
    status, doc = api.call("GET", "/health")
    if status != 200 or doc.get("service") != "myweli-api":
        die(f"{api.base} does not answer as a MyWeli server on /health: nothing is written")
    if doc.get("env") != "dev":
        die(f"{api.base} says it runs as « {doc.get('env')} », not « dev »: nothing is written")


# ---- one salon -------------------------------------------------------------------

def owner(api: Api, salon: dict, create: bool) -> tuple[str, str, bool]:
    """Sign the salon's owner in: (token, the salon's id, whether the salon
    was created now). The code comes back in the answer, as a development
    server does; it is not printed."""
    email = salon["owner"]
    asked = need(api.call("POST", "/auth/provider/email/otp/request", body={"email": email}), 202,
                 f"{salon['name']}: asking for a sign-in code")
    code = asked.get("devCode")
    if not code:
        die(f"{salon['name']}: the server returned no sign-in code. It is not in development mode: no salon is written")
    status, doc = api.call("POST", "/auth/provider/email/otp/verify", body={"email": email, "code": code})
    created = False
    if status == 404 and doc.get("error") == "provider_not_found":
        if not create:
            die(f"{salon['name']} is not on this server")
        doc = need(api.call("POST", "/auth/provider/register", body={
            "businessName": salon["name"], "businessType": salon["type"], "phoneNumber": salon["phone"],
            "address": salon["address"], "areaId": salon["commune"], "email": email, "code": code,
        }), 201, f"{salon['name']}: creating the salon")
        created = True
    elif status != 200:
        die(f"{salon['name']}: signing in: the server answered {status} « {doc.get('error', '')} »")
    token, account = doc.get("accessToken"), doc.get("provider") or {}
    if not token or not account.get("providerId"):
        die(f"{salon['name']}: the sign-in answer has no token or no salon")
    return token, account["providerId"], created


def wire(clock: str) -> str:
    """A time of day as the server reads it."""
    return f"2024-01-01T{clock}:00.000Z"


def same_service(have: dict, want: dict) -> bool:
    return (float(have.get("price", -1)) == want["price"] and int(have.get("durationMinutes", -1)) == want["minutes"]
            and (None if have.get("priceMax") is None else float(have["priceMax"])) == want.get("priceMax"))


def write(api: Api, admin: str, salon: dict, book: dict, photos: str) -> str:
    """Bring one salon to what the file says, then live. Run again, it adds
    nothing: what is there is compared, and a difference stops the run."""
    name = salon["name"]
    token, sid, created = owner(api, salon, create=True)
    done = ["created" if created else "found"]

    doc = need(api.call("GET", "/me/provider", token), 200, f"{name}: reading the salon")
    have = doc.get("provider") or {}
    if have.get("id") != sid:
        die(f"{name}: the owner's salon is not the one the sign-in named")

    lat, lng = salon["pin"]
    need(api.call("PATCH", f"/providers/{sid}", token, {
        "name": name, "description": salon["description"], "address": salon["address"],
        "phoneNumber": salon["phone"], "latitude": lat, "longitude": lng,
    }), 200, f"{name}: its profile")
    done.append("profile")

    there = {x.get("name"): x for x in have.get("services") or []}
    wanted = {x["name"]: x for x in salon["services"]}
    extra = sorted(set(there) - set(wanted))
    changed = sorted(n for n in set(there) & set(wanted) if not same_service(there[n], wanted[n]))
    if extra or changed:
        die(f"{name} is already there with other services than the file's "
            f"({', '.join(extra + changed)}): start again on an empty database")
    for x in salon["services"]:
        if x["name"] not in there:
            body = {"name": x["name"], "price": x["price"], "durationMinutes": x["minutes"]}
            if x.get("priceMax"):
                body["priceMax"] = x["priceMax"]
            need(api.call("POST", f"/providers/{sid}/services", token, body), 201, f"{name}: the service « {x['name']} »")
    done.append(f"{len(salon['services'])} services")

    team = {x.get("name") for x in have.get("artists") or []}
    if team - set(salon["team"]):
        die(f"{name} is already there with other team members than the file's: start again on an empty database")
    for person in salon["team"]:
        if person not in team:
            need(api.call("POST", f"/providers/{sid}/artists", token, {"name": person}), 201, f"{name}: {person}")
    if salon["team"]:
        done.append(f"{len(salon['team'])} team members")

    addresses = [f"{photos}/{n}" for n in photos_of(salon)]
    saved = need(api.call("PUT", f"/providers/{sid}/gallery", token, {"imageUrls": addresses}), 200, f"{name}: its photos")
    if saved.get("imageUrls") != addresses:
        die(f"{name}: the server did not keep the three photos as given")
    done.append("3 photos")

    hours = book["hours"]
    day = [{"startTime": wire(hours["open"]), "endTime": wire(hours["close"]), "isAvailable": True}]
    need(api.call("PUT", f"/providers/{sid}/availability", token, {
        "weeklySchedule": {str(d): (day if d in hours["days"] else []) for d in range(7)},
        "bufferMinutes": 0, "blockedDates": [],
    }), 200, f"{name}: its opening hours")
    done.append("hours")

    if have.get("status") == "draft":
        if (doc.get("validation") or {}).get("state") != "pending":
            need(api.call("POST", f"/providers/{sid}/publish", token), 202, f"{name}: asking to go live")
        approved = need(api.call("POST", f"/admin/salons/{sid}/validation/approve", admin, {"from": "pending"}), 200,
                        f"{name}: the admin's approval")
        if approved.get("salonStatus") != "active":
            die(f"{name}: approved, and the salon is « {approved.get('salonStatus')} », not live")
        done.append("live")
    elif have.get("status") != "active":
        die(f"{name} is « {have.get('status')} » on this server: start again on an empty database")
    need(api.call("POST", f"/admin/providers/{sid}/feature", admin, {"featured": salon["featured"]}), 200,
         f"{name}: its place in the list")
    if salon["featured"]:
        done.append("featured")
    say(f"{name:14} {' · '.join(done)}")
    return sid


def listed(api: Api) -> list[dict]:
    """Every salon the app would list, in the list's order."""
    out, page = [], 1
    while True:
        doc = need(api.call("GET", f"/providers?page={page}&pageSize=50"), 200, "reading the list of salons")
        out += doc.get("items") or []
        if len(out) >= int(doc.get("total", 0)) or not doc.get("items"):
            return out
        page += 1


def sign_in_admin(api: Api) -> str:
    email, password = os.environ.get("SHOOT_ADMIN_EMAIL"), os.environ.get("SHOOT_ADMIN_PASSWORD")
    if not email or not password:
        die("SHOOT_ADMIN_EMAIL and SHOOT_ADMIN_PASSWORD are not set: the local server's admin, the one it was started with")
    doc = need(api.call("POST", "/admin/auth/login", body={"email": email, "password": password}), 200,
               "signing the local admin in")
    return doc.get("accessToken") or die("the admin's sign-in answer has no token")


def cmd_seed(a: argparse.Namespace) -> None:
    book, manifest = ready(a)
    api, photos = Api(local(a.api, "--api")), local(a.photos, "--photos")
    development(api)
    closed(api.base, "/health", is_myweli, "the server")
    first = photos_of(book["salons"][0])[0]
    closed(photos, f"/{first}", lambda status, body: status == 200 and refused(first, body, book, manifest) is None,
           "the pictures' server")

    # The pictures, as the app will get them: fetched from the address the
    # salons will carry, and compared with the record.
    shelf = Api(photos)
    for salon in book["salons"]:
        for name in photos_of(salon):
            status, data = shelf.raw("GET", f"/{name}")
            why = f"the photos' server answered {status}" if status != 200 else refused(name, data, book, manifest)
            if why:
                die(f"{salon['name']}: {name}: {why}. Nothing is written")
    say(f"pictures       {3 * len(book['salons'])} fetched from {photos}, each as recorded")

    # The server's own sample salons, by their ids; anything else that is
    # live and is not one of the six stops the run before anyone signs in.
    names = {s["name"] for s in book["salons"]}
    live = listed(api)
    strangers = [x for x in live if x.get("id") not in SAMPLES and x.get("name") not in names]
    if strangers:
        die("this database holds a salon the tool does not know ("
            + ", ".join(f"« {x.get('name')} »" for x in strangers)
            + "). It is not the shoot's own database: nothing is written")

    admin = sign_in_admin(api)
    for x in live:
        if x.get("id") in SAMPLES:
            need(api.call("POST", f"/admin/providers/{x['id']}/suspend", admin, {"reason": "App Store screenshots"}), 200,
                 f"hiding the sample salon « {x.get('name')} »")
            say(f"hidden         {x.get('name')} ({x['id']}), a sample salon")

    ids = [write(api, admin, salon, book, photos) for salon in book["salons"]]
    check(api, book, ids, photos)


def check(api: Api, book: dict, ids: list[str], photos: str) -> None:
    """What the app will read: exactly the six, in the file's order, each
    with its cover first, and nothing invented beside them (§19.4)."""
    live, found = listed(api), []
    if [x.get("id") for x in live] != ids:
        found.append("the list is " + ", ".join(f"« {x.get('name')} »" for x in live)
                     + ", not the six salons in the file's order")
    for salon, x in zip(book["salons"], live):
        who = salon["name"]
        if x.get("name") != who:
            continue
        if (x.get("rating") or 0) != 0 or (x.get("reviewCount") or 0) != 0:
            found.append(f"{who} has a rating or a review")
        if x.get("isVerified") or x.get("verified"):
            found.append(f"{who} carries the « Vérifié » badge")
        if x.get("depositRequired"):
            found.append(f"{who} asks for a deposit")
        if (x.get("imageUrls") or [None])[0] != f"{photos}/{salon['cover']}":
            found.append(f"{who}: its first photo is not its cover")
    if found:
        die("the server does not hold what the shoot needs:\n  - " + "\n  - ".join(found))
    say(f"read back      {len(live)} salons listed, the six, in order: "
        + ", ".join(x.get("name", "") for x in live))


def cmd_accept(a: argparse.Namespace) -> None:
    """Accept the booking that waits at a salon, as its owner (§19.6 step 10).
    Exactly one must wait: with none or several, nothing is accepted."""
    book, _ = ready(a)
    api = Api(local(a.api, "--api"))
    development(api)
    closed(api.base, "/health", is_myweli, "the server")
    salon = next((s for s in book["salons"] if s["key"] == a.salon), None) or die(f"« {a.salon} » is not one of the six salons")
    token, sid, _ = owner(api, salon, create=False)
    doc = need(api.call("GET", "/appointments", token), 200, f"{salon['name']}: reading its bookings")
    waiting = [x for x in doc.get("items") or [] if x.get("providerId") == sid and x.get("status") == "pending"]
    if len(waiting) != 1:
        die(f"{salon['name']}: {len(waiting)} bookings wait, not one: nothing is accepted")
    accepted = need(api.call("POST", f"/appointments/{waiting[0]['id']}/accept", token), 200,
                    f"{salon['name']}: accepting the booking")
    if accepted.get("status") != "confirmed":
        die(f"{salon['name']}: accepted, and the booking is « {accepted.get('status')} »")
    say(f"{salon['name']}: the booking is confirmed")


def cmd_check(a: argparse.Namespace) -> None:
    book, manifest = ready(a)
    say(f"{len(book['salons'])} salons and {len(manifest['photographs'])} pictures: nothing to say")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--salons", type=Path, default=SALONS, help=argparse.SUPPRESS)
    ap.add_argument("--manifest", type=Path, default=MANIFEST, help=argparse.SUPPRESS)
    sub = ap.add_subparsers(dest="command", required=True)
    sub.add_parser("check", help="the two files, offline").set_defaults(run=cmd_check)
    p = sub.add_parser("photos", help="check the pictures and make the plain images")
    p.add_argument("--from", dest="source", type=Path, required=True, help="the folder the pictures are kept in (only read)")
    p.add_argument("--to", type=Path, required=True, help="the folder that will be served (its own)")
    p.set_defaults(run=cmd_photos)
    p = sub.add_parser("serve", help="serve the pictures to this Mac only")
    p.add_argument("--dir", type=Path, required=True)
    p.add_argument("--port", type=int, default=8912)
    p.set_defaults(run=cmd_serve)
    p = sub.add_parser("seed", help="hide the sample salons and write the six")
    p.add_argument("--api", required=True, help="the development server, http://127.0.0.1:<port>")
    p.add_argument("--photos", required=True, help="the pictures' server, http://127.0.0.1:<port>")
    p.set_defaults(run=cmd_seed)
    p = sub.add_parser("accept", help="accept the one booking that waits at a salon")
    p.add_argument("--api", required=True)
    p.add_argument("--salon", required=True, help="the salon's key, as in salons.json")
    p.set_defaults(run=cmd_accept)
    a = ap.parse_args()
    a.run(a)


if __name__ == "__main__":
    main()
