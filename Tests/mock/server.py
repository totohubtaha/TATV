"""A small stand-in for an Xtream panel, used only by the automated tests."""
import base64, calendar, colorsys, json, os, struct, sys, threading, time, urllib.request, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs, unquote

HERE = os.path.dirname(os.path.abspath(__file__))
START = time.time()
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8099
BASE = f"http://127.0.0.1:{PORT}"
USER, PASS = "demo", "p@ss/1"
CATS = {"live": ["عام | General", "رياضة | Sports", "أخبار | News", "أطفال | Kids", "AR | beIN SPORTS", "AR | قنوات عامة", "UK | Sports"],
        "vod": ["أفلام عربية", "Action", "Drama", "أنمي | Anime"], "series": ["مسلسلات عربية", "Sci-Fi", "Comedy"]}
MOVIES = ["Crystal Night", "ليل الكريستال", "Blue Harbor", "The Quiet Signal", "مدينة الضوء", "Northern Line",
          "Paper Moons", "Glass Garden", "صمت البحر", "Second Orbit", "Afterglow", "Velvet Static"]
SHOWS = ["Deep Signal", "حارة القمر", "Orbit Nine", "Low Tide", "بيت الريح", "Night Shift"]

# Names the way panels write them, several qualities of the same channel included.
BRANDS = [("##### BEIN SPORTS #####", 5)] + [(f"AR: beIN SPORTS {n} {q}", 5) for n in (1, 2, 3, 10) for q in ("HD", "FHD", "4K")] + [
    ("AR: beIN SPORTS NEWS HD", 5), ("AR: beIN MOVIES 1 HD", 5), ("AR: THMANYAH 1 FHD", 6), ("AR: THMANYAH 2 FHD", 6), ("AR: MBC ACTION HD", 6), ("AR: MBC 1 HD", 6),
    ("الجزيرة HD", 6), ("AR: MBC 3", 6), ("UK: Sky Sports Main Event FHD", 7), ("UK: Sky Sports Football HD", 7), ("UK: Sky News HD", 7), ("US: ESPN 2 HD", 7)]
MATCH = {}
LOCK = threading.Lock()
def match():
    """Real Madrid's next real match, so the guide has something true to find. Channel 105 carries it."""
    if not MATCH:
        MATCH["at"] = 0
        try:
            link = "https://site.api.espn.com/apis/site/v2/sports/soccer/all/teams/86/schedule?fixture=true"
            for e in json.load(urllib.request.urlopen(link, timeout=15))["events"]:
                at = calendar.timegm(time.strptime(e["date"], "%Y-%m-%dT%H:%MZ"))
                if at > time.time() - 7200:
                    names = {c["homeAway"]: c["team"]["displayName"] for c in e["competitions"][0]["competitors"]}
                    MATCH.update(at=at, title=f"LaLiga: {names['home']} vs {names['away']}"); break
        except Exception as error: print("no match", error, flush=True)
    return MATCH

def asked():
    # Several requests can arrive together, and all of them must wait for the first answer.
    with LOCK: return match()

def png(seed, w=200, h=300):
    a = colorsys.hsv_to_rgb((0.52 + (seed * 0.037) % 0.3), 0.75, 0.95); b = colorsys.hsv_to_rgb(0.68, 0.7, 0.18)
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        for x in range(w):
            t = min(1, max(0, (y / h) * 0.8 + (0.35 if (x * 2 + y + seed * 40) % 220 < 90 else 0)))
            rows += bytes(int((a[i] * (1 - t) + b[i] * t) * 255) for i in range(3))
    def chunk(k, d): return struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(rows))) + chunk(b"IEND", b"")
CACHE = {}

def b64(s): return base64.b64encode(s.encode()).decode()
def epg(n=6, past=2):
    out, slot = [], 3600
    first = int(time.time()) // slot * slot - past * slot
    for i in range(n):
        s = first + i * slot
        f = lambda t: time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(t))
        out.append({"id": str(i), "title": b64(f"برنامج المساء {i + 1}"), "description": b64("وصف قصير للبرنامج."), "start": f(s), "end": f(s + slot),
                    "start_timestamp": str(s), "stop_timestamp": str(s + slot), "has_archive": 1 if i < past else 0})
    return {"epg_listings": out}

