#!/usr/bin/env python3
"""Pretends to be OpenRouter, TypeSafe and Suddenly's own server, so all of it can be rehearsed without a key, a bill or an account.
It answers in the documented formats and prints what it was asked. Usage: stand-in.py <port>"""
import base64, hashlib, json, os, re, struct, sys, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# A file with what was really suggested for a real book, for the website's screenshots. They don't show a price.
IDEAS = os.environ.get("IDEAS")

SCRIPT = {"title": "The Last Biscuit", "characters": [{"name": "ADA", "look": "a tall woman with a red coat and round glasses"}, {"name": "BO", "look": "a small green dragon with a woolly hat"}],
  "pages": [{"panels": [
    {"description": "A tidy kitchen at night. One biscuit on a plate.", "lines": [{"kind": "caption", "speaker": "", "text": "11:58 at night.", "off_panel": False}]},
    {"description": "Ada reaches for the biscuit.", "lines": [{"kind": "whisper", "speaker": "ADA", "text": "Nobody will *know*.", "off_panel": False}]},
    {"description": "Bo stands in the doorway in a woolly hat.", "lines": [{"kind": "speech", "speaker": "BO", "text": "I will.", "off_panel": False}, {"kind": "effect", "speaker": "", "text": "CRUNCH", "off_panel": False}]},
    {"description": "Ada and Bo share the biscuit on the floor.", "lines": [{"kind": "speech", "speaker": "ADA", "text": "Half?", "off_panel": False}, {"kind": "speech", "speaker": "BO", "text": "The *big* half.", "off_panel": False}]}]}]}

