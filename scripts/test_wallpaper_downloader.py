#!/usr/bin/env python3
"""Offline unit tests for scripts/wallpaper_downloader.py."""

from __future__ import annotations

import errno
import io
import json
import os
import socket
import stat
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest import mock
import urllib.error

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import wallpaper_downloader as wd  # noqa: E402


class _FakeResponse:
    def __init__(self, body: bytes, status: int = 200, headers: dict[str, str] | None = None):
        self._buf = io.BytesIO(body)
        self.status = status
        self.headers = headers or {}
        self.closed = False

    def read(self, size: int = -1) -> bytes:
        return self._buf.read(size)

    def close(self) -> None:
        self.closed = True


class _FakeOpener:
    def __init__(self, responses: list[_FakeResponse | Exception]):
        self._responses = list(responses)
        self.requests: list[tuple[str, dict[str, str]]] = []

    def open(self, req, timeout=20):
        hdrs = {k.lower(): v for k, v in req.header_items()}
        self.requests.append((req.full_url, hdrs))
        if not self._responses:
            raise AssertionError(f"Unexpected request: {req.full_url}")
        nxt = self._responses.pop(0)
        if isinstance(nxt, Exception):
            raise nxt
        return nxt


def _public_dns(_host: str) -> list[str]:
    return ["93.184.216.34"]


class ProviderParserTests(unittest.TestCase):
    def test_wallhaven_search_and_error(self) -> None:
        payload = {
            "data": [
                {
                    "id": "ab12cd",
                    "url": "https://wallhaven.cc/w/ab12cd",
                    "path": "https://w.wallhaven.cc/full/ab/wallhaven-ab12cd.jpg",
                    "resolution": "3840x2160",
                    "file_size": 2048000,
                    "purity": "sfw",
                    "category": "anime",
                    "thumbs": {
                        "small": "https://th.wallhaven.cc/small/ab/ab12cd.jpg",
                        "large": "https://th.wallhaven.cc/lg/ab/ab12cd.jpg",
                    },
                }
            ],
            "meta": {"current_page": 2, "last_page": 10, "total": 240},
        }
        res = wd.parse_wallhaven_search(payload, requested_page=2)
        self.assertEqual(res["source"], "wallhaven")
        self.assertEqual(res["page"], 2)
        self.assertEqual(res["last_page"], 10)
        self.assertEqual(res["total"], 240)
        self.assertEqual(len(res["items"]), 1)
        item = res["items"][0]
        self.assertEqual(item["id"], "ab12cd")
        self.assertEqual(item["thumb_url"], "https://th.wallhaven.cc/lg/ab/ab12cd.jpg")
        self.assertEqual(item["media_type"], "image")

        with self.assertRaises(wd.DownloaderError):
            wd.parse_wallhaven_search({"error": "Invalid API key"})

    def test_wallhaven_collections(self) -> None:
        cols = wd.parse_wallhaven_collections(
            {"data": [{"id": 42, "label": "Cyberpunk", "count": 19}]}
        )
        self.assertEqual(cols, [{"id": "42", "label": "Cyberpunk", "count": 19}])
        with self.assertRaises(wd.DownloaderError):
            wd.parse_wallhaven_collections({"error": "Unauthorized"})

    def test_bing_daily_parse(self) -> None:
        payload = {
            "images": [
                {
                    "startdate": "20261219",
                    "urlbase": "/th?id=OHR.AlpineDawn_EN-US123456",
                    "url": "/th?id=OHR.AlpineDawn_EN-US123456_1920x1080.jpg",
                    "copyright": "Alpine dawn (c) Photo",
                    "copyrightlink": "https://www.bing.com/search?q=alps",
                    "title": "Alpine Dawn",
                }
            ]
        }
        res = wd.parse_bing_search(payload)
        self.assertEqual(res["page"], 1)
        self.assertEqual(res["last_page"], 1)
        item = res["items"][0]
        self.assertEqual(item["id"], "OHR.AlpineDawn_EN-US123456")
        self.assertTrue(item["full_url"].endswith("_UHD.jpg"))
        self.assertTrue(item["preview_url"].endswith("_1920x1080.jpg"))
        self.assertTrue(item["thumb_url"].endswith("_400x240.jpg"))
        self.assertEqual(item["resolution"], "3840x2160")

    def test_unsplash_parse_and_error(self) -> None:
        payload = {
            "total": 100,
            "total_pages": 5,
            "results": [
                {
                    "id": "u999",
                    "width": 5000,
                    "height": 3333,
                    "alt_description": "Night sky",
                    "urls": {
                        "full": "https://images.unsplash.com/photo-1?full",
                        "regular": "https://images.unsplash.com/photo-1?regular",
                        "small": "https://images.unsplash.com/photo-1?small",
                    },
                    "links": {
                        "download_location": "https://api.unsplash.com/photos/u999/download"
                    },
                    "user": {
                        "name": "Alice",
                        "links": {"html": "https://unsplash.com/@alice"},
                    },
                }
            ],
        }
        res = wd.parse_unsplash_search(payload, requested_page=1)
        item = res["items"][0]
        self.assertEqual(item["resolution"], "5000x3333")
        self.assertEqual(item["track_url"], "https://api.unsplash.com/photos/u999/download")
        self.assertIn("utm_source=dms-skwd-transitions", item["attribution_url"])
        with self.assertRaises(wd.DownloaderError):
            wd.parse_unsplash_search({"errors": ["OAuth error"]})

    def test_pexels_photos_parse_and_error(self) -> None:
        payload = {
            "total_results": 50,
            "photos": [
                {
                    "id": 777,
                    "width": 4000,
                    "height": 2250,
                    "alt": "Ocean waves",
                    "photographer": "Bob",
                    "url": "https://www.pexels.com/photo/777/",
                    "src": {
                        "original": "https://images.pexels.com/photos/777/original.jpg",
                        "large2x": "https://images.pexels.com/photos/777/large2x.jpg",
                        "large": "https://images.pexels.com/photos/777/large.jpg",
                    },
                }
            ],
        }
        res = wd.parse_pexels_photos(payload, requested_page=1, per_page=24)
        self.assertEqual(res["last_page"], 3)
        self.assertEqual(res["items"][0]["id"], "777")
        self.assertEqual(res["items"][0]["attribution"], "Photo by Bob on Pexels")
        with self.assertRaises(wd.DownloaderError):
            wd.parse_pexels_photos({"error": "Invalid key"})

    def test_pexels_videos_mp4_selection(self) -> None:
        payload = {
            "total_results": 25,
            "videos": [
                {
                    "id": 555,
                    "width": 3840,
                    "height": 2160,
                    "duration": 14,
                    "image": "https://images.pexels.com/videos/555/thumb.jpg",
                    "url": "https://www.pexels.com/video/555/",
                    "user": {"name": "Carol", "url": "https://www.pexels.com/@carol"},
                    "video_files": [
                        {
                            "file_type": "video/webm",
                            "width": 3840,
                            "height": 2160,
                            "link": "https://videos.pexels.com/555-4k.webm",
                        },
                        {
                            "file_type": "video/mp4",
                            "width": 7680,
                            "height": 4320,
                            "link": "https://videos.pexels.com/555-8k.mp4",
                        },
                        {
                            "file_type": "video/mp4",
                            "width": 3840,
                            "height": 2160,
                            "link": "https://videos.pexels.com/555-4k.mp4",
                        },
                        {
                            "file_type": "video/mp4",
                            "width": 960,
                            "height": 540,
                            "link": "https://videos.pexels.com/555-sd.mp4",
                        },
                        {
                            "file_type": "video/mp4",
                            "width": 1280,
                            "height": 720,
                            "link": "https://videos.pexels.com/555-hd.mp4",
                        },
                    ],
                }
            ],
        }
        res = wd.parse_pexels_videos(payload, requested_page=1, per_page=24)
        self.assertEqual(res["last_page"], 2)
        item = res["items"][0]
        self.assertEqual(item["media_type"], "video")
        # Prefers <= 4K MP4 over 8K MP4 and WebM.
        self.assertEqual(item["full_url"], "https://videos.pexels.com/555-4k.mp4")
        # Picks smallest MP4 inside 360..720 range for preview.
        self.assertEqual(item["preview_url"], "https://videos.pexels.com/555-sd.mp4")
        self.assertEqual(item["resolution"], "3840x2160")
        self.assertEqual(item["duration"], 14)

        with self.assertRaises(wd.DownloaderError):
            wd.parse_pexels_videos({"error": "Quota exceeded"})

    def test_pixabay_videos_thumbnail_variants_and_fallback(self) -> None:
        payload = {
            "total": 100,
            "totalHits": 48,
            "hits": [
                {
                    "id": 101,
                    "tags": "forest, mist",
                    "duration": 20,
                    "type": "film",
                    "user": "Dave",
                    "pageURL": "https://pixabay.com/videos/id-101/",
                    "videos": {
                        "large": {
                            "url": "https://cdn.pixabay.com/video/101-large.mp4",
                            "width": 3840,
                            "height": 2160,
                            "size": 15000000,
                            "thumbnail": "https://cdn.pixabay.com/video/101-large.jpg",
                        },
                        "medium": {
                            "url": "https://cdn.pixabay.com/video/101-med.mp4",
                            "width": 1920,
                            "height": 1080,
                            "size": 5000000,
                            "thumbnail": "https://cdn.pixabay.com/video/101-med.jpg",
                        },
                        "tiny": {
                            "url": "https://cdn.pixabay.com/video/101-tiny.mp4",
                            "width": 640,
                            "height": 360,
                            "size": 800000,
                        },
                    },
                },
                {
                    "id": 102,
                    "tags": "rain",
                    "duration": 10,
                    "picture_id": "99887766",
                    "user": "Eve",
                    "videos": {
                        "medium": {
                            "url": "https://cdn.pixabay.com/video/102-med.mp4",
                            "width": 1920,
                            "height": 1080,
                            "size": 4000000,
                        }
                    },
                },
            ],
        }
        res = wd.parse_pixabay_videos(payload, requested_page=1, per_page=24)
        self.assertEqual(res["last_page"], 2)
        self.assertEqual(res["items"][0]["thumb_url"], "https://cdn.pixabay.com/video/101-med.jpg")
        self.assertEqual(res["items"][0]["preview_url"], "https://cdn.pixabay.com/video/101-tiny.mp4")
        self.assertEqual(
            res["items"][1]["thumb_url"],
            "https://i.vimeocdn.com/video/99887766_640x360.jpg",
        )
        with self.assertRaises(wd.DownloaderError):
            wd.parse_pixabay_videos({"error": "Invalid key"})

    def test_search_uses_canonical_pexels_video_endpoints(self) -> None:
        fake_json = json.dumps({"total_results": 0, "videos": []}).encode("utf-8")
        with tempfile.TemporaryDirectory() as tmp:
            opener = _FakeOpener([_FakeResponse(fake_json)])
            wd.handle_search(
                {
                    "action": "search",
                    "source": "pexels-video",
                    "api_key": "test-pexels-key",
                    "query": "",
                    "filters": {},
                    "dest_dir": tmp,
                },
                resolve_host=_public_dns,
                opener=opener,
            )
            self.assertTrue(opener.requests[0][0].startswith("https://api.pexels.com/v1/videos/popular?"))

            opener2 = _FakeOpener([_FakeResponse(fake_json)])
            wd.handle_search(
                {
                    "action": "search",
                    "source": "pexels-video",
                    "api_key": "test-pexels-key",
                    "query": "rain",
                    "filters": {},
                    "dest_dir": tmp,
                },
                resolve_host=_public_dns,
                opener=opener2,
            )
            self.assertTrue(opener2.requests[0][0].startswith("https://api.pexels.com/v1/videos/search?"))

    def test_wallhaven_forces_nsfw_off_without_api_key(self) -> None:
        fake_json = json.dumps({"data": [], "meta": {"current_page": 1, "last_page": 1}}).encode("utf-8")
        with tempfile.TemporaryDirectory() as tmp:
            opener = _FakeOpener([_FakeResponse(fake_json)])
            wd.handle_search(
                {
                    "action": "search",
                    "source": "wallhaven",
                    "api_key": "",
                    "filters": {"purity": "111"},
                    "dest_dir": tmp,
                },
                resolve_host=_public_dns,
                opener=opener,
            )
            self.assertIn("purity=110", opener.requests[0][0])


class SecurityTests(unittest.TestCase):
    def test_rejects_bad_schemes_credentials_and_ports(self) -> None:
        bad_urls = [
            "http://wallhaven.cc/api/v1/search",
            "file:///etc/passwd",
            "https://user:pass@wallhaven.cc/w/123",
            "https://wallhaven.cc:8443/w/123",
            "https://wallhaven.cc/w/123\r\nX-Injected: 1",
            "",
        ]
        for url in bad_urls:
            with self.assertRaises(wd.DownloaderError, msg=f"Should reject {url!r}"):
                wd.require_public_https(url, resolve_host=_public_dns)

    def test_rejects_invalid_item_ids(self) -> None:
        for bad in ("", "../evil", "a/b", "a\\b", "..", "id with spaces", "a" * 129):
            with self.assertRaises(wd.DownloaderError, msg=f"Should reject {bad!r}"):
                wd.validate_item_id(bad)

    def test_rejects_private_and_mapped_ips(self) -> None:
        for ip in ("127.0.0.1", "10.0.0.5", "169.254.169.254", "::1", "::ffff:127.0.0.1"):
            with self.assertRaises(wd.DownloaderError, msg=f"Should reject {ip}"):
                wd.require_public_https(
                    "https://wallhaven.cc/file.jpg",
                    resolve_host=lambda _h, addr=ip: [addr],
                )

    def test_rejects_disallowed_domains_per_source(self) -> None:
        cases = [
            ("wallhaven", "https://evil.example.com/a.jpg"),
            ("bing", "https://notbing.com/a.jpg"),
            ("unsplash", "https://api.pexels.com/a.jpg"),
            ("pexels", "https://evil.pexels.com.attacker.io/a.jpg"),
            ("pexels-video", "https://youtube.com/watch?v=123"),
            ("pixabay-video", "https://evil-cdn.org/v.mp4"),
        ]
        for source, url in cases:
            with self.assertRaises(wd.DownloaderError, msg=f"Should reject {source} -> {url}"):
                wd.require_allowed_url(source, url, api=False, resolve_host=_public_dns)

    def test_redirect_revalidation_and_auth_stripping(self) -> None:
        # Redirect to private IP must fail.
        opener_private = _FakeOpener(
            [_FakeResponse(b"", status=302, headers={"Location": "https://127.0.0.1/secret"})]
        )
        with self.assertRaises(wd.DownloaderError):
            wd.fetch_guarded(
                "https://w.wallhaven.cc/start.jpg",
                "wallhaven",
                resolve_host=_public_dns,
                opener=opener_private,
            )

        # Redirect to disallowed domain must fail.
        opener_bad_host = _FakeOpener(
            [_FakeResponse(b"", status=302, headers={"Location": "https://evil.example/x.jpg"})]
        )
        with self.assertRaises(wd.DownloaderError):
            wd.fetch_guarded(
                "https://w.wallhaven.cc/start.jpg",
                "wallhaven",
                resolve_host=_public_dns,
                opener=opener_bad_host,
            )

        # Valid allowlisted redirect succeeds and strips Authorization across hosts.
        opener_ok = _FakeOpener(
            [
                _FakeResponse(b"", status=302, headers={"Location": "https://images.pexels.com/file.mp4"}),
                _FakeResponse(b"ok", status=200),
            ]
        )
        resp, final_url = wd.fetch_guarded(
            "https://videos.pexels.com/start.mp4",
            "pexels-video",
            headers={"Authorization": "secret-token"},
            resolve_host=_public_dns,
            opener=opener_ok,
        )
        resp.close()
        self.assertEqual(final_url, "https://images.pexels.com/file.mp4")
        self.assertIn("authorization", opener_ok.requests[0][1])
        self.assertNotIn("authorization", opener_ok.requests[1][1])

    def test_scrubs_secrets(self) -> None:
        msg = "Failed URL https://pixabay.com/api/videos/?key=SUPERSECRET123&q=sky auth Client-ID MYTOKEN99"
        cleaned = wd.scrub_secrets(msg, ["SUPERSECRET123", "MYTOKEN99"])
        self.assertNotIn("SUPERSECRET123", cleaned)
        self.assertNotIn("MYTOKEN99", cleaned)
        self.assertIn("[REDACTED]", cleaned)

    def test_rejects_multicast_nat64_and_dot_usernames(self) -> None:
        for ip in ("224.0.0.1", "64:ff9b::127.0.0.1", "64:ff9b::10.0.0.1"):
            with self.assertRaises(wd.DownloaderError, msg=f"Should reject {ip}"):
                wd.require_public_https(
                    "https://wallhaven.cc/file.jpg",
                    resolve_host=lambda _h, addr=ip: [addr],
                )
        with self.assertRaises(wd.DownloaderError):
            wd.handle_collections({"username": ".."}, resolve_host=_public_dns, opener=_FakeOpener([]))

    def test_redirect_aba_does_not_reattach_authorization(self) -> None:
        opener = _FakeOpener(
            [
                _FakeResponse(b"", status=302, headers={"Location": "https://images.pexels.com/hop.mp4"}),
                _FakeResponse(b"", status=302, headers={"Location": "https://videos.pexels.com/final.mp4"}),
                _FakeResponse(b"ok", status=200),
            ]
        )
        resp, final_url = wd.fetch_guarded(
            "https://videos.pexels.com/start.mp4",
            "pexels-video",
            headers={"Authorization": "secret-token"},
            resolve_host=_public_dns,
            opener=opener,
        )
        resp.close()
        self.assertEqual(final_url, "https://videos.pexels.com/final.mp4")
        self.assertIn("authorization", opener.requests[0][1])
        self.assertNotIn("authorization", opener.requests[1][1])
        self.assertNotIn("authorization", opener.requests[2][1])

    def test_parsers_sanitize_thumb_and_preview_urls(self) -> None:
        # Wallhaven: invalid thumb_url cleared, invalid full_url item dropped.
        wh = wd.parse_wallhaven_search(
            {
                "data": [
                    {
                        "id": "good1",
                        "path": "https://w.wallhaven.cc/full/g/good1.jpg",
                        "thumbs": {"large": "http://127.0.0.1/evil.jpg", "small": "file:///etc/passwd"},
                    },
                    {
                        "id": "bad1",
                        "path": "https://evil.example/bad1.jpg",
                        "thumbs": {"large": "https://th.wallhaven.cc/lg/bad1.jpg"},
                    },
                ]
            }
        )
        self.assertEqual(len(wh["items"]), 1)
        self.assertEqual(wh["items"][0]["thumb_url"], "")

        # Bing: arbitrary https host in raw url must be rejected.
        bing = wd.parse_bing_search(
            {"images": [{"startdate": "20261219", "url": "https://evil.example/x.jpg"}]}
        )
        self.assertEqual(bing["items"], [])

        # Unsplash: disallowed track_url and thumb_url cleared.
        us = wd.parse_unsplash_search(
            {
                "results": [
                    {
                        "id": "u1",
                        "urls": {
                            "full": "https://images.unsplash.com/ok.jpg",
                            "regular": "https://evil.example/reg.jpg",
                            "small": "http://images.unsplash.com/insecure.jpg",
                        },
                        "links": {"download_location": "https://evil.example/track"},
                    }
                ]
            }
        )
        self.assertEqual(us["items"][0]["preview_url"], "https://images.unsplash.com/ok.jpg")
        self.assertEqual(us["items"][0]["thumb_url"], "")
        self.assertEqual(us["items"][0]["track_url"], "")

        # Pexels Videos: ignores disallowed host video_files entry, drops bad thumb.
        pxv = wd.parse_pexels_videos(
            {
                "videos": [
                    {
                        "id": 9,
                        "image": "https://evil.example/thumb.jpg",
                        "video_files": [
                            {"file_type": "video/mp4", "width": 3840, "height": 2160, "link": "https://evil.example/v.mp4"},
                            {"file_type": "video/mp4", "width": 1920, "height": 1080, "link": "https://videos.pexels.com/ok.mp4"},
                        ],
                    }
                ]
            }
        )
        self.assertEqual(pxv["items"][0]["full_url"], "https://videos.pexels.com/ok.mp4")
        self.assertEqual(pxv["items"][0]["thumb_url"], "")

        # Pixabay Videos: drops disallowed thumb and url variants.
        pbx = wd.parse_pixabay_videos(
            {
                "hits": [
                    {
                        "id": 7,
                        "videos": {
                            "large": {"url": "https://evil.example/bad.mp4", "thumbnail": "http://evil.example/t.jpg"},
                            "medium": {"url": "https://cdn.pixabay.com/ok.mp4", "thumbnail": "file:///etc/passwd"},
                        },
                    }
                ]
            }
        )
        self.assertEqual(pbx["items"][0]["full_url"], "https://cdn.pixabay.com/ok.mp4")
        self.assertEqual(pbx["items"][0]["thumb_url"], "")