def api(q):
    if q.get("username") != USER or q.get("password") != PASS: return {"user_info": {"auth": 0}}
    a, img = q.get("action"), lambda i, s="p": f"{BASE}/img/{s}/{i}.png"
    now = int(time.time())
    if a is None:
        return {"user_info": {"auth": 1, "status": "Active", "exp_date": str(now + 86400 * 90), "max_connections": "2", "active_cons": 0,
                              "allowed_output_formats": ["m3u8", "ts"]}, "server_info": {}}
    for k, act in (("live", "get_live_categories"), ("vod", "get_vod_categories"), ("series", "get_series_categories")):
        if a == act: return [{"category_id": str(i + 1), "category_name": n} for i, n in enumerate(CATS[k])]
    if a == "get_live_streams":
        return [{"num": i, "stream_id": i if i % 2 else str(i), "name": f"TA {['One','Sports','News','Kids'][i % 4]} {i} HD", "stream_icon": img(i, "s"),
                 "category_id": str(i % 4 + 1), "tv_archive": 1 if i % 3 == 0 else 0} for i in range(1, 41)] + [
                {"num": 100 + k, "stream_id": 100 + k, "name": n, "stream_icon": img(100 + k, "s"), "category_id": str(c), "tv_archive": 0} for k, (n, c) in enumerate(BRANDS)]
    if a == "get_vod_streams":
        return [{"stream_id": 500 + i, "name": {2: "EN - %s (2026) [4K HDR]", 3: "%s 4K HDR10", 4: "%s 4K"}.get(i, "%s") % MOVIES[i % 12] + ("" if i < 12 else f" {i // 12 + 1}"), "stream_icon": img(i), "category_id": str(i % 4 + 1),
                 "rating": str(round(5 + (i * 7 % 45) / 10, 1)), "added": str(now - i * 5000), "container_extension": "mkv" if i % 2 else "mp4"} for i in range(48)]
    if a == "get_series":
        return [{"series_id": 900 + i, "name": SHOWS[i % 6] + ("" if i < 6 else " II"), "cover": img(i + 50), "category_id": i % 3 + 1, "plot": "قصة مشوقة.",
                 "rating": 7.5, "last_modified": str(now - i * 900), "backdrop_path": [img(i + 50, "b")], "genre": "Drama & Mystery"} for i in range(12)]
    if a == "get_vod_info":
        i = int(q["vod_id"]); hdr = {"video": {"codec_name": "hevc", "width": 3840, "height": 2160, "color_transfer": "smpte2084"}, "audio": {"channels": 6}} if i in (502, 503, 504) else {"video": [], "audio": []}
        return {"info": {**hdr, "plot": "في مدينة لا تنام، إشارة غامضة تغيّر كل شيء.", "genre": "Action, Drama, Mystery", "cast": "A. Stone, B. Reed", "releasedate": "2026-02-01",
                "duration_secs": 24, "backdrop_path": [img(i, "b")]}, "movie_data": {"container_extension": "mp4" if i % 2 == 0 else "mkv"}}
    if a == "get_series_info":
        return {"info": {"plot": "قصة مشوقة عن فريق صغير وليلة طويلة.", "backdrop_path": []}, "episodes": {str(s): [
            {"id": str(s * 100 + e), "episode_num": e, "title": f"الحلقة {e}", "season": s, "container_extension": "mp4", "info": {"duration_secs": 24}} for e in (2, 1, 3)] for s in (1, 2)}}
    if a == "get_short_epg": return {"epg_listings": epg()["epg_listings"][2:2 + int(q.get("limit", 4))]}
    if a == "get_simple_data_table":
        out = epg()
        if int(q["stream_id"]) in (104, 105, 106) and asked().get("title"):
            out["epg_listings"].append({"id": "m", "title": b64(MATCH["title"]), "description": "", "start": "", "end": "", "start_timestamp": str(MATCH["at"] - 900), "stop_timestamp": str(MATCH["at"] + 7200), "has_archive": 0})
        return out
    return []

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): print(self.command, self.path.split("?")[0], self.headers.get("Range", ""), flush=True)
    def send(self, body, kind, code=200, extra=()):
        self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(body)))
        for k, v in extra: self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD": self.wfile.write(body)
    def file(self, name, kind, odd=False):
        data = open(os.path.join(HERE, name), "rb").read(); r = self.headers.get("Range")
        # The tag Apple's player turns down. The picture itself is the same.
        if odd: data = data.replace(b"hvc1", b"hev1", 2)
        if r and r.startswith("bytes="):
            a, _, b = r[6:].partition("-"); a = int(a or 0); b = min(int(b) if b else len(data) - 1, len(data) - 1)
            return self.send(data[a:b + 1], kind, 206, [("Accept-Ranges", "bytes"), ("Content-Range", f"bytes {a}-{b}/{len(data)}")])
        self.send(data, kind, 200, [("Accept-Ranges", "bytes")])
    def do_HEAD(self): self.do_GET()
    def do_GET(self):
        try: self.route()
        except (BrokenPipeError, ConnectionResetError): pass
    def route(self):
        u = urlparse(self.path); p = u.path
        if p == "/player_api.php":
            return self.send(json.dumps(api({k: v[0] for k, v in parse_qs(u.query).items()})).encode(), "application/json")
        if p.startswith("/img/"):
            _, _, shape, n = p.split("/")
            if shape in "pb": return self.send(open(os.path.join(HERE, "art", f"{shape}{int(n[:-4]) % 18}.jpg"), "rb").read(), "image/jpeg")
            key = (shape, int(n[:-4]))
            if key not in CACHE: CACHE[key] = png(key[1], *((160, 160) if shape == "s" else (200, 300)))
            return self.send(CACHE[key], "image/png")
        parts = [unquote(x) for x in p.split("/")[1:]]
        if parts[0] in ("live", "movie", "series", "timeshift"):
            if "seg" in parts: return self.file("hls/" + parts[-1], "video/mp2t")
            if parts[1:3] != [USER, PASS]: return self.send(b"", "text/plain", 403)
            ext = p.rsplit(".", 1)[-1]
            # Channels 2 and 4 behave like real live ones: a moving playlist, and a stream that never ends but drops every 9 seconds.
            if parts[0] == "live" and parts[3] == "2.m3u8":
                first = int((time.time() - START) / 4)
                return self.send(("#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:%d\n" % first + "".join("#EXTINF:4.0,\n%s/live/seg/s%d.ts\n" % (BASE, n % 6) for n in range(first, first + 4))).encode(), "application/vnd.apple.mpegurl")
            if parts[0] == "live" and parts[3] == "4.m3u8": return self.send(b"", "text/plain", 404)
            if parts[0] == "live" and parts[3] == "4.ts":
                data = open(os.path.join(HERE, "clip.ts"), "rb").read(); step = len(data) // 188 // 48 * 188
                self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.send_header("Connection", "close"); self.end_headers(); self.close_connection = True
                for n in range(18): self.wfile.write(data[n * step:(n + 1) * step]); self.wfile.flush(); time.sleep(0.5)
                return
            if ext == "m3u8":
                text = open(os.path.join(HERE, "hls/live.m3u8")).read().replace("\ns", f"\n{BASE}/live/seg/s")
                return self.send(text.encode(), "application/vnd.apple.mpegurl")
            if parts[0] == "movie" and parts[3].split(".")[0] in ("502", "503", "504"):
                return self.file("hdr." + ext, {"mkv": "video/x-matroska"}.get(ext, "video/mp4"), odd=parts[3].startswith("504"))
            return self.file("clip." + ext, {"ts": "video/mp2t", "mkv": "video/x-matroska"}.get(ext, "video/mp4"))
        self.send(b"", "text/plain", 404)

ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