def picture(ratio, shade):
    """A plain face on a plain ground: enough for tails to have something to point at."""
    a, b = (int(x) for x in ratio.split(":")); w, h = (320, max(8, 320 * b // a)) if a >= b else (max(8, 320 * a // b), 320)
    cx, cy, r = w * .62, h * .55, min(w, h) * .2
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        for x in range(w):
            d = ((x - cx) ** 2 + (y - cy) ** 2) ** .5
            eye = min(((x - cx - s * r * .4) ** 2 + (y - cy + r * .2) ** 2) ** .5 for s in (-1, 1)) < r * .14
            rows += bytes((20, 20, 30) if eye or abs(d - r) < 2 else (250, 214, 170) if d < r else (90 + shade * 30 % 120, 150, 200 - y * 60 // h))
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b"")
    return base64.b64encode(png).decode(), {"left": (cx - r) / w, "right": (cx + r) / w, "top": (cy - r) / h, "bottom": (cy + r) / h}

def suggest(asked):
    """What somebody would suggest who has read the book in a request: scenes that quote it, one that doesn't, and three covers."""
    if IDEAS: return json.load(open(IDEAS))
    more = "suggested before" in asked
    pages = [(int(n), " ".join(t.split()).split()) for n, t in re.findall(r"^\[(\d+)\] ([^\[]+)", asked, re.M)]
    pages = [(n, w) for n, w in pages if len(w) > 60][more::2]
    does = ["counts the boats in an empty harbour at dawn, with a bunch of keys in her hand.", "sits on the harbour wall beside her brother and looks at a dry rope.", "stands under the lighthouse while the fog comes in.",
            "looks at a ferry with one lamp burning in its wheelhouse.", "rows a small boat into the fog, in a coat that is too large for her."]
    most = int(re.search(r"Suggest (\d+) ", asked)[1]); pages = pages[::max(1, len(pages) // most)][:most]
    scenes = [{"page": n, "passage": " ".join(w[24:38]), "shows": ("This time Marta " if more else "Marta ") + does[i % 5], "worth": i + 1} for i, (n, w) in enumerate(pages)]
    if not more: scenes.append({"page": 4, "passage": "The whale looked at her with one old eye and sank.", "shows": "Marta and a whale look at each other.", "worth": len(scenes) + 1})
    return {"title": "The Last Ferry", "author": "Ana Reis", "ends_on": pages[-1][0], "style": "engraved", "letters": "classic", "scenes": scenes,
        "blurb": "Every morning for thirty years, Marta has counted the boats. Now there is one too few, and nobody on the island will say who took it. The rope is still there, and it is dry. Before the winter storms close the harbour, she has to find out who was the last to cross, and why the ferry has a light on that nobody lit.",
        "people": [{"name": "Marta", "role": "the harbour master", "look": "about sixty, short grey hair, a long dark coat, a large bunch of keys"}, {"name": "Her brother", "role": "her brother", "look": "seventy, thin, a flat cap and a pipe"}],
        "covers": [] if more else [
            {"shows": "Marta from behind, in a long coat, small in front of a grey sea.", "promises": "A quiet book about somebody who waits.", "worth": 1},
            {"shows": "A ferry in the fog with one lamp burning in its wheelhouse.", "promises": "A mystery with cold hands.", "worth": 2},
            {"shows": "A dry rope, tied to nothing, on a harbour wall.", "promises": "Somebody has left, and somebody knows why.", "worth": 3}]}

BOOK = "0197f3a0-0000-7000-8000-000000000001"

class Stand(BaseHTTPRequestHandler):
    drawn = 0; box = {"left": .4, "right": .8, "top": .35, "bottom": .75}
    # Each copy of the app is an account of its own: its name for this server is the first part of every path.
    accounts = {}
    def log_message(self, *a): pass
    def answer(self, out, status=200):
        data = json.dumps(out).encode()
        self.send_response(status); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self): self.cloud(None)
    def do_PUT(self): self.cloud(self.rfile.read(int(self.headers["Content-Length"])))

    def cloud(self, raw):
        """What the Mac app needs of server/, for run-throughs. The first question whether anybody said yes gets a no."""
        _, who, path = self.path.split("/", 2); a = Stand.accounts.setdefault(who, {"asked": 0, "used": 0, "edition": 0, "files": set(), "visibility": "public"})
        here = f"http://localhost:{self.server.server_address[1]}/{who}"
        if path == "api/device": return self.answer({"device_code": "d", "user_code": "KRAK-1234", "url": f"{here}/connect?code=KRAK-1234", "interval": 1, "expires_in": 600})
        if path == "api/device/token": a["asked"] += 1; return self.answer({"token": "mac"} if a["asked"] > 1 else {"token": None})
        if self.headers["Authorization"] != "Bearer mac": return self.answer({"error": {"code": "signed_out", "message": "Sign in first."}}, 401)
        if path == "api/me":
            plan = {"id": "pencils", "name": "Pencils", "pictures": 6, "scripts": 5}
            return self.answer({"id": BOOK, "session": BOOK, "email": "ada@example.com", "profile": {"handle": "ada", "name": "Ada", "url": f"{here}/@ada"}, "drawing": True,
                "allowance": {"plan": plan, "status": "none", "renews": None, "pictures_used": a["used"], "scripts_used": 0},
                "sharing": {"used": int(a["edition"] > 0 and a["visibility"] != "private"), "most": 1}})
        if path.startswith("rest/books"): return self.answer([{"id": BOOK, "title": "On the Shelf", "edition": a["edition"], "visibility": a["visibility"]}] if a["edition"] else [])
        if path == "api/editions":
            a["pages"] = json.loads(raw)["pages"]; print("edition:", len(a["pages"]), "pages of", json.loads(raw)["title"], flush=True)
            return self.answer({"id": BOOK, "missing": sorted({h for p in a["pages"] for h in [p["image"], *([p["art"]] if p.get("art") else []), *(l["image"] for l in p["letters"])]} - a["files"])})
        if path.startswith("api/files/"):
            assert hashlib.sha256(raw).hexdigest() == path.split("/")[-1]; a["files"].add(path.split("/")[-1]); return self.answer({})
        if path.endswith("/publish"):
            new = a["edition"] == 0; a["edition"] += 1
            if new: a["visibility"] = json.loads(raw)["visibility"]
            return self.answer({"id": BOOK, "new": new, "edition": a["edition"], "visibility": a["visibility"], "url": f"{here}/@ada/on-the-shelf", "edit": f"{here}/app/books/{BOOK}"})
        if path in ("ai/v1/chat/completions", "ai/v1/images"):
            if path.endswith("images"):
                if a["used"] >= 6: return self.answer({"error": {"code": "used_up", "message": "You’ve used the pictures that come with a free account. Pick a plan to go on."}}, 402)
                a["used"] += 1
            self.path = "/api/v1/" + path[6:]; return self.models(json.loads(raw))
        self.answer({"error": {"code": "missing", "message": "There is nothing here."}}, 404)

    def do_POST(self):
        raw = self.rfile.read(int(self.headers["Content-Length"]))
        if not self.path.startswith(("/api/v1/", "/v1/")): return self.cloud(raw)
        assert self.headers["Authorization"] == "Bearer test"
        self.models(json.loads(raw))

    def models(self, body):
        if self.path == "/api/v1/chat/completions":
            name = body["response_format"]["json_schema"]["name"]; asked = body["messages"][1]["content"]
            print("write:", body["model"], name, "|", asked.splitlines()[0 if name == "book_pictures" else -1], flush=True)
            out = {"choices": [{"message": {"role": "assistant", "content": json.dumps(suggest(asked) if name == "book_pictures" else SCRIPT)}}], "usage": {} if IDEAS else {"cost": 0.02}}
        elif self.path == "/api/v1/images":
            Stand.drawn += 1; data, Stand.box = picture(body["aspect_ratio"], Stand.drawn)
            print("draw:", body["model"], body["aspect_ratio"], len(body.get("input_references", [])), "references |", body["prompt"].splitlines()[0], flush=True)
            out = {"data": [{"b64_json": data, "media_type": "image/png"}], "usage": {"cost": 0.04}}
        elif self.path == "/v1/systemone":
            answers = {}
            for k, q in body["questions"].items():
                if q["type"] == "choice":
                    names = list(q["criteria"]); pick = "cover1" if k == "cover" else names[-1 - int(k[1:]) % len(names)] if k.startswith("m") else "shout" if "speech" in names else names[0]
                    answers[k] = {"type": "choice", "choice": pick, "confidence": .9, "probabilities": {n: .9 if n == pick else .02 for n in names}}
                # Of what is suggested for a book, the fifth scene gives something away.
                elif q["type"] == "noul": answers[k] = {"type": "noul", "noul": .05 if re.match("differs|tells[^4]", k) else .95}
                elif q["type"] == "score": answers[k] = {"type": "score", "score": 3 - int(k[5:]) % 4 * .5, "confidence": .9}
                else: answers[k] = {"type": "box", "box": Stand.box, "confidence": .9}
            print("judge:", " ".join(sorted(body["questions"])), "| images:", self.headers.get("TypeSafe-Danger-Zone-Images"), flush=True)
            out = {"model": "jev-stand-in", "answers": answers, "usage": {}}
        else: self.send_error(404); return
        self.answer(out)

ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Stand).serve_forever()