class DownloadTests(unittest.TestCase):
    def test_resolve_dest_dir_strips_file_uri_and_rejects_invalid(self) -> None:
        self.assertEqual(wd._resolve_dest_dir("file:///tmp/My%20Walls"), Path("/tmp/My Walls").resolve())
        self.assertEqual(wd._resolve_dest_dir("file://localhost/tmp/walls"), Path("/tmp/walls").resolve())
        with self.assertRaises(wd.DownloaderError):
            wd._resolve_dest_dir("file://evil.example/share")
        with self.assertRaises(wd.DownloaderError):
            wd._resolve_dest_dir("file:///tmp/bad%00dir")
        with tempfile.TemporaryDirectory() as tmp:
            fake_home = Path(tmp) / "home"
            fake_home.mkdir()
            missing_dirs = fake_home / ".config" / "user-dirs.dirs"
            default_dir = (fake_home / "Pictures" / "Wallpapers").resolve()
            self.assertEqual(
                wd._resolve_dest_dir("", env={}, user_dirs_path=missing_dirs, home_dir=fake_home),
                default_dir,
            )
            self.assertEqual(
                wd._resolve_dest_dir("file://", env={}, user_dirs_path=missing_dirs, home_dir=fake_home),
                default_dir,
            )

    def test_resolve_dest_dir_respects_xdg_pictures_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            fake_home = Path(tmp) / "home"
            cfg_dir = fake_home / ".config"
            cfg_dir.mkdir(parents=True)
            user_dirs = cfg_dir / "user-dirs.dirs"
            user_dirs.write_text(
                '# comment\nXDG_PICTURES_DIR="$HOME/Imágenes"\n',
                encoding="utf-8",
            )
            self.assertEqual(
                wd._resolve_dest_dir("", env={}, user_dirs_path=user_dirs, home_dir=fake_home),
                (fake_home / "Imágenes" / "Wallpapers").resolve(),
            )
            # Explicit env var wins over user-dirs.dirs.
            self.assertEqual(
                wd._resolve_dest_dir(
                    "",
                    env={"XDG_PICTURES_DIR": str(fake_home / "Fotos")},
                    user_dirs_path=user_dirs,
                    home_dir=fake_home,
                ),
                (fake_home / "Fotos" / "Wallpapers").resolve(),
            )
            # Disabled XDG dir pointing directly at $HOME falls back to ~/Pictures/Wallpapers.
            user_dirs.write_text('XDG_PICTURES_DIR="$HOME"\n', encoding="utf-8")
            self.assertEqual(
                wd._resolve_dest_dir("", env={}, user_dirs_path=user_dirs, home_dir=fake_home),
                (fake_home / "Pictures" / "Wallpapers").resolve(),
            )

    def test_steam_roots_include_snap_and_xdg_data_home(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            fake_home = Path(tmp) / "home"
            custom_xdg = Path(tmp) / "xdg_data"
            roots = wd._default_steam_roots(fake_home, env={"XDG_DATA_HOME": str(custom_xdg)})
            self.assertIn(custom_xdg / "Steam", roots)
            self.assertIn(fake_home / "snap" / "steam" / "common" / ".local" / "share" / "Steam", roots)
            vdfs = wd._default_steam_vdf_paths(fake_home, env={"XDG_DATA_HOME": str(custom_xdg)})
            self.assertIn(custom_xdg / "Steam" / "steamapps" / "libraryfolders.vdf", vdfs)
            self.assertIn(
                fake_home / "snap" / "steam" / "common" / ".local" / "share" / "Steam" / "steamapps" / "libraryfolders.vdf",
                vdfs,
            )

    def test_find_terminal_command_ptyxis_and_xfce(self) -> None:
        def make_which(target: str):
            return lambda name: f"/usr/bin/{name}" if name == target else None

        name, argv = wd._find_terminal_command("/usr/bin/steamcmd", "alice", which=make_which("ptyxis"))
        self.assertEqual(name, "ptyxis")
        self.assertEqual(argv, ["/usr/bin/ptyxis", "--", "/usr/bin/steamcmd", "+login", "alice", "+quit"])

        name, argv = wd._find_terminal_command("/usr/bin/steamcmd", "alice", which=make_which("xfce4-terminal"))
        self.assertEqual(name, "xfce4-terminal")
        self.assertEqual(argv, ["/usr/bin/xfce4-terminal", "-x", "/usr/bin/steamcmd", "+login", "alice", "+quit"])

    def test_magic_bytes_detection(self) -> None:
        self.assertEqual(wd.detect_media_extension(b"\xff\xd8\xff\xe0" + b"\x00" * 16, "image"), "jpg")
        self.assertEqual(wd.detect_media_extension(b"\x89PNG\r\n\x1a\n" + b"\x00" * 16, "image"), "png")
        self.assertEqual(wd.detect_media_extension(b"RIFF\x12\x34\x56\x78WEBP", "image"), "webp")
        self.assertEqual(wd.detect_media_extension(b"\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00", "video"), "mp4")
        self.assertEqual(wd.detect_media_extension(b"\x1a\x45\xdf\xa3\x01\x00\x00\x00", "video"), "webm")
        self.assertIsNone(wd.detect_media_extension(b"<html>error</html>", "image"))
        self.assertIsNone(wd.detect_media_extension(b"<html>error</html>", "video"))
        self.assertIsNone(wd.detect_media_extension(b"\x00\x00\x00\x18ftypavif\x00\x00\x00\x00", "video"))

    def test_rejects_html_and_cleans_part_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            opener = _FakeOpener([_FakeResponse(b"<!doctype html>blocked", headers={"Content-Length": "22"})])
            with self.assertRaises(wd.DownloaderError):
                wd.download_media(
                    {
                        "source": "wallhaven",
                        "id": "badhtml",
                        "url": "https://w.wallhaven.cc/full/ba/wallhaven-badhtml.jpg",
                        "media_type": "image",
                        "dest_dir": tmp,
                    },
                    emit=lambda _e: None,
                    resolve_host=_public_dns,
                    opener=opener,
                )
            self.assertEqual(list(Path(tmp).iterdir()), [])

    def test_enforces_size_limit_and_cleans_part_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            big_body = b"\xff\xd8\xff\xe0" + b"\x00" * 1024
            opener = _FakeOpener([_FakeResponse(big_body)])
            with mock.patch.object(wd, "MAX_IMAGE_BYTES", 128):
                with self.assertRaises(wd.DownloaderError):
                    wd.download_media(
                        {
                            "source": "wallhaven",
                            "id": "toobig",
                            "url": "https://w.wallhaven.cc/full/tb/wallhaven-toobig.jpg",
                            "media_type": "image",
                            "dest_dir": tmp,
                        },
                        emit=lambda _e: None,
                        resolve_host=_public_dns,
                        opener=opener,
                    )
            self.assertEqual(list(Path(tmp).iterdir()), [])

    def test_atomic_save_reuse_and_scan_longest_prefix(self) -> None:
        events: list[dict] = []
        jpeg_bytes = b"\xff\xd8\xff\xe0" + b"\x00" * 32
        mp4_bytes = b"\x00\x00\x00\x18ftypisom\x00\x00\x02\x00" + b"\x00" * 32
        with tempfile.TemporaryDirectory() as tmp:
            opener = _FakeOpener([_FakeResponse(jpeg_bytes, headers={"Content-Length": str(len(jpeg_bytes))})])
            done = wd.download_media(
                {
                    "source": "pexels",
                    "id": "123",
                    "url": "https://images.pexels.com/photos/123/orig.jpg",
                    "media_type": "image",
                    "dest_dir": tmp,
                },
                emit=events.append,
                resolve_host=_public_dns,
                opener=opener,
            )
            saved = Path(done["path"])
            self.assertEqual(saved.name, "pexels-123.jpg")
            self.assertEqual(stat.S_IMODE(saved.stat().st_mode), 0o644)

            # Second non-forced call must return cached file without hitting network.
            empty_opener = _FakeOpener([])
            done2 = wd.download_media(
                {
                    "source": "pexels",
                    "id": "123",
                    "url": "https://images.pexels.com/photos/123/orig.jpg",
                    "media_type": "image",
                    "dest_dir": tmp,
                },
                emit=lambda _e: None,
                resolve_host=_public_dns,
                opener=empty_opener,
            )
            self.assertEqual(done2["path"], str(saved))

            # Also save a pexels-video item and confirm scan matches longest source prefix.
            vid_opener = _FakeOpener([_FakeResponse(mp4_bytes, headers={"Content-Length": str(len(mp4_bytes))})])
            vid_done = wd.download_media(
                {
                    "source": "pexels-video",
                    "id": "999",
                    "url": "https://videos.pexels.com/999.mp4",
                    "media_type": "video",
                    "dest_dir": tmp,
                },
                emit=lambda _e: None,
                resolve_host=_public_dns,
                opener=vid_opener,
            )
            self.assertEqual(Path(vid_done["path"]).name, "pexels-video-999.mp4")

            scanned = wd.scan_downloaded_files(Path(tmp))
            self.assertEqual(scanned["pexels:123"], str(saved))
            self.assertEqual(scanned["pexels-video:999"], vid_done["path"])
            self.assertNotIn("pexels:video-999", scanned)


def _make_tar_gz(entries: list[tuple[str, str, bytes | str]]) -> bytes:
    """Build an in-memory .tar.gz from (kind, name, payload) tuples."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tf:
        for kind, name, payload in entries:
            info = tarfile.TarInfo(name=name)
            if kind == "file":
                raw = payload if isinstance(payload, bytes) else payload.encode("utf-8")
                info.size = len(raw)
                info.mode = 0o755 if name.endswith(".sh") else 0o644
                tf.addfile(info, io.BytesIO(raw))
            elif kind == "dir":
                info.type = tarfile.DIRTYPE
                info.mode = 0o755
                tf.addfile(info)
            elif kind == "symlink":
                info.type = tarfile.SYMTYPE
                info.linkname = str(payload)
                tf.addfile(info)
            elif kind == "hardlink":
                info.type = tarfile.LNKTYPE
                info.linkname = str(payload)
                tf.addfile(info)
    return buf.getvalue()


class _FakeCompletedProcess:
    def __init__(self, returncode: int = 0, stdout: str = "", stderr: str = ""):
        self.returncode = returncode
        self.stdout = stdout
        self.stderr = stderr


class _FakePopen:
    def __init__(self, lines: list[str] | None = None, returncode: int = 0):
        self.stdout = io.StringIO("".join(f"{line}\n" for line in (lines or [])))
        self.returncode = returncode

    def wait(self) -> int:
        return self.returncode

    def terminate(self) -> None:
        self.returncode = -15


class SteamWorkshopTests(unittest.TestCase):
    def test_extract_workshop_id_query(self) -> None:
        self.assertEqual(wd.extract_workshop_id_query("3852512843"), "3852512843")
        self.assertEqual(
            wd.extract_workshop_id_query(
                "https://steamcommunity.com/sharedfiles/filedetails/?id=3852512843"
            ),
            "3852512843",
        )
        self.assertEqual(
            wd.extract_workshop_id_query("steam://url/CommunityFilePage/3852512843"),
            "3852512843",
        )
        self.assertIsNone(wd.extract_workshop_id_query("https://evil.example/sharedfiles/?id=3852512843"))
        self.assertIsNone(wd.extract_workshop_id_query("cyberpunk rain"))
        self.assertIsNone(wd.extract_workshop_id_query("000000"))
        self.assertIsNone(wd.extract_workshop_id_query("2077"))
        self.assertIsNone(wd.extract_workshop_id_query("1984"))
        self.assertIsNone(wd.extract_workshop_id_query("404"))

    def test_steam_query_pairs_filters_and_nsfw_exclusion(self) -> None:
        pairs = wd.build_steam_query_pairs(
            query="neon",
            page=2,
            per_page=30,
            filters={
                "query_type": 3,
                "trend_days": 3,
                "we_type": "Video",
                "resolution": "3440 x 1440",
                "category": "Cyberpunk",
                "allow_nsfw": False,
            },
        )
        mapping = dict(pairs)
        self.assertEqual(mapping["appid"], "431960")
        self.assertEqual(mapping["query_type"], "3")
        self.assertEqual(mapping["days"], "3")
        self.assertEqual(mapping["search_text"], "neon")
        self.assertEqual(mapping["page"], "2")
        required = [v for k, v in pairs if k.startswith("requiredtags[")]
        excluded = [v for k, v in pairs if k.startswith("excludedtags[")]
        self.assertEqual(required, ["Video", "Ultrawide 3440 x 1440", "Cyberpunk"])
        self.assertIn("Web", excluded)
        self.assertIn("Application", excluded)
        self.assertIn("Mature", excluded)

        pairs_nsfw = wd.build_steam_query_pairs(
            query="",
            page=1,
            per_page=24,
            filters={"allow_nsfw": True},
        )
        excluded_nsfw = [v for k, v in pairs_nsfw if k.startswith("excludedtags[")]
        self.assertEqual(excluded_nsfw, ["Web", "Application"])

    def test_parse_steam_items_filters_types_and_sanitizes_urls(self) -> None:
        payload = {
            "response": {
                "total": 3,
                "publishedfiledetails": [
                    {
                        "publishedfileid": "111111111",
                        "title": "Cyber Scene",
                        "preview_url": "https://images.steamusercontent.com/ugc/1/preview.jpg",
                        "consumer_appid": 431960,
                        "result": 1,
                        "file_size": "2048",
                        "tags": [{"tag": "Scene"}, {"tag": "3840 x 2160"}, {"tag": "Cyberpunk"}],
                    },
                    {
                        "publishedfileid": "222222222",
                        "title": "Rain Video",
                        "preview_url": "https://evil.attacker.example/track.jpg",
                        "consumer_appid": 431960,
                        "result": 1,
                        "file_size": 4096,
                        "tags": [{"tag": "Video"}, {"tag": "1920 x 1080"}],
                    },
                    {
                        "publishedfileid": "333333333",
                        "title": "Web App Ignored",
                        "preview_url": "https://steamstatic.com/web.jpg",
                        "consumer_appid": 431960,
                        "result": 1,
                        "tags": [{"tag": "Web"}],
                    },
                ],
            }
        }
        parsed = wd.parse_steam_items(payload, requested_page=1, per_page=24)
        self.assertEqual(len(parsed["items"]), 2)
        scene, video = parsed["items"]
        self.assertEqual(scene["we_type"], "scene")
        self.assertEqual(scene["media_type"], "image")
        self.assertEqual(scene["resolution"], "3840 x 2160")
        self.assertEqual(scene["preview_url"], "https://images.steamusercontent.com/ugc/1/preview.jpg")
        self.assertEqual(video["we_type"], "video")
        self.assertEqual(video["media_type"], "video")
        self.assertEqual(video["preview_url"], "")

    def test_steam_direct_url_lookup_works_without_api_key(self) -> None:
        resp_body = json.dumps(
            {
                "response": {
                    "publishedfiledetails": [
                        {
                            "publishedfileid": "3852512843",
                            "title": "Direct Item",
                            "preview_url": "https://steamstatic.com/direct.jpg",
                            "consumer_app_id": 431960,
                            "result": 1,
                            "tags": [{"tag": "Scene"}],
                        }
                    ]
                }
            }
        ).encode("utf-8")
        opener = _FakeOpener([_FakeResponse(resp_body)])
        with tempfile.TemporaryDirectory() as tmp:
            res = wd.handle_steam_search(
                {"source": "steam"},
                dest_dir=Path(tmp),
                query="https://steamcommunity.com/sharedfiles/filedetails/?id=3852512843",
                api_key="",
                page=1,
                per_page=24,
                filters={},
                resolve_host=_public_dns,
                opener=opener,
                data_dir=Path(tmp) / "data",
            )
            self.assertEqual(res["type"], "result")
            self.assertEqual(len(res["items"]), 1)
            self.assertEqual(res["items"][0]["id"], "3852512843")
            self.assertIn("GetPublishedFileDetails", opener.requests[0][0])

    def test_steam_online_search_without_key_errors_clearly(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(wd.DownloaderError) as ctx:
                wd.handle_steam_search(
                    {"source": "steam"},
                    dest_dir=Path(tmp),
                    query="anime",
                    api_key="",
                    page=1,
                    per_page=24,
                    filters={"view": "online"},
                    resolve_host=_public_dns,
                    data_dir=Path(tmp) / "data",
                )
            self.assertIn("API key", str(ctx.exception))


class WallpaperEngineSecurityTests(unittest.TestCase):
    def test_steamcmd_tarball_install_valid_and_rejects_attacks(self) -> None:
        valid_tar = _make_tar_gz(
            [
                ("dir", "linux32", b""),
                ("file", "steamcmd.sh", b"#!/bin/sh\necho ok\n"),
                ("file", "linux32/steamcmd", b"\x7fELFdummy"),
            ]
        )
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "data"
            opener = _FakeOpener([_FakeResponse(valid_tar, headers={"Content-Length": str(len(valid_tar))})])
            done = wd.handle_steam_install_steamcmd(
                data_dir=data_dir,
                emit=lambda _e: None,
                resolve_host=_public_dns,
                opener=opener,
            )
            installed_sh = Path(done["steamcmd_path"])
            self.assertTrue(installed_sh.is_file())
            self.assertTrue(os.access(installed_sh, os.X_OK))
            self.assertTrue(os.access(data_dir / "steamcmd" / "linux32" / "steamcmd", os.X_OK))

            # Reject tar-slip, absolute path, symlink, hardlink, and size bomb.
            bad_archives = [
                _make_tar_gz([("file", "../escape.sh", b"bad")]),
                _make_tar_gz([("file", "/etc/evil", b"bad")]),
                _make_tar_gz([("symlink", "link", "/etc/passwd")]),
                _make_tar_gz([("hardlink", "hlink", "steamcmd.sh")]),
            ]
            for bad in bad_archives:
                bad_dir = Path(tmp) / f"bad-{id(bad)}"
                bad_opener = _FakeOpener([_FakeResponse(bad)])
                with self.assertRaises(wd.DownloaderError):
                    wd.handle_steam_install_steamcmd(
                        data_dir=bad_dir,
                        emit=lambda _e: None,
                        resolve_host=_public_dns,
                        opener=bad_opener,
                    )
                if bad_dir.exists():
                    self.assertEqual(list(bad_dir.glob("steamcmd-stage-*")), [])

            oversized_tar = _make_tar_gz([("file", "steamcmd.sh", b"x" * 2048)])
            with mock.patch.object(wd, "MAX_STEAMCMD_EXTRACTED_BYTES", 512):
                with self.assertRaises(wd.DownloaderError):
                    wd.handle_steam_install_steamcmd(
                        data_dir=Path(tmp) / "oversized",
                        emit=lambda _e: None,
                        resolve_host=_public_dns,
                        opener=_FakeOpener([_FakeResponse(oversized_tar)]),
                    )

            # Too many entries must fail immediately during streaming iteration.
            many_tar = _make_tar_gz([( "file", f"f{i}.txt", b"a") for i in range(10)])
            with mock.patch.object(wd, "MAX_STEAMCMD_FILES", 3):
                with self.assertRaises(wd.DownloaderError):
                    wd.handle_steam_install_steamcmd(
                        data_dir=Path(tmp) / "many",
                        emit=lambda _e: None,
                        resolve_host=_public_dns,
                        opener=_FakeOpener([_FakeResponse(many_tar)]),
                    )

    def test_project_json_bom_traversal_and_preset_cycles(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            item_dir = root / "1001"
            item_dir.mkdir()
            (item_dir / "project.json").write_bytes(
                b"\xef\xbb\xbf" + json.dumps({"title": "BOM Item", "type": "scene", "preview": "preview.jpg"}).encode("utf-8")
            )
            doc = wd.read_we_project(item_dir)
            self.assertEqual(doc["title"], "BOM Item")

            # Traversal rejected
            with self.assertRaises(wd.DownloaderError):
                wd.safe_subpath(item_dir, "../../etc/passwd")

            # Escaping symlink rejected
            outside = root / "outside.jpg"
            outside.write_bytes(b"\xff\xd8\xff\xe0" + b"0" * 32)
            escape_link = item_dir / "escape.jpg"
            escape_link.symlink_to(outside)
            with self.assertRaises(wd.DownloaderError):
                wd.safe_subpath(item_dir, "escape.jpg")

            # Preset dependency resolves cleanly
            parent_dir = root / "2002"
            parent_dir.mkdir()
            (parent_dir / "project.json").write_text(
                json.dumps({"title": "Base Scene", "type": "scene", "file": "scene.pkg"}),
                encoding="utf-8",
            )
            (parent_dir / "scene.pkg").write_bytes(b"PKG")
            preset_dir = root / "3003"
            preset_dir.mkdir()
            (preset_dir / "project.json").write_text(
                json.dumps({"title": "Preset", "dependency": "2002", "preset": {}}),
                encoding="utf-8",
            )
            resolved_dir, resolved_doc = wd.resolve_we_project(preset_dir, [root])
            self.assertEqual(resolved_dir, parent_dir.resolve())
            self.assertEqual(resolved_doc["title"], "Base Scene")

            # Cycle detected
            cyc_a = root / "4001"
            cyc_b = root / "4002"
            cyc_a.mkdir()
            cyc_b.mkdir()
            (cyc_a / "project.json").write_text(json.dumps({"dependency": "4002"}), encoding="utf-8")
            (cyc_b / "project.json").write_text(json.dumps({"dependency": "4001"}), encoding="utf-8")
            with self.assertRaises(wd.DownloaderError):
                wd.resolve_we_project(cyc_a, [root])

    def test_steamcmd_args_percent_and_auth_validation(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            args = wd.build_steamcmd_args("alice_01", Path(tmp), "3852512843")
            self.assertEqual(
                args,
                [
                    "+force_install_dir",
                    tmp,
                    "+login",
                    "alice_01",
                    "+workshop_download_item",
                    "431960",
                    "3852512843",
                    "+quit",
                ],
            )
            for bad_user in ("", "anonymous", "-flag", "alice;rm -rf /", "../bad"):
                with self.assertRaises(wd.DownloaderError):
                    wd.build_steamcmd_args(bad_user, Path(tmp), "3852512843")
            for bad_id in ("", "0", "abc", "123;id"):
                with self.assertRaises(wd.DownloaderError):
                    wd.build_steamcmd_args("alice", Path(tmp), bad_id)

        self.assertAlmostEqual(wd.extract_steamcmd_percent("Update state (0x61) downloading, progress: 42.50 (10 / 20) %") or 0.0, 0.0)
        self.assertAlmostEqual(wd.extract_steamcmd_percent("progress: 42.5% complete") or 0.0, 0.425)
        self.assertTrue(wd.is_steamcmd_auth_error("ERROR: Cached credentials not found"))
        self.assertTrue(wd.is_steamcmd_auth_error("Steam Guard code:"))
        self.assertFalse(wd.is_steamcmd_auth_error("Success. Downloaded item 3852512843"))

    def test_prepare_video_scene_and_scan(self) -> None:
        jpg_bytes = b"\xff\xd8\xff\xe0" + b"\x00" * 32
        mp4_bytes = b"\x00\x00\x00\x18ftypmp42" + b"\x00" * 32
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ws_dir = root / "workshop"
            dest_dir = root / "wallpapers"
            data_dir = root / "data"

            vid_item = ws_dir / "555555"
            vid_item.mkdir(parents=True)
            (vid_item / "project.json").write_text(
                json.dumps({"title": "Rain", "type": "video", "file": "rain.mp4", "preview": "preview.jpg"}),
                encoding="utf-8",
            )
            (vid_item / "rain.mp4").write_bytes(mp4_bytes)
            (vid_item / "preview.jpg").write_bytes(jpg_bytes)

            scene_item = ws_dir / "666666"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps({"title": "Galaxy", "type": "scene", "file": "scene.pkg", "preview": "preview.jpg"}),
                encoding="utf-8",
            )
            (scene_item / "scene.pkg").write_bytes(b"PKG")
            (scene_item / "preview.jpg").write_bytes(jpg_bytes)

            vid_done = wd.prepare_we_item(vid_item, "555555", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(vid_done["media_type"], "video")
            self.assertEqual(Path(vid_done["path"]).name, "Rain.mp4")

            scene_done = wd.prepare_we_item(
                scene_item,
                "666666",
                dest_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                which=lambda _n: None,
            )
            self.assertEqual(scene_done["media_type"], "scene")
            self.assertEqual(Path(scene_done["path"]).name, "Galaxy [we-666666].jpg")
            idx = wd.load_we_index(data_dir)
            self.assertEqual(idx["666666"]["scene_dir"], str(scene_item.resolve()))
            self.assertEqual(idx["555555"]["media_path"], vid_done["path"])

            scanned = wd.scan_downloaded_files(dest_dir, data_dir=data_dir)
            self.assertEqual(scanned["steam:555555"], vid_done["path"])
            self.assertEqual(scanned["steam:666666"], scene_done["path"])

    def test_steam_download_auth_required_response(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "data"
            fake_cmd = data_dir / "steamcmd" / "steamcmd.sh"
            fake_cmd.parent.mkdir(parents=True)
            fake_cmd.write_text("#!/bin/sh\n", encoding="utf-8")
            os.chmod(fake_cmd, 0o755)

            events: list[dict] = []
            res = wd.handle_steam_download(
                {
                    "id": "3852512843",
                    "username": "alice",
                    "dest_dir": str(Path(tmp) / "wallpapers"),
                    "workshop_dir": str(Path(tmp) / "empty_ws"),
                },
                emit=events.append,
                data_dir=data_dir,
                popen=lambda *_a, **_kw: _FakePopen(["Cached credentials not found"], returncode=5),
            )
            self.assertEqual(res["type"], "error")
            self.assertEqual(res["code"], "steam_auth_required")

    def test_we_control_socket_guard_and_argv(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_item = ws_dir / "777777"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps({"title": "Scene 777", "type": "scene", "file": "scene.pkg"}),
                encoding="utf-8",
            )
            (scene_item / "scene.pkg").write_bytes(b"PKG")
            wd.update_we_index(
                "777777",
                {"scene_dir": str(scene_item.resolve()), "title": "Scene 777"},
                data_dir=data_dir,
            )

            called: list[list[str]] = []

            def fake_run(argv: list[str], **_kwargs):
                called.append(argv)
                return _FakeCompletedProcess(0)

            missing_sock = str(root / "does-not-exist.sock")
            stopped_idle = wd.handle_we_control(
                {"command": "stop", "output": "HDMI-A-5"},
                data_dir=data_dir,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_run,
                socket_path=missing_sock,
            )
            self.assertFalse(stopped_idle["stopped"])
            self.assertEqual(stopped_idle["reason"], "not_running")
            self.assertEqual(called, [])

            active_sock = root / "paper.sock"
            sock_server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_server.bind(str(active_sock))
                stopped_live = wd.handle_we_control(
                    {"command": "stop", "output": "HDMI-A-5"},
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run,
                    socket_path=str(active_sock),
                )
                self.assertTrue(stopped_live["stopped"])
                self.assertEqual(called[-1], ["/usr/bin/skwd-paper-v2", "stop", "HDMI-A-5"])

                applied = wd.handle_we_control(
                    {
                        "command": "apply",
                        "output": "HDMI-A-5",
                        "workshop_id": "777777",
                        "workshop_dir": str(ws_dir),
                        "layer": "background",
                        "mute": True,
                    },
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run,
                    socket_path=str(active_sock),
                    assets_dir="",
                )
                self.assertTrue(applied["applied"])
                self.assertEqual(
                    called[-1],
                    [
                        "/usr/bin/skwd-paper-v2",
                        "apply",
                        "HDMI-A-5",
                        str(scene_item.resolve()),
                        "--kind",
                        "we",
                        "--layer",
                        "background",
                        "--mute",
                        "true",
                    ],
                )

                # Regular file must NOT pass Unix socket guard.
                fake_file = root / "not-a-sock"
                fake_file.write_text("", encoding="utf-8")
                called_before = len(called)
                skipped_file = wd.handle_we_control(
                    {"command": "stop", "output": "HDMI-A-5"},
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run,
                    socket_path=str(fake_file),
                )
                self.assertFalse(skipped_file["stopped"])
                self.assertEqual(len(called), called_before)

                for bad_out in ("../bad;cmd", "-flag"):
                    with self.assertRaises(wd.DownloaderError):
                        wd.handle_we_control(
                            {"command": "apply", "output": bad_out, "workshop_id": "777777"},
                            data_dir=data_dir,
                            which=lambda _name: "/usr/bin/skwd-paper-v2",
                            run_cmd=fake_run,
                            socket_path=str(active_sock),
                        )
            finally:
                sock_server.close()

    def test_steamcmd_runs_in_isolated_home(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "data"
            fake_cmd = data_dir / "steamcmd" / "steamcmd.sh"
            fake_cmd.parent.mkdir(parents=True)
            fake_cmd.write_text("#!/bin/sh\n", encoding="utf-8")
            os.chmod(fake_cmd, 0o755)
            expected_home = (data_dir / "steamcmd_home").resolve()

            launched: list[list[str]] = []

            def fake_term_popen(argv, **_kwargs):
                launched.append(argv)
                return _FakePopen()

            wd.handle_steam_launch_login(
                {"username": "alice_01"},
                data_dir=data_dir,
                which=lambda name: "/usr/bin/kitty" if name == "kitty" else ("/usr/bin/env" if name == "env" else None),
                popen=fake_term_popen,
            )
            self.assertEqual(stat.S_IMODE(expected_home.stat().st_mode), 0o700)
            self.assertIn(f"HOME={expected_home}", launched[0])
            self.assertIn(f"XDG_DATA_HOME={expected_home / '.local' / 'share'}", launched[0])

            captured_env: list[dict[str, str]] = []

            def fake_dl_popen(_argv, **kwargs):
                captured_env.append(kwargs.get("env") or {})
                return _FakePopen(["Cached credentials not found"], returncode=5)

            wd.handle_steam_download(
                {
                    "id": "3852512843",
                    "username": "alice_01",
                    "dest_dir": str(Path(tmp) / "wallpapers"),
                    "workshop_dir": str(Path(tmp) / "empty_ws"),
                },
                emit=lambda _e: None,
                data_dir=data_dir,
                popen=fake_dl_popen,
            )
            self.assertEqual(captured_env[0].get("HOME"), str(expected_home))
            self.assertEqual(captured_env[0].get("XDG_DATA_HOME"), str(expected_home / ".local" / "share"))

    def test_candidate_workshop_dirs_reads_libraryfolders_vdf(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            secondary = root / "mnt_data" / "SteamLibrary"
            ws_dir = secondary / "steamapps" / "workshop" / "content" / "431960"
            ws_dir.mkdir(parents=True)
            vdf = root / "libraryfolders.vdf"
            vdf_content = f'"libraryfolders"\n{{\n\t"1"\n\t{{\n\t\t"path"\t\t"{secondary}"\n\t}}\n}}\n'
            vdf.write_text(vdf_content, encoding="utf-8")

            found = wd.candidate_workshop_dirs(
                data_dir=root / "data",
                vdf_paths=[vdf],
            )
            self.assertIn(ws_dir, found)
            # Confirm strictly read-only.
            self.assertEqual(vdf.read_text(encoding="utf-8"), vdf_content)

    def test_prepare_we_video_symlink_fallback_and_large_cap(self) -> None:
        mp4_bytes = b"\x00\x00\x00\x18ftypmp42" + b"\x00" * 200
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ws_dir = root / "workshop"
            dest_dir = root / "wallpapers"
            data_dir = root / "data"
            vid_item = ws_dir / "888888"
            vid_item.mkdir(parents=True)
            (vid_item / "project.json").write_text(
                json.dumps({"title": "Big Video", "type": "video", "file": "wallpapers.mp4"}),
                encoding="utf-8",
            )
            src_vid = vid_item / "wallpapers.mp4"
            src_vid.write_bytes(mp4_bytes)

            with mock.patch.object(wd.os, "link", side_effect=OSError(errno.EXDEV, "cross-device")):
                with mock.patch.object(wd, "MAX_VIDEO_BYTES", 64):
                    done = wd.prepare_we_item(
                        vid_item, "888888", dest_dir, extra_roots=[ws_dir], data_dir=data_dir
                    )
            out_path = Path(done["path"])
            self.assertTrue(out_path.is_symlink())
            self.assertEqual(out_path.resolve(), src_vid.resolve())
            scanned = wd.scan_downloaded_files(dest_dir, data_dir=data_dir)
            self.assertEqual(scanned["steam:888888"], str(out_path))

            # Exceeding MAX_LOCAL_WE_VIDEO_BYTES must fail.
            out_path.unlink()
            with mock.patch.object(wd, "MAX_LOCAL_WE_VIDEO_BYTES", 64):
                with self.assertRaises(wd.DownloaderError):
                    wd.prepare_we_item(
                        vid_item, "888888", dest_dir, extra_roots=[ws_dir], data_dir=data_dir
                    )

    def test_is_steam_client_running_pid_proc_and_ignores_steamcmd(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            proc_root = root / "proc"
            pid_file = root / "steam.pid"
            my_uid = os.getuid()

            # Non-matching steamcmd process must be ignored.
            p_cmd = proc_root / "111"
            p_cmd.mkdir(parents=True)
            (p_cmd / "comm").write_text("steam\n", encoding="utf-8")
            (p_cmd / "cmdline").write_bytes(b"/opt/steamcmd/linux32/steamcmd\x00+quit\x00")
            pid_file.write_text("111\n", encoding="utf-8")
            self.assertFalse(
                wd.is_steam_client_running(pid_files=[pid_file], proc_root=proc_root, uid=my_uid)
            )

            # Foreign UID must be ignored.
            self.assertFalse(
                wd.is_steam_client_running(pid_files=[pid_file], proc_root=proc_root, uid=my_uid + 9999)
            )

            # Real desktop Steam via pid file.
            p_desk = proc_root / "222"
            p_desk.mkdir(parents=True)
            (p_desk / "comm").write_text("steam\n", encoding="utf-8")
            (p_desk / "cmdline").write_bytes(b"/home/u/.local/share/Steam/steamrt64/steam\x00")
            pid_file.write_text("222\n", encoding="utf-8")
            self.assertTrue(
                wd.is_steam_client_running(pid_files=[pid_file], proc_root=proc_root, uid=my_uid)
            )

            # Real desktop Steam via /proc fallback when pid file is missing.
            self.assertTrue(
                wd.is_steam_client_running(pid_files=[root / "missing.pid"], proc_root=proc_root, uid=my_uid)
            )

    def test_steam_download_auto_mode_routes_by_running_state(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "data"
            fake_cmd = data_dir / "steamcmd" / "steamcmd.sh"
            fake_cmd.parent.mkdir(parents=True)
            fake_cmd.write_text("#!/bin/sh\n", encoding="utf-8")
            os.chmod(fake_cmd, 0o755)

            status = wd.handle_steam_status({}, data_dir=data_dir, steam_running=True)
            self.assertTrue(status["steam_client_running"])

            popen_calls: list[list[str]] = []

            def fake_popen(argv, **_kwargs):
                popen_calls.append(argv)
                return _FakePopen(["Cached credentials not found"], returncode=5)

            # Desktop Steam open + auto mode => open_in_steam without calling steamcmd.
            res_open = wd.handle_steam_download(
                {
                    "id": "3852512843",
                    "mode": "auto",
                    "username": "alice_01",
                    "dest_dir": str(Path(tmp) / "wallpapers"),
                    "workshop_dir": str(Path(tmp) / "empty_ws"),
                },
                emit=lambda _e: None,
                data_dir=data_dir,
                popen=fake_popen,
                steam_running=True,
            )
            self.assertEqual(res_open["type"], "open_in_steam")
            self.assertEqual(res_open["id"], "3852512843")
            self.assertEqual(popen_calls, [])

            # Desktop Steam closed + auto mode => spawns steamcmd.
            res_closed = wd.handle_steam_download(
                {
                    "id": "3852512843",
                    "mode": "auto",
                    "username": "alice_01",
                    "dest_dir": str(Path(tmp) / "wallpapers"),
                    "workshop_dir": str(Path(tmp) / "empty_ws"),
                },
                emit=lambda _e: None,
                data_dir=data_dir,
                popen=fake_popen,
                steam_running=False,
            )
            self.assertEqual(res_closed["type"], "error")
            self.assertEqual(res_closed["code"], "steam_auth_required")
            self.assertEqual(len(popen_calls), 1)

    def test_we_control_apply_failure_stops_stale_scene(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_item = ws_dir / "3135696887"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps({"title": "Broken Shader", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            wd.update_we_index(
                "3135696887",
                {"scene_dir": str(scene_item.resolve()), "title": "Broken Shader"},
                data_dir=data_dir,
            )

            called: list[list[str]] = []

            def fake_run(argv: list[str], **_kwargs):
                called.append(argv)
                if len(argv) > 1 and argv[1] == "apply":
                    return _FakeCompletedProcess(1, stderr="shader unavailable")
                return _FakeCompletedProcess(0)

            active_sock = root / "paper.sock"
            sock_server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_server.bind(str(active_sock))
                res = wd.handle_we_control(
                    {
                        "command": "apply",
                        "output": "HDMI-A-5",
                        "workshop_id": "3135696887",
                        "workshop_dir": str(ws_dir),
                    },
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run,
                    socket_path=str(active_sock),
                    assets_dir="",
                )
            finally:
                sock_server.close()

            self.assertEqual(res["type"], "error")
            self.assertEqual(res["code"], "skwd_paper_apply_failed")
            self.assertEqual(res["output"], "HDMI-A-5")
            self.assertEqual(called[-1], ["/usr/bin/skwd-paper-v2", "stop", "HDMI-A-5"])

    def test_steam_delete_removes_plugin_files_preserves_steam_client_library(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            dest_dir = root / "wallpapers"
            dest_dir.mkdir()
            ext_ws = root / "external_steam" / "steamapps" / "workshop" / "content" / "431960"
            ext_item = ext_ws / "999111"
            ext_item.mkdir(parents=True)
            (ext_item / "project.json").write_text(
                json.dumps({"title": "External Item", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            # Prepared bridge & video copies in dest_dir
            bridge = dest_dir / "we-999111.gif"
            vid = dest_dir / "steam-999111.mp4"
            bridge.write_bytes(b"GIF89a")
            vid.write_bytes(b"ftyp")
            wd.update_we_index("999111", {"scene_dir": str(ext_item.resolve())}, data_dir=data_dir)
            wd.save_we_properties("999111", {"schemecolor": "1.000 0.000 0.000"}, data_dir=data_dir)

            # Plugin-managed download directory + symlink pointing to external dir (symlink must be unlinked, NOT rmtree'd!)
            managed_root = data_dir / "steamcmd_downloads" / "steamapps" / "workshop" / "content" / "431960"
            managed_root.mkdir(parents=True)
            sym_target = managed_root / "999111"
            sym_target.symlink_to(ext_item)

            # Real plugin-managed directory for another item
            owned_root = data_dir / "we" / "888222"
            owned_root.mkdir(parents=True)
            (owned_root / "project.json").write_text("{}", encoding="utf-8")

            called: list[list[str]] = []

            def fake_run(argv: list[str], **_kwargs):
                called.append(argv)
                if argv[1] == "status":
                    return _FakeCompletedProcess(
                        0,
                        stdout=json.dumps(
                            {
                                "result": {
                                    "assignments": [
                                        {
                                            "outputs": ["HDMI-A-5"],
                                            "source": {"path": str(ext_item)},
                                        }
                                    ]
                                }
                            }
                        ),
                    )
                return _FakeCompletedProcess(0)

            active_sock = root / "paper.sock"
            sock_server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_server.bind(str(active_sock))
                res = wd.handle_steam_delete(
                    {"id": "999111", "dest_dir": str(dest_dir), "workshop_dir": str(ext_ws)},
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run,
                    socket_path=str(active_sock),
                    vdf_paths=[],
                )
                res_owned = wd.handle_steam_delete(
                    {"id": "888222", "dest_dir": str(dest_dir)},
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run,
                    socket_path=str(active_sock),
                    vdf_paths=[],
                )
            finally:
                sock_server.close()

            self.assertFalse(bridge.exists())
            self.assertFalse(vid.exists())
            self.assertFalse(sym_target.exists() or sym_target.is_symlink())
            # External Steam Client library MUST remain untouched!
            self.assertTrue((ext_item / "project.json").is_file())
            self.assertTrue(res["steam_subscribed"])
            self.assertEqual(res["stopped_outputs"], ["HDMI-A-5"])
            self.assertIn(["/usr/bin/skwd-paper-v2", "stop", "HDMI-A-5"], called)
            self.assertNotIn("999111", wd.load_we_index(data_dir))
            self.assertNotIn("999111", wd.load_we_properties(data_dir))
            self.assertFalse(owned_root.exists())
            self.assertFalse(res_owned["steam_subscribed"])

    def test_steam_properties_get_set_reset_and_apply_flag(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_item = ws_dir / "2256909779"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps(
                    {
                        "title": "Timeless",
                        "type": "scene",
                        "file": "scene.json",
                        "general": {
                            "properties": {
                                "info_html": {"type": "text", "text": "<b>Banner</b>", "order": 1},
                                "schemecolor": {
                                    "type": "color",
                                    "text": "ui_browse_properties_scheme_color",
                                    "value": "0.01176 0.01176 0.18039",
                                    "order": 0,
                                },
                                "showclock": {"type": "bool", "text": "Show Clock", "value": True, "order": 2},
                                "speed": {
                                    "type": "slider",
                                    "text": "Speed",
                                    "min": 0.5,
                                    "max": 2.0,
                                    "step": 0.1,
                                    "fraction": True,
                                    "precision": 2,
                                    "value": 1.0,
                                    "order": 3,
                                },
                                "mode": {
                                    "type": "combo",
                                    "text": "Mode",
                                    "value": "day",
                                    "options": [
                                        {"label": "Day", "value": "day"},
                                        {"label": "Night", "value": "night"},
                                    ],
                                    "order": 4,
                                },
                                "label_txt": {"type": "textinput", "text": "Greeting", "value": "Hi", "order": 5},
                            }
                        },
                    }
                ),
                encoding="utf-8",
            )

            got = wd.handle_steam_properties_get(
                {"id": "2256909779", "workshop_dir": str(ws_dir)}, data_dir=data_dir
            )
            self.assertEqual([r["name"] for r in got["properties"]], ["schemecolor", "showclock", "speed", "mode", "label_txt"])
            color_row = got["properties"][0]
            self.assertEqual(color_row["label"], "Scheme Color")
            self.assertEqual(color_row["value"], "#03032e")

            # Undeclared key must fail
            with self.assertRaises(wd.DownloaderError):
                wd.handle_steam_properties_set(
                    {"id": "2256909779", "workshop_dir": str(ws_dir), "properties": {"evil": True}},
                    data_dir=data_dir,
                )

            # Invalid combo option must fail
            with self.assertRaises(wd.DownloaderError):
                wd.handle_steam_properties_set(
                    {"id": "2256909779", "workshop_dir": str(ws_dir), "properties": {"mode": "invalid"}},
                    data_dir=data_dir,
                )

            saved = wd.handle_steam_properties_set(
                {
                    "id": "2256909779",
                    "workshop_dir": str(ws_dir),
                    "properties": {
                        "schemecolor": "#ff0000",
                        "showclock": False,
                        "speed": 9.9,  # clamped to 2.0
                        "mode": "night",
                        "label_txt": "Hello",
                    },
                },
                data_dir=data_dir,
            )
            self.assertEqual(saved["properties"]["schemecolor"], "1.000 0.000 0.000")
            self.assertFalse(saved["properties"]["showclock"])
            self.assertEqual(saved["properties"]["speed"], 2.0)
            self.assertEqual(saved["properties"]["mode"], "night")
            self.assertEqual(saved["properties"]["label_txt"], "Hello")

            called: list[list[str]] = []

            def fake_run(argv: list[str], **_kwargs):
                called.append(argv)
                return _FakeCompletedProcess(0)

            wd.handle_we_control(
                {
                    "command": "apply",
                    "output": "HDMI-A-5",
                    "workshop_id": "2256909779",
                    "workshop_dir": str(ws_dir),
                },
                data_dir=data_dir,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_run,
                assets_dir="",
            )
            self.assertIn("--properties", called[-1])
            prop_idx = called[-1].index("--properties")
            passed_props = json.loads(called[-1][prop_idx + 1])
            self.assertEqual(passed_props["mode"], "night")

            # Reset clears saved overrides
            wd.handle_steam_properties_set({"id": "2256909779", "reset": True}, data_dir=data_dir)
            self.assertNotIn("2256909779", wd.load_we_properties(data_dir))

    def test_discover_we_assets_dir_from_vdf_and_workshop_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fake_home = root / "home"
            fake_home.mkdir()
            data_dir = root / "data"

            # Library without shaders/ must be ignored.
            bad_lib = root / "bad_lib"
            (bad_lib / "steamapps" / "common" / "wallpaper_engine" / "assets").mkdir(parents=True)

            # Valid secondary library from libraryfolders.vdf.
            good_lib = root / "secondary_lib"
            good_assets = good_lib / "steamapps" / "common" / "wallpaper_engine" / "assets"
            (good_assets / "shaders").mkdir(parents=True)

            vdf_file = root / "libraryfolders.vdf"
            vdf_file.write_text(
                f'''"libraryfolders"
{{
    "0"
    {{
        "path"        "{bad_lib}"
    }}
    "1"
    {{
        "path"        "{good_lib}"
    }}
}}
''',
                encoding="utf-8",
            )

            found = wd.discover_we_assets_dir(vdf_paths=[vdf_file], home_dir=fake_home)
            self.assertEqual(found, str(good_assets.resolve()))

            status = wd.handle_steam_status(
                {},
                data_dir=data_dir,
                which=lambda _name: None,
                steam_running=False,
                vdf_paths=[vdf_file],
                home_dir=fake_home,
            )
            self.assertTrue(status["we_assets_ready"])
            self.assertEqual(status["we_assets_dir"], str(good_assets.resolve()))

            # No matching assets directory reports ready=False.
            missing_status = wd.handle_steam_status(
                {},
                data_dir=data_dir,
                which=lambda _name: None,
                steam_running=False,
                vdf_paths=[],
                home_dir=fake_home,
            )
            self.assertFalse(missing_status["we_assets_ready"])
            self.assertEqual(missing_status["we_assets_dir"], "")

            # Custom workshop_dir inside a steamapps tree resolves its sibling assets/.
            custom_lib = root / "custom_lib"
            custom_assets = custom_lib / "steamapps" / "common" / "wallpaper_engine" / "assets"
            (custom_assets / "shaders").mkdir(parents=True)
            custom_ws = custom_lib / "steamapps" / "workshop" / "content" / "431960"
            custom_ws.mkdir(parents=True)
            self.assertEqual(
                wd.discover_we_assets_dir(
                    str(custom_ws), vdf_paths=[vdf_file], home_dir=fake_home
                ),
                str(custom_assets.resolve()),
            )

    def test_we_control_apply_manifest_with_assets_dir_and_properties(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_item = ws_dir / "3135696887"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps(
                    {
                        "title": "Frieren",
                        "type": "scene",
                        "file": "scene.json",
                        "general": {
                            "properties": {
                                "showclock": {"type": "bool", "value": True},
                            }
                        },
                    }
                ),
                encoding="utf-8",
            )
            wd.update_we_index(
                "3135696887",
                {"scene_dir": str(scene_item.resolve()), "title": "Frieren"},
                data_dir=data_dir,
            )
            assets_path = str((root / "we_assets").resolve())
            calls: list[tuple[list[str], dict[str, object]]] = []

            def fake_run(argv: list[str], **kwargs):
                calls.append((argv, kwargs))
                return _FakeCompletedProcess(0)

            # Without saved properties, source.properties must be omitted.
            res_plain = wd.handle_we_control(
                {
                    "command": "apply",
                    "output": "HDMI-A-5",
                    "workshop_id": "3135696887",
                    "workshop_dir": str(ws_dir),
                    "layer": "background",
                    "mute": True,
                },
                data_dir=data_dir,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_run,
                assets_dir=assets_path,
            )
            self.assertTrue(res_plain["applied"])
            self.assertEqual(res_plain["assets_dir"], assets_path)
            argv, kwargs = calls[-1]
            self.assertEqual(argv, ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"])
            self.assertNotIn("stdin", kwargs)
            manifest = json.loads(str(kwargs["input"]))
            self.assertFalse(manifest["replace_all"])
            self.assertEqual(manifest["policy"], {"scene": {"assets_dir": assets_path}})
            assignment = manifest["assignments"][0]
            self.assertEqual(assignment["outputs"], ["HDMI-A-5"])
            self.assertEqual(assignment["mute"], True)
            self.assertEqual(assignment["layer"], "background")
            self.assertEqual(
                assignment["source"],
                {"kind": "we", "path": str(scene_item.resolve())},
            )
            self.assertNotIn("properties", assignment["source"])

            # With saved properties, source.properties must be forwarded.
            wd.handle_steam_properties_set(
                {
                    "id": "3135696887",
                    "workshop_dir": str(ws_dir),
                    "properties": {"showclock": False},
                },
                data_dir=data_dir,
            )
            res_props = wd.handle_we_control(
                {
                    "command": "apply",
                    "output": "HDMI-A-5",
                    "workshop_id": "3135696887",
                    "workshop_dir": str(ws_dir),
                    "layer": "bottom",
                    "mute": False,
                },
                data_dir=data_dir,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_run,
                assets_dir=assets_path,
            )
            self.assertTrue(res_props["applied"])
            argv, kwargs = calls[-1]
            self.assertEqual(argv, ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"])
            self.assertNotIn("stdin", kwargs)
            manifest = json.loads(str(kwargs["input"]))
            self.assertEqual(manifest["assignments"][0]["mute"], False)
            self.assertEqual(manifest["assignments"][0]["layer"], "bottom")
            self.assertEqual(
                manifest["assignments"][0]["source"]["properties"],
                {"showclock": False},
            )

    def test_we_control_apply_retries_once_on_policy_change_error(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_item = ws_dir / "3135696887"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps({"title": "Frieren", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            wd.update_we_index(
                "3135696887",
                {"scene_dir": str(scene_item.resolve()), "title": "Frieren"},
                data_dir=data_dir,
            )
            assets_path = str((root / "we_assets").resolve())
            active_sock = root / "paper.sock"
            sock_server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_server.bind(str(active_sock))

                # Multi-monitor policy mismatch queries status, preserves DP-2 without status-only fields,
                # and retries with replace_all=True without stopping DP-2.
                calls_ok: list[list[str]] = []
                manifests_ok: list[dict[str, object]] = []
                attempts_ok = 0

                def fake_run_ok(argv: list[str], **kwargs):
                    nonlocal attempts_ok
                    calls_ok.append(argv)
                    if len(argv) > 1 and argv[1] == "status":
                        return _FakeCompletedProcess(
                            0,
                            stdout=json.dumps(
                                {
                                    "result": {
                                        "assignments": [
                                            {
                                                "outputs": ["HDMI-A-5"],
                                                "source": {"kind": "we", "path": "/tmp/old"},
                                                "mute": True,
                                                "layer": "background",
                                                "generation": 1,
                                                "pid": 100,
                                                "ready": True,
                                            },
                                            {
                                                "outputs": ["DP-2"],
                                                "source": {"kind": "static", "path": "/tmp/dp2.png"},
                                                "fill_mode": "fill",
                                                "mute": False,
                                                "volume": 50,
                                                "layer": "bottom",
                                                "generation": 2,
                                                "pid": 200,
                                                "ready": True,
                                            },
                                        ]
                                    }
                                }
                            ),
                        )
                    if len(argv) > 1 and argv[1] == "apply":
                        attempts_ok += 1
                        manifests_ok.append(json.loads(kwargs["input"]))
                        if attempts_ok == 1:
                            return _FakeCompletedProcess(
                                1, stderr="changing renderer policy requires replace_all"
                            )
                    return _FakeCompletedProcess(0)

                res_ok = wd.handle_we_control(
                    {
                        "command": "apply",
                        "output": "HDMI-A-5",
                        "workshop_id": "3135696887",
                        "workshop_dir": str(ws_dir),
                    },
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run_ok,
                    socket_path=str(active_sock),
                    assets_dir=assets_path,
                )
                self.assertTrue(res_ok["applied"])
                self.assertEqual(
                    calls_ok,
                    [
                        ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"],
                        ["/usr/bin/skwd-paper-v2", "status"],
                        ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"],
                    ],
                )
                self.assertEqual(manifests_ok[0]["replace_all"], False)
                self.assertEqual(manifests_ok[1]["replace_all"], True)
                self.assertEqual(
                    manifests_ok[1]["assignments"],
                    [
                        {
                            "outputs": ["DP-2"],
                            "source": {"kind": "static", "path": "/tmp/dp2.png"},
                            "fill_mode": "fill",
                            "mute": False,
                            "volume": 50,
                            "layer": "bottom",
                        },
                        {
                            "outputs": ["HDMI-A-5"],
                            "source": {"kind": "we", "path": str(scene_item.resolve())},
                            "mute": True,
                            "layer": "background",
                        },
                    ],
                )
                for removed_key in ("generation", "pid", "ready"):
                    self.assertNotIn(removed_key, manifests_ok[1]["assignments"][0])

                # If status fails, fall back to stopping only target output and retrying with replace_all=False.
                calls_fallback: list[list[str]] = []
                manifests_fallback: list[dict[str, object]] = []
                attempts_fb = 0

                def fake_run_fallback(argv: list[str], **kwargs):
                    nonlocal attempts_fb
                    calls_fallback.append(argv)
                    if len(argv) > 1 and argv[1] == "status":
                        return _FakeCompletedProcess(1, stderr="status unavailable")
                    if len(argv) > 1 and argv[1] == "apply":
                        attempts_fb += 1
                        manifests_fallback.append(json.loads(kwargs["input"]))
                        if attempts_fb == 1:
                            return _FakeCompletedProcess(
                                1, stderr="changing renderer policy requires replace_all"
                            )
                    return _FakeCompletedProcess(0)

                res_fb = wd.handle_we_control(
                    {
                        "command": "apply",
                        "output": "HDMI-A-5",
                        "workshop_id": "3135696887",
                        "workshop_dir": str(ws_dir),
                    },
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run_fallback,
                    socket_path=str(active_sock),
                    assets_dir=assets_path,
                )
                self.assertTrue(res_fb["applied"])
                self.assertEqual(
                    calls_fallback,
                    [
                        ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"],
                        ["/usr/bin/skwd-paper-v2", "status"],
                        ["/usr/bin/skwd-paper-v2", "stop", "HDMI-A-5"],
                        ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"],
                    ],
                )
                self.assertEqual(manifests_fallback[1]["replace_all"], False)

                # If the retry also fails, stop only target output and return skwd_paper_apply_failed.
                calls_fail: list[list[str]] = []

                def fake_run_fail(argv: list[str], **_kwargs):
                    calls_fail.append(argv)
                    if len(argv) > 1 and argv[1] == "status":
                        return _FakeCompletedProcess(
                            0, stdout=json.dumps({"result": {"assignments": []}})
                        )
                    if len(argv) > 1 and argv[1] == "apply":
                        return _FakeCompletedProcess(
                            1, stderr="changing renderer policy requires replace_all"
                        )
                    return _FakeCompletedProcess(0)

                res_fail = wd.handle_we_control(
                    {
                        "command": "apply",
                        "output": "HDMI-A-5",
                        "workshop_id": "3135696887",
                        "workshop_dir": str(ws_dir),
                    },
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_run_fail,
                    socket_path=str(active_sock),
                    assets_dir=assets_path,
                )
                self.assertEqual(res_fail["type"], "error")
                self.assertEqual(res_fail["code"], "skwd_paper_apply_failed")
                self.assertEqual(res_fail["output"], "HDMI-A-5")
                self.assertEqual(
                    calls_fail,
                    [
                        ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"],
                        ["/usr/bin/skwd-paper-v2", "status"],
                        ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"],
                        ["/usr/bin/skwd-paper-v2", "stop", "HDMI-A-5"],
                    ],
                )
            finally:
                sock_server.close()

    def test_capture_we_scene_preview_and_upgrade_from_square_gif(self) -> None:
        gif_bytes = b"GIF89a\xc0\x00\xc0\x00" + b"\x00" * 32
        png_bytes = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ws_dir = root / "workshop"
            dest_dir = root / "wallpapers"
            data_dir = root / "data"
            dest_dir.mkdir(parents=True)

            scene_item = ws_dir / "3135696887"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps(
                    {
                        "title": "Frieren",
                        "type": "scene",
                        "file": "scene.pkg",
                        "preview": "preview.gif",
                        "general": {
                            "properties": {
                                "showclock": {"type": "bool", "value": True},
                            }
                        },
                    }
                ),
                encoding="utf-8",
            )
            (scene_item / "scene.pkg").write_bytes(b"PKG")
            (scene_item / "preview.gif").write_bytes(gif_bytes)

            # Seed an older square GIF bridge and saved property override.
            stale_gif = dest_dir / "we-3135696887.gif"
            stale_gif.write_bytes(gif_bytes)
            wd.handle_steam_properties_set(
                {
                    "id": "3135696887",
                    "workshop_dir": str(ws_dir),
                    "properties": {"showclock": False},
                },
                data_dir=data_dir,
            )

            assets_path = str((root / "we_assets").resolve())
            seen_calls: list[tuple[list[str], dict[str, object]]] = []

            def fake_capture(argv: list[str], **kwargs):
                seen_calls.append((argv, kwargs))
                req = json.loads(str(kwargs["input"]))
                Path(req["destination"]).write_bytes(png_bytes)
                return _FakeCompletedProcess(
                    0,
                    stdout=json.dumps({"source": req["source"], "error": None}) + "\n",
                )

            done = wd.prepare_we_item(
                scene_item,
                "3135696887",
                dest_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                workshop_dir=str(ws_dir),
                assets_dir=assets_path,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_capture,
            )
            self.assertEqual(Path(done["path"]).name, "Frieren [we-3135696887].png")
            self.assertFalse(stale_gif.exists())
            self.assertEqual(
                wd.load_we_index(data_dir)["3135696887"]["bridge_path"],
                done["path"],
            )
            argv, kwargs = seen_calls[-1]
            self.assertEqual(argv, ["/usr/bin/skwd-paper-v2", "capture-scenes"])
            self.assertNotIn("stdin", kwargs)
            self.assertEqual(kwargs["env"]["SKWD_WE_ASSETS"], assets_path)
            sent = json.loads(str(kwargs["input"]))
            self.assertEqual(sent["source"], str(scene_item.resolve()))
            self.assertEqual(sent["properties"], {"showclock": False})

            # Fallback to preview.gif when capture-scenes fails.
            def fake_capture_err(argv: list[str], **_kwargs):
                return _FakeCompletedProcess(
                    0,
                    stdout=json.dumps({"source": str(scene_item.resolve()), "error": "boom"}) + "\n",
                )

            fb_dir = root / "wallpapers_fb"
            fb_done = wd.prepare_we_item(
                scene_item,
                "3135696887",
                fb_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                workshop_dir=str(ws_dir),
                assets_dir=assets_path,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_capture_err,
            )
            self.assertEqual(Path(fb_done["path"]).name, "Frieren [we-3135696887].gif")

            # Fallback when skwd-paper is missing.
            no_bin_dir = root / "wallpapers_nobin"
            nobin_done = wd.prepare_we_item(
                scene_item,
                "3135696887",
                no_bin_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                workshop_dir=str(ws_dir),
                assets_dir=assets_path,
                which=lambda _name: None,
            )
            self.assertEqual(Path(nobin_done["path"]).name, "Frieren [we-3135696887].gif")

            # scan_downloaded_files prefers .png over .gif if both exist.
            dual_dir = root / "wallpapers_dual"
            dual_dir.mkdir()
            (dual_dir / "we-3135696887.png").write_bytes(png_bytes)
            (dual_dir / "we-3135696887.gif").write_bytes(gif_bytes)
            scanned = wd.scan_downloaded_files(dual_dir)
            self.assertEqual(Path(scanned["steam:3135696887"]).name, "we-3135696887.png")

            # Mode 0o644 on captured PNG bridge.
            self.assertEqual(Path(done["path"]).stat().st_mode & 0o777, 0o644)

            # Reuse valid existing PNG without invoking capture-scenes; refresh_preview=True re-runs it.
            calls_before = len(seen_calls)
            reused = wd.prepare_we_item(
                scene_item,
                "3135696887",
                dest_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                workshop_dir=str(ws_dir),
                assets_dir=assets_path,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_capture,
            )
            self.assertEqual(len(seen_calls), calls_before)
            self.assertEqual(reused["path"], done["path"])
            wd.prepare_we_item(
                scene_item,
                "3135696887",
                dest_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                workshop_dir=str(ws_dir),
                assets_dir=assets_path,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_capture,
                refresh_preview=True,
            )
            self.assertEqual(len(seen_calls), calls_before + 1)

            # Non-PNG output rejected and temp file cleaned up.
            bad_png_dir = root / "wallpapers_badpng"
            bad_png_dir.mkdir()
            def fake_capture_non_png(_argv: list[str], **kwargs):
                req = json.loads(str(kwargs["input"]))
                Path(req["destination"]).write_bytes(b"NOT_A_PNG_DATA")
                return _FakeCompletedProcess(
                    0, stdout=json.dumps({"source": req["source"], "error": None}) + "\n"
                )
            self.assertFalse(
                wd.capture_we_scene_preview(
                    scene_item,
                    bad_png_dir / "we-3135696887.png",
                    assets_dir=assets_path,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_capture_non_png,
                )
            )
            self.assertEqual(list(bad_png_dir.iterdir()), [])

            # Oversized (> MAX_IMAGE_BYTES) output rejected and temp file cleaned up.
            big_dir = root / "wallpapers_big"
            big_dir.mkdir()
            def fake_capture_oversized(_argv: list[str], **kwargs):
                req = json.loads(str(kwargs["input"]))
                Path(req["destination"]).write_bytes(png_bytes + b"\x00" * wd.MAX_IMAGE_BYTES)
                return _FakeCompletedProcess(
                    0, stdout=json.dumps({"source": req["source"], "error": None}) + "\n"
                )
            self.assertFalse(
                wd.capture_we_scene_preview(
                    scene_item,
                    big_dir / "we-3135696887.png",
                    assets_dir=assets_path,
                    which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                    run_cmd=fake_capture_oversized,
                )
            )
            self.assertEqual(list(big_dir.iterdir()), [])

            # Symlinked we-<id>.png is NOT reused; stale symlinked we-<id>.gif is unlinked without removing its target.
            sym_dir = root / "wallpapers_sym"
            sym_dir.mkdir()
            outside_target = root / "outside_target.png"
            outside_target.write_bytes(png_bytes)
            outside_gif_target = root / "outside_target.gif"
            outside_gif_target.write_bytes(gif_bytes)
            os.symlink(outside_target, sym_dir / "we-3135696887.png")
            os.symlink(outside_gif_target, sym_dir / "we-3135696887.gif")
            calls_sym_before = len(seen_calls)
            wd.prepare_we_item(
                scene_item,
                "3135696887",
                sym_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                workshop_dir=str(ws_dir),
                assets_dir=assets_path,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_capture,
            )
            self.assertEqual(len(seen_calls), calls_sym_before + 1)
            self.assertFalse((sym_dir / "we-3135696887.png").exists())
            self.assertFalse((sym_dir / "we-3135696887.gif").exists())
            self.assertTrue((sym_dir / "Frieren [we-3135696887].png").is_file())
            self.assertFalse((sym_dir / "Frieren [we-3135696887].png").is_symlink())
            self.assertTrue(outside_target.exists())
            self.assertTrue(outside_gif_target.exists())

    def test_we_control_apply_manifest_with_surface_namespace(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_item = ws_dir / "3135696887"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps({"title": "Frieren", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            wd.update_we_index(
                "3135696887",
                {"scene_dir": str(scene_item.resolve()), "title": "Frieren"},
                data_dir=data_dir,
            )
            assets_path = str((root / "we_assets").resolve())
            calls: list[tuple[list[str], dict[str, object]]] = []

            def fake_run(argv: list[str], **kwargs):
                calls.append((argv, kwargs))
                return _FakeCompletedProcess(0)

            # With surface_namespace only (no assets_dir).
            res_ns_only = wd.handle_we_control(
                {
                    "command": "apply",
                    "output": "HDMI-A-5",
                    "workshop_id": "3135696887",
                    "workshop_dir": str(ws_dir),
                    "surface_namespace": "skwd-paper",
                },
                data_dir=data_dir,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_run,
                assets_dir="",
            )
            self.assertTrue(res_ns_only["applied"])
            self.assertEqual(res_ns_only["surface_namespace"], "skwd-paper")
            argv, kwargs = calls[-1]
            self.assertEqual(argv, ["/usr/bin/skwd-paper-v2", "apply", "--manifest", "-"])
            self.assertNotIn("stdin", kwargs)
            manifest = json.loads(str(kwargs["input"]))
            self.assertEqual(
                manifest["policy"],
                {"surface": {"namespace": "skwd-paper", "blur": 0, "dim": 0}},
            )

            # With both surface_namespace and assets_dir.
            res_both = wd.handle_we_control(
                {
                    "command": "apply",
                    "output": "HDMI-A-5",
                    "workshop_id": "3135696887",
                    "workshop_dir": str(ws_dir),
                    "surface_namespace": "skwd-paper",
                },
                data_dir=data_dir,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_run,
                assets_dir=assets_path,
            )
            self.assertTrue(res_both["applied"])
            manifest_both = json.loads(str(calls[-1][1]["input"]))
            self.assertEqual(
                manifest_both["policy"],
                {
                    "scene": {"assets_dir": assets_path},
                    "surface": {"namespace": "skwd-paper", "blur": 0, "dim": 0},
                },
            )

            # Invalid surface namespaces must raise DownloaderError.
            for bad_ns in (
                "bad\nns",
                "skwd-paper\n",
                "\r\n",
                "a\x85b",
                "a\x9bb",
                "x" * 129,
                "é" * 65,
                123,
                ["skwd-paper"],
            ):
                with self.assertRaises(wd.DownloaderError):
                    wd.handle_we_control(
                        {
                            "command": "apply",
                            "output": "HDMI-A-5",
                            "workshop_id": "3135696887",
                            "workshop_dir": str(ws_dir),
                            "surface_namespace": bad_ns,
                        },
                        data_dir=data_dir,
                        which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                        run_cmd=fake_run,
                        assets_dir="",
                    )

    def test_we_control_surface_rpc_and_apply_blur(self) -> None:
        import threading

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_item = ws_dir / "3135696887"
            scene_item.mkdir(parents=True)
            (scene_item / "project.json").write_text(
                json.dumps({"title": "Frieren", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            wd.update_we_index(
                "3135696887",
                {"scene_dir": str(scene_item.resolve()), "title": "Frieren"},
                data_dir=data_dir,
            )

            # Missing socket returns updated=False cleanly without raising.
            missing = wd.handle_we_control(
                {
                    "command": "surface",
                    "surface_namespace": "skwd-paper",
                    "blur": 24,
                    "dim": 0,
                },
                data_dir=data_dir,
                socket_path=str(root / "missing.sock"),
            )
            self.assertEqual(missing["type"], "done")
            self.assertFalse(missing["updated"])

            # Invalid blur/dim/namespace values must raise DownloaderError.
            for bad_val in (-1, 101, True, False, "abc"):
                with self.assertRaises(wd.DownloaderError):
                    wd.handle_we_control(
                        {
                            "command": "surface",
                            "surface_namespace": "skwd-paper",
                            "blur": bad_val,
                            "dim": 0,
                        },
                        data_dir=data_dir,
                        socket_path=str(root / "missing.sock"),
                    )
                with self.assertRaises(wd.DownloaderError):
                    wd.handle_we_control(
                        {
                            "command": "surface",
                            "surface_namespace": "skwd-paper",
                            "blur": 0,
                            "dim": bad_val,
                        },
                        data_dir=data_dir,
                        socket_path=str(root / "missing.sock"),
                    )
            with self.assertRaises(wd.DownloaderError):
                wd.handle_we_control(
                    {"command": "surface", "surface_namespace": "", "blur": 24, "dim": 0},
                    data_dir=data_dir,
                    socket_path=str(root / "missing.sock"),
                )

            # Live AF_UNIX NDJSON round-trip.
            sock_path = root / "paper.sock"
            received: list[dict[str, object]] = []
            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            server.bind(str(sock_path))
            server.listen(1)

            def serve_once() -> None:
                conn, _ = server.accept()
                with conn:
                    raw = conn.recv(4096)
                    line = raw.split(b"\n", 1)[0]
                    received.append(json.loads(line.decode("utf-8")))
                    conn.sendall(b'{"id":1,"result":{"namespace":"skwd-paper","blur":24,"dim":0}}\n')

            thread = threading.Thread(target=serve_once, daemon=True)
            thread.start()
            try:
                res = wd.handle_we_control(
                    {
                        "command": "surface",
                        "surface_namespace": "skwd-paper",
                        "blur": 24,
                        "dim": 0,
                    },
                    data_dir=data_dir,
                    socket_path=str(sock_path),
                )
            finally:
                thread.join(timeout=2)
                server.close()

            self.assertEqual(res["type"], "done")
            self.assertTrue(res["updated"])
            self.assertEqual(
                received,
                [
                    {
                        "id": 1,
                        "method": "paper.surface.set",
                        "params": {"namespace": "skwd-paper", "blur": 24, "dim": 0},
                    }
                ],
            )

            # command == "apply" forwards surface_blur and surface_dim into policy.surface.
            calls: list[dict[str, object]] = []

            def fake_run(argv: list[str], **kwargs):
                calls.append({"argv": argv, "input": kwargs.get("input")})
                return _FakeCompletedProcess(0)

            wd.handle_we_control(
                {
                    "command": "apply",
                    "output": "HDMI-A-5",
                    "workshop_id": "3135696887",
                    "workshop_dir": str(ws_dir),
                    "surface_namespace": "skwd-paper",
                    "surface_blur": 24,
                    "surface_dim": 10,
                },
                data_dir=data_dir,
                which=lambda name: "/usr/bin/skwd-paper-v2" if name == "skwd-paper-v2" else None,
                run_cmd=fake_run,
                assets_dir="",
            )
            manifest = json.loads(str(calls[-1]["input"]))
            self.assertEqual(
                manifest["policy"]["surface"],
                {"namespace": "skwd-paper", "blur": 24, "dim": 10},
            )


_FAKE_MP4_BYTES = b"\x00\x00\x00\x20ftypisom\x00\x00\x02\x00isomiso2avc1mp41" + (b"\x00" * 64)
_FAKE_WEBM_BYTES = b"\x1a\x45\xdf\xa3\x9f\x42\x86\x81\x01\x42\xf7\x81\x01" + (b"\x00" * 64)


class _FakeFFmpegPopen:
    def __init__(
        self,
        argv: list[str],
        *,
        lines: list[str] | None = None,
        returncode: int = 0,
        output_bytes: bytes = _FAKE_MP4_BYTES,
        stderr_text: str = "",
        on_start=None,
    ):
        self.argv = argv
        self.pid = 424242
        self.returncode = returncode
        self.stdout = io.StringIO("".join(f"{line}\n" for line in (lines or [])))
        self.stderr = io.StringIO(stderr_text)
        self._output_bytes = output_bytes
        if on_start is not None:
            on_start(self)
        if returncode == 0 and output_bytes is not None and argv:
            out_path = Path(argv[-1])
            if str(out_path) != "-":
                out_path.write_bytes(output_bytes)

    def poll(self) -> int:
        return self.returncode

    def wait(self, timeout: float | None = None) -> int:
        return self.returncode

    def terminate(self) -> None:
        self.returncode = -15

    def kill(self) -> None:
        self.returncode = -9


def _ffprobe_json(
    *,
    width: int = 1920,
    height: int = 1080,
    codec_name: str = "h264",
    pix_fmt: str = "yuv420p",
    r_frame_rate: str = "30/1",
    avg_frame_rate: str = "30/1",
    refs: int | None = 4,
    stream_bit_rate: str | None = "6000000",
    format_bit_rate: str | None = "6000000",
    duration: str = "10.0",
    size: str = "7500000",
) -> str:
    stream: dict[str, object] = {
        "width": width,
        "height": height,
        "codec_name": codec_name,
        "pix_fmt": pix_fmt,
        "r_frame_rate": r_frame_rate,
        "avg_frame_rate": avg_frame_rate,
    }
    if refs is not None:
        stream["refs"] = refs
    if stream_bit_rate is not None:
        stream["bit_rate"] = stream_bit_rate
    fmt: dict[str, object] = {"duration": duration, "size": size}
    if format_bit_rate is not None:
        fmt["bit_rate"] = format_bit_rate
    return json.dumps({"streams": [stream], "format": fmt})


class VideoOptimizationTests(unittest.TestCase):
    def test_validate_video_optimize_config(self) -> None:
        self.assertEqual(
            wd.validate_video_optimize_config(None),
            {
                "enabled": False,
                "max_resolution": "1080p",
                "max_fps": 30,
                "encoder": "auto",
                "strip_audio": True,
            },
        )
        # Accepts integer and numeric string max_fps (including "0" / 0).
        cfg_str = wd.validate_video_optimize_config(
            {
                "enabled": True,
                "max_resolution": "1440p",
                "max_fps": "0",
                "encoder": "vaapi",
                "strip_audio": False,
            }
        )
        self.assertEqual(cfg_str["max_fps"], 0)
        self.assertTrue(cfg_str["enabled"])
        self.assertFalse(cfg_str["strip_audio"])
        cfg_int = wd.validate_video_optimize_config({"max_fps": 60})
        self.assertEqual(cfg_int["max_fps"], 60)

        # Rejects bool as max_fps, bad allowlist values, non-bool flags, and non-dicts.
        for bad in (
            "invalid",
            {"max_fps": True},
            {"max_fps": False},
            {"max_fps": 45},
            {"max_fps": "Original"},
            {"max_resolution": "8k"},
            {"encoder": "qsv"},
            {"enabled": "yes"},
            {"strip_audio": 1},
        ):
            with self.assertRaises(wd.DownloaderError):
                wd.validate_video_optimize_config(bad)

    def test_probe_video_stream_prefers_avg_fps_and_bitrate_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            sample = Path(tmp) / ".pexels-video-1.part"
            sample.write_bytes(_FAKE_WEBM_BYTES)

            def fake_run(argv: list[str], **_kwargs):
                self.assertIn("refs", " ".join(argv))
                return _FakeCompletedProcess(
                    0,
                    stdout=_ffprobe_json(
                        width=3840,
                        height=2160,
                        codec_name="vp9",
                        pix_fmt="yuv420p10le",
                        r_frame_rate="1000/1",
                        avg_frame_rate="30000/1001",
                        refs=6,
                        stream_bit_rate="N/A",
                        format_bit_rate="N/A",
                        duration="10.0",
                        size="25000000",
                    ),
                )

            meta = wd.probe_video_stream(
                sample,
                which=lambda name: f"/usr/bin/{name}",
                run_cmd=fake_run,
                detected_ext="webm",
            )
            self.assertIsNotNone(meta)
            assert meta is not None
            self.assertEqual(meta["ext"], "webm")
            self.assertAlmostEqual(meta["fps"], 30000.0 / 1001.0, places=2)
            self.assertEqual(meta["refs"], 6)
            # (25_000_000 * 8) / 10.0 = 20 Mbps
            self.assertAlmostEqual(meta["bitrate_mbps"], 20.0, places=2)

            # Missing ffprobe returns None cleanly.
            self.assertIsNone(wd.probe_video_stream(sample, which=lambda _n: None, run_cmd=fake_run))

    def test_needs_video_optimization_rules(self) -> None:
        cfg = wd.validate_video_optimize_config(
            {"enabled": True, "max_resolution": "1080p", "max_fps": "30", "strip_audio": True}
        )
        optimal = {
            "ext": "mp4",
            "codec": "h264",
            "pix_fmt": "yuv420p",
            "refs": 4,
            "width": 1920,
            "height": 1080,
            "fps": 30.0,
            "bitrate_mbps": 12.0,
            "duration": 10.0,
            "size": 15_000_000,
        }
        # strip_audio alone must not trigger re-encode on an already-optimal file.
        self.assertEqual(wd.needs_video_optimization(optimal, cfg), (False, "already_optimal"))
        # Portrait 1080x1920 fits 1080p orientation-aware bounds.
        portrait = dict(optimal, width=1080, height=1920)
        self.assertEqual(wd.needs_video_optimization(portrait, cfg), (False, "already_optimal"))

        cases = [
            (dict(optimal, ext="webm"), "container"),
            (dict(optimal, codec="hevc"), "codec"),
            (dict(optimal, pix_fmt="yuv420p10le"), "pix_fmt"),
            (dict(optimal, refs=8), "refs"),
            (dict(optimal, width=3840, height=2160), "resolution"),
            (dict(optimal, width=1440, height=2560), "resolution"),
            (dict(optimal, fps=59.94), "fps"),
            (dict(optimal, bitrate_mbps=149.2), "bitrate"),
        ]
        for meta, expected_reason in cases:
            needed, reason = wd.needs_video_optimization(meta, cfg)
            self.assertTrue(needed, f"expected optimization for {expected_reason}")
            self.assertEqual(reason, expected_reason)

    def test_detect_video_encoder_fallback_and_dynamic_vaapi_discovery(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            drm_root = Path(tmp) / "drm"
            dev_root = Path(tmp) / "dri"
            dri_dir = Path(tmp) / "lib" / "dri"
            (drm_root / "renderD129" / "device").mkdir(parents=True)
            (drm_root / "renderD130" / "device").mkdir(parents=True)
            (drm_root / "renderD131" / "device").mkdir(parents=True)
            dev_root.mkdir(parents=True)
            dri_dir.mkdir(parents=True)
            (drm_root / "renderD129" / "device" / "driver").symlink_to("/sys/bus/pci/drivers/nvidia")
            (drm_root / "renderD130" / "device" / "driver").symlink_to("/sys/bus/pci/drivers/i915")
            (drm_root / "renderD131" / "device" / "driver").symlink_to("/sys/bus/pci/drivers/amdgpu")
            (dev_root / "renderD129").write_text("")
            (dev_root / "renderD130").write_text("")
            (dev_root / "renderD131").write_text("")
            ihd_path = dri_dir / "iHD_drv_video.so"
            ihd_path.write_text("")

            candidates = wd._discover_vaapi_candidates(
                drm_root=drm_root,
                dev_root=dev_root,
                dri_paths=(str(ihd_path),),
                env={"LIBVA_DRIVER_NAME": "nvidia"},
            )
            self.assertEqual(candidates[0][0], str(dev_root / "renderD130"))
            self.assertEqual(candidates[0][1]["LIBVA_DRIVER_NAME"], "iHD")
            self.assertEqual(candidates[1][0], str(dev_root / "renderD131"))
            self.assertEqual(candidates[1][1]["LIBVA_DRIVER_NAME"], "radeonsi")

            # Auto falls back NVENC -> VAAPI (VBR fails, CQP succeeds) with Intel iHD env.
            seen_vaapi_envs: list[str | None] = []

            def fake_run_vaapi_cqp(argv: list[str], **kwargs):
                if "h264_nvenc" in argv:
                    return _FakeCompletedProcess(1, stderr="no nvenc")
                if "h264_vaapi" in argv:
                    seen_vaapi_envs.append((kwargs.get("env") or {}).get("LIBVA_DRIVER_NAME"))
                    if "VBR" in argv:
                        return _FakeCompletedProcess(1, stderr="VBR unsupported")
                    return _FakeCompletedProcess(0)
                return _FakeCompletedProcess(1)

            info = wd.detect_video_encoder(
                "auto",
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run_vaapi_cqp,
                env={"LIBVA_DRIVER_NAME": "nvidia", "PATH": "/usr/bin"},
                vaapi_candidates=candidates,
            )
            self.assertEqual(info["name"], "h264_vaapi")
            self.assertTrue(info["hardware"])
            self.assertEqual(info["vaapi_rc_mode"], "CQP")
            self.assertEqual(info["device"], str(dev_root / "renderD130"))
            self.assertEqual(seen_vaapi_envs, ["iHD", "iHD"])

            # Falls back to libx264 when hardware probes fail.
            cpu_info = wd.detect_video_encoder(
                "auto",
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=lambda argv, **_kw: _FakeCompletedProcess(0 if "libx264" in argv else 1),
                env={"PATH": "/usr/bin"},
                vaapi_candidates=candidates,
            )
            self.assertEqual(cpu_info["name"], "libx264")
            self.assertFalse(cpu_info["hardware"])

            # Explicit missing ffmpeg reports not ready.
            missing = wd.detect_video_encoder("auto", which=lambda _n: None)
            self.assertFalse(missing["ffmpeg_ready"])
            self.assertIsNone(missing["name"])

    def test_build_ffmpeg_optimize_cmd_encoders_scaling_and_audio(self) -> None:
        cfg_1080 = wd.validate_video_optimize_config(
            {"enabled": True, "max_resolution": "1080p", "max_fps": "30", "strip_audio": True}
        )
        # h264_vaapi portrait 1080x1920 @ 24fps (no upscale, no fps upsample, no -pix_fmt yuv420p)
        vaapi_info = {
            "name": "h264_vaapi",
            "hardware": True,
            "label": "VAAPI (Hardware)",
            "device": "/dev/dri/renderD128",
            "env_overrides": {"LIBVA_DRIVER_NAME": "iHD"},
            "vaapi_rc_mode": "VBR",
        }
        cmd_vaapi = wd.build_ffmpeg_optimize_cmd(
            Path("/in.mp4"),
            Path("/out.opt.mp4"),
            {"width": 1440, "height": 2560, "fps": 24.0},
            cfg_1080,
            vaapi_info,
        )
        self.assertIn("-vaapi_device", cmd_vaapi)
        self.assertNotIn("-pix_fmt", cmd_vaapi)
        vf_vaapi = cmd_vaapi[cmd_vaapi.index("-vf") + 1]
        self.assertIn("min(iw,1080)", vf_vaapi)
        self.assertIn("min(ih,1920)", vf_vaapi)
        self.assertNotIn("fps=", vf_vaapi)
        self.assertTrue(vf_vaapi.endswith("format=nv12,hwupload"))
        self.assertIn("-rc_mode", cmd_vaapi)
        self.assertIn("VBR", cmd_vaapi)
        self.assertIn("-bf", cmd_vaapi)
        self.assertIn("-refs", cmd_vaapi)
        self.assertIn("-an", cmd_vaapi)
        self.assertIn("-nostdin", cmd_vaapi)
        self.assertIn("-y", cmd_vaapi)
        self.assertEqual(cmd_vaapi[cmd_vaapi.index("-map") + 1], "0:v:0")
        self.assertIn("-sn", cmd_vaapi)
        self.assertIn("-dn", cmd_vaapi)
        self.assertNotIn("0:a:0?", cmd_vaapi)

        # h264_nvenc 4K 60fps -> 1080p 30fps with audio preserved
        cfg_keep_audio = dict(cfg_1080, strip_audio=False)
        nvenc_info = {
            "name": "h264_nvenc",
            "hardware": True,
            "label": "NVIDIA NVENC",
            "device": None,
            "env_overrides": {},
            "vaapi_rc_mode": "",
        }
        cmd_nvenc = wd.build_ffmpeg_optimize_cmd(
            Path("/in.mp4"),
            Path("/out.opt.mp4"),
            {"width": 3840, "height": 2160, "fps": 60.0},
            cfg_keep_audio,
            nvenc_info,
        )
        self.assertEqual(cmd_nvenc[cmd_nvenc.index("-pix_fmt") + 1], "yuv420p")
        self.assertEqual(cmd_nvenc[cmd_nvenc.index("-preset") + 1], "p4")
        self.assertEqual(cmd_nvenc[cmd_nvenc.index("-rc") + 1], "vbr")
        self.assertEqual(cmd_nvenc[cmd_nvenc.index("-cq") + 1], "23")
        self.assertEqual(cmd_nvenc[cmd_nvenc.index("-b:v") + 1], "0")
        self.assertEqual(cmd_nvenc[cmd_nvenc.index("-maxrate") + 1], "15M")
        self.assertEqual(cmd_nvenc[cmd_nvenc.index("-bufsize") + 1], "30M")
        self.assertIn("fps=30", cmd_nvenc[cmd_nvenc.index("-vf") + 1])
        self.assertNotIn("-an", cmd_nvenc)
        self.assertIn("-c:a", cmd_nvenc)
        self.assertIn("0:a:0?", cmd_nvenc)

        # libx264 original odd dimensions -> even trunc scale
        cfg_orig = wd.validate_video_optimize_config(
            {"enabled": True, "max_resolution": "original", "max_fps": "0", "strip_audio": True}
        )
        cpu_info = {
            "name": "libx264",
            "hardware": False,
            "label": "CPU (libx264)",
            "device": None,
            "env_overrides": {},
            "vaapi_rc_mode": "",
        }
        cmd_cpu = wd.build_ffmpeg_optimize_cmd(
            Path("/in.mp4"),
            Path("/out.opt.mp4"),
            {"width": 1919, "height": 1079, "fps": 30.0},
            cfg_orig,
            cpu_info,
        )
        self.assertEqual(cmd_cpu[cmd_cpu.index("-crf") + 1], "22")
        self.assertEqual(cmd_cpu[cmd_cpu.index("-preset") + 1], "veryfast")
        self.assertEqual(cmd_cpu[cmd_cpu.index("-maxrate") + 1], "25M")
        self.assertEqual(cmd_cpu[cmd_cpu.index("-bufsize") + 1], "50M")
        self.assertIn("scale=trunc(iw/2)*2:trunc(ih/2)*2", cmd_cpu[cmd_cpu.index("-vf") + 1])

        # meta=None with original still forces even dimensions for yuv420p/nv12 safety.
        cmd_cpu_unknown = wd.build_ffmpeg_optimize_cmd(
            Path("/in.mp4"),
            Path("/out.opt.mp4"),
            None,
            cfg_orig,
            cpu_info,
        )
        self.assertIn("scale=trunc(iw/2)*2:trunc(ih/2)*2", cmd_cpu_unknown[cmd_cpu_unknown.index("-vf") + 1])

    def test_video_opt_audit_fixes_rotation_mapping_timeout_and_encoder_errors(self) -> None:
        # Non-ASCII superscript digit rejected with DownloaderError (not ValueError).
        with self.assertRaises(wd.DownloaderError):
            wd.validate_video_optimize_config({"enabled": True, "max_fps": "²"})

        # Rotation metadata swaps width/height for +/-90 degree portrait phone videos.
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sample = root / "portrait.mp4"
            sample.write_bytes(_FAKE_MP4_BYTES)

            def _make_rot_probe(stream_extra: dict):
                def _run(_argv: list[str], **_kw):
                    stream = {
                        "width": 3840,
                        "height": 2160,
                        "avg_frame_rate": "30/1",
                        "r_frame_rate": "30/1",
                        "codec_name": "h264",
                        "pix_fmt": "yuv420p",
                        "refs": 4,
                        "bit_rate": "8000000",
                    }
                    stream.update(stream_extra)
                    return _FakeCompletedProcess(
                        0, stdout=json.dumps({"streams": [stream], "format": {"duration": "5.0"}})
                    )

                return _run

            meta_sd = wd.probe_video_stream(
                sample,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=_make_rot_probe({"side_data_list": [{"rotation": -90}]}),
            )
            assert meta_sd is not None
            self.assertEqual((meta_sd["width"], meta_sd["height"]), (2160, 3840))

            meta_tag = wd.probe_video_stream(
                sample,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=_make_rot_probe({"tags": {"rotate": "90"}}),
            )
            assert meta_tag is not None
            self.assertEqual((meta_tag["width"], meta_tag["height"]), (2160, 3840))

            cfg_1080 = wd.validate_video_optimize_config({"enabled": True, "max_resolution": "1080p", "max_fps": "30"})
            cpu_enc = {
                "name": "libx264",
                "hardware": False,
                "label": "CPU (libx264)",
                "device": None,
                "env_overrides": {},
                "vaapi_rc_mode": "",
            }
            cmd_rot = wd.build_ffmpeg_optimize_cmd(sample, root / "out.opt.mp4", meta_sd, cfg_1080, cpu_enc)
            vf_rot = cmd_rot[cmd_rot.index("-vf") + 1]
            self.assertIn("min(iw,1080)", vf_rot)
            self.assertIn("min(ih,1920)", vf_rot)

            # Explicit unavailable encoder gives a clear error across batch, download_media, and prepare_we_item.
            dest_dir = root / "walls"
            dest_dir.mkdir()
            (dest_dir / "big.mp4").write_bytes(_FAKE_MP4_BYTES)

            def _nvenc_missing(argv: list[str], **_kw):
                if argv[0].endswith("ffprobe"):
                    return _FakeCompletedProcess(
                        0,
                        stdout=json.dumps(
                            {
                                "streams": [
                                    {
                                        "width": 3840,
                                        "height": 2160,
                                        "avg_frame_rate": "60/1",
                                        "codec_name": "hevc",
                                        "pix_fmt": "yuv420p",
                                        "refs": 4,
                                        "bit_rate": "25000000",
                                    }
                                ],
                                "format": {"duration": "5.0"},
                            }
                        ),
                    )
                return _FakeCompletedProcess(1, stderr="Cannot load libnvidia-encode")

            expected_enc_err = "Selected video encoder (nvenc) is not available on this system"
            with self.assertRaises(wd.DownloaderError) as batch_ctx:
                wd.handle_video_opt_batch(
                    {
                        "dest_dir": str(dest_dir),
                        "video_optimize": {"enabled": True, "encoder": "nvenc", "max_resolution": "1080p"},
                    },
                    emit=lambda _e: None,
                    which=lambda n: f"/usr/bin/{n}",
                    run_cmd=_nvenc_missing,
                )
            self.assertEqual(str(batch_ctx.exception), expected_enc_err)

            dl_dir = root / "dl"
            dl_dir.mkdir()
            dl_done = wd.download_media(
                {
                    "source": "pexels-video",
                    "id": "999",
                    "url": "https://videos.pexels.com/video-files/999/clip.mp4",
                    "media_type": "video",
                    "dest_dir": str(dl_dir),
                    "video_optimize": {"enabled": True, "encoder": "nvenc", "max_resolution": "1080p"},
                },
                emit=lambda _e: None,
                resolve_host=_public_dns,
                opener=_FakeOpener([_FakeResponse(_FAKE_MP4_BYTES, headers={"Content-Length": str(len(_FAKE_MP4_BYTES))})]),
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=_nvenc_missing,
            )
            self.assertFalse(dl_done["optimized"])
            self.assertEqual(dl_done["optimization_warning"], expected_enc_err)

            ws_dir = root / "ws"
            we_item = ws_dir / "123456"
            we_item.mkdir(parents=True)
            (we_item / "project.json").write_text(
                json.dumps({"title": "Big Vid", "type": "video", "file": "clip.mp4"}), encoding="utf-8"
            )
            (we_item / "clip.mp4").write_bytes(_FAKE_MP4_BYTES)
            we_done = wd.prepare_we_item(
                we_item,
                "123456",
                dl_dir,
                extra_roots=[ws_dir],
                data_dir=root / "data",
                emit=lambda _e: None,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=_nvenc_missing,
                video_optimize={"enabled": True, "encoder": "nvenc", "max_resolution": "1080p"},
            )
            self.assertFalse(we_done["optimized"])
            self.assertEqual(we_done["optimization_warning"], expected_enc_err)

            # NVENC 1-frame probe uses the same preset/rate-control flags as real encodes.
            seen_nvenc_probe: list[str] = []

            def _capture_nvenc(argv: list[str], **_kw):
                if "h264_nvenc" in argv:
                    seen_nvenc_probe.extend(argv)
                return _FakeCompletedProcess(0)

            wd.detect_video_encoder("nvenc", which=lambda n: f"/usr/bin/{n}", run_cmd=_capture_nvenc)
            for flag in ("-preset", "p4", "-rc", "vbr", "-cq", "23", "-b:v", "0", "-maxrate", "6M", "-bufsize", "12M"):
                self.assertIn(flag, seen_nvenc_probe)

            # No temp file leaked if build_ffmpeg_optimize_cmd raises before Popen.
            leak_dir = root / "leak"
            leak_dir.mkdir()
            with mock.patch.object(wd, "build_ffmpeg_optimize_cmd", side_effect=wd.DownloaderError("bad cmd")):
                with self.assertRaises(wd.DownloaderError):
                    wd.optimize_video_file(
                        sample,
                        leak_dir / "out.mp4",
                        meta_sd,
                        cfg_1080,
                        cpu_enc,
                        emit=lambda _e: None,
                        which=lambda n: f"/usr/bin/{n}",
                    )
            self.assertEqual(list(leak_dir.iterdir()), [])

            # Deadline timeout fires on a stalled OS pipe even when stdout never reaches EOF.
            read_fd, write_fd = os.pipe()
            stalled_stdout = os.fdopen(read_fd, "r", buffering=1)
            killed_flags: list[str] = []

            class _StalledPopen:
                def __init__(self, _argv, **_kw):
                    self.stdout = stalled_stdout
                    self.stderr = io.StringIO("")
                    self.pid = 0
                    self.returncode = None

                def poll(self):
                    return self.returncode

                def terminate(self):
                    killed_flags.append("terminate")
                    self.returncode = -15

                def wait(self, timeout=None):
                    return self.returncode if self.returncode is not None else -15

            try:
                with mock.patch.object(wd, "VIDEO_OPTIMIZE_TIMEOUT_SECONDS", 0.05):
                    with self.assertRaises(wd.DownloaderError) as timeout_ctx:
                        wd.optimize_video_file(
                            sample,
                            leak_dir / "out.mp4",
                            meta_sd,
                            cfg_1080,
                            cpu_enc,
                            emit=lambda _e: None,
                            which=lambda n: f"/usr/bin/{n}",
                            popen=_StalledPopen,
                        )
                self.assertEqual(str(timeout_ctx.exception), "Video optimization timed out")
                self.assertEqual(killed_flags, ["terminate"])
                self.assertEqual(list(leak_dir.iterdir()), [])
            finally:
                stalled_stdout.close()
                os.close(write_fd)

            # handle_video_opt_batch propagates cancellation and leaves symlink targets untouched.
            sym_dir = root / "sym_walls"
            sym_dir.mkdir()
            orig_target = root / "orig_source.mp4"
            orig_bytes = _FAKE_MP4_BYTES + b"ORIGINAL"
            orig_target.write_bytes(orig_bytes)
            sym_entry = sym_dir / "linked.mp4"
            os.symlink(str(orig_target), str(sym_entry))

            def _cancel_popen(argv, **_kw):
                raise wd.DownloaderError("Download cancelled")

            with self.assertRaises(wd.DownloaderError) as cancel_ctx:
                wd.handle_video_opt_batch(
                    {"dest_dir": str(sym_dir), "video_optimize": {"enabled": True, "encoder": "cpu"}},
                    emit=lambda _e: None,
                    which=lambda n: f"/usr/bin/{n}",
                    run_cmd=lambda argv, **_kw: (
                        _FakeCompletedProcess(
                            0,
                            stdout=json.dumps(
                                {
                                    "streams": [
                                        {
                                            "width": 3840,
                                            "height": 2160,
                                            "avg_frame_rate": "60/1",
                                            "codec_name": "hevc",
                                            "pix_fmt": "yuv420p",
                                            "refs": 4,
                                            "bit_rate": "25000000",
                                        }
                                    ],
                                    "format": {"duration": "5.0"},
                                }
                            ),
                        )
                        if argv[0].endswith("ffprobe")
                        else _FakeCompletedProcess(0)
                    ),
                    popen=_cancel_popen,
                )
            self.assertEqual(str(cancel_ctx.exception), "Download cancelled")

            # Replacing symlink in batch swaps only the directory entry; original target stays intact.
            res_sym = wd.handle_video_opt_batch(
                {"dest_dir": str(sym_dir), "video_optimize": {"enabled": True, "encoder": "cpu"}},
                emit=lambda _e: None,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=lambda argv, **_kw: (
                    _FakeCompletedProcess(
                        0,
                        stdout=json.dumps(
                            {
                                "streams": [
                                    {
                                        "width": 3840,
                                        "height": 2160,
                                        "avg_frame_rate": "60/1",
                                        "codec_name": "hevc",
                                        "pix_fmt": "yuv420p",
                                        "refs": 4,
                                        "bit_rate": "25000000",
                                    }
                                ],
                                "format": {"duration": "5.0"},
                            }
                        ),
                    )
                    if argv[0].endswith("ffprobe")
                    else _FakeCompletedProcess(0)
                ),
                popen=lambda argv, **_kw: _FakeFFmpegPopen(
                    argv, lines=["out_time_us=5000000", "progress=end"], returncode=0
                ),
            )
            self.assertEqual(res_sym["optimized"], 1)
            self.assertFalse(sym_entry.is_symlink())
            self.assertEqual(orig_target.read_bytes(), orig_bytes)

    def test_optimize_video_file_progress_active_child_and_cleanup(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "src.mp4"
            dst = Path(tmp) / "dst.mp4"
            src.write_bytes(_FAKE_MP4_BYTES)
            cfg = wd.validate_video_optimize_config({"enabled": True})
            enc = {
                "name": "h264_nvenc",
                "hardware": True,
                "label": "NVIDIA NVENC",
                "device": None,
                "env_overrides": {},
                "vaapi_rc_mode": "",
            }
            events: list[dict[str, object]] = []
            observed: dict[str, object] = {}

            def fake_popen(argv: list[str], **kwargs):
                observed["start_new_session"] = kwargs.get("start_new_session")
                proc = _FakeFFmpegPopen(
                    argv,
                    lines=[
                        "out_time_us=N/A",
                        "out_time_us=5000000",
                        "out_time_ms=10000000",
                        "progress=end",
                    ],
                    returncode=0,
                    on_start=lambda p: observed.setdefault("tmp_parent", Path(argv[-1]).parent),
                )
                return proc

            res = wd.optimize_video_file(
                src,
                dst,
                {"width": 3840, "height": 2160, "fps": 60.0, "duration": 10.0},
                cfg,
                enc,
                item_id="abc",
                emit=events.append,
                which=lambda n: f"/usr/bin/{n}",
                popen=fake_popen,
            )
            self.assertTrue(observed["start_new_session"])
            self.assertEqual(observed["tmp_parent"], dst.parent)
            self.assertIsNone(wd._active_child)
            self.assertTrue(dst.is_file())
            self.assertEqual(res["encoder"], "h264_nvenc")
            progress_evts = [e for e in events if e.get("type") == "progress"]
            self.assertTrue(progress_evts)
            for evt in progress_evts:
                self.assertIn("stage", evt)
                self.assertGreaterEqual(float(evt["percent"]), 0.0)
                self.assertLessEqual(float(evt["percent"]), 1.0)

            # Failure cleans up temp file and leaves destination untouched.
            dst_bad = Path(tmp) / "dst_bad.mp4"
            with self.assertRaises(wd.DownloaderError):
                wd.optimize_video_file(
                    src,
                    dst_bad,
                    {"width": 3840, "height": 2160, "fps": 60.0, "duration": 10.0},
                    cfg,
                    enc,
                    item_id="abc",
                    emit=lambda _e: None,
                    which=lambda n: f"/usr/bin/{n}",
                    popen=lambda argv, **_kw: _FakeFFmpegPopen(
                        argv, returncode=1, output_bytes=b"partial", stderr_text="boom"
                    ),
                )
            self.assertFalse(dst_bad.exists())
            self.assertEqual([p.name for p in Path(tmp).glob("*.opt.mp4")], [])
            self.assertIsNone(wd._active_child)

    def test_download_media_video_optimize_and_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            dest_dir = Path(tmp) / "walls"
            dest_dir.mkdir()
            stale_mkv = dest_dir / "pexels-video-77.mkv"
            stale_mkv.write_bytes(b"stale")
            opener = _FakeOpener(
                [_FakeResponse(_FAKE_WEBM_BYTES)]
            )
            events: list[dict[str, object]] = []

            def fake_run(argv: list[str], **_kw):
                if argv[0].endswith("ffprobe"):
                    return _FakeCompletedProcess(
                        0,
                        stdout=_ffprobe_json(
                            width=3840, height=2160, codec_name="vp9", pix_fmt="yuv420p"
                        ),
                    )
                return _FakeCompletedProcess(0 if "h264_nvenc" in argv else 1)

            res = wd.download_media(
                {
                    "source": "pexels-video",
                    "id": "77",
                    "url": "https://images.pexels.com/v/77.webm",
                    "media_type": "video",
                    "dest_dir": str(dest_dir),
                    "force": False,
                    "video_optimize": {"enabled": True, "max_resolution": "1080p", "max_fps": "30"},
                },
                emit=events.append,
                resolve_host=_public_dns,
                opener=opener,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run,
                popen=lambda argv, **_kw: _FakeFFmpegPopen(
                    argv, lines=["out_time_us=10000000", "progress=end"], returncode=0
                ),
            )
            self.assertEqual(res["type"], "done")
            self.assertTrue(res["optimized"])
            self.assertEqual(Path(res["path"]), dest_dir / "pexels-video-77.mp4")
            self.assertTrue(Path(res["path"]).is_file())
            self.assertFalse(stale_mkv.exists())
            self.assertEqual(list(dest_dir.glob("*.part")), [])

            # Fallback on ffmpeg failure preserves downloaded file and attaches warning.
            opener_fail = _FakeOpener(
                [_FakeResponse(_FAKE_WEBM_BYTES)]
            )
            res_fail = wd.download_media(
                {
                    "source": "pexels-video",
                    "id": "78",
                    "url": "https://images.pexels.com/v/78.webm",
                    "media_type": "video",
                    "dest_dir": str(dest_dir),
                    "video_optimize": {"enabled": True},
                },
                emit=lambda _e: None,
                resolve_host=_public_dns,
                opener=opener_fail,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run,
                popen=lambda argv, **_kw: _FakeFFmpegPopen(argv, returncode=1, stderr_text="enc fail"),
            )
            self.assertEqual(res_fail["type"], "done")
            self.assertFalse(res_fail["optimized"])
            self.assertIn("optimization_warning", res_fail)
            self.assertTrue((dest_dir / "pexels-video-78.webm").is_file())

    def test_prepare_we_item_optimize_cache_reuse_and_emit(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "data"
            ws_dir = Path(tmp) / "workshop" / "431960"
            dest_dir = Path(tmp) / "dest"
            item_dir = ws_dir / "3471858909"
            item_dir.mkdir(parents=True)
            dest_dir.mkdir(parents=True)
            src_video = item_dir / "scene.mp4"
            original_payload = _FAKE_MP4_BYTES + b"ORIGINAL_WORKSHOP_MARKER"
            src_video.write_bytes(original_payload)
            (item_dir / "project.json").write_text(
                json.dumps({"title": "Heavy Loop", "type": "video", "file": "scene.mp4"})
            )
            stale_webm = dest_dir / "steam-3471858909.webm"
            stale_webm.write_bytes(b"old")
            # Pre-create a legacy hardlink pointing at Steam original to ensure os.replace never mutates it
            # and legacy steam-<id> files are cleaned after transcoding to the real title name.
            existing_link = dest_dir / "steam-3471858909.mp4"
            real_out = dest_dir / "Heavy Loop.mp4"
            os.link(src_video, existing_link)
            src_inode = src_video.stat().st_ino

            ffmpeg_calls = 0

            def fake_run(argv: list[str], **_kw):
                if argv[0].endswith("ffprobe"):
                    target = Path(argv[-1])
                    if target == real_out and not os.path.samefile(real_out, src_video):
                        return _FakeCompletedProcess(0, stdout=_ffprobe_json())
                    return _FakeCompletedProcess(
                        0,
                        stdout=_ffprobe_json(
                            width=3840, height=2160, codec_name="hevc", stream_bit_rate="149200000"
                        ),
                    )
                return _FakeCompletedProcess(0 if "h264_nvenc" in argv else 1)

            def fake_popen(argv: list[str], **_kw):
                nonlocal ffmpeg_calls
                ffmpeg_calls += 1
                return _FakeFFmpegPopen(
                    argv,
                    lines=["out_time_us=5000000", "progress=end"],
                    returncode=0,
                    output_bytes=_FAKE_MP4_BYTES + b"OPT",
                )

            events: list[dict[str, object]] = []
            with mock.patch.object(wd, "find_local_workshop_dir", return_value=item_dir), mock.patch.object(
                wd, "candidate_workshop_dirs", return_value=[ws_dir]
            ):
                res1 = wd.handle_steam_prepare(
                    {
                        "action": "steam_prepare",
                        "id": "3471858909",
                        "dest_dir": str(dest_dir),
                        "video_optimize": {"enabled": True, "max_resolution": "1080p", "max_fps": "30"},
                    },
                    emit=events.append,
                    data_dir=data_dir,
                    which=lambda n: f"/usr/bin/{n}",
                    run_cmd=fake_run,
                    popen=fake_popen,
                )
            self.assertEqual(ffmpeg_calls, 1)
            self.assertTrue(res1["optimized"])
            self.assertEqual(Path(res1["path"]), real_out)
            self.assertFalse(stale_webm.exists())
            self.assertFalse(existing_link.exists())
            self.assertTrue(any(e.get("stage") for e in events if e.get("type") == "progress"))
            # Original Steam Workshop file must remain completely untouched.
            self.assertEqual(src_video.read_bytes(), original_payload)
            self.assertEqual(src_video.stat().st_ino, src_inode)
            self.assertNotEqual(real_out.stat().st_ino, src_inode)

            # Repeat Apply reuses the optimized non-samefile MP4 without invoking ffmpeg again.
            with mock.patch.object(wd, "find_local_workshop_dir", return_value=item_dir), mock.patch.object(
                wd, "candidate_workshop_dirs", return_value=[ws_dir]
            ):
                res2 = wd.handle_steam_prepare(
                    {
                        "action": "steam_prepare",
                        "id": "3471858909",
                        "dest_dir": str(dest_dir),
                        "video_optimize": {"enabled": True, "max_resolution": "1080p", "max_fps": "30"},
                    },
                    emit=events.append,
                    data_dir=data_dir,
                    which=lambda n: f"/usr/bin/{n}",
                    run_cmd=fake_run,
                    popen=fake_popen,
                )
            self.assertEqual(ffmpeg_calls, 1)
            self.assertTrue(res2["optimized"])

    def test_video_opt_status_and_batch_containment_and_collisions(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "data"
            dest_dir = Path(tmp) / "dest"
            outside_dir = Path(tmp) / "outside"
            dest_dir.mkdir()
            outside_dir.mkdir()
            (dest_dir / "sub").mkdir()
            (dest_dir / "sub" / "nested.mp4").write_bytes(_FAKE_MP4_BYTES)
            (dest_dir / ".hidden.mp4").write_bytes(_FAKE_MP4_BYTES)
            (dest_dir / "broken.mp4").symlink_to(outside_dir / "missing.mp4")

            steam_orig = outside_dir / "orig.mp4"
            steam_orig_bytes = _FAKE_MP4_BYTES + b"ORIG"
            steam_orig.write_bytes(steam_orig_bytes)
            linked_mp4 = dest_dir / "steam-1.mp4"
            os.link(steam_orig, linked_mp4)

            convert_webm = dest_dir / "clip.webm"
            convert_webm.write_bytes(_FAKE_WEBM_BYTES)

            conflict_mp4 = dest_dir / "dup.mp4"
            conflict_mp4.write_bytes(_FAKE_MP4_BYTES)
            conflict_webm = dest_dir / "dup.webm"
            conflict_webm.write_bytes(_FAKE_WEBM_BYTES)

            upper_src = dest_dir / "upper.MP4"
            upper_src.write_bytes(_FAKE_MP4_BYTES)
            upper_conflict_lower = dest_dir / "dup2.mp4"
            upper_conflict_lower.write_bytes(_FAKE_MP4_BYTES)
            upper_conflict_upper = dest_dir / "dup2.MP4"
            upper_conflict_upper.write_bytes(_FAKE_MP4_BYTES)

            def fake_run(argv: list[str], **_kw):
                if argv[0].endswith("ffprobe"):
                    name = Path(argv[-1]).name
                    if name in ("dup.mp4", "dup2.mp4"):
                        return _FakeCompletedProcess(0, stdout=_ffprobe_json())
                    return _FakeCompletedProcess(
                        0,
                        stdout=_ffprobe_json(width=3840, height=2160, codec_name="hevc"),
                    )
                return _FakeCompletedProcess(0 if "libx264" in argv else 1)

            status = wd.handle_video_opt_status(
                {"dest_dir": str(dest_dir), "video_optimize": {"max_resolution": "1080p", "max_fps": "30"}},
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run,
            )
            self.assertTrue(status["ffmpeg_ready"])
            self.assertTrue(status["ffprobe_ready"])
            self.assertEqual(status["total_videos"], 7)
            self.assertEqual(status["needs_optimization"], 5)

            events: list[dict[str, object]] = []
            batch = wd.handle_video_opt_batch(
                {"dest_dir": str(dest_dir), "video_optimize": {"max_resolution": "1080p", "max_fps": "30"}},
                emit=events.append,
                data_dir=data_dir,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run,
                popen=lambda argv, **_kw: _FakeFFmpegPopen(
                    argv, lines=["out_time_us=10000000", "progress=end"], returncode=0
                ),
            )
            self.assertEqual(batch["type"], "video_opt_batch_done")
            self.assertEqual(batch["optimized"], 3)  # steam-1.mp4, clip.webm->clip.mp4, upper.MP4->upper.mp4
            self.assertEqual(batch["skipped"], 4)  # dup.mp4, dup.webm, dup2.mp4, dup2.MP4
            self.assertEqual(batch["failed"], 0)
            self.assertTrue(batch["warnings"])
            # Original Steam file untouched, webm & uppercase .MP4 converted & removed, conflicts preserved.
            self.assertEqual(steam_orig.read_bytes(), steam_orig_bytes)
            self.assertNotEqual(linked_mp4.stat().st_ino, steam_orig.stat().st_ino)
            self.assertTrue((dest_dir / "clip.mp4").is_file())
            self.assertFalse(convert_webm.exists())
            self.assertTrue((dest_dir / "upper.mp4").is_file())
            self.assertFalse(upper_src.exists())
            self.assertTrue(conflict_mp4.is_file())
            self.assertTrue(conflict_webm.is_file())
            self.assertTrue(upper_conflict_lower.is_file())
            self.assertTrue(upper_conflict_upper.is_file())
            for evt in events:
                if evt.get("type") == "progress":
                    self.assertGreaterEqual(float(evt["percent"]), 0.0)
                    self.assertLessEqual(float(evt["percent"]), 1.0)

    def test_we_real_title_sanitization_collision_migration_and_delete(self) -> None:
        # Sanitization covers unsafe chars, control chars, leading dots, CJK UTF-8 byte cap, and empty fallback.
        self.assertEqual(
            wd._sanitize_we_filename('  ...Cyber/Punk: "City"*?<>|\n4K\x00 --- '),
            "Cyber Punk City 4K",
        )
        cjk = "桜の雨アニメーション" * 20
        sanitized_cjk = wd._sanitize_we_filename(cjk, max_bytes=140)
        self.assertLessEqual(len(sanitized_cjk.encode("utf-8")), 140)
        self.assertTrue(sanitized_cjk)
        self.assertEqual(wd._sanitize_we_filename("...///---"), "")

        # Bridge ID extraction matches legacy and real-title [we-<id>] names, rejects zeros and non-WE names.
        self.assertEqual(wd._extract_we_bridge_id_from_stem("we-12345"), "12345")
        self.assertEqual(wd._extract_we_bridge_id_from_stem("Sakura Rain [we-12345]"), "12345")
        self.assertIsNone(wd._extract_we_bridge_id_from_stem("we-0000"))
        self.assertIsNone(wd._extract_we_bridge_id_from_stem("Sakura Rain"))

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ws_dir = root / "workshop" / "431960"
            dest_dir = root / "wallpapers"
            outside_dir = root / "outside"
            data_dir = root / "data"
            dest_dir.mkdir(parents=True)
            outside_dir.mkdir(parents=True)

            # Two distinct video items sharing the exact same title "Neon Loop".
            v1_dir = ws_dir / "111111"
            v2_dir = ws_dir / "222222"
            v1_dir.mkdir(parents=True)
            v2_dir.mkdir(parents=True)
            (v1_dir / "project.json").write_text(
                json.dumps({"title": "Neon Loop", "type": "video", "file": "v1.mp4"}), encoding="utf-8"
            )
            (v2_dir / "project.json").write_text(
                json.dumps({"title": "Neon Loop", "type": "video", "file": "v2.mp4"}), encoding="utf-8"
            )
            (v1_dir / "v1.mp4").write_bytes(_FAKE_MP4_BYTES + b"ONE")
            (v2_dir / "v2.mp4").write_bytes(_FAKE_MP4_BYTES + b"TWO")

            d1 = wd.prepare_we_item(v1_dir, "111111", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            d2 = wd.prepare_we_item(v2_dir, "222222", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(Path(d1["path"]).name, "Neon Loop.mp4")
            self.assertEqual(Path(d2["path"]).name, "Neon Loop (222222).mp4")
            scanned = wd.scan_downloaded_files(dest_dir, data_dir=data_dir)
            self.assertEqual(scanned["steam:111111"], d1["path"])
            self.assertEqual(scanned["steam:222222"], d2["path"])

            # Delete removes real-name video AND refuses an indexed path outside dest_dir.
            outside_victim = outside_dir / "keep.mp4"
            outside_victim.write_bytes(_FAKE_MP4_BYTES)
            idx_111 = wd.load_we_index(data_dir)["111111"]
            idx_111["bridge_path"] = str(outside_victim)
            wd.update_we_index("111111", idx_111, data_dir=data_dir)
            del_res = wd.handle_steam_delete(
                {"id": "111111", "dest_dir": str(dest_dir), "workshop_dir": str(ws_dir)},
                data_dir=data_dir,
                which=lambda _n: None,
                vdf_paths=[],
            )
            self.assertFalse(Path(d1["path"]).exists())
            self.assertTrue(Path(d2["path"]).exists())
            self.assertTrue(outside_victim.exists())
            self.assertIn(d1["path"], del_res["deleted_files"])

            # Legacy optimal steam-<id>.mp4 migrates atomically to <Title>.mp4 without re-encoding.
            v3_dir = ws_dir / "333333"
            v3_dir.mkdir(parents=True)
            (v3_dir / "project.json").write_text(
                json.dumps({"title": "Legacy Opt", "type": "video", "file": "orig.mp4"}), encoding="utf-8"
            )
            (v3_dir / "orig.mp4").write_bytes(_FAKE_MP4_BYTES + b"HEAVY")
            legacy_mp4 = dest_dir / "steam-333333.mp4"
            legacy_mp4.write_bytes(_FAKE_MP4_BYTES + b"OPT")
            enc_calls = 0

            def no_ffmpeg(*_a, **_kw):
                nonlocal enc_calls
                enc_calls += 1
                raise AssertionError("should not invoke ffmpeg during legacy migration")

            mig_vid = wd.prepare_we_item(
                v3_dir,
                "333333",
                dest_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=lambda *_a, **_kw: _FakeCompletedProcess(0, stdout=_ffprobe_json()),
                popen=no_ffmpeg,
                video_optimize={"enabled": True, "max_resolution": "1080p", "max_fps": "30"},
            )
            self.assertEqual(enc_calls, 0)
            self.assertEqual(Path(mig_vid["path"]).name, "Legacy Opt.mp4")
            self.assertFalse(legacy_mp4.exists())

            # Legacy valid we-<id>.png migrates atomically to <Title> [we-<id>].png without re-capturing.
            png_bytes = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32
            s1_dir = ws_dir / "444444"
            s1_dir.mkdir(parents=True)
            (s1_dir / "project.json").write_text(
                json.dumps({"title": "Legacy Scene", "type": "scene", "file": "scene.pkg"}), encoding="utf-8"
            )
            (s1_dir / "scene.pkg").write_bytes(b"PKG")
            legacy_png = dest_dir / "we-444444.png"
            legacy_png.write_bytes(png_bytes)
            mig_scene = wd.prepare_we_item(
                s1_dir,
                "444444",
                dest_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                which=lambda _n: None,
            )
            self.assertEqual(Path(mig_scene["path"]).name, "Legacy Scene [we-444444].png")
            self.assertFalse(legacy_png.exists())

            # handle_video_opt_batch converting <Title>.webm -> <Title>.mp4 updates we-index.json.
            v4_dir = ws_dir / "555555"
            v4_dir.mkdir(parents=True)
            (v4_dir / "project.json").write_text(
                json.dumps({"title": "Webm Loop", "type": "video", "file": "loop.webm"}), encoding="utf-8"
            )
            (v4_dir / "loop.webm").write_bytes(_FAKE_WEBM_BYTES)
            webm_done = wd.prepare_we_item(v4_dir, "555555", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(Path(webm_done["path"]).name, "Webm Loop.webm")

            batch = wd.handle_video_opt_batch(
                {"dest_dir": str(dest_dir), "video_optimize": {"max_resolution": "1080p", "max_fps": "30"}},
                emit=lambda _e: None,
                data_dir=data_dir,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=lambda argv, **_kw: (
                    _FakeCompletedProcess(
                        0,
                        stdout=_ffprobe_json(width=3840, height=2160, codec_name="vp9")
                        if Path(argv[-1]).name == "Webm Loop.webm"
                        else _ffprobe_json(),
                    )
                    if argv[0].endswith("ffprobe")
                    else _FakeCompletedProcess(0 if "libx264" in argv else 1)
                ),
                popen=lambda argv, **_kw: _FakeFFmpegPopen(
                    argv, lines=["out_time_us=10000000", "progress=end"], returncode=0
                ),
            )
            self.assertEqual(batch["optimized"], 1)
            expected_mp4 = dest_dir / "Webm Loop.mp4"
            self.assertTrue(expected_mp4.is_file())
            self.assertFalse(Path(webm_done["path"]).exists())
            self.assertEqual(wd.load_we_index(data_dir)["555555"]["media_path"], str(expected_mp4))
            self.assertEqual(wd.scan_downloaded_files(dest_dir, data_dir=data_dir)["steam:555555"], str(expected_mp4))

            # Cross-extension safety: item owning "Cross Loop.webm" must NOT hijack unrelated "Cross Loop.mp4".
            v6_dir = ws_dir / "666666"
            v6_dir.mkdir(parents=True)
            (v6_dir / "project.json").write_text(
                json.dumps({"title": "Cross Loop", "type": "video", "file": "loop.webm"}), encoding="utf-8"
            )
            (v6_dir / "loop.webm").write_bytes(_FAKE_WEBM_BYTES)
            owned_webm = dest_dir / "Cross Loop.webm"
            owned_webm.write_bytes(_FAKE_WEBM_BYTES)
            foreign_mp4 = dest_dir / "Cross Loop.mp4"
            foreign_bytes = _FAKE_MP4_BYTES + b"FOREIGN_USER_FILE"
            foreign_mp4.write_bytes(foreign_bytes)
            wd.update_we_index(
                "666666",
                {"we_type": "video", "title": "Cross Loop", "item_dir": str(v6_dir), "media_path": str(owned_webm)},
                data_dir=data_dir,
            )
            cross_done = wd.prepare_we_item(
                v6_dir,
                "666666",
                dest_dir,
                extra_roots=[ws_dir],
                data_dir=data_dir,
                emit=lambda _e: None,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=lambda argv, **_kw: (
                    _FakeCompletedProcess(0, stdout=_ffprobe_json(width=3840, height=2160, codec_name="vp9"))
                    if argv[0].endswith("ffprobe")
                    else _FakeCompletedProcess(0 if "libx264" in argv else 1)
                ),
                popen=lambda argv, **_kw: _FakeFFmpegPopen(
                    argv, lines=["out_time_us=10000000", "progress=end"], returncode=0
                ),
                video_optimize={"enabled": True, "max_resolution": "1080p", "max_fps": "30"},
            )
            self.assertEqual(Path(cross_done["path"]).name, "Cross Loop (666666).mp4")
            self.assertEqual(foreign_mp4.read_bytes(), foreign_bytes)

            # Disambiguated stem stays stable even after the colliding file ("Neon Loop.mp4") is gone.
            d2_again = wd.prepare_we_item(v2_dir, "222222", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(Path(d2_again["path"]).name, "Neon Loop (222222).mp4")

            # handle_steam_delete ignores non-media files matching [we-<id>].
            note_file = dest_dir / "My Notes [we-222222].txt"
            note_file.write_text("keep me", encoding="utf-8")
            wd.handle_steam_delete(
                {"id": "222222", "dest_dir": str(dest_dir), "workshop_dir": str(ws_dir)},
                data_dir=data_dir,
                which=lambda _n: None,
                vdf_paths=[],
            )
            self.assertTrue(note_file.exists())
            self.assertFalse(Path(d2_again["path"]).exists())

    def test_we_bridge_video_isolation_tags_dangling_symlink_and_apply_errors(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            ws_dir = root / "workshop"
            dest_dir = root / "walls"
            data_dir = root / "data"
            ws_dir.mkdir()
            dest_dir.mkdir()
            data_dir.mkdir()

            # Video titled "... [we-222222]" is disambiguated and not hijacked/deleted as item 222222.
            v_dir = ws_dir / "777777"
            v_dir.mkdir()
            (v_dir / "project.json").write_text(
                json.dumps({"title": "Demo [we-222222]", "type": "video", "file": "demo.mp4", "tags": 123}),
                encoding="utf-8",
            )
            (v_dir / "demo.mp4").write_bytes(_FAKE_MP4_BYTES)
            info = wd.inspect_we_item(v_dir, extra_roots=[ws_dir])
            self.assertIsNotNone(info)
            assert info is not None
            self.assertEqual(info["tags"], [])
            # Boolean and string tags also fall back safely without TypeError or char splitting.
            for bad_tags in (True, "Anime"):
                (v_dir / "project.json").write_text(
                    json.dumps({"title": "Demo [we-222222]", "type": "video", "file": "demo.mp4", "tags": bad_tags}),
                    encoding="utf-8",
                )
                bad_info = wd.inspect_we_item(v_dir, extra_roots=[ws_dir])
                self.assertIsNotNone(bad_info)
                assert bad_info is not None
                self.assertEqual(bad_info["tags"], [])

            prepared = wd.prepare_we_item(v_dir, "777777", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(Path(prepared["path"]).name, "Demo [we-222222] (777777).mp4")
            foreign_vid = dest_dir / "Other [we-222222].mp4"
            foreign_vid.write_bytes(_FAKE_MP4_BYTES)
            scanned = wd.scan_downloaded_files(dest_dir, data_dir=data_dir)
            self.assertNotIn("steam:222222", scanned)
            self.assertEqual(scanned["steam:777777"], prepared["path"])
            wd.handle_steam_delete(
                {"id": "222222", "dest_dir": str(dest_dir), "workshop_dir": str(ws_dir)},
                data_dir=data_dir,
                which=lambda _n: None,
                vdf_paths=[],
            )
            self.assertTrue(foreign_vid.exists())
            self.assertTrue(Path(prepared["path"]).exists())

            # Dangling video symlink is replaced with a live link/copy.
            broken_target = Path(prepared["path"])
            broken_target.unlink()
            os.symlink(str(root / "nonexistent.mp4"), str(broken_target))
            self.assertTrue(broken_target.is_symlink())
            self.assertFalse(broken_target.exists())
            repaired = wd.prepare_we_item(v_dir, "777777", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertTrue(Path(repaired["path"]).exists())

            # handle_we_control error dicts include command="apply" and workshop_id.
            missing_res = wd.handle_we_control(
                {"command": "apply", "output": "eDP-1", "workshop_id": "3135696887"},
                data_dir=data_dir,
                which=lambda _n: None,
            )
            self.assertEqual(missing_res["type"], "error")
            self.assertEqual(missing_res["code"], "skwd_paper_missing")
            self.assertEqual(missing_res["command"], "apply")
            self.assertEqual(missing_res["workshop_id"], "3135696887")

            s_dir = ws_dir / "888888"
            s_dir.mkdir()
            (s_dir / "project.json").write_text(
                json.dumps({"title": "Scene Fail", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            (s_dir / "scene.json").write_text("{}", encoding="utf-8")
            fail_res = wd.handle_we_control(
                {"command": "apply", "output": "eDP-1", "workshop_id": "888888", "workshop_dir": str(ws_dir)},
                data_dir=data_dir,
                which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                run_cmd=lambda _argv, **_kw: _FakeCompletedProcess(1, stderr="boom"),
            )
            self.assertEqual(fail_res["type"], "error")
            self.assertEqual(fail_res["code"], "skwd_paper_apply_failed")
            self.assertEqual(fail_res["command"], "apply")
            self.assertEqual(fail_res["workshop_id"], "888888")


class CodeRabbitAuditFixesTests(unittest.TestCase):
    def test_steam_download_force_propagates_exit_and_auth_error(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop" / "431960"
            dest_dir = root / "dest"
            item_dir = ws_dir / "111111"
            item_dir.mkdir(parents=True)
            dest_dir.mkdir(parents=True)
            (item_dir / "project.json").write_text(
                json.dumps({"title": "Existing Vid", "type": "video", "file": "vid.mp4"}),
                encoding="utf-8",
            )
            orig_bytes = _FAKE_MP4_BYTES + b"KEEP_ME"
            (item_dir / "vid.mp4").write_bytes(orig_bytes)

            with self.assertRaisesRegex(wd.DownloaderError, r"exit 42"):
                wd.handle_steam_download(
                    {
                        "id": "111111",
                        "dest_dir": str(dest_dir),
                        "workshop_dir": str(ws_dir),
                        "username": "testuser",
                        "mode": "steamcmd",
                        "force": True,
                    },
                    emit=lambda _e: None,
                    data_dir=data_dir,
                    which=lambda n: "/usr/bin/steamcmd" if n == "steamcmd" else None,
                    popen=lambda *_a, **_kw: _FakePopen(lines=["ERROR! Timeout"], returncode=42),
                )
            self.assertEqual((item_dir / "vid.mp4").read_bytes(), orig_bytes)

            auth_res = wd.handle_steam_download(
                {
                    "id": "111111",
                    "dest_dir": str(dest_dir),
                    "workshop_dir": str(ws_dir),
                    "username": "testuser",
                    "mode": "steamcmd",
                    "force": True,
                },
                emit=lambda _e: None,
                data_dir=data_dir,
                which=lambda n: "/usr/bin/steamcmd" if n == "steamcmd" else None,
                popen=lambda *_a, **_kw: _FakePopen(lines=["Cached credentials not found"], returncode=5),
            )
            self.assertEqual(auth_res["type"], "error")
            self.assertEqual(auth_res["code"], "steam_auth_required")
            self.assertEqual((item_dir / "vid.mp4").read_bytes(), orig_bytes)

    def test_steam_download_resumes_missing_preset_dependencies(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop" / "431960"
            dest_dir = root / "dest"
            dest_dir.mkdir(parents=True)

            # Case 1: A (local) -> B (missing)
            dir_a = ws_dir / "100001"
            dir_a.mkdir(parents=True)
            (dir_a / "project.json").write_text(
                json.dumps({"title": "Preset A", "type": "video", "dependency": "100002"}),
                encoding="utf-8",
            )
            fetched_1: list[str] = []

            def fake_popen_1(argv: list[str], **_kw):
                wid = argv[argv.index("+workshop_download_item") + 2]
                fetched_1.append(wid)
                target = ws_dir / wid
                target.mkdir(parents=True, exist_ok=True)
                (target / "project.json").write_text(
                    json.dumps({"title": "Base B", "type": "video", "file": "b.mp4"}),
                    encoding="utf-8",
                )
                (target / "b.mp4").write_bytes(_FAKE_MP4_BYTES)
                return _FakePopen(lines=["Success. Downloaded item 100002"], returncode=0)

            res_1 = wd.handle_steam_download(
                {
                    "id": "100001",
                    "dest_dir": str(dest_dir),
                    "workshop_dir": str(ws_dir),
                    "username": "testuser",
                    "mode": "steamcmd",
                    "force": False,
                },
                emit=lambda _e: None,
                data_dir=data_dir,
                which=lambda n: "/usr/bin/steamcmd" if n == "steamcmd" else None,
                popen=fake_popen_1,
            )
            self.assertEqual(fetched_1, ["100002"])
            self.assertEqual(res_1["type"], "done")
            self.assertTrue(Path(res_1["path"]).exists())

            # Case 2: A (local) -> B (local) -> C (missing)
            dir_b = ws_dir / "100002"
            (dir_b / "project.json").write_text(
                json.dumps({"title": "Preset B", "type": "video", "dependency": "100003"}),
                encoding="utf-8",
            )
            fetched_2: list[str] = []

            def fake_popen_2(argv: list[str], **_kw):
                wid = argv[argv.index("+workshop_download_item") + 2]
                fetched_2.append(wid)
                target = ws_dir / wid
                target.mkdir(parents=True, exist_ok=True)
                (target / "project.json").write_text(
                    json.dumps({"title": "Base C", "type": "video", "file": "c.mp4"}),
                    encoding="utf-8",
                )
                (target / "c.mp4").write_bytes(_FAKE_MP4_BYTES)
                return _FakePopen(lines=["Success. Downloaded item 100003"], returncode=0)

            res_2 = wd.handle_steam_download(
                {
                    "id": "100001",
                    "dest_dir": str(dest_dir),
                    "workshop_dir": str(ws_dir),
                    "username": "testuser",
                    "mode": "steamcmd",
                    "force": False,
                },
                emit=lambda _e: None,
                data_dir=data_dir,
                which=lambda n: "/usr/bin/steamcmd" if n == "steamcmd" else None,
                popen=fake_popen_2,
            )
            self.assertEqual(fetched_2, ["100003"])
            self.assertEqual(res_2["type"], "done")
            self.assertTrue(Path(res_2["path"]).exists())

    def test_resolve_we_video_stem_avoids_foreign_disambiguated_collision(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            dest_dir = root / "dest"
            item_dir = ws_dir / "123456"
            item_dir.mkdir(parents=True)
            dest_dir.mkdir(parents=True)
            (item_dir / "project.json").write_text(
                json.dumps({"title": "Ocean", "type": "video", "file": "ocean.mp4"}),
                encoding="utf-8",
            )
            (item_dir / "ocean.mp4").write_bytes(_FAKE_MP4_BYTES + b"NEW_ITEM")

            foreign_base = dest_dir / "Ocean.mp4"
            foreign_base_bytes = _FAKE_MP4_BYTES + b"FOREIGN_BASE"
            foreign_base.write_bytes(foreign_base_bytes)
            foreign_disambig = dest_dir / "Ocean (123456).mp4"
            foreign_disambig_bytes = _FAKE_MP4_BYTES + b"FOREIGN_DISAMBIG"
            foreign_disambig.write_bytes(foreign_disambig_bytes)

            done_1 = wd.prepare_we_item(item_dir, "123456", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(Path(done_1["path"]).name, "Ocean (123456)-2.mp4")
            self.assertEqual(foreign_base.read_bytes(), foreign_base_bytes)
            self.assertEqual(foreign_disambig.read_bytes(), foreign_disambig_bytes)

            # Re-preparing remains idempotent on the chosen stem even after Ocean (123456).mp4 disappears.
            foreign_disambig.unlink()
            done_2 = wd.prepare_we_item(item_dir, "123456", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(Path(done_2["path"]).name, "Ocean (123456)-2.mp4")
            self.assertTrue(Path(done_2["path"]).exists())

            # Owned disambiguated file is reused when owned by the same workshop ID.
            owned_dir = ws_dir / "654321"
            owned_dir.mkdir(parents=True)
            (owned_dir / "project.json").write_text(
                json.dumps({"title": "Ocean", "type": "video", "file": "ocean.mp4"}),
                encoding="utf-8",
            )
            (owned_dir / "ocean.mp4").write_bytes(_FAKE_MP4_BYTES + b"OWNED_654321")
            owned_file = dest_dir / "Ocean (654321).mp4"
            os.link(owned_dir / "ocean.mp4", owned_file)
            wd.update_we_index(
                "654321",
                {
                    "we_type": "video",
                    "title": "Ocean",
                    "item_dir": str(owned_dir),
                    "media_path": str(owned_file),
                },
                data_dir=data_dir,
            )
            owned_done = wd.prepare_we_item(owned_dir, "654321", dest_dir, extra_roots=[ws_dir], data_dir=data_dir)
            self.assertEqual(Path(owned_done["path"]).name, "Ocean (654321).mp4")

    def test_download_media_rejects_truncated_content_length(self) -> None:
        png_data = b"\x89PNG\r\n\x1a\n" + b"\x00" * 56
        with tempfile.TemporaryDirectory() as tmp:
            # Truncated body (64 of 1024 bytes) fails and cleans .part file.
            opener_trunc = _FakeOpener([_FakeResponse(png_data, headers={"Content-Length": "1024"})])
            with self.assertRaisesRegex(wd.DownloaderError, r"Incomplete download"):
                wd.download_media(
                    {
                        "source": "wallhaven",
                        "id": "trunc1",
                        "url": "https://w.wallhaven.cc/full/tr/wallhaven-trunc1.png",
                        "media_type": "image",
                        "dest_dir": tmp,
                    },
                    emit=lambda _e: None,
                    resolve_host=_public_dns,
                    opener=opener_trunc,
                )
            self.assertEqual(list(Path(tmp).iterdir()), [])

            # Missing Content-Length still succeeds.
            opener_no_len = _FakeOpener([_FakeResponse(png_data, headers={})])
            res_no_len = wd.download_media(
                {
                    "source": "wallhaven",
                    "id": "nolen1",
                    "url": "https://w.wallhaven.cc/full/nl/wallhaven-nolen1.png",
                    "media_type": "image",
                    "dest_dir": tmp,
                },
                emit=lambda _e: None,
                resolve_host=_public_dns,
                opener=opener_no_len,
            )
            self.assertTrue(Path(res_no_len["path"]).exists())

            # Matching Content-Length succeeds.
            opener_match = _FakeOpener(
                [_FakeResponse(png_data, headers={"Content-Length": str(len(png_data))})]
            )
            res_match = wd.download_media(
                {
                    "source": "wallhaven",
                    "id": "match1",
                    "url": "https://w.wallhaven.cc/full/ma/wallhaven-match1.png",
                    "media_type": "image",
                    "dest_dir": tmp,
                },
                emit=lambda _e: None,
                resolve_host=_public_dns,
                opener=opener_match,
            )
            self.assertTrue(Path(res_match["path"]).exists())

    def test_prepare_we_item_invalidates_stale_optimized_and_direct_videos(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop" / "431960"
            dest_dir = root / "dest"
            item_dir = ws_dir / "246810"
            item_dir.mkdir(parents=True)
            dest_dir.mkdir(parents=True)
            src_video = item_dir / "scene.mp4"
            src_video.write_bytes(_FAKE_MP4_BYTES + b"V1")
            (item_dir / "project.json").write_text(
                json.dumps({"title": "Update Loop", "type": "video", "file": "scene.mp4"}),
                encoding="utf-8",
            )
            opt_out = dest_dir / "Update Loop.mp4"
            ffmpeg_calls = 0

            def fake_run(argv: list[str], **_kw):
                if argv[0].endswith("ffprobe"):
                    target = Path(argv[-1])
                    if target == opt_out and not os.path.samefile(opt_out, src_video):
                        return _FakeCompletedProcess(0, stdout=_ffprobe_json())
                    return _FakeCompletedProcess(
                        0,
                        stdout=_ffprobe_json(
                            width=3840, height=2160, codec_name="hevc", stream_bit_rate="100000000"
                        ),
                    )
                return _FakeCompletedProcess(0 if "libx264" in argv else 1)

            def fake_popen(argv: list[str], **_kw):
                nonlocal ffmpeg_calls
                ffmpeg_calls += 1
                return _FakeFFmpegPopen(
                    argv,
                    lines=["out_time_us=5000000", "progress=end"],
                    returncode=0,
                    output_bytes=_FAKE_MP4_BYTES + f"OPT{ffmpeg_calls}".encode("ascii"),
                )

            opt_cfg = {"enabled": True, "max_resolution": "1080p", "max_fps": "30"}
            # Initial optimize.
            wd.prepare_we_item(
                item_dir, "246810", dest_dir, extra_roots=[ws_dir], data_dir=data_dir,
                emit=lambda _e: None, which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run, popen=fake_popen, video_optimize=opt_cfg,
            )
            self.assertEqual(ffmpeg_calls, 1)

            # Unchanged source hits cache.
            wd.prepare_we_item(
                item_dir, "246810", dest_dir, extra_roots=[ws_dir], data_dir=data_dir,
                emit=lambda _e: None, which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run, popen=fake_popen, video_optimize=opt_cfg,
            )
            self.assertEqual(ffmpeg_calls, 1)

            # force=True re-optimizes even when source is unchanged.
            wd.prepare_we_item(
                item_dir, "246810", dest_dir, extra_roots=[ws_dir], data_dir=data_dir,
                emit=lambda _e: None, which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run, popen=fake_popen, video_optimize=opt_cfg, force=True,
            )
            self.assertEqual(ffmpeg_calls, 2)

            # Atomically replaced Workshop source invalidates cache even with force=False.
            tmp_src = item_dir / "scene.mp4.new"
            tmp_src.write_bytes(_FAKE_MP4_BYTES + b"V2_UPDATED_CONTENT")
            os.replace(tmp_src, src_video)
            wd.prepare_we_item(
                item_dir, "246810", dest_dir, extra_roots=[ws_dir], data_dir=data_dir,
                emit=lambda _e: None, which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run, popen=fake_popen, video_optimize=opt_cfg, force=False,
            )
            self.assertEqual(ffmpeg_calls, 3)

            # Non-optimized branch refreshes hardlink when source inode changes.
            direct_item = ws_dir / "135790"
            direct_item.mkdir(parents=True)
            direct_src = direct_item / "clip.mp4"
            direct_src.write_bytes(_FAKE_MP4_BYTES + b"OLD_DIRECT")
            (direct_item / "project.json").write_text(
                json.dumps({"title": "Direct Loop", "type": "video", "file": "clip.mp4"}),
                encoding="utf-8",
            )
            res_old = wd.prepare_we_item(
                direct_item, "135790", dest_dir, extra_roots=[ws_dir], data_dir=data_dir
            )
            self.assertEqual(Path(res_old["path"]).read_bytes(), _FAKE_MP4_BYTES + b"OLD_DIRECT")
            tmp_direct = direct_item / "clip.mp4.new"
            tmp_direct.write_bytes(_FAKE_MP4_BYTES + b"NEW_DIRECT")
            os.replace(tmp_direct, direct_src)
            res_new = wd.prepare_we_item(
                direct_item, "135790", dest_dir, extra_roots=[ws_dir], data_dir=data_dir
            )
            self.assertEqual(Path(res_new["path"]).read_bytes(), _FAKE_MP4_BYTES + b"NEW_DIRECT")

    def test_video_opt_batch_updates_index_before_unlink_and_handles_failure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            dest_dir = root / "dest"
            target_dir = root / "workshop_src"
            dest_dir.mkdir()
            target_dir.mkdir()
            real_webm = target_dir / "src.webm"
            real_webm.write_bytes(_FAKE_WEBM_BYTES)
            sym_webm = dest_dir / "SymLoop.webm"
            os.symlink(str(real_webm), str(sym_webm))
            wd.update_we_index(
                "314159",
                {
                    "we_type": "video",
                    "title": "SymLoop",
                    "item_dir": str(target_dir),
                    "media_path": str(real_webm),
                },
                data_dir=data_dir,
            )

            def fake_run(argv: list[str], **_kw):
                if argv[0].endswith("ffprobe"):
                    return _FakeCompletedProcess(
                        0, stdout=_ffprobe_json(width=3840, height=2160, codec_name="vp9")
                    )
                return _FakeCompletedProcess(0 if "libx264" in argv else 1)

            def fake_popen(argv: list[str], **_kw):
                return _FakeFFmpegPopen(
                    argv, lines=["out_time_us=5000000", "progress=end"], returncode=0
                )

            # Failure during index write preserves original .webm and removes orphan .mp4.
            with mock.patch.object(wd, "_atomic_write_json", side_effect=OSError("disk full")):
                fail_res = wd.handle_video_opt_batch(
                    {"dest_dir": str(dest_dir), "video_optimize": {"enabled": True}},
                    emit=lambda _e: None,
                    data_dir=data_dir,
                    which=lambda n: f"/usr/bin/{n}",
                    run_cmd=fake_run,
                    popen=fake_popen,
                )
            self.assertEqual(fail_res["failed"], 1)
            self.assertEqual(fail_res["optimized"], 0)
            self.assertTrue(sym_webm.is_symlink())
            self.assertFalse((dest_dir / "SymLoop.mp4").exists())
            self.assertTrue(any("disk full" in w for w in fail_res["warnings"]))
            self.assertEqual(wd.load_we_index(data_dir)["314159"]["media_path"], str(real_webm))

            # On success, symlink realpath matches index before unlink and updates index to .mp4.
            ok_res = wd.handle_video_opt_batch(
                {"dest_dir": str(dest_dir), "video_optimize": {"enabled": True}},
                emit=lambda _e: None,
                data_dir=data_dir,
                which=lambda n: f"/usr/bin/{n}",
                run_cmd=fake_run,
                popen=fake_popen,
            )
            self.assertEqual(ok_res["optimized"], 1)
            self.assertEqual(ok_res["failed"], 0)
            self.assertFalse(sym_webm.exists() or sym_webm.is_symlink())
            self.assertTrue((dest_dir / "SymLoop.mp4").exists())
            self.assertEqual(
                wd.load_we_index(data_dir)["314159"]["media_path"], str(dest_dir / "SymLoop.mp4")
            )

    def test_concurrent_json_updates_do_not_lose_entries(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp) / "data"
            worker_code = (
                "import sys; from pathlib import Path; "
                f"sys.path.insert(0, {str(SCRIPTS_DIR)!r}); "
                "import wallpaper_downloader as wd; "
                "data_dir = Path(sys.argv[1]); wid = sys.argv[2]; "
                "wd.update_we_index(wid, {'we_type': 'video', 'title': wid}, data_dir=data_dir); "
                "wd.save_we_properties(wid, {'scheme': wid}, data_dir=data_dir)"
            )
            wids = [str(900000 + i) for i in range(16)]
            procs = [
                subprocess.Popen([sys.executable, "-c", worker_code, str(data_dir), wid])
                for wid in wids
            ]
            for proc in procs:
                self.assertEqual(proc.wait(timeout=15), 0)
            idx = wd.load_we_index(data_dir)
            props = wd.load_we_properties(data_dir)
            self.assertEqual(set(idx.keys()), set(wids))
            self.assertEqual(set(props.keys()), set(wids))

    def test_next_missing_we_item_matches_resolve_we_project_root_precedence(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            configured_ws = root / "configured_ws"
            managed_ws = wd.steamcmd_download_root(data_dir) / "steamapps" / "workshop" / "content" / "431960"
            dest_dir = root / "dest"
            configured_ws.mkdir(parents=True)
            managed_ws.mkdir(parents=True)
            dest_dir.mkdir(parents=True)

            # Managed dir holds complete A -> B; configured dir holds incomplete B -> C (missing).
            managed_a = managed_ws / "100100"
            managed_a.mkdir()
            (managed_a / "project.json").write_text(
                json.dumps({"title": "Preset A", "type": "video", "dependency": "100200"}),
                encoding="utf-8",
            )
            managed_b = managed_ws / "100200"
            managed_b.mkdir()
            (managed_b / "project.json").write_text(
                json.dumps({"title": "Base B", "type": "video", "file": "b.mp4"}),
                encoding="utf-8",
            )
            (managed_b / "b.mp4").write_bytes(_FAKE_MP4_BYTES + b"MANAGED_B")

            configured_b = configured_ws / "100200"
            configured_b.mkdir()
            (configured_b / "project.json").write_text(
                json.dumps({"title": "Broken B", "type": "video", "dependency": "100300"}),
                encoding="utf-8",
            )

            self.assertIsNone(
                wd._next_missing_we_item("100100", str(configured_ws), data_dir=data_dir)
            )
            res = wd.handle_steam_download(
                {
                    "id": "100100",
                    "dest_dir": str(dest_dir),
                    "workshop_dir": str(configured_ws),
                    "mode": "auto",
                    "force": False,
                },
                emit=lambda _e: None,
                data_dir=data_dir,
                which=lambda _n: None,
                steam_running=True,
            )
            self.assertEqual(res["type"], "done")
            self.assertEqual(Path(res["path"]).read_bytes(), _FAKE_MP4_BYTES + b"MANAGED_B")

    def test_we_control_serializes_status_retry_and_stop_across_processes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "424242"
            scene_dir.mkdir(parents=True)
            (scene_dir / "project.json").write_text(
                json.dumps({"title": "Lock Scene", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            (scene_dir / "scene.json").write_text("{}", encoding="utf-8")
            assets_dir = root / "assets"
            assets_dir.mkdir()
            event_log = root / "events.log"
            active_sock = root / "paper.sock"
            sock_server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_server.bind(str(active_sock))
                worker_apply = (
                    "import json, sys, time; from pathlib import Path; "
                    f"sys.path.insert(0, {str(SCRIPTS_DIR)!r}); "
                    "import wallpaper_downloader as wd; "
                    "data_dir, ws_dir, sock, assets, log_path = sys.argv[1:6]\n"
                    "attempts = 0\n"
                    "class P:\n"
                    "  def __init__(self, rc, out='', err=''): self.returncode, self.stdout, self.stderr = rc, out, err\n"
                    "def log(tag):\n"
                    "  with open(log_path, 'a', encoding='utf-8') as f: f.write(tag + '\\n')\n"
                    "def run_cmd(argv, **_kw):\n"
                    "  global attempts\n"
                    "  if argv[1] == 'apply':\n"
                    "    attempts += 1\n"
                    "    if attempts == 1:\n"
                    "      log('apply_start')\n"
                    "      return P(1, err='changing renderer policy requires replace_all')\n"
                    "    log('apply_retry')\n"
                    "    return P(0)\n"
                    "  if argv[1] == 'status':\n"
                    "    log('status')\n"
                    "    time.sleep(0.15)\n"
                    "    return P(0, out=json.dumps({'result': {'assignments': []}}))\n"
                    "  return P(0)\n"
                    "res = wd.handle_we_control("
                    "{'command': 'apply', 'output': 'DP-1', 'workshop_id': '424242', 'workshop_dir': ws_dir}, "
                    "data_dir=Path(data_dir), which=lambda n: '/usr/bin/skwd-paper-v2' if n == 'skwd-paper-v2' else None, "
                    "run_cmd=run_cmd, socket_path=sock, assets_dir=assets)\n"
                    "assert res['applied'] is True, res"
                )
                worker_stop = (
                    "import sys, time; from pathlib import Path; "
                    f"sys.path.insert(0, {str(SCRIPTS_DIR)!r}); "
                    "import wallpaper_downloader as wd; "
                    "data_dir, sock, log_path = sys.argv[1:4]\n"
                    "class P:\n"
                    "  def __init__(self, rc): self.returncode, self.stdout, self.stderr = rc, '', ''\n"
                    "def run_cmd(argv, **_kw):\n"
                    "  with open(log_path, 'a', encoding='utf-8') as f: f.write('stop\\n')\n"
                    "  return P(0)\n"
                    "time.sleep(0.05)\n"
                    "res = wd.handle_we_control("
                    "{'command': 'stop', 'output': 'DP-2'}, "
                    "data_dir=Path(data_dir), which=lambda n: '/usr/bin/skwd-paper-v2' if n == 'skwd-paper-v2' else None, "
                    "run_cmd=run_cmd, socket_path=sock)\n"
                    "assert res['stopped'] is True, res"
                )
                p_apply = subprocess.Popen(
                    [sys.executable, "-c", worker_apply, str(data_dir), str(ws_dir), str(active_sock), str(assets_dir), str(event_log)]
                )
                p_stop = subprocess.Popen(
                    [sys.executable, "-c", worker_stop, str(data_dir), str(active_sock), str(event_log)]
                )
                self.assertEqual(p_apply.wait(timeout=15), 0)
                self.assertEqual(p_stop.wait(timeout=15), 0)
                events = event_log.read_text(encoding="utf-8").splitlines()
                self.assertIn(
                    events,
                    (
                        ["apply_start", "status", "apply_retry", "stop"],
                        ["stop", "apply_start", "status", "apply_retry"],
                    ),
                )
            finally:
                sock_server.close()

    def test_we_scene_opt_crud_and_cascade(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "3354366708"
            scene_dir.mkdir(parents=True)
            (scene_dir / "scene.pkg").write_bytes(b"x" * 2048)
            (scene_dir / "project.json").write_text(
                json.dumps({
                    "title": "Test Scene",
                    "type": "scene",
                    "file": "scene.pkg",
                    "general": {"properties": {"clock": {"type": "bool", "value": True}}},
                }),
                encoding="utf-8",
            )

            # Set per-scene override (fps=60, dim=2560, particles=False)
            saved = wd.handle_we_scene_opt_set(
                {
                    "id": "3354366708",
                    "overrides": {
                        "max_dimension": 2560,
                        "fps": 60,
                        "effect_preset": "unlimited",
                        "disable_particles": False,
                        "idle_seconds": 0,
                    },
                },
                data_dir=data_dir,
            )
            self.assertFalse(saved["reset"])
            self.assertEqual(saved["overrides"]["max_dimension"], 2560)
            self.assertEqual(saved["overrides"]["fps"], 60)

            # List reflects override, pkg size, and has_properties
            with mock.patch.object(wd, "_default_steam_roots", return_value=[]), \
                    mock.patch.object(wd, "_default_steam_vdf_paths", return_value=[]):
                listed = wd.handle_we_scene_opt_list(
                    {
                        "workshop_dir": str(ws_dir),
                        "scene_opt": {"max_dimension": 1920, "fps": 30, "effect_preset": "balanced", "idle_seconds": 60},
                    },
                    data_dir=data_dir,
                )
            self.assertEqual(listed["total"], 1)
            self.assertEqual(listed["custom_count"], 1)
            entry = listed["scenes"][0]
            self.assertTrue(entry["has_opt_override"])
            self.assertTrue(entry["has_properties"])
            self.assertEqual(entry["pkg_size_bytes"], 2048)
            self.assertEqual(entry["effective"]["max_dimension"], 2560)
            self.assertEqual(entry["effective"]["fps"], 60)

            # Power cap strictly caps per-scene overrides
            capped = wd.resolve_effective_scene_opt(
                {"max_dimension": 1920, "fps": 30, "effect_preset": "balanced", "idle_seconds": 60},
                entry["overrides"],
                {"max_dimension": 1280, "fps": 24, "effect_preset": "low", "disable_particles": True, "idle_seconds": 30},
            )
            self.assertEqual(capped["max_dimension"], 1280)
            self.assertEqual(capped["fps"], 24)
            self.assertEqual(capped["effect_preset"], "low")
            self.assertTrue(capped["disable_particles"])
            self.assertEqual(capped["idle_seconds"], 30)

            # Reset removes override cleanly
            reset_res = wd.handle_we_scene_opt_set({"id": "3354366708", "reset": True}, data_dir=data_dir)
            self.assertTrue(reset_res["reset"])
            self.assertEqual(wd.load_we_scene_opt(data_dir), {})

    def _make_fake_drm_card(
        self,
        root: Path,
        card_name: str,
        *,
        vendor_id: str,
        driver: str,
        boot_vga: bool = False,
        on_root_bus: bool = True,
    ) -> None:
        if on_root_bus:
            real_dev = root / "devices" / "pci0000:00" / f"0000:00:0{card_name[-1]}.0"
        else:
            real_dev = root / "devices" / "pci0000:00" / "0000:00:01.0" / f"0000:0{card_name[-1]}:00.0"
        real_dev.mkdir(parents=True, exist_ok=True)
        (real_dev / "vendor").write_text(f"{vendor_id}\n", encoding="utf-8")
        (real_dev / "boot_vga").write_text("1\n" if boot_vga else "0\n", encoding="utf-8")
        drv_dir = root / "drivers" / driver
        drv_dir.mkdir(parents=True, exist_ok=True)
        (real_dev / "driver").symlink_to(drv_dir)
        drm_dir = root / "drm"
        drm_dir.mkdir(parents=True, exist_ok=True)
        card_dir = drm_dir / card_name
        card_dir.mkdir(parents=True, exist_ok=True)
        (card_dir / "device").symlink_to(real_dev)

    def test_build_skwd_paper_env_modes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            icd_dir = root / "icd.d"
            dri_dir = root / "dri"
            icd_dir.mkdir()
            dri_dir.mkdir()
            intel_icd = icd_dir / "intel_icd.x86_64.json"
            intel_hasvk_icd = icd_dir / "intel_hasvk_icd.x86_64.json"
            nvidia_icd = icd_dir / "nvidia_icd.x86_64.json"
            radeon_icd = icd_dir / "radeon_icd.x86_64.json"
            lvp_icd = icd_dir / "lvp_icd.x86_64.json"
            for f in (intel_icd, intel_hasvk_icd, nvidia_icd, radeon_icd, lvp_icd):
                f.write_text("{}", encoding="utf-8")
            (dri_dir / "iHD_drv_video.so").write_text("", encoding="utf-8")
            (dri_dir / "radeonsi_drv_video.so").write_text("", encoding="utf-8")

            # 1) Hybrid Intel iGPU + NVIDIA dGPU
            self._make_fake_drm_card(root / "h_intel_nv", "card0", vendor_id="0x10de", driver="nvidia", on_root_bus=False)
            self._make_fake_drm_card(root / "h_intel_nv", "card1", vendor_id="0x8086", driver="i915", boot_vga=True, on_root_bus=True)
            base = {"PATH": "/usr/bin", "LIBVA_DRIVER_NAME": "nvidia"}
            env_igpu, fp_igpu = wd.build_skwd_paper_env(
                {"low_vram": True, "gpu_preference": "auto-igpu"},
                base_env=base,
                icd_dir=icd_dir,
                drm_root=root / "h_intel_nv" / "drm",
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertEqual(env_igpu["SKWD_PAPER_SCENE_MSAA"], "0")
            self.assertEqual(env_igpu["SKWD_PAPER_TEX_MIPS"], "0")
            expected_intel = f"{intel_icd}:{intel_hasvk_icd}"
            self.assertEqual(env_igpu["VK_ICD_FILENAMES"], expected_intel)
            self.assertEqual(env_igpu["VK_DRIVER_FILES"], expected_intel)
            self.assertEqual(env_igpu["SKWD_VK_DEVICE"], "integrated")
            self.assertEqual(env_igpu["LIBVA_DRIVER_NAME"], "iHD")

            # Intel Gen7-8 fallback to i965 when iHD is absent.
            dri_legacy = root / "dri_legacy"
            dri_legacy.mkdir()
            (dri_legacy / "i965_drv_video.so").write_text("", encoding="utf-8")
            env_legacy, _ = wd.build_skwd_paper_env(
                {"low_vram": False, "gpu_preference": "auto-igpu"},
                base_env=base,
                icd_dir=icd_dir,
                drm_root=root / "h_intel_nv" / "drm",
                dri_dirs=(dri_legacy,),
                arch="x86_64",
            )
            self.assertEqual(env_legacy["LIBVA_DRIVER_NAME"], "i965")

            # Discrete mode clears ICD overrides and conflicting iHD on NVIDIA dGPU.
            env_disc, fp_disc = wd.build_skwd_paper_env(
                {"low_vram": False, "gpu_preference": "discrete"},
                base_env={"VK_ICD_FILENAMES": str(intel_icd), "SKWD_PAPER_SCENE_MSAA": "0", "LIBVA_DRIVER_NAME": "iHD"},
                icd_dir=icd_dir,
                drm_root=root / "h_intel_nv" / "drm",
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertNotIn("SKWD_PAPER_SCENE_MSAA", env_disc)
            self.assertNotIn("SKWD_PAPER_TEX_MIPS", env_disc)
            self.assertNotIn("VK_ICD_FILENAMES", env_disc)
            self.assertNotIn("LIBVA_DRIVER_NAME", env_disc)
            self.assertEqual(env_disc["SKWD_VK_DEVICE"], "discrete")
            self.assertNotEqual(fp_igpu, fp_disc)

            # System mode leaves ICDs and LIBVA untouched and removes SKWD_VK_DEVICE.
            env_sys, _ = wd.build_skwd_paper_env(
                {"low_vram": False, "gpu_preference": "system"},
                base_env={"SKWD_VK_DEVICE": "integrated", "VK_ICD_FILENAMES": str(nvidia_icd), "LIBVA_DRIVER_NAME": "nvidia"},
                icd_dir=icd_dir,
                drm_root=root / "h_intel_nv" / "drm",
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertNotIn("SKWD_VK_DEVICE", env_sys)
            self.assertEqual(env_sys["VK_ICD_FILENAMES"], str(nvidia_icd))
            self.assertEqual(env_sys["LIBVA_DRIVER_NAME"], "nvidia")

            # 2) Hybrid AMD iGPU + NVIDIA dGPU (even with intel_icd.x86_64.json present!)
            self._make_fake_drm_card(root / "h_amd_nv", "card0", vendor_id="0x1002", driver="amdgpu", boot_vga=True, on_root_bus=True)
            self._make_fake_drm_card(root / "h_amd_nv", "card1", vendor_id="0x10de", driver="nvidia", on_root_bus=False)
            env_amd_nv, _ = wd.build_skwd_paper_env(
                {"low_vram": True, "gpu_preference": "auto-igpu"},
                base_env=base,
                icd_dir=icd_dir,
                drm_root=root / "h_amd_nv" / "drm",
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertEqual(env_amd_nv["VK_ICD_FILENAMES"], str(radeon_icd))
            self.assertEqual(env_amd_nv["VK_DRIVER_FILES"], str(radeon_icd))
            self.assertEqual(env_amd_nv["SKWD_VK_DEVICE"], "integrated")
            self.assertEqual(env_amd_nv["LIBVA_DRIVER_NAME"], "radeonsi")

            # 3) Single AMD desktop WITH intel_icd.x86_64.json on disk
            self._make_fake_drm_card(root / "single_amd", "card0", vendor_id="0x1002", driver="amdgpu", boot_vga=True, on_root_bus=False)
            env_s_amd, _ = wd.build_skwd_paper_env(
                {"low_vram": False, "gpu_preference": "auto-igpu"},
                base_env={"LIBVA_DRIVER_NAME": "nvidia"},
                icd_dir=icd_dir,
                drm_root=root / "single_amd" / "drm",
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertNotIn("VK_ICD_FILENAMES", env_s_amd)
            self.assertNotIn("SKWD_VK_DEVICE", env_s_amd)
            self.assertEqual(env_s_amd["LIBVA_DRIVER_NAME"], "radeonsi")

            # 4) Single NVIDIA desktop WITH intel_icd.x86_64.json on disk
            self._make_fake_drm_card(root / "single_nv", "card0", vendor_id="0x10de", driver="nvidia", boot_vga=True, on_root_bus=False)
            env_s_nv, _ = wd.build_skwd_paper_env(
                {"low_vram": False, "gpu_preference": "auto-igpu"},
                base_env={"LIBVA_DRIVER_NAME": "iHD"},
                icd_dir=icd_dir,
                drm_root=root / "single_nv" / "drm",
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertNotIn("VK_ICD_FILENAMES", env_s_nv)
            self.assertNotIn("SKWD_VK_DEVICE", env_s_nv)
            self.assertNotIn("LIBVA_DRIVER_NAME", env_s_nv)

            # 5) Hybrid Intel iGPU + AMD dGPU
            self._make_fake_drm_card(root / "h_intel_amd", "card0", vendor_id="0x8086", driver="xe", boot_vga=True, on_root_bus=True)
            self._make_fake_drm_card(root / "h_intel_amd", "card1", vendor_id="0x1002", driver="amdgpu", on_root_bus=False)
            gpus_ia = wd.discover_system_gpus(drm_root=root / "h_intel_amd" / "drm")
            self.assertEqual([(g["vendor"], g["role"]) for g in gpus_ia], [("intel", "integrated"), ("amd", "discrete")])
            env_ia, _ = wd.build_skwd_paper_env(
                {"low_vram": False, "gpu_preference": "auto-igpu"},
                base_env={},
                icd_dir=icd_dir,
                drm_root=root / "h_intel_amd" / "drm",
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertEqual(env_ia["VK_ICD_FILENAMES"], expected_intel)
            self.assertEqual(env_ia["SKWD_VK_DEVICE"], "integrated")

            # 6) Dual-AMD hybrid
            self._make_fake_drm_card(root / "h_dual_amd", "card0", vendor_id="0x1002", driver="amdgpu", boot_vga=False, on_root_bus=False)
            self._make_fake_drm_card(root / "h_dual_amd", "card1", vendor_id="0x1002", driver="amdgpu", boot_vga=True, on_root_bus=True)
            gpus_aa = wd.discover_system_gpus(drm_root=root / "h_dual_amd" / "drm")
            self.assertEqual([(g["card"], g["role"]) for g in gpus_aa], [("card0", "discrete"), ("card1", "integrated")])

            # 7) aarch64 / NixOS ICD directory filtering
            nix_icd = root / "nixos_icd"
            nix_icd.mkdir()
            arm_pan = nix_icd / "panfrost_icd.aarch64.json"
            x86_pan = nix_icd / "panfrost_icd.x86_64.json"
            i686_pan = nix_icd / "panfrost_icd.i686.json"
            for f in (arm_pan, x86_pan, i686_pan):
                f.write_text("{}", encoding="utf-8")
            icds_arm = wd.discover_vulkan_icds_for_vendors(["panfrost"], icd_dirs=(nix_icd,), arch="aarch64")
            self.assertEqual(icds_arm, [str(arm_pan)])

            # 8) describe_gpu_selection & handle_we_scene_opt_list include gpu_info
            desc = wd.describe_gpu_selection(
                "auto-igpu",
                drm_root=root / "h_amd_nv" / "drm",
                icd_dir=icd_dir,
                dri_dirs=(dri_dir,),
                arch="x86_64",
            )
            self.assertTrue(desc["is_hybrid"])
            self.assertIn("AMD (integrated)", desc["summary"])
            self.assertIn("NVIDIA (discrete)", desc["summary"])
            self.assertIn("VAAPI: radeonsi", desc["effective_mode"])

            res_list = wd.handle_we_scene_opt_list({"gpu_preference": "system"}, data_dir=root / "data")
            self.assertIn("gpu_info", res_list)
            self.assertIn("summary", res_list["gpu_info"])
            self.assertIn("effective_mode", res_list["gpu_info"])

    def test_we_control_reapply_active_merges_dual_monitor_scene_policies(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            for sid in ("111111", "222222"):
                sd = ws_dir / sid
                sd.mkdir(parents=True)
                (sd / "project.json").write_text(json.dumps({"title": f"S{sid}", "type": "scene", "file": "scene.json"}), encoding="utf-8")
            wd.save_we_scene_opt("111111", {"max_dimension": 2560, "fps": 60, "effect_preset": "unlimited", "idle_seconds": 120}, data_dir=data_dir)
            wd.save_we_scene_opt("222222", {"max_dimension": 1280, "fps": 24, "effect_preset": "low", "disable_particles": True, "idle_seconds": 30}, data_dir=data_dir)
            sock_path = root / "paper.sock"
            sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_srv.bind(str(sock_path))
                captured_manifest: dict[str, object] = {}
                captured_env: dict[str, str] = {}
                calls: list[list[str]] = []

                def fake_run(argv: list[str], **kwargs):
                    calls.append(argv)
                    if len(argv) > 1 and argv[1] == "stop":
                        sock_path.unlink(missing_ok=True)
                        return _FakeCompletedProcess(0)
                    if len(argv) > 1 and argv[1] == "status":
                        return _FakeCompletedProcess(0, stdout=json.dumps({
                            "result": {
                                "assignments": [
                                    {"outputs": ["HDMI-A-5"], "source": {"kind": "we", "path": str(ws_dir / "111111")}, "mute": True, "layer": "background"},
                                    {"outputs": ["eDP-1"], "source": {"kind": "we", "path": str(ws_dir / "222222")}, "mute": True, "layer": "background"},
                                ]
                            }
                        }))
                    if len(argv) > 1 and argv[1] == "apply":
                        captured_manifest.update(json.loads(kwargs["input"]))
                        if "env" in kwargs and isinstance(kwargs["env"], dict):
                            captured_env.update(kwargs["env"])
                    return _FakeCompletedProcess(0)

                with mock.patch.object(
                    wd,
                    "build_skwd_paper_env",
                    return_value=(
                        {
                            "SKWD_PAPER_SCENE_MSAA": "0",
                            "SKWD_PAPER_TEX_MIPS": "0",
                            "LIBVA_DRIVER_NAME": "iHD",
                        },
                        "fake-igpu-lowvram",
                    ),
                ):
                    res = wd.handle_we_control(
                        {
                            "command": "reapply_active",
                            "workshop_dir": str(ws_dir),
                            "scene_opt": {"max_dimension": 1920, "fps": 30, "effect_preset": "balanced", "idle_seconds": 60},
                            "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                        },
                        data_dir=data_dir,
                        which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                        run_cmd=fake_run,
                        socket_path=str(sock_path),
                        assets_dir="/tmp/assets",
                    )
                self.assertTrue(res["reapplied"])
                self.assertTrue(res["daemon_restarted"])
                self.assertTrue(captured_manifest["replace_all"])
                pol = captured_manifest["policy"]
                self.assertEqual(pol["output_fps"], {"HDMI-A-5": 60, "eDP-1": 24})
                self.assertEqual(pol["scene"]["max_dimension"], 1280)
                self.assertEqual(pol["scene"]["fps"], 24)
                self.assertEqual(pol["scene"]["max_effect_chains"], 4)
                self.assertEqual(pol["scene"]["max_effect_passes"], 12)
                self.assertTrue(pol["scene"]["disable_particles"])
                self.assertEqual(pol["idle_seconds"], 30)

                # Default "unlimited" must omit chain/pass caps so bloom/combine passes are never truncated.
                unlim_pol, _ = wd.merge_scene_policies(
                    [wd.resolve_effective_scene_opt({}, None, None)],
                    assets_dir="/tmp/assets",
                )
                self.assertNotIn("max_effect_chains", unlim_pol)
                self.assertNotIn("max_effect_passes", unlim_pol)
                self.assertEqual(captured_env.get("SKWD_PAPER_SCENE_MSAA"), "0")
                self.assertEqual(captured_env.get("SKWD_PAPER_TEX_MIPS"), "0")
                self.assertEqual(captured_env.get("LIBVA_DRIVER_NAME"), "iHD")
                self.assertTrue(any(len(c) > 1 and c[1] == "stop" for c in calls))
            finally:
                sock_srv.close()

    def test_video_bridge_prepare_and_cache_reuse(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            video = root / "sample.mp4"
            video.write_bytes(b"fake-video-data")
            ffmpeg_calls: list[list[str]] = []

            def fake_run(argv: list[str], **kwargs):
                ffmpeg_calls.append(argv)
                out_path = Path(argv[-1])
                out_path.write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res1 = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertEqual(res1["type"], "video_bridge")
            self.assertFalse(res1["cached"])
            self.assertTrue(Path(res1["bridge_path"]).is_file())
            self.assertEqual(wd._extract_video_bridge_id_from_stem(Path(res1["bridge_path"]).stem), res1["video_id"])
            self.assertEqual(len(ffmpeg_calls), 1)

            # Second call hits cache without re-running ffmpeg
            res2 = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertTrue(res2["cached"])
            self.assertEqual(res2["bridge_path"], res1["bridge_path"])
            self.assertEqual(len(ffmpeg_calls), 1)

    def test_video_bridge_session_path_uses_source_folder(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            session_path = Path(res["session_path"])
            self.assertEqual(session_path.parent, wallpapers)
            self.assertTrue(session_path.name.startswith(video.name + " [vid-"))
            self.assertTrue(session_path.is_file())
            self.assertEqual(session_path.read_bytes(), Path(res["bridge_path"]).read_bytes())
            self.assertEqual(res["master_bridge_dir"], str(data_dir / "video-bridges"))
            self.assertTrue(res["session_path_is_alias"])

            cached = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertTrue(cached["cached"])
            self.assertEqual(cached["session_path"], res["session_path"])

            resolved = wd.handle_video_bridge_resolve(
                {"video_id": res["video_id"]},
                data_dir=data_dir,
            )
            self.assertEqual(resolved["bridge_path"], res["bridge_path"])
            self.assertEqual(resolved["session_path"], res["session_path"])
            self.assertTrue(resolved["poster_available"])

            listing = wd.handle_list_static_wallpapers(
                {"folder": str(wallpapers), "recursive": True}
            )
            self.assertEqual(listing["count"], 0)

    def test_video_bridge_resolve_requires_existing_poster(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            Path(res["bridge_path"]).unlink()

            resolved = wd.handle_video_bridge_resolve(
                {"video_id": res["video_id"]},
                data_dir=data_dir,
            )
            self.assertFalse(resolved["poster_available"])
            self.assertEqual(resolved["session_path"], "")

    def test_video_bridge_cleanup_preserves_inactive_aliases(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video_a = wallpapers / "a.mp4"
            video_b = wallpapers / "b.mp4"
            video_a.write_bytes(b"a")
            video_b.write_bytes(b"b")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res_a = wd.prepare_video_bridge(
                str(video_a), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            res_b = wd.prepare_video_bridge(
                str(video_b), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertTrue(Path(res_a["session_path"]).is_file())
            self.assertTrue(Path(res_b["session_path"]).is_file())
            self.assertTrue(res_a["session_identity"])

            cleaned = wd.cleanup_video_bridge_aliases(
                [res_b["session_path"]],
                data_dir=data_dir,
            )
            self.assertEqual(cleaned["removed"], [])
            self.assertIn(res_a["session_path"], cleaned["skipped"])
            self.assertTrue(Path(res_a["session_path"]).is_file())
            self.assertTrue(Path(res_b["session_path"]).is_file())

    def test_video_bridge_cleanup_preserves_replaced_and_active_aliases(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            alias = Path(res["session_path"])
            alias.unlink()
            alias.write_text("user replacement", encoding="utf-8")

            cleaned = wd.cleanup_video_bridge_aliases(
                ["/some/other/active/wallpaper.jpg"],
                data_dir=data_dir,
            )
            self.assertEqual(cleaned["removed"], [])
            self.assertEqual(alias.read_text(encoding="utf-8"), "user replacement")

            video_b = wallpapers / "b.mp4"
            video_b.write_bytes(b"b")
            res_b = wd.prepare_video_bridge(
                str(video_b), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertTrue(Path(res_b["session_path"]).is_file())

            empty = wd.cleanup_video_bridge_aliases([], data_dir=data_dir)
            self.assertEqual(empty["removed"], [])
            self.assertTrue(alias.is_file())
            self.assertTrue(Path(res_b["session_path"]).is_file())

    def test_video_bridge_session_path_preserves_dangling_symlink(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            alias = Path(res["session_path"])
            alias.unlink()
            alias.symlink_to(root / "missing-target.jpg")

            again = wd.prepare_video_bridge(
                str(video), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertTrue(alias.is_symlink())
            self.assertFalse(alias.exists())
            self.assertTrue(again["session_path_is_alias"])
            self.assertNotEqual(again["session_path"], str(alias))
            self.assertTrue(Path(again["session_path"]).is_file())

    def test_video_bridge_cleanup_preserves_in_place_modified_alias(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            alias = Path(res["session_path"])
            alias.unlink()
            alias.write_bytes(Path(res["bridge_path"]).read_bytes())
            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            entry["session_identity"] = wd._file_identity(alias)
            entry["session_content_hash"] = wd._file_sha256(alias)
            wd.save_video_bridge_entry(res["video_id"], entry, data_dir=data_dir)

            inode = alias.stat().st_ino
            with alias.open("ab") as handle:
                handle.write(b"user edit")
            self.assertEqual(alias.stat().st_ino, inode)

            cleaned = wd.cleanup_video_bridge_aliases(
                ["/some/other/active/wallpaper.jpg"],
                data_dir=data_dir,
            )
            self.assertEqual(cleaned["removed"], [])
            self.assertTrue(alias.is_file())
            self.assertTrue(alias.read_bytes().endswith(b"user edit"))

            alias.unlink()
            alias.write_bytes(Path(res["bridge_path"]).read_bytes())
            replaced = wd.cleanup_video_bridge_aliases(
                ["/some/other/active/wallpaper.jpg"],
                data_dir=data_dir,
            )
            self.assertEqual(replaced["removed"], [])
            self.assertTrue(alias.is_file())

    def test_video_bridge_resolve_persists_created_alias(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video), data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            alias = Path(res["session_path"])
            alias.unlink()
            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            entry.pop("session_path", None)
            entry.pop("session_identity", None)
            entry.pop("session_content_hash", None)
            index[res["video_id"]] = entry
            wd.video_bridge_index_path(data_dir).write_text(json.dumps(index), encoding="utf-8")

            first = wd.handle_video_bridge_resolve(
                {"video_id": res["video_id"]},
                data_dir=data_dir,
            )
            self.assertTrue(first["session_path_is_alias"])
            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]
            self.assertEqual(stored["session_path"], first["session_path"])
            self.assertTrue(stored["session_identity"])
            self.assertTrue(stored["session_content_hash"])

            second = wd.handle_video_bridge_resolve(
                {"video_id": res["video_id"]},
                data_dir=data_dir,
            )
            self.assertEqual(second["session_path"], first["session_path"])
            self.assertTrue(second["session_path_is_alias"])

    def test_video_bridge_resolve_reports_legacy_alias_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            legacy_dir = wallpapers / wd.VIDEO_BRIDGE_SESSION_DIR
            legacy_dir.symlink_to(data_dir / "video-bridges", target_is_directory=True)
            legacy_path = legacy_dir / Path(res["bridge_path"]).name

            resolved = wd.handle_video_bridge_resolve(
                {"video_id": res["video_id"]},
                data_dir=data_dir,
            )
            self.assertEqual(resolved["legacy_session_path"], str(legacy_path))

    def test_video_bridge_session_path_never_replaces_user_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            video.write_bytes(b"video")
            video_id = wd.hashlib.sha256(str(video.resolve()).encode("utf-8")).hexdigest()[:12]
            user_path = wallpapers / f"{video.name} [vid-{video_id}].jpg"
            user_path.write_text("user data", encoding="utf-8")

            def fake_run(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            res = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertTrue(res["session_path_is_alias"])
            self.assertNotEqual(res["session_path"], str(user_path))
            self.assertTrue(Path(res["session_path"]).name.endswith(f" [vid-{video_id}].jpg"))
            self.assertEqual(user_path.read_text(encoding="utf-8"), "user data")

    def test_we_control_apply_video_mixed_with_we_scene(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "3354366708"
            scene_dir.mkdir(parents=True)
            (scene_dir / "project.json").write_text(json.dumps({"title": "Scene", "type": "scene", "file": "scene.json"}), encoding="utf-8")
            video = root / "clip.mp4"
            video.write_bytes(b"video")

            def fake_ffmpeg(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0jpg")
                return _FakeCompletedProcess(0)

            bridge = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_ffmpeg,
            )
            sock_path = root / "paper.sock"
            sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            extra_socks: list[socket.socket] = []
            try:
                sock_srv.bind(str(sock_path))
                manifests: list[dict[str, object]] = []
                envs: list[dict[str, str]] = []
                attempts = 0

                def fake_run(argv: list[str], **kwargs):
                    nonlocal attempts
                    if len(argv) > 1 and argv[1] == "stop":
                        sock_path.unlink(missing_ok=True)
                        return _FakeCompletedProcess(0)
                    if len(argv) > 1 and argv[1] == "status":
                        return _FakeCompletedProcess(0, stdout=json.dumps({
                            "result": {
                                "assignments": [
                                    {"outputs": ["HDMI-A-5"], "source": {"kind": "we", "path": str(scene_dir)}, "mute": True, "layer": "background"},
                                ]
                            }
                        }))
                    if len(argv) > 1 and argv[1] == "apply":
                        attempts += 1
                        manifests.append(json.loads(kwargs["input"]))
                        if "env" in kwargs:
                            envs.append(dict(kwargs["env"]))
                        if not sock_path.exists():
                            restarted_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                            restarted_srv.bind(str(sock_path))
                            extra_socks.append(restarted_srv)
                        if attempts == 1:
                            return _FakeCompletedProcess(1, stderr="changing renderer policy requires replace_all")
                    return _FakeCompletedProcess(0)

                with mock.patch.object(
                    wd,
                    "build_skwd_paper_env",
                    return_value=(
                        {
                            "SKWD_PAPER_SCENE_MSAA": "0",
                            "SKWD_PAPER_TEX_MIPS": "0",
                            "LIBVA_DRIVER_NAME": "iHD",
                        },
                        "fake-igpu-lowvram",
                    ),
                ):
                    res = wd.handle_we_control(
                        {
                            "command": "apply_video",
                            "output": "eDP-1",
                            "video_id": bridge["video_id"],
                            "workshop_dir": str(ws_dir),
                            "layer": "background",
                            "mute": True,
                            "max_fps": 30,
                            "idle_seconds": 60,
                            "overview_live_blur": False,
                            "surface_namespace": "skwd-paper",
                            "surface_blur": 24,
                            "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                        },
                        data_dir=data_dir,
                        which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                        run_cmd=fake_run,
                        socket_path=str(sock_path),
                        assets_dir="/tmp/assets",
                    )
                self.assertTrue(res["applied"])
                self.assertEqual(res["kind"], "video")
                final_m = manifests[-1]
                self.assertTrue(final_m["replace_all"])
                self.assertEqual(len(final_m["assignments"]), 2)
                self.assertEqual(final_m["policy"]["surface"], {"namespace": "skwd-paper", "blur": 0, "dim": 0})
                self.assertEqual(final_m["policy"]["output_fps"]["eDP-1"], 30)
                self.assertEqual(final_m["policy"]["scene"]["assets_dir"], "/tmp/assets")
                self.assertEqual(envs[-1]["LIBVA_DRIVER_NAME"], "iHD")
            finally:
                for extra_srv in extra_socks:
                    extra_srv.close()
                sock_srv.close()

    def test_list_static_wallpapers_excludes_videos_and_bridges(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "alpine.jpg").write_bytes(b"img")
            (root / "sunset.webp").write_bytes(b"img")
            (root / "clip.mp4").write_bytes(b"vid")
            (root / "we-3354366708.png").write_bytes(b"bridge")
            (root / "Anime [we-3135696887].jpg").write_bytes(b"bridge")
            (root / "Loop [vid-abcdef123456].jpg").write_bytes(b"bridge")
            (root / ".hidden.png").write_bytes(b"hidden")
            sub = root / "sub"
            sub.mkdir()
            (sub / "forest.png").write_bytes(b"img")
            (sub / "subclip.webm").write_bytes(b"vid")

            res_flat = wd.handle_list_static_wallpapers({"folder": str(root), "recursive": False})
            self.assertEqual(res_flat["count"], 2)
            self.assertEqual(
                [Path(p).name for p in res_flat["files"]],
                ["alpine.jpg", "sunset.webp"],
            )
            self.assertEqual(
                [(Path(e["path"]).name, e["is_static"]) for e in res_flat["entries"]],
                [
                    ("alpine.jpg", True),
                    ("Anime [we-3135696887].jpg", False),
                    ("clip.mp4", False),
                    ("Loop [vid-abcdef123456].jpg", False),
                    ("sunset.webp", True),
                    ("we-3354366708.png", False),
                ],
            )

            res_rec = wd.handle_list_static_wallpapers({"folder": str(root), "recursive": True})
            self.assertEqual(res_rec["count"], 3)
            self.assertEqual(
                [Path(p).name for p in res_rec["files"]],
                ["alpine.jpg", "forest.png", "sunset.webp"],
            )
            self.assertEqual(len(res_rec["entries"]), 8)

    def test_we_control_aborts_restart_when_status_fails_on_env_change(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "3354366708"
            scene_dir.mkdir(parents=True)
            (scene_dir / "project.json").write_text(
                json.dumps({"title": "Scene", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            video = root / "clip.mp4"
            video.write_bytes(b"video")

            def fake_ffmpeg(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0jpg")
                return _FakeCompletedProcess(0)

            bridge = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_ffmpeg,
            )
            sock_path = root / "paper.sock"
            for cmd_name, extra in (
                ("apply", {"workshop_id": "3354366708", "workshop_dir": str(ws_dir)}),
                ("apply_video", {"video_id": bridge["video_id"], "workshop_dir": str(ws_dir)}),
            ):
                sock_path.unlink(missing_ok=True)
                sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                try:
                    sock_srv.bind(str(sock_path))
                    wd._save_skwd_paper_env_fingerprint("old-fp", data_dir=data_dir)
                    fail_calls: list[list[str]] = []

                    def fake_fail_run(argv: list[str], **kwargs):
                        fail_calls.append(argv)
                        if len(argv) > 1 and argv[1] == "status":
                            return _FakeCompletedProcess(1, stderr="timeout")
                        return _FakeCompletedProcess(0)

                    with mock.patch.object(
                        wd,
                        "build_skwd_paper_env",
                        return_value=({"SKWD_PAPER_SCENE_MSAA": "0"}, "new-fp"),
                    ):
                        res = wd.handle_we_control(
                            {
                                "command": cmd_name,
                                "output": "eDP-1",
                                "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                                **extra,
                            },
                            data_dir=data_dir,
                            which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                            run_cmd=fake_fail_run,
                            socket_path=str(sock_path),
                            assets_dir="/tmp/assets",
                        )
                    self.assertEqual(res["type"], "error")
                    self.assertEqual(res["code"], "skwd_paper_status_failed")
                    self.assertFalse(any(len(c) > 1 and c[1] in ("stop", "apply") for c in fail_calls))

                    empty_calls: list[list[str]] = []

                    def fake_empty_run(argv: list[str], **kwargs):
                        empty_calls.append(argv)
                        if len(argv) > 1 and argv[1] == "stop":
                            sock_path.unlink(missing_ok=True)
                            return _FakeCompletedProcess(0)
                        if len(argv) > 1 and argv[1] == "status":
                            return _FakeCompletedProcess(0, stdout=json.dumps({"result": {"assignments": []}}))
                        return _FakeCompletedProcess(0)

                    with mock.patch.object(
                        wd,
                        "build_skwd_paper_env",
                        return_value=({"SKWD_PAPER_SCENE_MSAA": "0"}, "new-fp"),
                    ):
                        res_ok = wd.handle_we_control(
                            {
                                "command": cmd_name,
                                "output": "eDP-1",
                                "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                                **extra,
                            },
                            data_dir=data_dir,
                            which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                            run_cmd=fake_empty_run,
                            socket_path=str(sock_path),
                            assets_dir="/tmp/assets",
                        )
                    self.assertEqual(res_ok["type"], "done")
                    self.assertTrue(res_ok["daemon_restarted"])
                    self.assertTrue(any(len(c) > 1 and c[1] == "stop" for c in empty_calls))
                    self.assertTrue(any(len(c) > 1 and c[1] == "apply" for c in empty_calls))
                finally:
                    sock_srv.close()

    def test_we_control_reapply_active_clears_reset_properties(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            ws_dir.mkdir(parents=True)
            data_dir.mkdir(parents=True)
            (data_dir / "we-properties.json").write_text(
                json.dumps({"222222": {"speed": 0.5}}),
                encoding="utf-8",
            )
            sock_path = root / "paper.sock"
            sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_srv.bind(str(sock_path))
                captured_manifest: dict[str, object] = {}

                def fake_run(argv: list[str], **kwargs):
                    if len(argv) > 1 and argv[1] == "status":
                        return _FakeCompletedProcess(
                            0,
                            stdout=json.dumps(
                                {
                                    "result": {
                                        "assignments": [
                                            {
                                                "outputs": ["HDMI-A-5"],
                                                "source": {
                                                    "kind": "we",
                                                    "path": str(ws_dir / "111111"),
                                                    "properties": {"speed": 2},
                                                },
                                                "mute": True,
                                                "layer": "background",
                                            },
                                            {
                                                "outputs": ["eDP-1"],
                                                "source": {
                                                    "kind": "we",
                                                    "path": str(ws_dir / "222222"),
                                                    "properties": {"speed": 1},
                                                },
                                                "mute": True,
                                                "layer": "background",
                                            },
                                        ]
                                    }
                                }
                            ),
                        )
                    if len(argv) > 1 and argv[1] == "apply":
                        captured_manifest.update(json.loads(kwargs["input"]))
                    return _FakeCompletedProcess(0)

                res = wd.handle_we_control(
                    {"command": "reapply_active", "workshop_dir": str(ws_dir)},
                    data_dir=data_dir,
                    which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                    run_cmd=fake_run,
                    socket_path=str(sock_path),
                    assets_dir="/tmp/assets",
                )
                self.assertTrue(res["reapplied"])
                assignments = captured_manifest["assignments"]
                self.assertNotIn("properties", assignments[0]["source"])
                self.assertEqual(assignments[1]["source"]["properties"], {"speed": 0.5})
            finally:
                sock_srv.close()

    def test_video_bridge_resolve_and_missing_skwd_paper_fallback_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            video = root / "clip.mp4"
            video.write_bytes(b"video")

            def fake_ffmpeg(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0jpg")
                return _FakeCompletedProcess(0)

            bridge = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_ffmpeg,
            )
            resolved = wd.handle_video_bridge_resolve(
                {"video_id": bridge["video_id"]},
                data_dir=data_dir,
            )
            self.assertEqual(resolved["type"], "video_bridge_resolved")
            self.assertEqual(resolved["video_path"], str(video.resolve()))

            with self.assertRaises(wd.DownloaderError):
                wd.handle_video_bridge_resolve({"video_id": "deadbeef1234"}, data_dir=data_dir)

            res = wd.handle_we_control(
                {"command": "apply_video", "output": "eDP-1", "video_id": bridge["video_id"]},
                data_dir=data_dir,
                which=lambda _: None,
            )
            self.assertEqual(res["type"], "error")
            self.assertEqual(res["code"], "skwd_paper_missing")
            self.assertEqual(res["video_path"], str(video.resolve()))

    def test_we_control_restart_failure_preserves_fingerprint_and_retries(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "3354366708"
            scene_dir.mkdir(parents=True)
            (scene_dir / "project.json").write_text(
                json.dumps({"title": "Scene", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            video = root / "clip.mp4"
            video.write_bytes(b"video")

            def fake_ffmpeg(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0jpg")
                return _FakeCompletedProcess(0)

            bridge = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_ffmpeg,
            )
            sock_path = root / "paper.sock"
            status_payload = json.dumps({
                "result": {
                    "assignments": [
                        {
                            "outputs": ["HDMI-A-5"],
                            "source": {"kind": "we", "path": str(scene_dir)},
                            "mute": True,
                            "layer": "background",
                        }
                    ]
                }
            })

            for cmd_name, extra in (
                ("apply", {"output": "eDP-1", "workshop_id": "3354366708", "workshop_dir": str(ws_dir)}),
                ("apply_video", {"output": "eDP-1", "video_id": bridge["video_id"], "workshop_dir": str(ws_dir)}),
                ("reapply_active", {"workshop_dir": str(ws_dir)}),
            ):
                sock_path.unlink(missing_ok=True)
                sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                try:
                    sock_srv.bind(str(sock_path))
                    wd._save_skwd_paper_env_fingerprint("old-fp", data_dir=data_dir)
                    fail_calls: list[list[str]] = []

                    def fake_stop_fail(argv: list[str], **kwargs):
                        fail_calls.append(argv)
                        if len(argv) > 1 and argv[1] == "status":
                            return _FakeCompletedProcess(0, stdout=status_payload)
                        if len(argv) > 1 and argv[1] == "stop":
                            return _FakeCompletedProcess(1, stderr="busy")
                        return _FakeCompletedProcess(0)

                    with (
                        mock.patch.object(
                            wd,
                            "build_skwd_paper_env",
                            return_value=({"SKWD_PAPER_SCENE_MSAA": "0"}, "new-fp"),
                        ),
                        mock.patch.object(wd.time, "sleep", return_value=None),
                    ):
                        res_fail = wd.handle_we_control(
                            {
                                "command": cmd_name,
                                "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                                **extra,
                            },
                            data_dir=data_dir,
                            which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                            run_cmd=fake_stop_fail,
                            socket_path=str(sock_path),
                            assets_dir="/tmp/assets",
                        )
                    self.assertEqual(res_fail["type"], "error")
                    self.assertEqual(res_fail["code"], "skwd_paper_restart_failed")
                    self.assertFalse(any(len(c) > 1 and c[1] == "apply" for c in fail_calls))
                    self.assertEqual(wd._load_skwd_paper_env_fingerprint(data_dir), "old-fp")

                    retry_calls: list[list[str]] = []

                    def fake_stop_ok(argv: list[str], **kwargs):
                        retry_calls.append(argv)
                        if len(argv) > 1 and argv[1] == "status":
                            return _FakeCompletedProcess(0, stdout=status_payload)
                        if len(argv) > 1 and argv[1] == "stop":
                            sock_path.unlink(missing_ok=True)
                            return _FakeCompletedProcess(0)
                        return _FakeCompletedProcess(0)

                    with (
                        mock.patch.object(
                            wd,
                            "build_skwd_paper_env",
                            return_value=({"SKWD_PAPER_SCENE_MSAA": "0"}, "new-fp"),
                        ),
                        mock.patch.object(wd.time, "sleep", return_value=None),
                    ):
                        res_ok = wd.handle_we_control(
                            {
                                "command": cmd_name,
                                "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                                **extra,
                            },
                            data_dir=data_dir,
                            which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                            run_cmd=fake_stop_ok,
                            socket_path=str(sock_path),
                            assets_dir="/tmp/assets",
                        )
                    self.assertEqual(res_ok["type"], "done")
                    self.assertTrue(res_ok["daemon_restarted"])
                    self.assertTrue(any(len(c) > 1 and c[1] == "stop" for c in retry_calls))
                    self.assertTrue(any(len(c) > 1 and c[1] == "apply" for c in retry_calls))
                    self.assertEqual(wd._load_skwd_paper_env_fingerprint(data_dir), "new-fp")
                finally:
                    sock_srv.close()

    def test_we_control_reapply_active_merges_video_idle_consistently(self) -> None:
        self.assertEqual(wd._merge_idle_seconds(None, 45), 45)
        self.assertEqual(wd._merge_idle_seconds(None, 0), 0)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "3354366708"
            scene_dir.mkdir(parents=True)
            (scene_dir / "project.json").write_text(
                json.dumps({"title": "Scene", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            video = root / "clip.mp4"
            video.write_bytes(b"video")
            sock_path = root / "paper.sock"
            sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock_srv.bind(str(sock_path))
                cases = (
                    (0, 30, True, 30),
                    (120, 30, True, 30),
                    (120, 0, True, 120),
                    (0, 0, True, 0),
                    (120, 30, False, 120),
                )
                for scene_idle, video_idle, include_video, expected in cases:
                    with self.subTest(
                        scene_idle=scene_idle,
                        video_idle=video_idle,
                        include_video=include_video,
                    ):
                        assignments = [
                            {
                                "outputs": ["HDMI-A-5"],
                                "source": {"kind": "we", "path": str(scene_dir)},
                                "mute": True,
                                "layer": "background",
                            }
                        ]
                        if include_video:
                            assignments.append(
                                {
                                    "outputs": ["eDP-1"],
                                    "source": {"kind": "video", "path": str(video)},
                                    "mute": True,
                                    "layer": "background",
                                }
                            )
                        captured_manifest: dict[str, object] = {}

                        def fake_run(argv: list[str], **kwargs):
                            if len(argv) > 1 and argv[1] == "status":
                                return _FakeCompletedProcess(
                                    0, stdout=json.dumps({"result": {"assignments": assignments}})
                                )
                            if len(argv) > 1 and argv[1] == "apply":
                                captured_manifest.update(json.loads(kwargs["input"]))
                            return _FakeCompletedProcess(0)

                        res = wd.handle_we_control(
                            {
                                "command": "reapply_active",
                                "workshop_dir": str(ws_dir),
                                "scene_opt": {
                                    "max_dimension": 1920,
                                    "fps": 30,
                                    "effect_preset": "unlimited",
                                    "idle_seconds": scene_idle,
                                },
                                "video_idle_seconds": video_idle,
                            },
                            data_dir=data_dir,
                            which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                            run_cmd=fake_run,
                            socket_path=str(sock_path),
                            assets_dir="/tmp/assets",
                        )
                        self.assertTrue(res["reapplied"])
                        self.assertEqual(captured_manifest["policy"]["idle_seconds"], expected)
            finally:
                sock_srv.close()

    def test_we_control_post_restart_apply_failure_restores_other_monitors(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "3354366708"
            scene_dir.mkdir(parents=True)
            (scene_dir / "project.json").write_text(
                json.dumps({"title": "Scene", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            video = root / "clip.mp4"
            video.write_bytes(b"video")

            def fake_ffmpeg(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0jpg")
                return _FakeCompletedProcess(0)

            bridge = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_ffmpeg,
            )
            sock_path = root / "paper.sock"
            status_payload = json.dumps({
                "result": {
                    "assignments": [
                        {
                            "outputs": ["HDMI-A-5"],
                            "source": {"kind": "we", "path": str(scene_dir)},
                            "mute": True,
                            "layer": "background",
                        }
                    ]
                }
            })

            for cmd_name, extra in (
                ("apply_video", {"output": "eDP-1", "video_id": bridge["video_id"], "workshop_dir": str(ws_dir), "max_fps": 30}),
                ("apply", {"output": "eDP-1", "workshop_id": "3354366708", "workshop_dir": str(ws_dir), "scene_opt": {"max_dimension": 1920, "fps": 30, "effect_preset": "unlimited", "idle_seconds": 0}}),
            ):
                with self.subTest(cmd_name=cmd_name):
                    sock_path.unlink(missing_ok=True)
                    sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                    try:
                        sock_srv.bind(str(sock_path))
                        wd._save_skwd_paper_env_fingerprint("old-fp", data_dir=data_dir)
                        apply_manifests: list[dict[str, object]] = []

                        def fake_run(argv: list[str], **kwargs):
                            if len(argv) > 1 and argv[1] == "status":
                                return _FakeCompletedProcess(0, stdout=status_payload)
                            if len(argv) > 1 and argv[1] == "stop":
                                sock_path.unlink(missing_ok=True)
                                return _FakeCompletedProcess(0)
                            if len(argv) > 1 and argv[1] == "apply":
                                manifest = json.loads(kwargs["input"])
                                apply_manifests.append(manifest)
                                if len(apply_manifests) == 1:
                                    return _FakeCompletedProcess(1, stderr="target failed")
                                return _FakeCompletedProcess(0)
                            return _FakeCompletedProcess(0)

                        with mock.patch.object(
                            wd,
                            "build_skwd_paper_env",
                            return_value=({"SKWD_PAPER_SCENE_MSAA": "0"}, "new-fp"),
                        ):
                            res = wd.handle_we_control(
                                {
                                    "command": cmd_name,
                                    "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                                    **extra,
                                },
                                data_dir=data_dir,
                                which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                                run_cmd=fake_run,
                                socket_path=str(sock_path),
                                assets_dir="/tmp/assets",
                            )
                        self.assertEqual(res["type"], "error")
                        self.assertEqual(res["code"], "skwd_paper_apply_failed")
                        self.assertTrue(res["daemon_restarted"])
                        self.assertTrue(res["other_outputs_restored"])
                        self.assertEqual(res["preserved_outputs"], ["HDMI-A-5"])
                        self.assertEqual(len(apply_manifests), 2)
                        rollback = apply_manifests[1]
                        self.assertTrue(rollback["replace_all"])
                        self.assertEqual(len(rollback["assignments"]), 1)
                        self.assertEqual(rollback["assignments"][0]["outputs"], ["HDMI-A-5"])
                        out_fps = (rollback.get("policy") or {}).get("output_fps") or {}
                        self.assertNotIn("eDP-1", out_fps)
                    finally:
                        sock_srv.close()

    def test_we_control_post_restart_apply_exception_restores_other_monitors(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            ws_dir = root / "workshop"
            scene_dir = ws_dir / "3354366708"
            scene_dir.mkdir(parents=True)
            (scene_dir / "project.json").write_text(
                json.dumps({"title": "Scene", "type": "scene", "file": "scene.json"}),
                encoding="utf-8",
            )
            video = root / "clip.mp4"
            video.write_bytes(b"video")

            def fake_ffmpeg(argv: list[str], **kwargs):
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0jpg")
                return _FakeCompletedProcess(0)

            bridge = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda n: "/usr/bin/ffmpeg" if n == "ffmpeg" else None,
                run_cmd=fake_ffmpeg,
            )
            sock_path = root / "paper.sock"
            status_payload = json.dumps({
                "result": {
                    "assignments": [
                        {
                            "outputs": ["HDMI-A-5"],
                            "source": {"kind": "we", "path": str(scene_dir)},
                            "mute": True,
                            "layer": "background",
                        }
                    ]
                }
            })

            for cmd_name, extra, exc_factory in (
                (
                    "apply_video",
                    {"output": "eDP-1", "video_id": bridge["video_id"], "workshop_dir": str(ws_dir), "max_fps": 30},
                    lambda: subprocess.TimeoutExpired(cmd=["skwd-paper-v2", "apply"], timeout=20),
                ),
                (
                    "apply",
                    {"output": "eDP-1", "workshop_id": "3354366708", "workshop_dir": str(ws_dir), "scene_opt": {"max_dimension": 1920, "fps": 30, "effect_preset": "unlimited", "idle_seconds": 0}},
                    lambda: OSError("spawn failed"),
                ),
            ):
                with self.subTest(cmd_name=cmd_name):
                    sock_path.unlink(missing_ok=True)
                    sock_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                    try:
                        sock_srv.bind(str(sock_path))
                        wd._save_skwd_paper_env_fingerprint("old-fp", data_dir=data_dir)
                        apply_manifests: list[dict[str, object]] = []

                        def fake_run(argv: list[str], **kwargs):
                            if len(argv) > 1 and argv[1] == "status":
                                return _FakeCompletedProcess(0, stdout=status_payload)
                            if len(argv) > 1 and argv[1] == "stop":
                                sock_path.unlink(missing_ok=True)
                                return _FakeCompletedProcess(0)
                            if len(argv) > 1 and argv[1] == "apply":
                                manifest = json.loads(kwargs["input"])
                                apply_manifests.append(manifest)
                                if len(apply_manifests) == 1:
                                    raise exc_factory()
                                return _FakeCompletedProcess(0)
                            return _FakeCompletedProcess(0)

                        with mock.patch.object(
                            wd,
                            "build_skwd_paper_env",
                            return_value=({"SKWD_PAPER_SCENE_MSAA": "0"}, "new-fp"),
                        ):
                            res = wd.handle_we_control(
                                {
                                    "command": cmd_name,
                                    "daemon_env": {"low_vram": True, "gpu_preference": "auto-igpu"},
                                    **extra,
                                },
                                data_dir=data_dir,
                                which=lambda n: "/usr/bin/skwd-paper-v2" if n == "skwd-paper-v2" else None,
                                run_cmd=fake_run,
                                socket_path=str(sock_path),
                                assets_dir="/tmp/assets",
                            )
                        self.assertEqual(res["type"], "error")
                        self.assertEqual(res["code"], "skwd_paper_apply_failed")
                        self.assertTrue(res["daemon_restarted"])
                        self.assertTrue(res["other_outputs_restored"])
                        self.assertEqual(res["preserved_outputs"], ["HDMI-A-5"])
                        self.assertEqual(len(apply_manifests), 2)
                        rollback = apply_manifests[1]
                        self.assertTrue(rollback["replace_all"])
                        self.assertEqual(len(rollback["assignments"]), 1)
                        self.assertEqual(rollback["assignments"][0]["outputs"], ["HDMI-A-5"])
                        out_fps = (rollback.get("policy") or {}).get("output_fps") or {}
                        self.assertNotIn("eDP-1", out_fps)
                    finally:
                        sock_srv.close()

    def _prepare_video_bridge_fixture(self, root: Path, video: Path, data_dir: Path) -> dict:
        video.write_bytes(b"video")

        def fake_run(argv: list[str], **kwargs):
            Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
            return _FakeCompletedProcess(0)

        return wd.prepare_video_bridge(
            str(video),
            data_dir=data_dir,
            which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
            run_cmd=fake_run,
        )

    def test_video_bridge_alias_edit_does_not_mutate_master(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            master = Path(res["bridge_path"])
            alias = Path(res["session_path"])
            master_before = master.read_bytes()

            with alias.open("ab") as handle:
                handle.write(b"user edit")

            self.assertEqual(master.read_bytes(), master_before)

    def test_video_bridge_prepare_preserves_registered_alias_requiring_replacement(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            alias.unlink()
            alias.write_bytes(b"user replacement")

            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            entry["session_identity"] = wd._file_identity(alias)
            entry["session_content_hash"] = wd._file_sha256(alias)
            wd.save_video_bridge_entry(res["video_id"], entry, data_dir=data_dir)

            real_replace = wd.os.replace

            def guard_alias_replace(src, dst):
                if Path(dst) == alias:
                    raise AssertionError("alias must not be replaced")
                return real_replace(src, dst)

            with mock.patch.object(wd.os, "replace", side_effect=guard_alias_replace):
                again = self._prepare_video_bridge_fixture(root, video, data_dir)

            self.assertTrue(again["session_path_is_alias"])
            self.assertNotEqual(again["session_path"], str(alias))
            self.assertTrue(Path(again["session_path"]).name.endswith(f" [vid-{res['video_id']}].jpg"))
            self.assertEqual(alias.read_bytes(), b"user replacement")

            third = self._prepare_video_bridge_fixture(root, video, data_dir)

            self.assertTrue(third["session_path_is_alias"])
            self.assertEqual(third["session_path"], again["session_path"])

    def test_video_bridge_prepare_reuses_alternate_alias_after_video_and_poster_change(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"

            def prepare_with_poster(video_bytes, poster_bytes):
                video.write_bytes(video_bytes)

                def fake_run(argv, **kwargs):
                    Path(argv[-1]).write_bytes(poster_bytes)
                    return _FakeCompletedProcess(0)

                return wd.prepare_video_bridge(
                    str(video),
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
                    run_cmd=fake_run,
                )

            first = prepare_with_poster(b"video v1", b"\xff\xd8\xff\xe0poster-one")
            first_alias = Path(first["session_path"])
            second = prepare_with_poster(b"video v2", b"\xff\xd8\xff\xe0poster-two")
            second_alias = Path(second["session_path"])

            self.assertTrue(second["session_path_is_alias"])
            self.assertNotEqual(second_alias, first_alias)
            self.assertTrue(second_alias.name.endswith(f" [vid-{first['video_id']}].jpg"))
            self.assertEqual(second_alias.read_bytes(), b"\xff\xd8\xff\xe0poster-two")
            self.assertEqual(first_alias.read_bytes(), b"\xff\xd8\xff\xe0poster-one")

            third = prepare_with_poster(b"video v2", b"\xff\xd8\xff\xe0poster-two")

            self.assertTrue(third["session_path_is_alias"])
            self.assertEqual(third["session_path"], second["session_path"])

    def test_video_bridge_cleanup_preserves_registered_user_replacement(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            alias.unlink()
            alias.write_bytes(b"user replacement")

            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            entry["session_identity"] = wd._file_identity(alias)
            entry["session_content_hash"] = wd._file_sha256(alias)
            wd.save_video_bridge_entry(res["video_id"], entry, data_dir=data_dir)

            cleaned = wd.cleanup_video_bridge_aliases(
                ["/some/other/active/wallpaper.jpg"],
                data_dir=data_dir,
            )

            self.assertEqual(cleaned["removed"], [])
            self.assertEqual(alias.read_bytes(), b"user replacement")

    def test_video_bridge_resolve_does_not_adopt_alias_replaced_after_publish(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            original_identity = res["session_identity"]
            original_hash = res["session_content_hash"]
            alias.unlink()

            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            entry.pop("session_path", None)
            entry.pop("session_identity", None)
            entry.pop("session_content_hash", None)
            index[res["video_id"]] = entry
            wd.video_bridge_index_path(data_dir).write_text(json.dumps(index), encoding="utf-8")

            real_helper = wd._video_bridge_session_path
            published_metadata = {}

            def swap_after_publish(*args, **kwargs):
                result = real_helper(*args, **kwargs)
                published = result.path if hasattr(result, "path") else str(result)
                published_metadata["identity"] = result.identity
                published_metadata["content_hash"] = result.content_hash
                if published and published != res["bridge_path"]:
                    published_path = Path(published)
                    published_path.unlink()
                    published_path.write_bytes(b"user replacement")
                return result

            with mock.patch.object(wd, "_video_bridge_session_path", side_effect=swap_after_publish):
                wd.handle_video_bridge_resolve({"video_id": res["video_id"]}, data_dir=data_dir)

            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]
            self.assertEqual(alias.read_bytes(), b"user replacement")
            self.assertEqual(stored.get("session_identity"), published_metadata["identity"])
            self.assertEqual(stored.get("session_content_hash"), published_metadata["content_hash"])
            self.assertNotEqual(stored.get("session_content_hash"), wd._file_sha256(alias))

    def test_video_bridge_cached_prepare_does_not_adopt_alias_replaced_after_publish(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            original_identity = res["session_identity"]
            original_hash = res["session_content_hash"]
            real_helper = wd._video_bridge_session_path

            def swap_after_publish(*args, **kwargs):
                result = real_helper(*args, **kwargs)
                published = result.path if hasattr(result, "path") else str(result)
                if published and published != res["bridge_path"]:
                    published_path = Path(published)
                    published_path.unlink()
                    published_path.write_bytes(b"user replacement")
                return result

            def fail_ffmpeg(*args, **kwargs):
                raise AssertionError("cached prepare must not execute ffmpeg")

            with mock.patch.object(wd, "_video_bridge_session_path", side_effect=swap_after_publish):
                again = wd.prepare_video_bridge(
                    str(video),
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
                    run_cmd=fail_ffmpeg,
                )

            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]
            self.assertTrue(again["cached"])
            self.assertTrue(again["session_path_is_alias"])
            self.assertEqual(alias.read_bytes(), b"user replacement")
            self.assertEqual(stored.get("session_identity"), original_identity)
            self.assertEqual(stored.get("session_content_hash"), original_hash)
            self.assertNotEqual(stored.get("session_content_hash"), wd._file_sha256(alias))

    def test_video_bridge_prepare_persists_changed_source_metadata_without_session_change(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            ffmpeg_calls = []

            def fake_run(argv, **kwargs):
                ffmpeg_calls.append(argv)
                Path(argv[-1]).write_bytes(b"\xff\xd8\xff\xe0fakejpeg")
                return _FakeCompletedProcess(0)

            video.write_bytes(b"video")
            first = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            video.write_bytes(b"version-two-longer")
            second = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            stored = wd.load_video_bridge_index(data_dir)[first["video_id"]]
            st = video.stat()
            self.assertFalse(second["cached"])
            self.assertTrue(second["index_persisted"])
            self.assertEqual(stored["size"], st.st_size)
            self.assertEqual(stored["mtime_ns"], st.st_mtime_ns)

            third = wd.prepare_video_bridge(
                str(video),
                data_dir=data_dir,
                which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
                run_cmd=fake_run,
            )
            self.assertTrue(third["cached"])
            self.assertEqual(len(ffmpeg_calls), 2)

    def test_video_bridge_cached_prepare_survives_index_write_failure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            for key in ("session_path", "session_identity", "session_content_hash"):
                entry.pop(key, None)
            wd.save_video_bridge_entry(res["video_id"], entry, data_dir=data_dir)

            def fail_ffmpeg(*args, **kwargs):
                raise AssertionError("cached prepare must not execute ffmpeg")

            with mock.patch.object(wd, "save_video_bridge_entry", side_effect=OSError("read-only index")):
                again = wd.prepare_video_bridge(
                    str(video),
                    data_dir=data_dir,
                    which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
                    run_cmd=fail_ffmpeg,
                )

            self.assertTrue(again["cached"])
            self.assertFalse(again["index_persisted"])
            self.assertTrue(again["warning"])
            self.assertEqual(again["session_path"], res["bridge_path"])
            self.assertFalse(again["session_path_is_alias"])

    def test_video_bridge_cached_prepare_survives_lock_acquisition_failure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            index_before = wd.video_bridge_index_path(data_dir).read_bytes()
            library_before = sorted(path.name for path in wallpapers.iterdir())

            def fail_ffmpeg(*args, **kwargs):
                raise AssertionError("cached prepare must not execute ffmpeg")

            for lock_error in (
                PermissionError("read-only locks"),
                OSError(errno.EROFS, "read-only filesystem"),
            ):
                with self.subTest(lock_error=type(lock_error).__name__):
                    with mock.patch.object(
                        wd,
                        "_locked_file",
                        side_effect=lock_error,
                    ):
                        with mock.patch.object(
                            wd,
                            "_video_bridge_session_path",
                            side_effect=AssertionError("session mutation requires the lock"),
                        ):
                            again = wd.prepare_video_bridge(
                                str(video),
                                data_dir=data_dir,
                                which=lambda name: "/usr/bin/ffmpeg" if name == "ffmpeg" else None,
                                run_cmd=fail_ffmpeg,
                            )

                    self.assertTrue(again["cached"])
                    self.assertFalse(again["index_persisted"])
                    self.assertEqual(again["session_path"], res["bridge_path"])
                    self.assertFalse(again["session_path_is_alias"])
                    self.assertEqual(
                        wd.video_bridge_index_path(data_dir).read_bytes(),
                        index_before,
                    )
                    self.assertEqual(
                        sorted(path.name for path in wallpapers.iterdir()),
                        library_before,
                    )
                    self.assertEqual(
                        again["warning"],
                        "Video bridge session lock unavailable",
                    )

    def test_video_bridge_query_does_not_create_alias_or_write_index(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            alias.unlink()
            index_before = wd.video_bridge_index_path(data_dir).read_bytes()
            library_before = sorted(path.name for path in wallpapers.iterdir())

            with mock.patch.object(
                wd,
                "save_video_bridge_entry",
                side_effect=AssertionError("query must not write the index"),
            ):
                resolved = wd.handle_video_bridge_resolve(
                    {"video_id": res["video_id"], "mode": "query"},
                    data_dir=data_dir,
                )

            self.assertEqual(resolved["video_path"], str(video.resolve()))
            self.assertTrue(resolved["poster_available"])
            self.assertTrue(resolved["read_only"])
            self.assertEqual(resolved["session_path"], res["bridge_path"])
            self.assertFalse(resolved["session_path_is_alias"])
            self.assertFalse(alias.exists())
            self.assertEqual(wd.video_bridge_index_path(data_dir).read_bytes(), index_before)
            self.assertEqual(sorted(path.name for path in wallpapers.iterdir()), library_before)

    def test_video_bridge_query_returns_existing_alias_without_writing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            index_before = wd.video_bridge_index_path(data_dir).read_bytes()

            with mock.patch.object(
                wd,
                "save_video_bridge_entry",
                side_effect=AssertionError("query must not write the index"),
            ):
                resolved = wd.handle_video_bridge_resolve(
                    {"video_id": res["video_id"], "mode": "query"},
                    data_dir=data_dir,
                )

            self.assertTrue(resolved["session_path_is_alias"])
            self.assertEqual(resolved["session_path"], str(alias))
            self.assertEqual(resolved["session_identity"], wd._file_identity(alias))
            self.assertEqual(resolved["session_content_hash"], wd._file_sha256(alias))
            self.assertEqual(wd.video_bridge_index_path(data_dir).read_bytes(), index_before)

    def test_video_bridge_pending_session_recovers_only_matching_alias(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])

            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            entry["session_pending"] = {
                "path": str(alias),
                "identity": wd._file_identity(alias),
                "content_hash": wd._file_sha256(alias),
            }
            for key in ("session_path", "session_identity", "session_content_hash"):
                entry.pop(key, None)
            index[res["video_id"]] = entry
            wd.video_bridge_index_path(data_dir).write_text(json.dumps(index), encoding="utf-8")

            resolved = wd.handle_video_bridge_resolve({"video_id": res["video_id"]}, data_dir=data_dir)
            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]
            self.assertEqual(resolved["session_path"], str(alias))
            self.assertEqual(stored["session_path"], str(alias))
            self.assertNotIn("session_pending", stored)

            alias.unlink()
            alias.write_bytes(b"user replacement")
            entry = dict(stored)
            entry["session_pending"] = {
                "path": str(alias),
                "identity": "0:0",
                "content_hash": "0" * 64,
            }
            for key in ("session_path", "session_identity", "session_content_hash"):
                entry.pop(key, None)
            wd.save_video_bridge_entry(res["video_id"], entry, data_dir=data_dir)

            wd.handle_video_bridge_resolve({"video_id": res["video_id"]}, data_dir=data_dir)
            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]
            self.assertEqual(alias.read_bytes(), b"user replacement")
            self.assertNotEqual(stored.get("session_path"), str(alias))
            self.assertNotIn("session_pending", stored)

    def test_video_bridge_pending_session_recovers_alternate_alias(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            master = Path(res["bridge_path"])
            digest = wd._file_sha256(master)
            alternate = wallpapers / (
                f"{video.name} [{digest[:12]}] [vid-{res['video_id']}].jpg"
            )
            alternate.write_bytes(master.read_bytes())

            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            entry["session_pending"] = {
                "path": str(alternate),
                "identity": wd._file_identity(alternate),
                "content_hash": wd._file_sha256(alternate),
            }
            for key in ("session_path", "session_identity", "session_content_hash"):
                entry.pop(key, None)
            wd.save_video_bridge_entry(res["video_id"], entry, data_dir=data_dir)

            resolved = wd.handle_video_bridge_resolve(
                {"video_id": res["video_id"]},
                data_dir=data_dir,
            )
            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]

            self.assertEqual(resolved["session_path"], str(alternate))
            self.assertEqual(stored["session_path"], str(alternate))
            self.assertNotIn("session_pending", stored)

    def test_video_bridge_resolve_survives_index_write_failure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            alias.unlink()

            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            for key in ("session_path", "session_identity", "session_content_hash"):
                entry.pop(key, None)
            index[res["video_id"]] = entry
            wd.video_bridge_index_path(data_dir).write_text(json.dumps(index), encoding="utf-8")

            real_save = wd.save_video_bridge_entry

            def fail_final_save(video_id, entry, *, data_dir=None):
                if entry.get("session_pending"):
                    return real_save(video_id, entry, data_dir=data_dir)
                raise OSError("simulated index write failure")

            with mock.patch.object(wd, "save_video_bridge_entry", side_effect=fail_final_save):
                resolved = wd.handle_video_bridge_resolve({"video_id": res["video_id"]}, data_dir=data_dir)

            self.assertEqual(resolved["type"], "video_bridge_resolved")
            self.assertFalse(resolved["index_persisted"])
            self.assertTrue(resolved["warning"])
            self.assertIn("session_pending", wd.load_video_bridge_index(data_dir)[res["video_id"]])

            recovered = wd.handle_video_bridge_resolve({"video_id": res["video_id"]}, data_dir=data_dir)
            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]
            self.assertTrue(recovered["index_persisted"])
            self.assertEqual(stored["session_path"], recovered["session_path"])
            self.assertNotIn("session_pending", stored)

    def test_video_bridge_resolve_returns_master_when_pending_write_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            alias.unlink()

            with mock.patch.object(wd, "save_video_bridge_entry", side_effect=OSError("disk full")):
                resolved = wd.handle_video_bridge_resolve({"video_id": res["video_id"]}, data_dir=data_dir)

            self.assertEqual(resolved["type"], "video_bridge_resolved")
            self.assertFalse(resolved["index_persisted"])
            self.assertTrue(resolved["warning"])
            self.assertEqual(resolved["session_path"], res["bridge_path"])
            self.assertFalse(resolved["session_path_is_alias"])
            self.assertFalse(alias.exists())

    def test_video_bridge_alias_temp_does_not_follow_replaced_path(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            victim_dir = root / "victim"
            victim_dir.mkdir()
            victim_poster = victim_dir / "poster.jpg"
            victim_marker = victim_dir / wd.ALIAS_TEMP_MARKER_NAME
            victim_poster.write_bytes(b"ORIGINAL POSTER")
            victim_marker.write_bytes(b"ORIGINAL MARKER")
            real_open = wd.os.open
            real_write = wd.os.write
            poster_fd = None
            injected = False

            def track_poster_fd(path, flags, *args, **kwargs):
                nonlocal poster_fd
                fd = real_open(path, flags, *args, **kwargs)
                if Path(path).name == "poster.jpg":
                    poster_fd = fd
                return fd

            def replace_temp_dir(fd, data):
                nonlocal injected
                if fd == poster_fd and not injected:
                    injected = True
                    tmp_dir = Path(os.readlink(f"/proc/self/fd/{fd}")).parent
                    tmp_dir.rename(tmp_dir.with_name(tmp_dir.name + ".original"))
                    tmp_dir.symlink_to(victim_dir, target_is_directory=True)
                return real_write(fd, data)

            with mock.patch.object(wd.os, "open", side_effect=track_poster_fd):
                with mock.patch.object(wd.os, "write", side_effect=replace_temp_dir):
                    res = self._prepare_video_bridge_fixture(root, video, data_dir)

            self.assertTrue(injected)
            self.assertTrue(res["session_path_is_alias"])
            self.assertEqual(victim_poster.read_bytes(), b"ORIGINAL POSTER")
            self.assertEqual(victim_marker.read_bytes(), b"ORIGINAL MARKER")

    def test_video_bridge_alias_temp_uses_private_directory_and_cleans_up(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            master = root / "master.jpg"
            master.write_bytes(b"master")
            alias = root / "clip.mp4.jpg"

            tmp_path, tmp_fd, identity, content_hash, workspace = wd._create_alias_temp(master, alias)
            self.assertIsNotNone(workspace)
            try:
                self.assertEqual(tmp_path.parent.parent, root)
                self.assertTrue(tmp_path.parent.name.startswith(wd.ALIAS_TEMP_DIR_PREFIX))
                self.assertEqual(stat.S_IMODE(tmp_path.parent.stat().st_mode), 0o700)
                self.assertEqual(wd._file_identity(tmp_path), identity)
                self.assertEqual(wd._file_sha256(tmp_path), content_hash)
            finally:
                wd._discard_alias_temp(tmp_fd, workspace)

            self.assertFalse(tmp_path.parent.exists())

    def test_video_bridge_stale_alias_temp_cleanup_is_conservative(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            now = 2_000_000_000.0
            stale = root / f"{wd.ALIAS_TEMP_DIR_PREFIX}stale"
            stale.mkdir(mode=0o700)
            (stale / "poster.jpg").write_bytes(b"stale")
            marker = stale / wd.ALIAS_TEMP_MARKER_NAME
            marker.write_bytes(wd.ALIAS_TEMP_MARKER_CONTENT)
            marker.chmod(0o600)
            old = now - wd.ALIAS_TEMP_MAX_AGE_SECONDS - 1
            os.utime(stale, (old, old))
            impostor = root / f"{wd.ALIAS_TEMP_DIR_PREFIX}impostor"
            impostor.mkdir(mode=0o700)
            (impostor / "poster.jpg").write_bytes(b"keep")
            os.utime(impostor, (old, old))
            recent = root / f"{wd.ALIAS_TEMP_DIR_PREFIX}recent"
            recent.mkdir(mode=0o700)
            recent_time = now - 10
            os.utime(recent, (recent_time, recent_time))
            target = root / "target"
            target.mkdir()
            (target / "keep.txt").write_bytes(b"keep")
            link = root / f"{wd.ALIAS_TEMP_DIR_PREFIX}link"
            link.symlink_to(target, target_is_directory=True)

            wd._cleanup_stale_alias_temp_dirs(root, now=now)

            self.assertFalse(stale.exists())
            self.assertTrue(impostor.exists())
            self.assertTrue(recent.exists())
            self.assertTrue(link.is_symlink())
            self.assertEqual((target / "keep.txt").read_bytes(), b"keep")

    def test_video_bridge_concurrent_resolves_are_serialized(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            data_dir = root / "data"
            wallpapers = root / "wallpapers"
            wallpapers.mkdir()
            video = wallpapers / "clip.mp4"
            res = self._prepare_video_bridge_fixture(root, video, data_dir)
            alias = Path(res["session_path"])
            alias.unlink()
            index = wd.load_video_bridge_index(data_dir)
            entry = dict(index[res["video_id"]])
            for key in ("session_path", "session_identity", "session_content_hash"):
                entry.pop(key, None)
            wd.save_video_bridge_entry(res["video_id"], entry, data_dir=data_dir)

            guard = threading.Lock()
            active = 0
            max_active = 0
            real_helper = wd._video_bridge_session_path

            def tracked_helper(*args, **kwargs):
                nonlocal active, max_active
                with guard:
                    active += 1
                    max_active = max(max_active, active)
                try:
                    time.sleep(0.05)
                    return real_helper(*args, **kwargs)
                finally:
                    with guard:
                        active -= 1

            def resolve_once(_):
                return wd.handle_video_bridge_resolve(
                    {"video_id": res["video_id"]},
                    data_dir=data_dir,
                )

            with mock.patch.object(wd, "_video_bridge_session_path", side_effect=tracked_helper):
                with ThreadPoolExecutor(max_workers=2) as pool:
                    results = list(pool.map(resolve_once, range(2)))

            stored = wd.load_video_bridge_index(data_dir)[res["video_id"]]
            self.assertEqual(max_active, 1)
            self.assertTrue(all(item["session_path_is_alias"] for item in results))
            self.assertTrue(alias.is_file())
            self.assertEqual(stored["session_path"], str(alias))
            self.assertEqual(stored["session_identity"], wd._file_identity(alias))
            self.assertEqual(stored["session_content_hash"], wd._file_sha256(alias))


class QmlLifecycleSourceTests(unittest.TestCase):
    def test_disable_clears_video_bridge_session_marks(self) -> None:
        qml_path = Path(__file__).resolve().parents[1] / "SkwdTransitions.qml"
        text = qml_path.read_text(encoding="utf-8")
        start = text.index("    onEnabledChanged: {")
        end = text.index("    onWeEnabledChanged: {", start)
        block = text[start:end]
        disabled = block[block.index("        if (!enabled) {"):block.index("        } else {")]
        reset = "root._videoBridgeSessionChecked = ({});"
        self.assertIn(reset, disabled)
        self.assertLess(disabled.index(reset), disabled.index('root.bumpVideoBridgeGen("")'))


if __name__ == "__main__":
    unittest.main()
