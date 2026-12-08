#!/usr/bin/env python3
"""Owned Stremio add-on fixture; loopback only, no external media or accounts."""
import argparse
import json
import threading
import time
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

INFO_HASH = "66848a1f4b3f287a33b10509f20da4a086a7910d"

MANIFEST = {
    "id": "org.cue.journey", "version": "1.0.0", "name": "Cue journey fixture",
    "description": "Owned simulator navigation fixture", "types": ["series", "movie"],
    "resources": ["catalog", {"name": "meta", "types": ["series", "movie"], "idPrefixes": ["cue-owned-", "tt0000042", "tt0000043"]},
                  {"name": "stream", "types": ["series", "movie"], "idPrefixes": ["cue-owned-"]},
                  {"name": "subtitles", "types": ["series"], "idPrefixes": ["cue-owned-"]}],
    "catalogs": [{"id": "owned", "type": "series", "name": "Owned series", "extra": [{"name": "search"}]},
                 {"id": "films", "type": "movie", "name": "Owned films"}],
}

class Handler(BaseHTTPRequestHandler):
    retry_lock = threading.Lock()
    retry_failed = False
    request_lock = threading.Lock()
    request_counts = {"stream": 0, "announce": 0}
    def do_GET(self):
        path = unquote(urlsplit(self.path).path)
        with Handler.request_lock:
            if path.startswith(("/stream/", "/recovery/stream/", "/available/stream/")):
                Handler.request_counts["stream"] += 1
            if path == "/announce":
                Handler.request_counts["announce"] += 1
        if path in ("/showrss-fixture.rss", "/showrss-page-fixture.rss"):
            number, external_id = ("1x26", 43) if path == "/showrss-page-fixture.rss" else ("2x02", 42)
            payload = (f'<rss version="2.0" xmlns:tv="https://showrss.info"><channel><item>'
                       f'<title>Owned showRSS {number}</title><tv:external_id>{external_id}</tv:external_id>'
                       f'<link>magnet:?xt=urn:btih:{INFO_HASH}&amp;tr=http://127.0.0.1:{self.server.server_port}/announce</link>'
                       '</item></channel></rss>').encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/rss+xml")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if path == "/captions.vtt":
            payload = b"WEBVTT\n\n00:00:00.000 --> 00:00:36.000\nOWNED CAPTION\n"
            self.send_response(200)
            self.send_header("Content-Type", "text/vtt")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if path == "/announce":
            # Compact peer list points only at our owned local seeder. No HTTP media.
            payload = b"d8:intervali30e5:peers6:" + bytes([127, 0, 0, 1]) + (42428).to_bytes(2, "big") + b"e"
            self.send_response(200)
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        if path == "/request-counts":
            with Handler.request_lock:
                body = Handler.request_counts.copy()
        elif path == "/recovery/manifest.json":
            body = {
                "id": "org.cue.recovery", "version": "1.0.0", "name": "Owned recovery source",
                "description": "Owned source for one previously unmatched episode",
                "types": ["series"],
                "resources": [{"name": "stream", "types": ["series"], "idPrefixes": ["tt0000042"]}],
                "catalogs": [],
            }
        elif path == "/recovery/stream/series/tt0000042:1:1.json":
            body = {"streams": [{
                "name": "Owned recovered episode", "infoHash": INFO_HASH, "fileIdx": 0,
                "sources": [f"tracker:http://127.0.0.1:{self.server.server_port}/announce"],
            }]}
        elif path == "/available/manifest.json":
            body = {
                "id": "org.cue.available", "version": "1.0.0", "name": "Owned available provider",
                "description": "Owned alternative to a provider that fails",
                "types": ["movie"],
                "resources": [{"name": "stream", "types": ["movie"], "idPrefixes": ["cue-owned-failed-film"]}],
                "catalogs": [],
            }
        elif path == "/available/stream/movie/cue-owned-failed-film.json":
            body = {"streams": [{
                "name": "Playable source from the available provider", "infoHash": INFO_HASH, "fileIdx": 0,
                "sources": [f"tracker:http://127.0.0.1:{self.server.server_port}/announce"],
            }]}
        elif path == "/manifest.json":
            body = MANIFEST
        elif path.startswith("/catalog/series/owned") and path.endswith(".json"):
            if path == "/catalog/series/owned/search=retry.json":
                with Handler.retry_lock:
                    fail = not Handler.retry_failed
                    Handler.retry_failed = True
                if fail:
                    self.send_error(503)
                    return
                body = {"metas": [{"id": "cue-owned-2", "name": "Needle search result", "type": "series"}]}
            elif path == "/catalog/series/owned/search=feedcheck.json":
                body = {"metas": [
                    {"id": "tt0000042", "name": "Owned feed result", "type": "series"},
                    {"id": "cue-owned-2", "name": "Catalog-only result", "type": "series"},
                ]}
            elif path == "/catalog/series/owned/search=needle.json":
                body = {"metas": [{"id": "cue-owned-2", "name": "Needle search result", "type": "series"}]}
            elif "/search=" in path:
                body = {"metas": []}
            else:
                body = {"metas": [{"id": f"cue-owned-{n}", "name": f"Owned series {n}", "type": "series"} for n in (1, 2, 3)]}
        elif path == "/catalog/movie/films.json":
            films = [{"id": "cue-owned-film", "name": "Owned film", "type": "movie"}]
            if self.server.source_outcomes:
                films.extend([
                    {"id": "cue-owned-failed-film", "name": "Unavailable film", "type": "movie"},
                    {"id": "cue-owned-unsupported-film", "name": "Unsupported film", "type": "movie"},
                    {"id": "cue-owned-later-film", "name": "Later source film", "type": "movie"},
                ])
            body = {"metas": films}
        elif path.startswith("/meta/movie/") and path.endswith("film.json"):
            films = {"cue-owned-film": "Owned film", "cue-owned-failed-film": "Unavailable film",
                     "cue-owned-unsupported-film": "Unsupported film", "cue-owned-later-film": "Later source film"}
            identity = path.rsplit("/", 1)[1][:-5]
            if identity not in films:
                self.send_error(404)
                return
            body = {"meta": {"id": identity, "type": "movie", "name": films[identity],
                             "description": "Owned film without episode metadata"}}
        elif path == "/stream/movie/cue-owned-failed-film.json":
            self.send_error(503)
            return
        elif path == "/stream/movie/cue-owned-unsupported-film.json":
            body = {"streams": [{"name": "Owned external source", "externalUrl": "https://example.invalid/fixture"}]}
        elif path == "/stream/movie/cue-owned-later-film.json":
            streams = [{"name": f"Unsupported fixture {index}", "externalUrl": f"https://example.invalid/{index}"}
                       for index in range(24)]
            streams.append({"name": "Owned playable source on page two", "infoHash": INFO_HASH, "fileIdx": 0,
                            "sources": [f"tracker:http://127.0.0.1:{self.server.server_port}/announce"]})
            body = {"streams": streams}
        elif path == "/stream/movie/cue-owned-film.json":
            if self.server.delay_film_sources:
                time.sleep(4)
            tracker = f"tracker:http://127.0.0.1:{self.server.server_port}/announce"
            films = [{"name": "Owned film peer fixture", "infoHash": INFO_HASH, "fileIdx": 0, "sources": [tracker]}]
            if self.server.multiple_film_sources:
                films.append({"name": "Owned alternate film source", "infoHash": INFO_HASH, "fileIdx": 1, "sources": [tracker]})
            body = {"streams": films}
        elif path == "/meta/series/tt0000043.json":
            body = {"meta": {"id": "tt0000043", "type": "series", "name": "Owned paged series",
                "description": ("An owned series used to exercise scrolling and episode paging on the television. "
                                "The fixture describes an ordinary journey across several chapters, with room for a title, "
                                "episode artwork and notes. The final chapter is tracked separately in the saved feed."),
                "videos": [
                    {"id": f"tt0000043:1:{episode}", "title": f"Episode {episode}", "season": 1, "episode": episode,
                     "released": "2024-01-01T00:00:00.000Z"} for episode in range(1, 28)]}}
        elif path == "/meta/series/tt0000042.json" or (path.startswith("/meta/series/cue-owned-") and path.endswith(".json")):
            identity = path.rsplit("/", 1)[1][:-5]
            body = {"meta": {"id": identity, "type": "series", "name": f"Owned series {identity[-1]}",
                "description": "Synthetic project media", "videos": [
                    {"id": f"{identity}:{season}:{episode}", "title": f"Episode {episode}", "season": season, "episode": episode,
                     "released": "2024-01-01T00:00:00.000Z", "overview": f"An owned playback sample for season {season}, episode {episode}."} for season in (1, 2) for episode in (1, 2)]}}
        elif path.startswith("/stream/series/cue-owned-") and path.endswith(".json"):
            body = {"streams": [{"name": "Owned peer fixture " + path.rsplit("/", 1)[1][:-5], "infoHash": INFO_HASH, "description": "Owned synthetic H.264/AAC",
                                  "fileIdx": 1 if path.endswith(":2.json") else 0, "sources": ["tracker:http://127.0.0.1:42427/announce"]}]}
            body["streams"].append({**body["streams"][0], "name": "Owned alternate peer fixture",
                                    "fileIdx": 2})
        elif path == "/subtitles/series/cue-owned-2:2:2.json":
            body = {"subtitles": [{"id": "owned", "lang": "eng", "label": "Owned English", "url": "http://127.0.0.1:42427/captions.vtt"}]}
        else:
            self.send_error(404)
            return
        payload = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *_):
        pass

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixture-manifest", type=Path)
    parser.add_argument("--port", type=int, default=42427)
    parser.add_argument("--multiple-film-sources", action="store_true")
    parser.add_argument("--source-outcomes", action="store_true")
    parser.add_argument("--delay-film-sources", action="store_true")
    args = parser.parse_args()
    if args.fixture_manifest:
        INFO_HASH = json.loads(args.fixture_manifest.read_text())["infoHash"]
        if len(INFO_HASH) != 40 or any(c not in "0123456789abcdef" for c in INFO_HASH):
            raise ValueError("Invalid owned fixture hash")
    server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    server.multiple_film_sources = args.multiple_film_sources
    server.source_outcomes = args.source_outcomes
    server.delay_film_sources = args.delay_film_sources
    server.serve_forever()
