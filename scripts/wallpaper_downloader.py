#!/usr/bin/env python3
"""Autonomous wallpaper search and download backend for dms-skwd-transitions.

Reads a single JSON request line from stdin (keeping API keys out of argv/ps)
and emits newline-delimited JSON events to stdout.
"""

from __future__ import annotations

from contextlib import contextmanager
import fcntl
import gzip
import hashlib
import ipaddress
import json
import math
import os
import platform
import re
import select
import shutil
import signal
import socket
import ssl
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Callable, NamedTuple

USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

VALID_SOURCES = (
    "pexels-video",
    "pixabay-video",
    "wallhaven",
    "unsplash",
    "pexels",
    "steam",
    "bing",
)
VALID_SOURCE_SET = frozenset(VALID_SOURCES)

API_ALLOWED_HOSTS: dict[str, tuple[str, ...]] = {
    "wallhaven": ("wallhaven.cc",),
    "bing": ("www.bing.com",),
    "unsplash": ("api.unsplash.com",),
    "pexels": ("api.pexels.com",),
    "pexels-video": ("api.pexels.com",),
    "pixabay-video": ("pixabay.com",),
    "steam": ("api.steampowered.com",),
}

MEDIA_ALLOWED_HOSTS: dict[str, tuple[str, ...]] = {
    "wallhaven": ("wallhaven.cc", "whvn.cc"),
    "bing": ("bing.com",),
    "unsplash": ("unsplash.com",),
    "pexels": ("pexels.com",),
    "pexels-video": ("pexels.com", "vimeo.com", "vimeocdn.com", "akamaized.net"),
    "pixabay-video": ("pixabay.com", "vimeocdn.com"),
    "steam": ("steamstatic.com", "steamusercontent.com", "steamuserimages-a.akamaihd.net"),
}

STEAM_APP_ID = "431960"
STEAMCMD_INSTALL_URL = "https://client-update.steamstatic.com/installer/steamcmd_linux.tar.gz"
STEAMCMD_ALLOWED_HOSTS = ("client-update.steamstatic.com",)
STEAM_QUERY_FILES_URL = "https://api.steampowered.com/IPublishedFileService/QueryFiles/v1/"
STEAM_GET_DETAILS_URL = "https://api.steampowered.com/IPublishedFileService/GetDetails/v1/"
STEAM_ITEM_DETAILS_URL = "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/"
STEAM_QUERY_TYPES = frozenset((0, 1, 3, 9, 21))
STEAM_TREND_DAYS = frozenset((1, 3, 7))
STEAM_TYPES = frozenset(("", "Scene", "Video"))
STEAM_RESOLUTION_TAG_MAP: dict[str, str] = {
    "1920 x 1080": "1920 x 1080",
    "2560 x 1440": "2560 x 1440",
    "3840 x 2160": "3840 x 2160",
    "2560 x 1080": "Ultrawide 2560 x 1080",
    "3440 x 1440": "Ultrawide 3440 x 1440",
    "3840 x 1080": "Dual 3840 x 1080",
}
STEAM_CATEGORIES = frozenset(
    (
        "Abstract",
        "Animal",
        "Anime",
        "CGI",
        "Cyberpunk",
        "Fantasy",
        "Game",
        "Girls",
        "Guys",
        "Landscape",
        "Medieval",
        "Music",
        "Nature",
        "Pixel art",
        "Relaxing",
        "Retro",
        "Sci-Fi",
        "Technology",
        "Vehicle",
    )
)
STEAM_UNSUPPORTED_TAGS = ("Web", "Application")
STEAM_NSFW_TAGS = ("Mature", "Questionable", "NSFW", "Partial Nudity", "Nudity", "Gore")
WORKSHOP_ID_RE = re.compile(r"^[0-9]{1,20}$")
WORKSHOP_BARE_QUERY_ID_RE = re.compile(r"^[0-9]{6,20}$")
WORKSHOP_URL_ID_RE = re.compile(
    r"(?:^|[^\d])(?:[?&]id=)?([0-9]{6,20})(?:$|[^0-9])"
)
OUTPUT_NAME_RE = re.compile(r"^[A-Za-z0-9._-]{1,64}$")
WE_LAYERS = frozenset(("background", "bottom"))
MAX_SCENE_PROPERTIES = 128
MAX_SCENE_PROPERTY_NAME = 128
WE_COLOR_HEX_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
WE_HTML_TAG_RE = re.compile(r"<[^>]+>")
MAX_STEAMCMD_TARBALL_BYTES = 50 * 1024 * 1024
MAX_STEAMCMD_EXTRACTED_BYTES = 100 * 1024 * 1024
MAX_STEAMCMD_FILES = 256
MAX_LOCAL_WE_VIDEO_BYTES = 8 * 1024 * 1024 * 1024
MAX_VDF_BYTES = 2 * 1024 * 1024
VDF_PATH_RE = re.compile(r'"path"\s+"([^"]+)"', re.IGNORECASE)
MAX_PROJECT_JSON_BYTES = 16 * 1024 * 1024
MAX_PRESET_DEPTH = 32
MAX_WE_DEPENDENCY_DOWNLOADS = 5
WE_PREVIEW_FALLBACKS = ("preview.jpg", "preview.jpeg", "preview.png", "preview.gif", "preview.webp")
WE_BRIDGE_STEM_RE = re.compile(r"^(?:we-([0-9]{1,20})|.+ \[we-([0-9]{1,20})\])$")
_active_child: subprocess.Popen[str] | None = None

IMAGE_EXTENSIONS = ("jpg", "jpeg", "png", "webp", "gif", "bmp", "avif", "heic")
VIDEO_EXTENSIONS = ("mp4", "webm")
ALL_MEDIA_EXTENSIONS = IMAGE_EXTENSIONS + VIDEO_EXTENSIONS
OPTIMIZABLE_VIDEO_EXTENSIONS = ("mp4", "webm", "mkv", "mov")

VIDEO_RESOLUTION_LIMITS: dict[str, tuple[int, int, float]] = {
    "720p": (1280, 720, 8.0),
    "1080p": (1920, 1080, 15.0),
    "1440p": (2560, 1440, 25.0),
    "original": (0, 0, 25.0),
}
VIDEO_ALLOWED_FPS = frozenset((0, 24, 30, 60))
VIDEO_ALLOWED_ENCODERS = frozenset(("auto", "nvenc", "vaapi", "cpu"))
VAAPI_DRIVERS = frozenset(("i915", "xe", "amdgpu", "radeon"))
_NON_RENDER_DRM_DRIVERS = frozenset(
    ("simpledrm", "efi-framebuffer", "vkms", "evdi", "udl", "gm12u320")
)
_VENDOR_ICD_TOKENS: dict[str, tuple[str, ...]] = {
    "intel": ("intel_icd", "intel_hasvk_icd"),
    "amd": ("radeon_icd", "amd_icd"),
    "nvidia": ("nvidia_icd", "nouveau_icd", "nvk_icd"),
    "asahi": ("asahi_icd",),
    "panfrost": ("panfrost_icd",),
    "freedreno": ("freedreno_icd",),
    "broadcom": ("broadcom_icd",),
    "virtio": ("virtio_icd",),
}
_ICD_ARCH_SYNONYMS: dict[str, str] = {
    "amd64": "x86_64",
    "arm64": "aarch64",
    "armv7": "armv7l",
    "i386": "i686",
}
_KNOWN_ICD_ARCHES = frozenset(
    ("x86_64", "amd64", "i686", "i386", "aarch64", "arm64", "armv7l", "armv7", "riscv64", "ppc64le", "s390x")
)
_BIT64_ARCHES = frozenset(("x86_64", "aarch64", "riscv64", "ppc64le", "s390x"))
_PCI_ROOT_BUS_RE = re.compile(r"^pci[0-9a-f]{4}:[0-9a-f]{2}$", re.IGNORECASE)
_PCI_SLOT_RE = re.compile(r"^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f]$", re.IGNORECASE)
_DRM_CARD_RE = re.compile(r"^card(\d+)$")


def _default_dri_dirs(
    arch: str | None = None,
    base_env: dict[str, str] | None = None,
) -> tuple[Path, ...]:
    env_map = os.environ if base_env is None else base_env
    raw_dirs: list[str] = []
    libva_path = str(env_map.get("LIBVA_DRIVERS_PATH") or "").strip()
    if libva_path:
        for entry in libva_path.split(":"):
            entry = entry.strip()
            if entry:
                raw_dirs.append(entry)
    machine = str(arch or platform.machine() or "x86_64").strip().lower()
    norm_machine = _ICD_ARCH_SYNONYMS.get(machine, machine)
    raw_dirs.extend(
        (
            "/run/opengl-driver/lib/dri",
            "/usr/lib64/dri",
            "/usr/lib/dri",
            f"/usr/lib/{norm_machine}-linux-gnu/dri",
            "/usr/lib/x86_64-linux-gnu/dri",
        )
    )
    seen: set[str] = set()
    out: list[Path] = []
    for raw in raw_dirs:
        if raw in seen:
            continue
        seen.add(raw)
        out.append(Path(raw))
    return tuple(out)


def discover_vaapi_driver(
    vendor: str,
    *,
    dri_dirs: tuple[Path, ...] | list[Path] | None = None,
    dri_paths: tuple[str, ...] | None = None,
    arch: str | None = None,
    base_env: dict[str, str] | None = None,
) -> str | None:
    def _has_driver(filename: str) -> bool:
        if dri_paths is not None:
            return any(
                Path(candidate).name == filename and Path(candidate).exists()
                for candidate in dri_paths
            )
        dirs = _default_dri_dirs(arch=arch, base_env=base_env) if dri_dirs is None else dri_dirs
        return any((Path(d) / filename).exists() for d in dirs)

    norm_vendor = str(vendor or "").strip().lower()
    if norm_vendor == "intel":
        if _has_driver("iHD_drv_video.so"):
            return "iHD"
        if _has_driver("i965_drv_video.so"):
            return "i965"
        return None
    if norm_vendor == "amd":
        if _has_driver("radeonsi_drv_video.so"):
            return "radeonsi"
        return None
    return None
VIDEO_PROBE_TIMEOUT_SECONDS = 10
VIDEO_ENCODER_PROBE_TIMEOUT_SECONDS = 10
VIDEO_OPTIMIZE_TIMEOUT_SECONDS = 1800

IMAGE_ONLY_FTYP_BRANDS = frozenset(
    (b"avif", b"avis", b"heic", b"heix", b"hevc", b"hevx", b"mif1", b"msf1")
)

ITEM_ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,128}$")
USERNAME_RE = re.compile(r"^[A-Za-z0-9._-]{1,64}$")
COLLECTION_ID_RE = re.compile(r"^[0-9]{1,20}$")
MARKET_RE = re.compile(r"^[a-z]{2}-[A-Z]{2}$")
HEX_COLOR_RE = re.compile(r"^[0-9a-fA-F]{6}$")
SECRET_QUERY_RE = re.compile(r"([?&](?:apikey|api_key|key)=)([^&\s'\"]+)", re.IGNORECASE)
AUTH_HEADER_RE = re.compile(r"(Client-ID\s+|Bearer\s+)([A-Za-z0-9._\-]+)", re.IGNORECASE)

MAX_IMAGE_BYTES = 100 * 1024 * 1024
MAX_VIDEO_BYTES = 500 * 1024 * 1024
MAX_API_BYTES = 8 * 1024 * 1024
MAX_REDIRECTS = 5
CONNECT_TIMEOUT = 20
CHUNK_SIZE = 64 * 1024
PROGRESS_INTERVAL = 0.1

WALLHAVEN_SORTINGS = frozenset(
    ("toplist", "hot", "date_added", "relevance", "views", "favorites", "random")
)
WALLHAVEN_TOP_RANGES = frozenset(("1d", "3d", "1w", "1M", "3M", "6M", "1y"))
WALLHAVEN_ATLEAST_RE = re.compile(r"^\d{3,5}x\d{3,5}$")
WALLHAVEN_RATIO_RE = re.compile(r"^\d{1,3}x\d{1,3}$")
UNSPLASH_ORIENTATIONS = frozenset(("landscape", "portrait", "squarish"))
UNSPLASH_COLORS = frozenset(
    (
        "black_and_white",
        "black",
        "white",
        "yellow",
        "orange",
        "red",
        "purple",
        "magenta",
        "green",
        "teal",
        "blue",
    )
)
PEXELS_ORIENTATIONS = frozenset(("landscape", "portrait", "square"))
PEXELS_SIZES = frozenset(("large", "medium", "small"))
PEXELS_COLORS = frozenset(
    (
        "red",
        "orange",
        "yellow",
        "green",
        "turquoise",
        "blue",
        "violet",
        "pink",
        "brown",
        "black",
        "gray",
        "white",
    )
)
PIXABAY_VIDEO_TYPES = frozenset(("all", "film", "animation"))
PIXABAY_CATEGORIES = frozenset(
    (
        "backgrounds",
        "fashion",
        "nature",
        "science",
        "education",
        "feelings",
        "health",
        "people",
        "religion",
        "places",
        "animals",
        "industry",
        "computer",
        "food",
        "sports",
        "transportation",
        "travel",
        "buildings",
        "business",
        "music",
    )
)

_part_seq = 0

HostResolver = Callable[[str], list[str]]
Emitter = Callable[[dict[str, Any]], None]


class DownloaderError(Exception):
    """Domain error with safe user-facing message."""


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req: Any, fp: Any, code: int, msg: str, headers: Any, newurl: str) -> Any:
        return None


def default_resolve_host(host: str) -> list[str]:
    infos = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
    ips: list[str] = []
    for info in infos:
        addr = info[4][0]
        # Strip IPv6 zone identifier if present.
        clean_addr = addr.split("%", 1)[0]
        if clean_addr not in ips:
            ips.append(clean_addr)
    if not ips:
        raise DownloaderError(f"DNS lookup returned no addresses for {host}")
    return ips


def emit_event(payload: dict[str, Any]) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def scrub_secrets(message: str, secrets: list[str] | None = None) -> str:
    cleaned = SECRET_QUERY_RE.sub(r"\1[REDACTED]", message)
    cleaned = AUTH_HEADER_RE.sub(r"\1[REDACTED]", cleaned)
    for secret in secrets or []:
        if secret and len(secret) >= 4:
            cleaned = cleaned.replace(secret, "[REDACTED]")
    return cleaned


def validate_source(source: str) -> str:
    value = str(source or "").strip().lower()
    if value not in VALID_SOURCE_SET:
        raise DownloaderError(f"Unsupported source: {value}")
    return value


def validate_item_id(item_id: str) -> str:
    value = str(item_id or "").strip()
    if not value or value in (".", "..") or ".." in value or not ITEM_ID_RE.fullmatch(value):
        raise DownloaderError(f"Invalid item id: {value}")
    return value


def _normalize_host(host: str) -> str:
    return host.strip().lower().rstrip(".")


def _host_matches(host: str, allowed_hosts: tuple[str, ...], exact_only: bool = False) -> bool:
    for allowed in allowed_hosts:
        if host == allowed:
            return True
        if not exact_only and host.endswith("." + allowed):
            return True
    return False


def _is_global_ip(raw_ip: str) -> bool:
    try:
        ip = ipaddress.ip_address(raw_ip)
    except ValueError:
        return False
    if (
        not ip.is_global
        or ip.is_multicast
        or ip.is_loopback
        or ip.is_private
        or ip.is_link_local
        or ip.is_reserved
        or ip.is_unspecified
    ):
        return False
    if isinstance(ip, ipaddress.IPv6Address):
        if ip.ipv4_mapped is not None and not _is_global_ip(str(ip.ipv4_mapped)):
            return False
        # Block NAT64 well-known prefix (64:ff9b::/96) embedding non-global IPv4.
        nat64_net = ipaddress.IPv6Network("64:ff9b::/96")
        if ip in nat64_net:
            embedded_v4 = ipaddress.IPv4Address(int(ip) & 0xFFFFFFFF)
            if not _is_global_ip(str(embedded_v4)):
                return False
    return True


def sanitize_source_url(source: str, raw_url: str, *, api: bool = False) -> str:
    """Validate URL syntax, HTTPS-only, literal IP safety, and source host allowlist without DNS."""
    raw = str(raw_url or "").strip()
    if not raw or any(ch in raw for ch in ("\r", "\n", "\x00")):
        return ""
    try:
        parsed = urllib.parse.urlsplit(raw)
        if parsed.scheme.lower() != "https":
            return ""
        if parsed.username is not None or parsed.password is not None:
            return ""
        if parsed.port not in (None, 443):
            return ""
        host = _normalize_host(parsed.hostname or "")
        if not host:
            return ""
        try:
            ipaddress.ip_address(host)
            is_literal = True
        except ValueError:
            is_literal = False
        if is_literal and not _is_global_ip(host):
            return ""
        src = validate_source(source)
        allowed = API_ALLOWED_HOSTS[src] if api else MEDIA_ALLOWED_HOSTS[src]
        if not _host_matches(host, allowed, exact_only=api):
            return ""
        return raw
    except (ValueError, DownloaderError):
        return ""


def require_public_https(
    url: str,
    resolve_host: HostResolver = default_resolve_host,
) -> tuple[str, str]:
    raw = str(url or "").strip()
    if not raw or any(ch in raw for ch in ("\r", "\n", "\x00")):
        raise DownloaderError("Blocked empty or malformed URL")
    parsed = urllib.parse.urlsplit(raw)
    if parsed.scheme.lower() != "https":
        raise DownloaderError(f"Blocked non-HTTPS URL scheme: {parsed.scheme or 'none'}")
    if parsed.username is not None or parsed.password is not None:
        raise DownloaderError("Blocked URL containing embedded credentials")
    try:
        port = parsed.port
    except ValueError as exc:
        raise DownloaderError("Blocked URL with invalid port") from exc
    if port not in (None, 443):
        raise DownloaderError(f"Blocked non-443 port: {port}")
    host = _normalize_host(parsed.hostname or "")
    if not host:
        raise DownloaderError("Blocked URL without hostname")

    # Reject literal non-global IP addresses immediately.
    try:
        literal_ip = ipaddress.ip_address(host)
    except ValueError:
        literal_ip = None
    if literal_ip is not None:
        if not _is_global_ip(host):
            raise DownloaderError(f"Blocked non-public IP address: {host}")
        return raw, host

    try:
        resolved_ips = resolve_host(host)
    except DownloaderError:
        raise
    except OSError as exc:
        raise DownloaderError(f"DNS resolution failed for {host}: {exc}") from exc
    if not resolved_ips:
        raise DownloaderError(f"DNS lookup returned no addresses for {host}")
    for raw_ip in resolved_ips:
        if not _is_global_ip(raw_ip):
            raise DownloaderError(f"Blocked non-public destination IP for {host}")
    return raw, host


def require_allowed_url(
    source: str,
    url: str,
    *,
    api: bool = False,
    allowed_hosts: tuple[str, ...] | None = None,
    resolve_host: HostResolver = default_resolve_host,
) -> str:
    src = validate_source(source)
    clean_url, host = require_public_https(url, resolve_host=resolve_host)
    if allowed_hosts is not None:
        allowed = allowed_hosts
        exact_only = True
    else:
        allowed = API_ALLOWED_HOSTS[src] if api else MEDIA_ALLOWED_HOSTS[src]
        exact_only = api
    if not _host_matches(host, allowed, exact_only=exact_only):
        kind = "API" if api else "media"
        raise DownloaderError(f"Blocked disallowed {src} {kind} host: {host}")
    return clean_url


def detect_media_extension(header_bytes: bytes, media_type: str) -> str | None:
    if media_type == "image":
        if header_bytes.startswith(b"\xff\xd8\xff"):
            return "jpg"
        if header_bytes.startswith(b"\x89PNG\r\n\x1a\n"):
            return "png"
        if len(header_bytes) >= 12 and header_bytes[:4] == b"RIFF" and header_bytes[8:12] == b"WEBP":
            return "webp"
        if header_bytes[:6] in (b"GIF87a", b"GIF89a"):
            return "gif"
        if header_bytes.startswith(b"BM"):
            return "bmp"
        if len(header_bytes) >= 12 and header_bytes[4:8] == b"ftyp":
            brand = header_bytes[8:12]
            if brand in (b"avif", b"avis"):
                return "avif"
            if brand in (b"heic", b"heix", b"hevc", b"hevx", b"mif1", b"msf1"):
                return "heic"
        return None
    if media_type == "video":
        if len(header_bytes) >= 12 and header_bytes[4:8] == b"ftyp":
            brand = header_bytes[8:12]
            if brand in IMAGE_ONLY_FTYP_BRANDS:
                return None
            return "mp4"
        if header_bytes.startswith(b"\x1a\x45\xdf\xa3"):
            return "webm"
        return None
    return None


def _build_opener() -> urllib.request.OpenerDirector:
    ctx = ssl.create_default_context()
    return urllib.request.build_opener(
        urllib.request.HTTPSHandler(context=ctx),
        _NoRedirectHandler(),
    )


def fetch_guarded(
    url: str,
    source: str,
    *,
    headers: dict[str, str] | None = None,
    api: bool = False,
    allowed_hosts: tuple[str, ...] | None = None,
    method: str = "GET",
    data: bytes | None = None,
    timeout: int = CONNECT_TIMEOUT,
    max_redirects: int = MAX_REDIRECTS,
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
) -> tuple[Any, str]:
    http_opener = opener if opener is not None else _build_opener()
    base_headers = {"User-Agent": USER_AGENT}
    if headers:
        base_headers.update(headers)

    req_method = method.upper()
    req_data = data
    current = require_allowed_url(
        source, url, api=api, allowed_hosts=allowed_hosts, resolve_host=resolve_host
    )
    initial_host = _normalize_host(urllib.parse.urlsplit(current).hostname or "")

    for hop in range(max_redirects + 1):
        if hop > 0:
            current = require_allowed_url(
                source, current, api=api, allowed_hosts=allowed_hosts, resolve_host=resolve_host
            )
        current_host = _normalize_host(urllib.parse.urlsplit(current).hostname or "")
        if current_host != initial_host:
            # Permanently drop auth tokens once redirected off the initial host (prevents A->B->A re-attach).
            for key in list(base_headers.keys()):
                if key.lower() == "authorization":
                    base_headers.pop(key, None)
        req_headers = dict(base_headers)

        req = urllib.request.Request(current, data=req_data, headers=req_headers, method=req_method)
        try:
            resp = http_opener.open(req, timeout=timeout)
        except urllib.error.HTTPError as err:
            if 300 <= err.code < 400:
                location = err.headers.get("Location") if err.headers else None
                code = err.code
                err.close()
                if not location:
                    raise DownloaderError(f"{source} redirect missing Location header") from err
                if req_method != "GET" and code in (301, 302, 303):
                    req_method = "GET"
                    req_data = None
                    for key in list(base_headers.keys()):
                        if key.lower() in ("content-type", "content-length"):
                            base_headers.pop(key, None)
                current = urllib.parse.urljoin(current, location)
                continue
            status = err.code
            err.close()
            raise DownloaderError(f"{source} request failed: HTTP {status}") from err
        except urllib.error.URLError as err:
            raise DownloaderError(f"{source} request failed: {err.reason}") from err

        status = getattr(resp, "status", 200)
        if 300 <= status < 400:
            resp_headers = getattr(resp, "headers", None)
            location = resp_headers.get("Location") if resp_headers else None
            if hasattr(resp, "close"):
                resp.close()
            if not location:
                raise DownloaderError(f"{source} redirect missing Location header")
            if req_method != "GET" and status in (301, 302, 303):
                req_method = "GET"
                req_data = None
                for key in list(base_headers.keys()):
                    if key.lower() in ("content-type", "content-length"):
                        base_headers.pop(key, None)
            current = urllib.parse.urljoin(current, location)
            continue
        return resp, current

    raise DownloaderError(f"{source} request exceeded max redirects ({max_redirects})")


def read_json_guarded(
    url: str,
    source: str,
    *,
    headers: dict[str, str] | None = None,
    method: str = "GET",
    data: bytes | None = None,
    timeout: int = CONNECT_TIMEOUT,
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
) -> dict[str, Any]:
    resp, _ = fetch_guarded(
        url,
        source,
        headers=headers,
        api=True,
        method=method,
        data=data,
        timeout=timeout,
        resolve_host=resolve_host,
        opener=opener,
    )
    try:
        chunks: list[bytes] = []
        total = 0
        while True:
            chunk = resp.read(CHUNK_SIZE)
            if not chunk:
                break
            total += len(chunk)
            if total > MAX_API_BYTES:
                raise DownloaderError(f"{source} API response exceeded size limit")
            chunks.append(chunk)
        raw_text = b"".join(chunks).decode("utf-8", errors="replace")
    finally:
        if hasattr(resp, "close"):
            resp.close()
    try:
        data = json.loads(raw_text)
    except json.JSONDecodeError as exc:
        raise DownloaderError(f"{source} returned invalid JSON") from exc
    if not isinstance(data, dict):
        raise DownloaderError(f"{source} returned unexpected JSON root")
    return data


def _sanitize_bits(raw: str, default: str, *, force_third_zero: bool = False) -> str:
    value = str(raw or "").strip()
    if len(value) != 3 or any(ch not in ("0", "1") for ch in value):
        value = default
    if force_third_zero:
        value = value[:2] + "0"
    if value == "000":
        value = default
    return value


def _clamp_int(value: Any, default: int, minimum: int, maximum: int) -> int:
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        return default
    return max(minimum, min(maximum, parsed))


def _with_query(base: str, params: dict[str, str]) -> str:
    query = urllib.parse.urlencode(params)
    return f"{base}?{query}" if query else base


def _referral_link(profile: str) -> str:
    clean = str(profile or "").strip()
    if not clean:
        return ""
    sep = "&" if "?" in clean else "?"
    return f"{clean}{sep}utm_source=dms-skwd-transitions&utm_medium=referral"


def _bing_id_from_urlbase(urlbase: str, startdate: str) -> str:
    if "id=" in urlbase:
        raw = urlbase.split("id=", 1)[1].split("&", 1)[0].split("?", 1)[0]
        if raw and ITEM_ID_RE.fullmatch(raw) and ".." not in raw:
            return raw
    fallback = str(startdate or "").strip()
    if fallback and ITEM_ID_RE.fullmatch(fallback) and ".." not in fallback:
        return fallback
    return re.sub(r"[^A-Za-z0-9._-]+", "_", urlbase)[-64:].strip("_") or "daily"


def _bing_abs(path: str) -> str:
    clean = str(path or "").strip()
    if not clean:
        return ""
    if clean.startswith("https://"):
        return sanitize_source_url("bing", clean)
    if clean.startswith("http://"):
        return ""
    if not clean.startswith("/") or ".." in clean:
        return ""
    return sanitize_source_url("bing", f"https://www.bing.com{clean}")


def parse_wallhaven_search(data: dict[str, Any], requested_page: int = 1) -> dict[str, Any]:
    err = data.get("error")
    if err:
        raise DownloaderError(f"Wallhaven error: {err}")
    raw_items = data.get("data") or []
    items: list[dict[str, Any]] = []
    for entry in raw_items:
        if not isinstance(entry, dict):
            continue
        item_id = str(entry.get("id") or "").strip()
        full_url = sanitize_source_url("wallhaven", str(entry.get("path") or ""))
        if not item_id or not full_url:
            continue
        thumbs = entry.get("thumbs") if isinstance(entry.get("thumbs"), dict) else {}
        thumb_url = (
            sanitize_source_url("wallhaven", str(thumbs.get("large") or ""))
            or sanitize_source_url("wallhaven", str(thumbs.get("small") or ""))
        )
        items.append(
            {
                "id": item_id,
                "source": "wallhaven",
                "media_type": "image",
                "full_url": full_url,
                "preview_url": full_url,
                "thumb_url": thumb_url,
                "resolution": str(entry.get("resolution") or ""),
                "file_size": _clamp_int(entry.get("file_size"), 0, 0, MAX_VIDEO_BYTES * 4),
                "duration": 0,
                "purity": str(entry.get("purity") or ""),
                "category": str(entry.get("category") or ""),
                "title": "",
                "attribution": "",
                "attribution_url": str(entry.get("url") or ""),
                "track_url": "",
                "downloaded": False,
                "local_path": "",
            }
        )
    meta = data.get("meta") if isinstance(data.get("meta"), dict) else {}
    return {
        "source": "wallhaven",
        "page": _clamp_int(meta.get("current_page"), requested_page, 1, 10000),
        "last_page": _clamp_int(meta.get("last_page"), 1, 1, 10000),
        "total": _clamp_int(meta.get("total"), len(items), 0, 10_000_000),
        "items": items,
    }


def parse_wallhaven_collections(data: dict[str, Any]) -> list[dict[str, Any]]:
    err = data.get("error")
    if err:
        raise DownloaderError(f"Wallhaven error: {err}")
    raw_items = data.get("data") or []
    result: list[dict[str, Any]] = []
    for entry in raw_items:
        if not isinstance(entry, dict):
            continue
        col_id = str(entry.get("id") or "").strip()
        if not col_id:
            continue
        result.append(
            {
                "id": col_id,
                "label": str(entry.get("label") or col_id),
                "count": _clamp_int(entry.get("count"), 0, 0, 10_000_000),
            }
        )
    return result


def parse_bing_search(data: dict[str, Any]) -> dict[str, Any]:
    raw_images = data.get("images") or []
    items: list[dict[str, Any]] = []
    for img in raw_images:
        if not isinstance(img, dict):
            continue
        urlbase = str(img.get("urlbase") or "").strip()
        raw_url = str(img.get("url") or "").strip()
        if not urlbase and not raw_url:
            continue
        if urlbase:
            full_url = _bing_abs(f"{urlbase}_UHD.jpg")
            preview_url = _bing_abs(f"{urlbase}_1920x1080.jpg")
            thumb_url = _bing_abs(f"{urlbase}_400x240.jpg")
        else:
            full_url = _bing_abs(raw_url)
            preview_url = full_url
            thumb_url = full_url
        if not full_url:
            continue
        item_id = _bing_id_from_urlbase(urlbase, str(img.get("startdate") or ""))
        copyright_text = str(img.get("copyright") or "").strip()
        copyright_link = str(img.get("copyrightlink") or "").strip()
        items.append(
            {
                "id": item_id,
                "source": "bing",
                "media_type": "image",
                "full_url": full_url,
                "preview_url": preview_url or full_url,
                "thumb_url": thumb_url or full_url,
                "resolution": "3840x2160",
                "file_size": 0,
                "duration": 0,
                "purity": "sfw",
                "category": "daily",
                "title": str(img.get("title") or "").strip(),
                "attribution": copyright_text,
                "attribution_url": copyright_link,
                "track_url": "",
                "downloaded": False,
                "local_path": "",
            }
        )
    return {
        "source": "bing",
        "page": 1,
        "last_page": 1,
        "total": len(items),
        "items": items,
    }


def parse_unsplash_search(data: dict[str, Any], requested_page: int = 1) -> dict[str, Any]:
    errors = data.get("errors")
    if isinstance(errors, list) and errors:
        raise DownloaderError(f"Unsplash error: {errors[0]}")
    raw_items = data.get("results") or []
    items: list[dict[str, Any]] = []
    for photo in raw_items:
        if not isinstance(photo, dict):
            continue
        item_id = str(photo.get("id") or "").strip()
        urls = photo.get("urls") if isinstance(photo.get("urls"), dict) else {}
        full_url = (
            sanitize_source_url("unsplash", str(urls.get("full") or ""))
            or sanitize_source_url("unsplash", str(urls.get("raw") or ""))
        )
        if not item_id or not full_url:
            continue
        preview_url = sanitize_source_url("unsplash", str(urls.get("regular") or "")) or full_url
        thumb_url = (
            sanitize_source_url("unsplash", str(urls.get("small") or ""))
            or sanitize_source_url("unsplash", str(urls.get("thumb") or ""))
        )
        width = _clamp_int(photo.get("width"), 0, 0, 100000)
        height = _clamp_int(photo.get("height"), 0, 0, 100000)
        links = photo.get("links") if isinstance(photo.get("links"), dict) else {}
        user = photo.get("user") if isinstance(photo.get("user"), dict) else {}
        user_links = user.get("links") if isinstance(user.get("links"), dict) else {}
        user_name = str(user.get("name") or "").strip()
        title = str(photo.get("alt_description") or photo.get("description") or "").strip()
        items.append(
            {
                "id": item_id,
                "source": "unsplash",
                "media_type": "image",
                "full_url": full_url,
                "preview_url": preview_url,
                "thumb_url": thumb_url,
                "resolution": f"{width}x{height}" if width and height else "",
                "file_size": 0,
                "duration": 0,
                "purity": "sfw",
                "category": "",
                "title": title,
                "attribution": f"Photo by {user_name} on Unsplash" if user_name else "",
                "attribution_url": _referral_link(str(user_links.get("html") or "")),
                "track_url": sanitize_source_url(
                    "unsplash", str(links.get("download_location") or ""), api=True
                ),
                "downloaded": False,
                "local_path": "",
            }
        )
    last_page = _clamp_int(data.get("total_pages"), 1, 1, 10000)
    total = _clamp_int(data.get("total"), len(items), 0, 10_000_000)
    return {
        "source": "unsplash",
        "page": max(1, requested_page),
        "last_page": last_page,
        "total": total,
        "items": items,
    }


def parse_pexels_photos(
    data: dict[str, Any], requested_page: int = 1, per_page: int = 24
) -> dict[str, Any]:
    err = data.get("error")
    if err:
        raise DownloaderError(f"Pexels error: {err}")
    raw_items = data.get("photos") or []
    items: list[dict[str, Any]] = []
    for photo in raw_items:
        if not isinstance(photo, dict):
            continue
        item_id = str(photo.get("id") or "").strip()
        src = photo.get("src") if isinstance(photo.get("src"), dict) else {}
        full_url = ""
        for key in ("original", "large2x", "large", "medium"):
            cand = sanitize_source_url("pexels", str(src.get(key) or ""))
            if cand:
                full_url = cand
                break
        if not item_id or not full_url:
            continue
        preview_url = (
            sanitize_source_url("pexels", str(src.get("large2x") or ""))
            or sanitize_source_url("pexels", str(src.get("large") or ""))
            or full_url
        )
        thumb_url = (
            sanitize_source_url("pexels", str(src.get("large") or ""))
            or sanitize_source_url("pexels", str(src.get("medium") or ""))
        )
        width = _clamp_int(photo.get("width"), 0, 0, 100000)
        height = _clamp_int(photo.get("height"), 0, 0, 100000)
        photographer = str(photo.get("photographer") or "").strip()
        link = str(photo.get("url") or photo.get("photographer_url") or "").strip()
        items.append(
            {
                "id": item_id,
                "source": "pexels",
                "media_type": "image",
                "full_url": full_url,
                "preview_url": preview_url,
                "thumb_url": thumb_url,
                "resolution": f"{width}x{height}" if width and height else "",
                "file_size": 0,
                "duration": 0,
                "purity": "sfw",
                "category": "",
                "title": str(photo.get("alt") or "").strip(),
                "attribution": f"Photo by {photographer} on Pexels" if photographer else "",
                "attribution_url": link,
                "track_url": "",
                "downloaded": False,
                "local_path": "",
            }
        )
    total_results = _clamp_int(data.get("total_results"), 0, 0, 10_000_000)
    pp = max(1, per_page)
    if total_results > 0:
        last_page = max(1, math.ceil(total_results / pp))
    elif data.get("next_page"):
        last_page = max(1, requested_page) + 1
    else:
        last_page = max(1, requested_page)
    return {
        "source": "pexels",
        "page": max(1, requested_page),
        "last_page": last_page,
        "total": total_results or len(items),
        "items": items,
    }


def _select_pexels_video_files(video_files: list[Any]) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
    valid_all = [
        vf
        for vf in video_files
        if isinstance(vf, dict) and sanitize_source_url("pexels-video", str(vf.get("link") or ""))
    ]
    if not valid_all:
        return None, None
    mp4_files = [vf for vf in valid_all if str(vf.get("file_type") or "").lower() == "video/mp4"]
    pool = mp4_files if mp4_files else valid_all

    def dims(vf: dict[str, Any]) -> tuple[int, int]:
        return (
            _clamp_int(vf.get("width"), 0, 0, 100000),
            _clamp_int(vf.get("height"), 0, 0, 100000),
        )

    def area(vf: dict[str, Any]) -> int:
        w, h = dims(vf)
        return w * h

    within_4k = [vf for vf in pool if 0 < dims(vf)[1] <= 2160]
    best = max(within_4k if within_4k else pool, key=area)

    mid_previews = [vf for vf in pool if 360 <= dims(vf)[1] <= 720]
    if mid_previews:
        preview = min(mid_previews, key=area)
    else:
        preview = min(pool, key=lambda vf: area(vf) if area(vf) > 0 else 10**12)
    return best, preview


def parse_pexels_videos(
    data: dict[str, Any], requested_page: int = 1, per_page: int = 24
) -> dict[str, Any]:
    err = data.get("error")
    if err:
        raise DownloaderError(f"Pexels Videos error: {err}")
    raw_items = data.get("videos") or []
    items: list[dict[str, Any]] = []
    for video in raw_items:
        if not isinstance(video, dict):
            continue
        item_id = str(video.get("id") or "").strip()
        video_files = video.get("video_files") if isinstance(video.get("video_files"), list) else []
        best, preview = _select_pexels_video_files(video_files)
        if not item_id or best is None:
            continue
        full_url = sanitize_source_url("pexels-video", str(best.get("link") or ""))
        if not full_url:
            continue
        preview_url = sanitize_source_url("pexels-video", str((preview or best).get("link") or "")) or full_url
        thumb_url = sanitize_source_url("pexels-video", str(video.get("image") or ""))
        if not thumb_url:
            pics = video.get("video_pictures") if isinstance(video.get("video_pictures"), list) else []
            for pic in pics:
                if isinstance(pic, dict):
                    cand_thumb = sanitize_source_url("pexels-video", str(pic.get("picture") or ""))
                    if cand_thumb:
                        thumb_url = cand_thumb
                        break
        width = _clamp_int(best.get("width") or video.get("width"), 0, 0, 100000)
        height = _clamp_int(best.get("height") or video.get("height"), 0, 0, 100000)
        user = video.get("user") if isinstance(video.get("user"), dict) else {}
        user_name = str(user.get("name") or "").strip()
        link = str(video.get("url") or user.get("url") or "").strip()
        items.append(
            {
                "id": item_id,
                "source": "pexels-video",
                "media_type": "video",
                "full_url": full_url,
                "preview_url": preview_url,
                "thumb_url": thumb_url,
                "resolution": f"{width}x{height}" if width and height else "",
                "file_size": _clamp_int(best.get("size"), 0, 0, MAX_VIDEO_BYTES * 4),
                "duration": _clamp_int(video.get("duration"), 0, 0, 86400),
                "purity": "sfw",
                "category": "video",
                "title": "",
                "attribution": f"Video by {user_name} on Pexels" if user_name else "",
                "attribution_url": link,
                "track_url": "",
                "downloaded": False,
                "local_path": "",
            }
        )
    total_results = _clamp_int(data.get("total_results"), 0, 0, 10_000_000)
    pp = max(1, per_page)
    if total_results > 0:
        last_page = max(1, math.ceil(total_results / pp))
    elif data.get("next_page"):
        last_page = max(1, requested_page) + 1
    else:
        last_page = max(1, requested_page)
    return {
        "source": "pexels-video",
        "page": max(1, requested_page),
        "last_page": last_page,
        "total": total_results or len(items),
        "items": items,
    }


def parse_pixabay_videos(
    data: dict[str, Any], requested_page: int = 1, per_page: int = 24
) -> dict[str, Any]:
    err = data.get("error")
    if err:
        raise DownloaderError(f"Pixabay Videos error: {err}")
    raw_items = data.get("hits") or []
    items: list[dict[str, Any]] = []
    for hit in raw_items:
        if not isinstance(hit, dict):
            continue
        item_id = str(hit.get("id") or "").strip()
        videos = hit.get("videos") if isinstance(hit.get("videos"), dict) else {}
        if not item_id or not videos:
            continue
        best_entry: dict[str, Any] | None = None
        best_url = ""
        for variant in ("large", "medium", "small", "tiny"):
            cand = videos.get(variant)
            if isinstance(cand, dict):
                cand_url = sanitize_source_url("pixabay-video", str(cand.get("url") or ""))
                if cand_url:
                    best_entry = cand
                    best_url = cand_url
                    break
        if best_entry is None:
            continue
        preview_url = best_url
        for variant in ("tiny", "small", "medium", "large"):
            cand = videos.get(variant)
            if isinstance(cand, dict):
                cand_url = sanitize_source_url("pixabay-video", str(cand.get("url") or ""))
                if cand_url:
                    preview_url = cand_url
                    break
        thumb_url = ""
        for variant in ("medium", "large", "small", "tiny"):
            cand = videos.get(variant)
            if isinstance(cand, dict):
                cand_thumb = sanitize_source_url("pixabay-video", str(cand.get("thumbnail") or ""))
                if cand_thumb:
                    thumb_url = cand_thumb
                    break
        if not thumb_url:
            picture_id = str(hit.get("picture_id") or "").strip()
            if picture_id and ITEM_ID_RE.fullmatch(picture_id):
                thumb_url = sanitize_source_url(
                    "pixabay-video", f"https://i.vimeocdn.com/video/{picture_id}_640x360.jpg"
                )
        width = _clamp_int(best_entry.get("width"), 0, 0, 100000)
        height = _clamp_int(best_entry.get("height"), 0, 0, 100000)
        user_name = str(hit.get("user") or "").strip()
        items.append(
            {
                "id": item_id,
                "source": "pixabay-video",
                "media_type": "video",
                "full_url": best_url,
                "preview_url": preview_url,
                "thumb_url": thumb_url,
                "resolution": f"{width}x{height}" if width and height else "",
                "file_size": _clamp_int(best_entry.get("size"), 0, 0, MAX_VIDEO_BYTES * 4),
                "duration": _clamp_int(hit.get("duration"), 0, 0, 86400),
                "purity": "sfw",
                "category": str(hit.get("type") or "video"),
                "title": str(hit.get("tags") or "").strip(),
                "attribution": f"Video by {user_name} on Pixabay" if user_name else "",
                "attribution_url": str(hit.get("pageURL") or "").strip(),
                "track_url": "",
                "downloaded": False,
                "local_path": "",
            }
        )
    # Pixabay caps searchable results via totalHits (max ~500).
    total_hits = _clamp_int(data.get("totalHits"), 0, 0, 10_000_000)
    total = _clamp_int(data.get("total"), total_hits or len(items), 0, 10_000_000)
    pp = max(1, per_page)
    last_page = max(1, math.ceil(total_hits / pp)) if total_hits > 0 else max(1, requested_page)
    return {
        "source": "pixabay-video",
        "page": max(1, requested_page),
        "last_page": last_page,
        "total": total,
        "items": items,
    }


def _default_wallpapers_dir(
    *,
    env: dict[str, str] | None = None,
    user_dirs_path: Path | None = None,
    home_dir: Path | None = None,
) -> Path:
    env_map = os.environ if env is None else env
    home = (Path.home() if home_dir is None else home_dir).expanduser()
    home_resolved = home.resolve()

    def _normalize_pictures_path(raw: str) -> Path | None:
        cleaned = raw.strip()
        if not cleaned or "\x00" in cleaned:
            return None
        if len(cleaned) >= 2 and cleaned[0] == cleaned[-1] and cleaned[0] in ('"', "'"):
            cleaned = cleaned[1:-1].strip()
        if not cleaned or "\x00" in cleaned:
            return None
        cleaned = cleaned.replace("${HOME}", str(home)).replace("$HOME", str(home))
        if cleaned.startswith("~/"):
            cleaned = str(home / cleaned[2:])
        elif cleaned == "~":
            cleaned = str(home)
        candidate = Path(cleaned)
        if not candidate.is_absolute():
            return None
        resolved = candidate.resolve()
        # XDG disables a user directory by pointing it directly at $HOME.
        if resolved == home_resolved:
            return None
        return resolved

    env_pics = _normalize_pictures_path(str(env_map.get("XDG_PICTURES_DIR") or ""))
    if env_pics is not None:
        return env_pics / "Wallpapers"

    if user_dirs_path is not None:
        cfg_file = user_dirs_path
    else:
        xdg_cfg = str(env_map.get("XDG_CONFIG_HOME") or "").strip()
        cfg_root = Path(os.path.expanduser(xdg_cfg)) if xdg_cfg else home / ".config"
        cfg_file = cfg_root / "user-dirs.dirs"

    if cfg_file.is_file():
        try:
            for line in cfg_file.read_text(encoding="utf-8", errors="ignore").splitlines():
                stripped = line.strip()
                if not stripped or stripped.startswith("#"):
                    continue
                if stripped.startswith("XDG_PICTURES_DIR="):
                    value = stripped.split("=", 1)[1]
                    pics_dir = _normalize_pictures_path(value)
                    if pics_dir is not None:
                        return pics_dir / "Wallpapers"
                    break
        except OSError:
            pass

    return (home / "Pictures" / "Wallpapers").resolve()


def _resolve_dest_dir(
    raw_dir: str,
    *,
    env: dict[str, str] | None = None,
    user_dirs_path: Path | None = None,
    home_dir: Path | None = None,
) -> Path:
    value = str(raw_dir or "").strip()
    if value.lower().startswith("file://"):
        parsed = urllib.parse.urlparse(value)
        if parsed.netloc not in ("", "localhost"):
            raise DownloaderError("Invalid destination directory")
        value = urllib.parse.unquote(parsed.path or "").strip()
    if not value:
        return _default_wallpapers_dir(env=env, user_dirs_path=user_dirs_path, home_dir=home_dir)
    if "\x00" in value:
        raise DownloaderError("Invalid destination directory")
    return Path(os.path.expanduser(value)).resolve()


def _truncate_utf8(text: str, max_bytes: int) -> str:
    if max_bytes <= 0 or not text:
        return ""
    encoded = text.encode("utf-8")
    if len(encoded) <= max_bytes:
        return text
    out: list[str] = []
    used = 0
    for ch in text:
        size = len(ch.encode("utf-8"))
        if used + size > max_bytes:
            break
        out.append(ch)
        used += size
    return "".join(out)


def _sanitize_we_filename(title: str, *, max_bytes: int = 140) -> str:
    normalized = unicodedata.normalize("NFC", str(title or ""))
    cleaned_chars: list[str] = []
    for ch in normalized:
        if unicodedata.category(ch) in ("Cc", "Cf"):
            continue
        if ch in '/\\:*?"<>|\r\n\t':
            cleaned_chars.append(" ")
        else:
            cleaned_chars.append(ch)
    collapsed = re.sub(r"\s+", " ", "".join(cleaned_chars))
    trimmed = collapsed.strip(" .").rstrip(" -")
    if not trimmed:
        return ""
    truncated = _truncate_utf8(trimmed, max_bytes)
    return truncated.strip(" .").rstrip(" -")


def _extract_we_bridge_id_from_stem(stem: str) -> str | None:
    match = WE_BRIDGE_STEM_RE.fullmatch(str(stem or ""))
    if not match:
        return None
    item_id = match.group(1) or match.group(2) or ""
    if not item_id or item_id.lstrip("0") == "":
        return None
    return item_id


def _resolve_we_video_stem(
    dest_dir: Path,
    clean_id: str,
    title: str,
    media_src: Path,
    data_dir: Path | None,
) -> str:
    base = _sanitize_we_filename(title, max_bytes=140) or f"steam-{clean_id}"
    short_base = _truncate_utf8(base, 115).strip(" .").rstrip(" -") or "steam"
    disambiguated = f"{short_base} ({clean_id})"
    resolved_dest = dest_dir.resolve()
    owned_name = ""
    owned_stem = ""
    try:
        idx_entry = load_we_index(data_dir).get(clean_id)
        if isinstance(idx_entry, dict):
            idx_media = str(idx_entry.get("media_path") or "").strip()
            if idx_media:
                idx_path = Path(idx_media)
                if idx_path.parent.resolve() == resolved_dest:
                    owned_name = idx_path.name
                    owned_stem = idx_path.stem
    except OSError:
        pass

    def _stem_has_foreign_file(candidate_stem: str) -> bool:
        for cand_ext in OPTIMIZABLE_VIDEO_EXTENSIONS:
            cand = dest_dir / f"{candidate_stem}.{cand_ext}"
            if not (cand.exists() or cand.is_symlink()):
                continue
            if owned_name and cand.name == owned_name:
                continue
            if cand.exists() and not cand.is_symlink() and _is_samefile(cand, media_src):
                continue
            return True
        return False

    def _is_owned_disambiguated(stem: str) -> bool:
        if stem == disambiguated:
            return True
        prefix = f"{disambiguated}-"
        if stem.startswith(prefix):
            suffix = stem[len(prefix):]
            return suffix.isascii() and suffix.isdigit() and int(suffix) >= 2
        return False

    def _pick_disambiguated() -> str:
        if not _stem_has_foreign_file(disambiguated):
            return disambiguated
        counter = 2
        while True:
            cand = f"{disambiguated}-{counter}"
            if not _stem_has_foreign_file(cand):
                return cand
            counter += 1

    if owned_stem and _is_owned_disambiguated(owned_stem) and not _stem_has_foreign_file(owned_stem):
        return owned_stem
    if _extract_we_bridge_id_from_stem(base) is not None:
        return _pick_disambiguated()
    if not _stem_has_foreign_file(base):
        return base
    return _pick_disambiguated()


def _cleanup_legacy_we_video_files(
    dest_dir: Path,
    clean_id: str,
    keep_path: Path,
    *,
    data_dir: Path | None = None,
) -> None:
    dest_resolved = dest_dir.resolve()
    keep_name = keep_path.name
    candidates: list[Path] = [
        dest_dir / f"steam-{clean_id}.{ext}" for ext in (*ALL_MEDIA_EXTENSIONS, "mkv", "mov")
    ]
    try:
        idx_entry = load_we_index(data_dir).get(clean_id)
        if isinstance(idx_entry, dict):
            old_media = str(idx_entry.get("media_path") or "").strip()
            if old_media:
                candidates.append(Path(old_media))
    except Exception:
        pass
    seen: set[str] = set()
    for cand in candidates:
        name = cand.name
        if not name or name == keep_name or name in seen:
            continue
        seen.add(name)
        try:
            if cand.parent.resolve() != dest_resolved:
                continue
            if cand.is_symlink() or cand.is_file():
                cand.unlink(missing_ok=True)
        except OSError:
            pass


def _cleanup_legacy_we_scene_files(
    dest_dir: Path,
    clean_id: str,
    scene_stem: str,
    keep_path: Path,
    *,
    data_dir: Path | None = None,
) -> None:
    dest_resolved = dest_dir.resolve()
    keep_name = keep_path.name
    scene_exts = ("png", "gif", "jpg", "jpeg", "webp", "bmp", "avif", "heic")
    candidates: list[Path] = [dest_dir / f"{scene_stem}.{ext}" for ext in scene_exts]
    candidates.extend(dest_dir / f"we-{clean_id}.{ext}" for ext in scene_exts)
    try:
        idx_entry = load_we_index(data_dir).get(clean_id)
        if isinstance(idx_entry, dict):
            old_bridge = str(idx_entry.get("bridge_path") or "").strip()
            if old_bridge:
                candidates.append(Path(old_bridge))
    except Exception:
        pass
    seen: set[str] = set()
    for cand in candidates:
        name = cand.name
        if not name or name == keep_name or name in seen:
            continue
        seen.add(name)
        try:
            if cand.parent.resolve() != dest_resolved:
                continue
            if cand.is_symlink() or cand.is_file():
                cand.unlink(missing_ok=True)
        except OSError:
            pass


def _file_source_fingerprint(path: Path) -> dict[str, Any]:
    resolved = path.resolve()
    st = resolved.stat()
    return {
        "source_path": str(resolved),
        "source_size": int(st.st_size),
        "source_mtime_ns": int(st.st_mtime_ns),
        "source_ino": int(st.st_ino),
    }


def _we_video_source_matches(
    idx_entry: dict[str, Any] | None,
    current_fp: dict[str, Any],
    *,
    dest_path: Path,
) -> bool | None:
    if not isinstance(idx_entry, dict):
        return None
    if not all(k in idx_entry for k in ("source_path", "source_size", "source_mtime_ns")):
        return None
    recorded_media = str(idx_entry.get("media_path") or "").strip()
    if recorded_media:
        try:
            if os.path.realpath(recorded_media) != os.path.realpath(str(dest_path)):
                return False
        except OSError:
            return False
    if str(idx_entry.get("source_path") or "") != current_fp["source_path"]:
        return False
    if idx_entry.get("source_size") != current_fp["source_size"]:
        return False
    if idx_entry.get("source_mtime_ns") != current_fp["source_mtime_ns"]:
        return False
    if "source_ino" in idx_entry and idx_entry.get("source_ino") != current_fp["source_ino"]:
        return False
    return True


def _update_we_video_index(
    clean_id: str,
    info: dict[str, Any],
    media_path: Path,
    *,
    source_fp: dict[str, Any] | None = None,
    data_dir: Path | None = None,
) -> None:
    entry: dict[str, Any] = {
        "we_type": "video",
        "title": info["title"],
        "item_dir": info["item_dir"],
        "media_path": str(media_path),
        "updated_at": int(time.time()),
    }
    if source_fp is not None:
        entry.update(source_fp)
    update_we_index(clean_id, entry, data_dir=data_dir)


def scan_downloaded_files(dest_dir: Path, *, data_dir: Path | None = None) -> dict[str, str]:
    found: dict[str, str] = {}
    if not dest_dir.is_dir():
        return found
    try:
        entries = list(dest_dir.iterdir())
    except OSError:
        return found
    ext_set = frozenset(ALL_MEDIA_EXTENSIONS) | {"mkv", "mov"}
    for entry in entries:
        if entry.name.startswith(".") or not entry.is_file():
            continue
        stem, dot, ext = entry.name.rpartition(".")
        if not dot or ext.lower() not in ext_set:
            continue
        matched = False
        for source in VALID_SOURCES:
            prefix = f"{source}-"
            if stem.startswith(prefix):
                item_id = stem[len(prefix) :]
                if item_id and ITEM_ID_RE.fullmatch(item_id) and ".." not in item_id:
                    found.setdefault(f"{source}:{item_id}", str(entry))
                matched = True
                break
        if not matched and ext.lower() in IMAGE_EXTENSIONS:
            bridge_id = _extract_we_bridge_id_from_stem(stem)
            if bridge_id is not None:
                key = f"steam:{bridge_id}"
                if ext.lower() == "png":
                    found[key] = str(entry)
                else:
                    found.setdefault(key, str(entry))

    try:
        dest_resolved = dest_dir.resolve()
        we_index = load_we_index(data_dir)
    except Exception:
        return found

    for wid, meta_entry in we_index.items():
        wid_str = str(wid or "").strip()
        if not WORKSHOP_ID_RE.fullmatch(wid_str) or wid_str.lstrip("0") == "":
            continue
        if not isinstance(meta_entry, dict):
            continue
        raw_path = str(meta_entry.get("bridge_path") or meta_entry.get("media_path") or "").strip()
        if not raw_path:
            continue
        cand = Path(raw_path)
        if cand.name.startswith("."):
            continue
        try:
            if cand.parent.resolve() != dest_resolved or not cand.is_file():
                continue
        except OSError:
            continue
        cand_ext = cand.suffix.lstrip(".").lower()
        if cand_ext not in ext_set:
            continue
        key = f"steam:{wid_str}"
        existing = found.get(key)
        if existing is None:
            found[key] = str(cand)
        elif cand_ext == "png" or not existing.lower().endswith(".png"):
            found[key] = str(cand)
    return found


def find_existing_file(dest_dir: Path, source: str, item_id: str) -> Path | None:
    src = validate_source(source)
    clean_id = validate_item_id(item_id)
    if not dest_dir.is_dir():
        return None
    for ext in ALL_MEDIA_EXTENSIONS:
        candidate = dest_dir / f"{src}-{clean_id}.{ext}"
        if candidate.is_file():
            return candidate
    return None


def _open_part_file(dest_dir: Path, source: str, item_id: str) -> tuple[int, Path]:
    global _part_seq
    pid = os.getpid()
    for _ in range(16):
        _part_seq += 1
        part_path = dest_dir / f".{source}-{item_id}.{pid}.{_part_seq}.part"
        try:
            fd = os.open(
                str(part_path),
                os.O_WRONLY | os.O_CREAT | os.O_EXCL,
                0o600,
            )
            return fd, part_path
        except FileExistsError:
            continue
    raise DownloaderError("Could not allocate temporary download file")


def validate_video_optimize_config(raw: Any) -> dict[str, Any]:
    defaults: dict[str, Any] = {
        "enabled": False,
        "max_resolution": "1080p",
        "max_fps": 30,
        "encoder": "auto",
        "strip_audio": True,
    }
    if raw is None:
        return defaults
    if not isinstance(raw, dict):
        raise DownloaderError("video_optimize must be an object")

    enabled = raw.get("enabled", defaults["enabled"])
    if not isinstance(enabled, bool):
        raise DownloaderError("video_optimize.enabled must be a boolean")

    strip_audio = raw.get("strip_audio", defaults["strip_audio"])
    if not isinstance(strip_audio, bool):
        raise DownloaderError("video_optimize.strip_audio must be a boolean")

    raw_res = raw.get("max_resolution", defaults["max_resolution"])
    if not isinstance(raw_res, str):
        raise DownloaderError("video_optimize.max_resolution must be a string")
    max_resolution = raw_res.strip().lower()
    if max_resolution not in VIDEO_RESOLUTION_LIMITS:
        raise DownloaderError(f"Unsupported video_optimize.max_resolution: {max_resolution or 'empty'}")

    raw_fps = raw.get("max_fps", defaults["max_fps"])
    if isinstance(raw_fps, bool):
        raise DownloaderError("video_optimize.max_fps cannot be a boolean")
    if isinstance(raw_fps, int):
        max_fps = raw_fps
    elif isinstance(raw_fps, str) and raw_fps.strip().isascii() and raw_fps.strip().isdigit():
        max_fps = int(raw_fps.strip(), 10)
    else:
        raise DownloaderError(f"Unsupported video_optimize.max_fps: {raw_fps!r}")
    if max_fps not in VIDEO_ALLOWED_FPS:
        raise DownloaderError(f"Unsupported video_optimize.max_fps: {max_fps}")

    raw_enc = raw.get("encoder", defaults["encoder"])
    if not isinstance(raw_enc, str):
        raise DownloaderError("video_optimize.encoder must be a string")
    encoder = raw_enc.strip().lower()
    if encoder not in VIDEO_ALLOWED_ENCODERS:
        raise DownloaderError(f"Unsupported video_optimize.encoder: {encoder or 'empty'}")

    return {
        "enabled": enabled,
        "max_resolution": max_resolution,
        "max_fps": max_fps,
        "encoder": encoder,
        "strip_audio": strip_audio,
    }


def _parse_ffprobe_rate(raw: Any) -> float:
    text = str(raw or "").strip()
    if not text or text.upper() == "N/A":
        return 0.0
    if "/" in text:
        parts = text.split("/", 1)
        try:
            num = float(parts[0])
            den = float(parts[1])
        except ValueError:
            return 0.0
        if den <= 0.0 or num <= 0.0:
            return 0.0
        rate = num / den
    else:
        try:
            rate = float(text)
        except ValueError:
            return 0.0
    return rate if math.isfinite(rate) and rate > 0.0 else 0.0


def _parse_positive_float(raw: Any) -> float:
    text = str(raw or "").strip()
    if not text or text.upper() == "N/A":
        return 0.0
    try:
        value = float(text)
    except ValueError:
        return 0.0
    return value if math.isfinite(value) and value > 0.0 else 0.0


def _parse_nonneg_int(raw: Any) -> int | None:
    if raw is None or isinstance(raw, bool):
        return None
    text = str(raw).strip()
    if not text or text.upper() == "N/A":
        return None
    try:
        value = int(text, 10)
    except ValueError:
        return None
    return value if value >= 0 else None


def _extract_stream_rotation(stream: dict[str, Any]) -> int:
    side_data = stream.get("side_data_list")
    if isinstance(side_data, list):
        for entry in side_data:
            if not isinstance(entry, dict) or "rotation" not in entry:
                continue
            try:
                rot = float(entry["rotation"])
            except (TypeError, ValueError):
                continue
            if math.isfinite(rot):
                return int(round(rot))
    tags = stream.get("tags")
    if isinstance(tags, dict) and "rotate" in tags:
        try:
            rot = float(tags["rotate"])
        except (TypeError, ValueError):
            return 0
        if math.isfinite(rot):
            return int(round(rot))
    return 0


def probe_video_stream(
    path: Path,
    *,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    detected_ext: str | None = None,
) -> dict[str, Any] | None:
    ffprobe_bin = which("ffprobe")
    if not ffprobe_bin:
        return None
    argv = [
        ffprobe_bin,
        "-v",
        "error",
        "-select_streams",
        "v:0",
        "-show_entries",
        "stream=width,height,r_frame_rate,avg_frame_rate,codec_name,pix_fmt,refs,bit_rate:stream_tags=rotate:stream_side_data=rotation:format=duration,bit_rate,size",
        "-of",
        "json",
        "--",
        str(path),
    ]
    try:
        proc = run_cmd(
            argv,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=VIDEO_PROBE_TIMEOUT_SECONDS,
            shell=False,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if getattr(proc, "returncode", 1) != 0:
        return None
    try:
        payload = json.loads(str(getattr(proc, "stdout", "") or "{}"))
    except (TypeError, ValueError):
        return None
    streams = payload.get("streams") or []
    if not isinstance(streams, list) or not streams or not isinstance(streams[0], dict):
        return None
    stream = streams[0]
    fmt = payload.get("format") if isinstance(payload.get("format"), dict) else {}

    width = _parse_nonneg_int(stream.get("width")) or 0
    height = _parse_nonneg_int(stream.get("height")) or 0
    if width <= 0 or height <= 0:
        return None
    if abs(_extract_stream_rotation(stream)) % 180 == 90:
        width, height = height, width

    avg_fps = _parse_ffprobe_rate(stream.get("avg_frame_rate"))
    raw_fps = _parse_ffprobe_rate(stream.get("r_frame_rate"))
    fps = avg_fps if avg_fps > 0.0 else raw_fps

    duration = _parse_positive_float(fmt.get("duration"))
    size = _parse_nonneg_int(fmt.get("size")) or 0
    if size <= 0:
        try:
            size = path.stat().st_size
        except OSError:
            size = 0

    bitrate_bps = _parse_positive_float(stream.get("bit_rate"))
    if bitrate_bps <= 0.0:
        bitrate_bps = _parse_positive_float(fmt.get("bit_rate"))
    if bitrate_bps <= 0.0 and duration > 0.0 and size > 0:
        bitrate_bps = (size * 8.0) / duration

    ext = (detected_ext if detected_ext is not None else path.suffix.lstrip(".")).strip().lower()
    return {
        "width": width,
        "height": height,
        "fps": fps,
        "codec": str(stream.get("codec_name") or "").strip().lower(),
        "pix_fmt": str(stream.get("pix_fmt") or "").strip().lower(),
        "refs": _parse_nonneg_int(stream.get("refs")),
        "bitrate_mbps": bitrate_bps / 1_000_000.0 if bitrate_bps > 0.0 else 0.0,
        "duration": duration,
        "size": size,
        "ext": ext,
    }


def _orientation_bounds(width: int, height: int, max_resolution: str) -> tuple[int, int, float]:
    max_w, max_h, max_mbps = VIDEO_RESOLUTION_LIMITS[max_resolution]
    if max_w > 0 and max_h > 0 and height > width:
        return max_h, max_w, max_mbps
    return max_w, max_h, max_mbps


def needs_video_optimization(
    meta: dict[str, Any] | None,
    cfg: dict[str, Any],
) -> tuple[bool, str]:
    if meta is None:
        return True, "probe_unavailable"
    ext = str(meta.get("ext") or "").strip().lower()
    if ext != "mp4":
        return True, "container"
    if str(meta.get("codec") or "").strip().lower() != "h264":
        return True, "codec"
    if str(meta.get("pix_fmt") or "").strip().lower() != "yuv420p":
        return True, "pix_fmt"
    refs = meta.get("refs")
    if isinstance(refs, int) and not isinstance(refs, bool) and refs > 4:
        return True, "refs"

    width = int(meta.get("width") or 0)
    height = int(meta.get("height") or 0)
    bound_w, bound_h, max_mbps = _orientation_bounds(width, height, cfg["max_resolution"])
    if bound_w > 0 and bound_h > 0 and (width > bound_w or height > bound_h):
        return True, "resolution"

    max_fps = int(cfg.get("max_fps") or 0)
    fps = float(meta.get("fps") or 0.0)
    if max_fps > 0 and fps > max_fps + 0.5:
        return True, "fps"

    bitrate_mbps = float(meta.get("bitrate_mbps") or 0.0)
    if max_mbps > 0.0 and bitrate_mbps > max_mbps:
        return True, "bitrate"

    return False, "already_optimal"


def _discover_vaapi_candidates(
    *,
    drm_root: Path = Path("/sys/class/drm"),
    dev_root: Path = Path("/dev/dri"),
    dri_paths: tuple[str, ...] | None = None,
    dri_dirs: tuple[Path, ...] | list[Path] | None = None,
    arch: str | None = None,
    env: dict[str, str] | None = None,
) -> list[tuple[str, dict[str, str | None]]]:
    base_env = os.environ if env is None else env
    candidates: list[tuple[str, dict[str, str | None]]] = []
    if not drm_root.is_dir():
        return candidates
    for entry in sorted(drm_root.glob("renderD*"), key=lambda p: p.name):
        dev_node = dev_root / entry.name
        if not dev_node.exists():
            continue
        driver_link = entry / "device" / "driver"
        try:
            driver_name = driver_link.resolve().name.lower()
        except OSError:
            continue
        if driver_name not in VAAPI_DRIVERS:
            continue
        overrides: dict[str, str | None] = {}
        if driver_name in ("i915", "xe"):
            vaapi = discover_vaapi_driver(
                "intel",
                dri_dirs=dri_dirs,
                dri_paths=dri_paths,
                arch=arch,
                base_env=base_env,
            )
            if vaapi:
                overrides["LIBVA_DRIVER_NAME"] = vaapi
            elif str(base_env.get("LIBVA_DRIVER_NAME") or "").strip().lower() == "nvidia":
                overrides["LIBVA_DRIVER_NAME"] = None
        elif driver_name in ("amdgpu", "radeon"):
            vaapi = discover_vaapi_driver(
                "amd",
                dri_dirs=dri_dirs,
                dri_paths=dri_paths,
                arch=arch,
                base_env=base_env,
            )
            if vaapi:
                overrides["LIBVA_DRIVER_NAME"] = vaapi
            elif dri_paths is not None:
                overrides["LIBVA_DRIVER_NAME"] = "radeonsi"
        candidates.append((str(dev_node), overrides))
    return candidates


def _apply_env_overrides(
    base_env: dict[str, str],
    overrides: dict[str, str | None],
) -> dict[str, str]:
    merged = dict(base_env)
    for key, value in overrides.items():
        if value is None:
            merged.pop(key, None)
        else:
            merged[key] = value
    return merged


def _run_encoder_probe(
    argv: list[str],
    *,
    run_cmd: Callable[..., Any],
    child_env: dict[str, str],
) -> bool:
    try:
        proc = run_cmd(
            argv,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=VIDEO_ENCODER_PROBE_TIMEOUT_SECONDS,
            shell=False,
            env=child_env,
        )
        return getattr(proc, "returncode", 1) == 0
    except (OSError, subprocess.SubprocessError):
        return False


def detect_video_encoder(
    mode: str,
    *,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    env: dict[str, str] | None = None,
    vaapi_candidates: list[tuple[str, dict[str, str | None]]] | None = None,
) -> dict[str, Any]:
    norm_mode = str(mode or "auto").strip().lower()
    if norm_mode not in VIDEO_ALLOWED_ENCODERS:
        norm_mode = "auto"

    ffmpeg_bin = which("ffmpeg")
    ffprobe_bin = which("ffprobe")
    ffmpeg_ready = bool(ffmpeg_bin)
    ffprobe_ready = bool(ffprobe_bin)
    unavailable = {
        "ffmpeg_ready": ffmpeg_ready,
        "ffprobe_ready": ffprobe_ready,
        "name": None,
        "hardware": False,
        "label": "Unavailable",
        "device": None,
        "env_overrides": {},
        "vaapi_rc_mode": "",
    }
    if not ffmpeg_bin or not ffprobe_bin:
        return unavailable

    base_env = dict(os.environ if env is None else env)
    order: list[str]
    if norm_mode == "auto":
        order = ["nvenc", "vaapi", "cpu"]
    else:
        order = [norm_mode]

    for candidate in order:
        if candidate == "nvenc":
            probe_argv = [
                ffmpeg_bin,
                "-hide_banner",
                "-loglevel",
                "error",
                "-f",
                "lavfi",
                "-i",
                "color=c=black:s=256x256:d=0.1",
                "-frames:v",
                "1",
                "-c:v",
                "h264_nvenc",
                "-pix_fmt",
                "yuv420p",
                "-preset",
                "p4",
                "-rc",
                "vbr",
                "-cq",
                "23",
                "-b:v",
                "0",
                "-maxrate",
                "6M",
                "-bufsize",
                "12M",
                "-bf",
                "2",
                "-refs",
                "4",
                "-f",
                "null",
                "-",
            ]
            if _run_encoder_probe(probe_argv, run_cmd=run_cmd, child_env=base_env):
                return {
                    "ffmpeg_ready": True,
                    "ffprobe_ready": True,
                    "name": "h264_nvenc",
                    "hardware": True,
                    "label": "NVIDIA NVENC",
                    "device": None,
                    "env_overrides": {},
                    "vaapi_rc_mode": "",
                }
        elif candidate == "vaapi":
            nodes = (
                _discover_vaapi_candidates(env=base_env)
                if vaapi_candidates is None
                else vaapi_candidates
            )
            for device, overrides in nodes:
                child_env = _apply_env_overrides(base_env, overrides)
                for rc_mode, rc_args in (
                    ("VBR", ["-rc_mode", "VBR", "-b:v", "4M", "-maxrate", "6M", "-bufsize", "12M"]),
                    ("CQP", ["-rc_mode", "CQP", "-qp", "23"]),
                ):
                    probe_argv = [
                        ffmpeg_bin,
                        "-hide_banner",
                        "-loglevel",
                        "error",
                        "-vaapi_device",
                        device,
                        "-f",
                        "lavfi",
                        "-i",
                        "color=c=black:s=256x256:d=0.1",
                        "-frames:v",
                        "1",
                        "-vf",
                        "format=nv12,hwupload",
                        "-c:v",
                        "h264_vaapi",
                        *rc_args,
                        "-bf",
                        "2",
                        "-refs",
                        "4",
                        "-f",
                        "null",
                        "-",
                    ]
                    if _run_encoder_probe(probe_argv, run_cmd=run_cmd, child_env=child_env):
                        return {
                            "ffmpeg_ready": True,
                            "ffprobe_ready": True,
                            "name": "h264_vaapi",
                            "hardware": True,
                            "label": "VAAPI (Hardware)",
                            "device": device,
                            "env_overrides": dict(overrides),
                            "vaapi_rc_mode": rc_mode,
                        }
        elif candidate == "cpu":
            probe_argv = [
                ffmpeg_bin,
                "-hide_banner",
                "-loglevel",
                "error",
                "-f",
                "lavfi",
                "-i",
                "color=c=black:s=256x256:d=0.1",
                "-frames:v",
                "1",
                "-c:v",
                "libx264",
                "-preset",
                "veryfast",
                "-pix_fmt",
                "yuv420p",
                "-bf",
                "2",
                "-refs",
                "4",
                "-f",
                "null",
                "-",
            ]
            if _run_encoder_probe(probe_argv, run_cmd=run_cmd, child_env=base_env):
                return {
                    "ffmpeg_ready": True,
                    "ffprobe_ready": True,
                    "name": "libx264",
                    "hardware": False,
                    "label": "CPU (libx264)",
                    "device": None,
                    "env_overrides": {},
                    "vaapi_rc_mode": "",
                }

    return unavailable


def _format_video_opt_summary(cfg: dict[str, Any], encoder_label: str = "") -> str:
    res_label = "Original" if cfg["max_resolution"] == "original" else cfg["max_resolution"]
    fps_label = "orig fps" if int(cfg["max_fps"]) == 0 else f"{cfg['max_fps']}fps"
    parts = [res_label, fps_label]
    if encoder_label:
        parts.append(encoder_label)
    return " · ".join(parts)


def build_ffmpeg_optimize_cmd(
    src: Path,
    dst_tmp: Path,
    meta: dict[str, Any] | None,
    cfg: dict[str, Any],
    encoder_info: dict[str, Any],
    *,
    ffmpeg_bin: str = "ffmpeg",
) -> list[str]:
    encoder = str(encoder_info.get("name") or "")
    if encoder not in ("h264_nvenc", "h264_vaapi", "libx264"):
        raise DownloaderError(f"Unsupported video encoder: {encoder or 'none'}")

    width = int((meta or {}).get("width") or 0)
    height = int((meta or {}).get("height") or 0)
    fps = float((meta or {}).get("fps") or 0.0)
    bound_w, bound_h, max_mbps = _orientation_bounds(width, height, cfg["max_resolution"])
    cap_mbps = max(1, int(round(max_mbps)))
    target_mbps = max(1, int(round(cap_mbps * 0.67)))
    buf_mbps = cap_mbps * 2

    vf_parts: list[str] = []
    if bound_w > 0 and bound_h > 0:
        vf_parts.append(
            f"scale='min(iw,{bound_w})':'min(ih,{bound_h})':force_original_aspect_ratio=decrease:force_divisible_by=2"
        )
    elif width <= 0 or height <= 0 or width % 2 == 1 or height % 2 == 1:
        vf_parts.append("scale=trunc(iw/2)*2:trunc(ih/2)*2")

    max_fps = int(cfg.get("max_fps") or 0)
    if max_fps > 0 and (fps <= 0.0 or fps > max_fps + 0.5):
        vf_parts.append(f"fps={max_fps}")

    cmd: list[str] = [ffmpeg_bin, "-y", "-nostdin", "-hide_banner", "-loglevel", "error"]
    if encoder == "h264_vaapi":
        device = str(encoder_info.get("device") or "")
        if not device:
            raise DownloaderError("VAAPI render device is missing")
        cmd.extend(["-vaapi_device", device])
        vf_parts.append("format=nv12,hwupload")

    cmd.extend(["-i", str(src), "-map", "0:v:0", "-sn", "-dn"])
    if not cfg.get("strip_audio", True):
        cmd.extend(["-map", "0:a:0?"])
    if vf_parts:
        cmd.extend(["-vf", ",".join(vf_parts)])

    cmd.extend(["-c:v", encoder])
    if encoder == "h264_nvenc":
        cmd.extend(
            [
                "-pix_fmt",
                "yuv420p",
                "-preset",
                "p4",
                "-rc",
                "vbr",
                "-cq",
                "23",
                "-b:v",
                "0",
                "-maxrate",
                f"{cap_mbps}M",
                "-bufsize",
                f"{buf_mbps}M",
            ]
        )
    elif encoder == "h264_vaapi":
        if str(encoder_info.get("vaapi_rc_mode") or "VBR").upper() == "CQP":
            cmd.extend(["-rc_mode", "CQP", "-qp", "23"])
        else:
            cmd.extend(
                [
                    "-rc_mode",
                    "VBR",
                    "-b:v",
                    f"{target_mbps}M",
                    "-maxrate",
                    f"{cap_mbps}M",
                    "-bufsize",
                    f"{buf_mbps}M",
                ]
            )
    else:
        cmd.extend(
            [
                "-pix_fmt",
                "yuv420p",
                "-preset",
                "veryfast",
                "-crf",
                "22",
                "-maxrate",
                f"{cap_mbps}M",
                "-bufsize",
                f"{buf_mbps}M",
            ]
        )

    cmd.extend(["-bf", "2", "-refs", "4", "-movflags", "+faststart"])
    if cfg.get("strip_audio", True):
        cmd.append("-an")
    else:
        cmd.extend(["-c:a", "aac", "-b:a", "128k"])
    cmd.extend(["-progress", "pipe:1", "-nostats", str(dst_tmp)])
    return cmd


def _open_opt_tmp_file(dest_dir: Path, stem: str) -> Path:
    global _part_seq
    safe_stem = (re.sub(r"[^A-Za-z0-9._-]+", "_", stem).strip(".") or "video")[:160]
    for _ in range(64):
        _part_seq += 1
        candidate = dest_dir / f".{safe_stem}.{os.getpid()}.{_part_seq}.opt.mp4"
        try:
            fd = os.open(str(candidate), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            os.close(fd)
            return candidate
        except FileExistsError:
            continue
    raise DownloaderError("Could not allocate temporary optimization file")


def _cleanup_sibling_files(
    dest_dir: Path,
    stem: str,
    keep_ext: str,
    extensions: tuple[str, ...] | frozenset[str],
) -> None:
    for other_ext in extensions:
        if other_ext == keep_ext:
            continue
        stale = dest_dir / f"{stem}.{other_ext}"
        if stale.is_symlink() or stale.is_file():
            try:
                stale.unlink()
            except OSError:
                pass


def _is_samefile(path_a: Path, path_b: Path) -> bool:
    try:
        return os.path.samefile(path_a, path_b)
    except OSError:
        return False


def _is_cancelled_error(exc: BaseException) -> bool:
    return isinstance(exc, DownloaderError) and str(exc) == "Download cancelled"


def _require_video_encoder(enc_info: dict[str, Any], cfg: dict[str, Any]) -> None:
    if not enc_info["ffmpeg_ready"] or not enc_info["ffprobe_ready"]:
        raise DownloaderError("ffmpeg and ffprobe are required for video optimization")
    if not enc_info["name"]:
        mode = str(cfg.get("encoder") or "auto")
        raise DownloaderError(
            f"Selected video encoder ({mode}) is not available on this system"
        )


def _iter_lines_with_deadline(stream: Any, deadline: float):
    fd: int | None = None
    try:
        raw_fd = stream.fileno()
        if isinstance(raw_fd, int) and raw_fd >= 0:
            fd = raw_fd
    except (AttributeError, OSError, ValueError):
        fd = None

    if fd is None:
        for raw_line in stream:
            if time.monotonic() >= deadline:
                raise DownloaderError("Video optimization timed out")
            yield raw_line
        return

    buf = bytearray()
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0.0:
            raise DownloaderError("Video optimization timed out")
        ready, _, _ = select.select([fd], [], [], min(remaining, 1.0))
        if not ready:
            continue
        chunk = os.read(fd, 4096)
        if not chunk:
            if buf:
                yield buf.decode("utf-8", errors="replace")
            return
        buf.extend(chunk)
        while True:
            nl = buf.find(b"\n")
            if nl < 0:
                break
            line_bytes = bytes(buf[: nl + 1])
            del buf[: nl + 1]
            yield line_bytes.decode("utf-8", errors="replace")


def optimize_video_file(
    src: Path,
    dst_path: Path,
    meta: dict[str, Any] | None,
    cfg: dict[str, Any],
    encoder_info: dict[str, Any],
    *,
    item_id: str = "",
    stage_prefix: str = "",
    emit: Emitter = emit_event,
    which: Callable[[str], str | None] = shutil.which,
    popen: Callable[..., Any] = subprocess.Popen,
    progress_base: float = 0.0,
    progress_span: float = 1.0,
) -> dict[str, Any]:
    global _active_child
    ffmpeg_bin = which("ffmpeg")
    if not ffmpeg_bin:
        raise DownloaderError("ffmpeg is not installed")
    encoder_label = str(encoder_info.get("label") or encoder_info.get("name") or "")
    summary = _format_video_opt_summary(cfg, encoder_label)
    stage_label = f"{stage_prefix} — {summary}" if stage_prefix else f"Optimizing video ({summary})"

    dst_path.parent.mkdir(parents=True, exist_ok=True)
    try:
        bytes_before = src.stat().st_size
    except OSError:
        bytes_before = 0
    tmp_path: Path | None = None
    child_env = _apply_env_overrides(dict(os.environ), encoder_info.get("env_overrides") or {})
    duration = float((meta or {}).get("duration") or 0.0)
    child: Any | None = None
    committed = False
    last_emit = 0.0

    try:
        tmp_path = _open_opt_tmp_file(dst_path.parent, dst_path.stem)
        argv = build_ffmpeg_optimize_cmd(src, tmp_path, meta, cfg, encoder_info, ffmpeg_bin=ffmpeg_bin)
        emit(
            {
                "type": "progress",
                "id": item_id or dst_path.stem,
                "stage": stage_label,
                "percent": round(max(0.0, min(1.0, progress_base)), 4),
            }
        )
        with tempfile.TemporaryFile(mode="w+t", encoding="utf-8", errors="replace") as err_file:
            deadline = time.monotonic() + VIDEO_OPTIMIZE_TIMEOUT_SECONDS
            child = popen(
                argv,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=err_file,
                text=True,
                bufsize=1,
                start_new_session=True,
                env=child_env,
            )
            _active_child = child
            assert child.stdout is not None
            for raw_line in _iter_lines_with_deadline(child.stdout, deadline):
                line = raw_line.strip()
                if line.startswith("out_time_us=") or line.startswith("out_time_ms="):
                    val = line.split("=", 1)[1].strip()
                    if val and val.upper() != "N/A" and duration > 0.0:
                        try:
                            cur_s = max(0.0, float(val) / 1_000_000.0)
                        except ValueError:
                            continue
                        frac = max(0.0, min(1.0, cur_s / duration))
                        now = time.monotonic()
                        if now - last_emit >= PROGRESS_INTERVAL or frac >= 1.0:
                            last_emit = now
                            emit(
                                {
                                    "type": "progress",
                                    "id": item_id or dst_path.stem,
                                    "stage": stage_label,
                                    "percent": round(
                                        max(0.0, min(1.0, progress_base + frac * progress_span)), 4
                                    ),
                                }
                            )
                elif line == "progress=end":
                    emit(
                        {
                            "type": "progress",
                            "id": item_id or dst_path.stem,
                            "stage": stage_label,
                            "percent": round(max(0.0, min(1.0, progress_base + progress_span)), 4),
                        }
                    )
            try:
                rc = child.wait(timeout=max(1.0, deadline - time.monotonic()))
            except subprocess.TimeoutExpired as exc:
                raise DownloaderError("Video optimization timed out") from exc

            if rc != 0:
                err_file.seek(0)
                err_text = err_file.read().strip()
                if not err_text:
                    fake_stderr = getattr(child, "stderr", None)
                    if fake_stderr is not None and hasattr(fake_stderr, "read"):
                        try:
                            err_text = str(fake_stderr.read() or "").strip()
                        except Exception:
                            err_text = ""
                snippet = (err_text.splitlines()[-1] if err_text else f"ffmpeg exited with {rc}")[:220]
                raise DownloaderError(f"Video optimization failed: {snippet}")

        if not tmp_path.is_file() or tmp_path.stat().st_size == 0:
            raise DownloaderError("Optimized video output is empty")
        with tmp_path.open("rb") as out_check:
            header = out_check.read(64)
        if detect_media_extension(header, "video") != "mp4":
            raise DownloaderError("Optimized output is not a valid MP4 file")
        bytes_after = tmp_path.stat().st_size
        os.chmod(str(tmp_path), 0o644)
        os.replace(str(tmp_path), str(dst_path))
        committed = True
        return {
            "path": str(dst_path),
            "bytes_before": bytes_before,
            "bytes_after": bytes_after,
            "encoder": str(encoder_info.get("name") or ""),
            "encoder_label": encoder_label,
            "summary": summary,
        }
    finally:
        if child is not None:
            try:
                if getattr(child, "poll", None) is not None and child.poll() is None:
                    pid = int(getattr(child, "pid", 0) or 0)
                    if pid > 0:
                        try:
                            os.killpg(pid, signal.SIGTERM)
                        except OSError:
                            child.terminate()
                    else:
                        child.terminate()
                    try:
                        child.wait(timeout=3)
                    except Exception:
                        try:
                            if pid > 0:
                                os.killpg(pid, signal.SIGKILL)
                            elif hasattr(child, "kill"):
                                child.kill()
                        except OSError:
                            pass
            except Exception:
                pass
            if _active_child is child:
                _active_child = None
        if not committed and tmp_path is not None and tmp_path.exists():
            try:
                tmp_path.unlink()
            except OSError:
                pass


def _iter_top_level_videos(dest_dir: Path) -> list[tuple[Path, os.stat_result, str]]:
    if not dest_dir.is_dir():
        return []
    resolved_root = dest_dir.resolve()
    items: list[tuple[Path, os.stat_result, str]] = []
    for entry in sorted(dest_dir.iterdir(), key=lambda p: p.name.lower()):
        if entry.name.startswith("."):
            continue
        ext = entry.suffix.lstrip(".").lower()
        if ext not in OPTIMIZABLE_VIDEO_EXTENSIONS:
            continue
        try:
            if entry.parent.resolve() != resolved_root:
                continue
            st = entry.stat()
        except OSError:
            continue
        if not stat.S_ISREG(st.st_mode):
            continue
        items.append((entry, st, ext))
    return items


def handle_video_opt_status(
    request: dict[str, Any],
    *,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
) -> dict[str, Any]:
    dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))
    cfg = validate_video_optimize_config(request.get("video_optimize"))
    encoder = detect_video_encoder(cfg["encoder"], which=which, run_cmd=run_cmd)
    total_videos = 0
    needs_opt_count = 0
    total_bytes = 0
    for entry, st, ext in _iter_top_level_videos(dest_dir):
        total_videos += 1
        total_bytes += st.st_size
        if encoder["ffprobe_ready"]:
            meta = probe_video_stream(entry, which=which, run_cmd=run_cmd, detected_ext=ext)
            if needs_video_optimization(meta, cfg)[0]:
                needs_opt_count += 1
    return {
        "type": "video_opt_status",
        "ffmpeg_ready": bool(encoder["ffmpeg_ready"]),
        "ffprobe_ready": bool(encoder["ffprobe_ready"]),
        "encoder": {
            "name": encoder["name"],
            "hardware": bool(encoder["hardware"]),
            "label": encoder["label"],
        },
        "dest_dir": str(dest_dir),
        "total_videos": total_videos,
        "needs_optimization": needs_opt_count,
        "total_bytes": total_bytes,
    }


def handle_video_opt_batch(
    request: dict[str, Any],
    *,
    emit: Emitter = emit_event,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    popen: Callable[..., Any] = subprocess.Popen,
) -> dict[str, Any]:
    dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))
    cfg = validate_video_optimize_config(request.get("video_optimize"))
    encoder = detect_video_encoder(cfg["encoder"], which=which, run_cmd=run_cmd)
    _require_video_encoder(encoder, cfg)

    resolved_root = dest_dir.resolve()
    candidates = _iter_top_level_videos(dest_dir)
    total = len(candidates)
    optimized = 0
    skipped = 0
    failed = 0
    bytes_before = 0
    bytes_after = 0
    warnings: list[str] = []

    for idx, (entry, st, ext) in enumerate(candidates):
        if entry.parent.resolve() != resolved_root:
            skipped += 1
            continue
        meta = probe_video_stream(entry, which=which, run_cmd=run_cmd, detected_ext=ext)
        should_opt, _reason = needs_video_optimization(meta, cfg)
        if not should_opt:
            skipped += 1
            continue
        dst_path = dest_dir / f"{entry.stem}.mp4"
        if entry.name != dst_path.name and (dst_path.exists() or dst_path.is_symlink()):
            skipped += 1
            warnings.append(f"Skipped {entry.name}: {dst_path.name} already exists")
            continue

        size_before = st.st_size
        try:
            res = optimize_video_file(
                entry,
                dst_path,
                meta,
                cfg,
                encoder,
                item_id=entry.name,
                stage_prefix=f"[{idx + 1}/{total}] {entry.name}",
                emit=emit,
                which=which,
                popen=popen,
                progress_base=idx / total if total > 0 else 0.0,
                progress_span=1.0 / total if total > 0 else 1.0,
            )
            if entry.name != dst_path.name:
                old_paths = {str(entry), os.path.abspath(str(entry))}
                try:
                    old_paths.add(os.path.realpath(str(entry)))
                except OSError:
                    pass
                try:
                    repoint_we_index_media(old_paths, dst_path, data_dir=data_dir)
                except Exception:
                    try:
                        dst_path.unlink(missing_ok=True)
                    except OSError:
                        pass
                    raise
                try:
                    entry.unlink()
                except OSError as exc:
                    warnings.append(
                        f"Converted {entry.name} to {dst_path.name}, but could not remove original: {exc}"
                    )
            optimized += 1
            bytes_before += size_before
            bytes_after += int(res["bytes_after"])
        except Exception as exc:
            if _is_cancelled_error(exc):
                raise
            failed += 1
            warnings.append(f"Failed {entry.name}: {exc}")

    return {
        "type": "video_opt_batch_done",
        "optimized": optimized,
        "skipped": skipped,
        "failed": failed,
        "bytes_before": bytes_before,
        "bytes_after": bytes_after,
        "warnings": warnings,
    }


def download_media(
    request: dict[str, Any],
    *,
    emit: Emitter = emit_event,
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    popen: Callable[..., Any] = subprocess.Popen,
) -> dict[str, Any]:
    source = validate_source(str(request.get("source") or ""))
    item_id = validate_item_id(str(request.get("id") or ""))
    url = str(request.get("url") or "").strip()
    media_type = str(request.get("media_type") or "image").strip().lower()
    if media_type not in ("image", "video"):
        raise DownloaderError(f"Unsupported media_type: {media_type}")
    force = bool(request.get("force", False))
    opt_cfg = validate_video_optimize_config(request.get("video_optimize"))
    dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))
    dest_dir.mkdir(parents=True, exist_ok=True)

    if not force:
        existing = find_existing_file(dest_dir, source, item_id)
        if existing is not None:
            return {"type": "done", "id": item_id, "source": source, "path": str(existing)}

    max_bytes = MAX_VIDEO_BYTES if media_type == "video" else MAX_IMAGE_BYTES
    resp, _ = fetch_guarded(
        url,
        source,
        api=False,
        timeout=CONNECT_TIMEOUT,
        resolve_host=resolve_host,
        opener=opener,
    )

    resp_headers = getattr(resp, "headers", None)
    raw_len = resp_headers.get("Content-Length") if resp_headers else None
    raw_encoding = (
        str(resp_headers.get("Content-Encoding") or "").strip().lower()
        if resp_headers
        else ""
    )
    expected_bytes: int | None = None
    if raw_len is not None:
        len_str = str(raw_len).strip()
        if len_str.isascii() and len_str.isdigit():
            parsed_len = int(len_str)
            if parsed_len > max_bytes:
                if hasattr(resp, "close"):
                    resp.close()
                raise DownloaderError(
                    f"Remote file exceeds max size limit ({max_bytes // (1024 * 1024)} MiB)"
                )
            if not raw_encoding or raw_encoding == "identity":
                expected_bytes = parsed_len
    total_bytes = expected_bytes or 0

    fd, part_path = _open_part_file(dest_dir, source, item_id)
    committed = False
    header_buf = bytearray()
    downloaded = 0
    last_emit = 0.0

    try:
        with os.fdopen(fd, "wb") as out:
            while True:
                chunk = resp.read(CHUNK_SIZE)
                if not chunk:
                    break
                downloaded += len(chunk)
                if downloaded > max_bytes:
                    raise DownloaderError(
                        f"Download exceeded max size limit ({max_bytes // (1024 * 1024)} MiB)"
                    )
                if len(header_buf) < 64:
                    need = 64 - len(header_buf)
                    header_buf.extend(chunk[:need])
                out.write(chunk)
                now = time.monotonic()
                if now - last_emit >= PROGRESS_INTERVAL:
                    last_emit = now
                    pct = round(min(100.0, downloaded * 100.0 / total_bytes), 1) if total_bytes > 0 else 0.0
                    emit(
                        {
                            "type": "progress",
                            "id": item_id,
                            "downloaded": downloaded,
                            "total": total_bytes,
                            "percent": pct,
                        }
                    )
            out.flush()
            os.fsync(out.fileno())
            if downloaded == 0:
                raise DownloaderError("Downloaded file is empty")
            if expected_bytes is not None and downloaded != expected_bytes:
                raise DownloaderError(
                    f"Incomplete download: received {downloaded} of {expected_bytes} bytes"
                )
            ext = detect_media_extension(bytes(header_buf), media_type)
            if ext is None:
                raise DownloaderError(f"Downloaded content is not a valid {media_type} file")
            os.fchmod(out.fileno(), 0o644)

        stem = f"{source}-{item_id}"
        final_ext = ext
        final_path = dest_dir / f"{stem}.{ext}"
        opt_fields: dict[str, Any] = {}
        did_transcode = False

        if media_type == "video" and opt_cfg["enabled"]:
            try:
                meta = probe_video_stream(
                    part_path, which=which, run_cmd=run_cmd, detected_ext=ext
                )
                should_opt, _reason = needs_video_optimization(meta, opt_cfg)
                if should_opt:
                    enc_info = detect_video_encoder(
                        opt_cfg["encoder"], which=which, run_cmd=run_cmd
                    )
                    _require_video_encoder(enc_info, opt_cfg)
                    opt_target = dest_dir / f"{stem}.mp4"
                    opt_res = optimize_video_file(
                        part_path,
                        opt_target,
                        meta,
                        opt_cfg,
                        enc_info,
                        item_id=item_id,
                        emit=emit,
                        which=which,
                        popen=popen,
                    )
                    try:
                        part_path.unlink(missing_ok=True)
                    except OSError:
                        pass
                    final_ext = "mp4"
                    final_path = opt_target
                    did_transcode = True
                    committed = True
                    opt_fields = {
                        "optimized": True,
                        "optimization_summary": opt_res["summary"],
                    }
            except Exception as exc:
                if _is_cancelled_error(exc):
                    raise
                opt_fields = {
                    "optimized": False,
                    "optimization_warning": str(exc),
                }

        if not committed:
            os.replace(str(part_path), str(final_path))
            committed = True

        # Clean up stale copies of the same id with a different extension.
        if did_transcode:
            _cleanup_sibling_files(
                dest_dir,
                stem,
                final_ext,
                frozenset(ALL_MEDIA_EXTENSIONS) | frozenset(OPTIMIZABLE_VIDEO_EXTENSIONS),
            )
        elif force:
            _cleanup_sibling_files(dest_dir, stem, final_ext, ALL_MEDIA_EXTENSIONS)

        # Best-effort Unsplash download tracking ping.
        track_url = str(request.get("track_url") or "").strip()
        api_key = str(request.get("api_key") or "").strip()
        if source == "unsplash" and track_url and api_key:
            try:
                track_resp, _ = fetch_guarded(
                    track_url,
                    "unsplash",
                    headers={"Authorization": f"Client-ID {api_key}"},
                    api=True,
                    timeout=5,
                    resolve_host=resolve_host,
                    opener=opener,
                )
                if hasattr(track_resp, "close"):
                    track_resp.close()
            except Exception:
                pass

        return {
            "type": "done",
            "id": item_id,
            "source": source,
            "path": str(final_path),
            **opt_fields,
        }
    finally:
        if hasattr(resp, "close"):
            resp.close()
        if not committed and part_path.exists():
            try:
                part_path.unlink()
            except OSError:
                pass


def handle_search(
    request: dict[str, Any],
    *,
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
) -> dict[str, Any]:
    source = validate_source(str(request.get("source") or "wallhaven"))
    api_key = str(request.get("api_key") or "").strip()
    query = str(request.get("query") or "").strip()
    page = _clamp_int(request.get("page"), 1, 1, 10000)
    per_page = _clamp_int(request.get("per_page"), 24, 1, 80)
    filters = request.get("filters") if isinstance(request.get("filters"), dict) else {}
    dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))

    if source == "wallhaven":
        collection_user = str(filters.get("collection_user") or "").strip()
        collection_id = str(filters.get("collection_id") or "").strip()
        purity = _sanitize_bits(
            str(filters.get("purity") or "100"), "100", force_third_zero=(not api_key)
        )
        if collection_user and collection_id:
            if collection_user in (".", "..") or ".." in collection_user or not USERNAME_RE.fullmatch(collection_user):
                raise DownloaderError("Invalid Wallhaven username")
            if not COLLECTION_ID_RE.fullmatch(collection_id):
                raise DownloaderError("Invalid Wallhaven collection id")
            params = {"page": str(page), "purity": purity}
            if api_key:
                params["apikey"] = api_key
            url = _with_query(
                f"https://wallhaven.cc/api/v1/collections/{collection_user}/{collection_id}",
                params,
            )
        else:
            categories = _sanitize_bits(str(filters.get("categories") or "111"), "111")
            sorting = str(filters.get("sorting") or "toplist").strip()
            if sorting not in WALLHAVEN_SORTINGS:
                sorting = "toplist"
            order = "asc" if str(filters.get("order") or "desc") == "asc" else "desc"
            params = {
                "categories": categories,
                "purity": purity,
                "sorting": sorting,
                "order": order,
                "page": str(page),
            }
            if query:
                params["q"] = query
            if sorting == "toplist":
                top_range = str(filters.get("top_range") or "1M").strip()
                if top_range in WALLHAVEN_TOP_RANGES:
                    params["topRange"] = top_range
            atleast = str(filters.get("atleast") or "").strip()
            if atleast and WALLHAVEN_ATLEAST_RE.fullmatch(atleast):
                params["atleast"] = atleast
            ratios = str(filters.get("ratios") or "").strip()
            if ratios and WALLHAVEN_RATIO_RE.fullmatch(ratios):
                params["ratios"] = ratios
            color = str(filters.get("colors") or "").strip().lstrip("#").lower()
            if color and HEX_COLOR_RE.fullmatch(color):
                params["colors"] = color
            if api_key:
                params["apikey"] = api_key
            url = _with_query("https://wallhaven.cc/api/v1/search", params)
        data = read_json_guarded(url, source, resolve_host=resolve_host, opener=opener)
        parsed = parse_wallhaven_search(data, requested_page=page)

    elif source == "bing":
        market = str(filters.get("market") or "en-US").strip()
        if not MARKET_RE.fullmatch(market):
            market = "en-US"
        url = _with_query(
            "https://www.bing.com/HPImageArchive.aspx",
            {"format": "js", "idx": "0", "n": "8", "mkt": market},
        )
        data = read_json_guarded(url, source, resolve_host=resolve_host, opener=opener)
        parsed = parse_bing_search(data)

    elif source == "unsplash":
        if not api_key:
            raise DownloaderError(
                "No Unsplash access key configured (free key at unsplash.com/developers)"
            )
        order_by = "latest" if str(filters.get("order_by") or "") == "latest" else "relevant"
        content_filter = "low" if str(filters.get("content_filter") or "") == "low" else "high"
        params = {
            "query": query or "wallpaper",
            "page": str(page),
            "per_page": str(min(per_page, 30)),
            "order_by": order_by,
            "content_filter": content_filter,
        }
        orientation = str(filters.get("orientation") or "").strip()
        if orientation in UNSPLASH_ORIENTATIONS:
            params["orientation"] = orientation
        color = str(filters.get("color") or "").strip()
        if color in UNSPLASH_COLORS:
            params["color"] = color
        url = _with_query("https://api.unsplash.com/search/photos", params)
        data = read_json_guarded(
            url,
            source,
            headers={"Authorization": f"Client-ID {api_key}"},
            resolve_host=resolve_host,
            opener=opener,
        )
        parsed = parse_unsplash_search(data, requested_page=page)

    elif source == "pexels":
        if not api_key:
            raise DownloaderError("No Pexels API key configured (free key at pexels.com/api)")
        orientation = str(filters.get("orientation") or "").strip()
        size = str(filters.get("size") or "").strip()
        color = str(filters.get("color") or "").strip().lower()
        valid_orientation = orientation if orientation in PEXELS_ORIENTATIONS else ""
        valid_size = size if size in PEXELS_SIZES else ""
        valid_color = (
            color
            if (color in PEXELS_COLORS or (color.startswith("#") and HEX_COLOR_RE.fullmatch(color[1:])))
            else ""
        )
        has_filters = bool(valid_orientation or valid_size or valid_color)
        params = {"page": str(page), "per_page": str(per_page)}
        if not query and not has_filters:
            base = "https://api.pexels.com/v1/curated"
        else:
            base = "https://api.pexels.com/v1/search"
            params["query"] = query or "wallpaper"
        if valid_orientation:
            params["orientation"] = valid_orientation
        if valid_size:
            params["size"] = valid_size
        if valid_color:
            params["color"] = valid_color
        url = _with_query(base, params)
        data = read_json_guarded(
            url,
            source,
            headers={"Authorization": api_key},
            resolve_host=resolve_host,
            opener=opener,
        )
        parsed = parse_pexels_photos(data, requested_page=page, per_page=per_page)

    elif source == "pexels-video":
        if not api_key:
            raise DownloaderError("No Pexels API key configured (free key at pexels.com/api)")
        orientation = str(filters.get("orientation") or "").strip()
        size = str(filters.get("size") or "").strip()
        valid_orientation = orientation if orientation in PEXELS_ORIENTATIONS else ""
        valid_size = size if size in PEXELS_SIZES else ""
        has_filters = bool(valid_orientation or valid_size)
        params = {"page": str(page), "per_page": str(per_page)}
        if not query and not has_filters:
            base = "https://api.pexels.com/v1/videos/popular"
        else:
            base = "https://api.pexels.com/v1/videos/search"
            params["query"] = query or "wallpaper"
        if valid_orientation:
            params["orientation"] = valid_orientation
        if valid_size:
            params["size"] = valid_size
        url = _with_query(base, params)
        data = read_json_guarded(
            url,
            source,
            headers={"Authorization": api_key},
            resolve_host=resolve_host,
            opener=opener,
        )
        parsed = parse_pexels_videos(data, requested_page=page, per_page=per_page)

    elif source == "pixabay-video":
        if not api_key:
            raise DownloaderError(
                "No Pixabay API key configured (free key at pixabay.com/api/docs)"
            )
        order = "latest" if str(filters.get("order") or "") == "latest" else "popular"
        video_type = str(filters.get("video_type") or "all").strip()
        if video_type not in PIXABAY_VIDEO_TYPES:
            video_type = "all"
        safesearch = "false" if filters.get("safesearch") is False else "true"
        params = {
            "key": api_key,
            "page": str(page),
            "per_page": str(max(3, per_page)),
            "order": order,
            "video_type": video_type,
            "safesearch": safesearch,
        }
        if query:
            params["q"] = query
        category = str(filters.get("category") or "").strip().lower()
        if category in PIXABAY_CATEGORIES:
            params["category"] = category
        url = _with_query("https://pixabay.com/api/videos/", params)
        data = read_json_guarded(url, source, resolve_host=resolve_host, opener=opener)
        parsed = parse_pixabay_videos(data, requested_page=page, per_page=max(3, per_page))
    elif source == "steam":
        return handle_steam_search(
            request,
            dest_dir=dest_dir,
            query=query,
            api_key=api_key,
            page=page,
            per_page=per_page,
            filters=filters,
            resolve_host=resolve_host,
            opener=opener,
        )
    else:
        raise DownloaderError(f"Unsupported source: {source}")

    existing_map = scan_downloaded_files(dest_dir)
    for item in parsed["items"]:
        key = f"{item['source']}:{item['id']}"
        local_path = existing_map.get(key, "")
        item["downloaded"] = bool(local_path)
        item["local_path"] = local_path

    return {"type": "result", **parsed}


def handle_collections(
    request: dict[str, Any],
    *,
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
) -> dict[str, Any]:
    username = str(request.get("username") or "").strip()
    api_key = str(request.get("api_key") or "").strip()
    if username in (".", "..") or ".." in username or not USERNAME_RE.fullmatch(username):
        raise DownloaderError("Invalid Wallhaven username")
    params: dict[str, str] = {}
    if api_key:
        params["apikey"] = api_key
    url = _with_query(f"https://wallhaven.cc/api/v1/collections/{username}", params)
    data = read_json_guarded(url, "wallhaven", resolve_host=resolve_host, opener=opener)
    return {"type": "collections", "items": parse_wallhaven_collections(data)}


# ---------------------------------------------------------------------------
# Optional Wallpaper Engine & Steam Workshop support
# ---------------------------------------------------------------------------


def plugin_data_dir(base_override: Path | None = None) -> Path:
    if base_override is not None:
        return base_override.resolve()
    xdg_data = os.environ.get("XDG_DATA_HOME", "").strip()
    root = Path(os.path.expanduser(xdg_data)) if xdg_data else Path.home() / ".local" / "share"
    return (root / "dms-skwd-transitions").resolve()


def steamcmd_dir(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "steamcmd"


def we_library_dir(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "we"


def we_index_path(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "we-index.json"


def we_properties_path(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "we-properties.json"


def we_scene_opt_path(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "we-scene-opt.json"


def video_bridges_dir(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "video-bridges"


VIDEO_BRIDGE_SESSION_DIR = ".dms-skwd-video-bridges"
ALIAS_TEMP_DIR_PREFIX = ".dms-skwd-alias-"
ALIAS_TEMP_MAX_AGE_SECONDS = 3600
ALIAS_TEMP_MARKER_NAME = ".dms-skwd-owner"
ALIAS_TEMP_MARKER_CONTENT = b"dms-skwd-transitions alias temp\n"


class _VideoBridgeSession(NamedTuple):
    path: str
    identity: str = ""
    content_hash: str = ""
    is_alias: bool = False
    index_persisted: bool = True
    warning: str = ""
    pending_blocked: bool = False


class _AliasTempWorkspace(NamedTuple):
    dir_name: str
    dir_fd: int
    identity: tuple[int, int]
    parent_fd: int
    marker_identity: tuple[int, int] | None = None
    poster_identity: tuple[int, int] | None = None


def _file_identity(path: str | Path) -> str:
    try:
        st = Path(path).stat()
        return f"{st.st_dev}:{st.st_ino}"
    except OSError:
        return ""


def _file_sha256(path: str | Path) -> str:
    digest = hashlib.sha256()
    try:
        with Path(path).open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()
    except OSError:
        return ""


def _same_file_content(first: Path, second: Path) -> bool:
    try:
        if os.path.samefile(first, second):
            return True
        if first.stat().st_size != second.stat().st_size:
            return False
        return first.read_bytes() == second.read_bytes()
    except OSError:
        return False


def _registered_session_entry_matches(
    entry: dict[str, Any],
    path: Path,
    master_path: Path,
) -> bool:
    identity = str(entry.get("session_identity") or "")
    content_hash = str(entry.get("session_content_hash") or "")
    if content_hash:
        if _file_sha256(path) != content_hash:
            return False
        if identity:
            return identity == _file_identity(path)
        return True
    if identity:
        return identity == _file_identity(path)
    return _same_file_content(path, master_path)


def _registered_session_entry(
    path: Path,
    master_path: Path,
    data_dir: Path | None = None,
) -> dict[str, Any] | None:
    target = str(path)
    for entry in load_video_bridge_index(data_dir).values():
        if str(entry.get("session_path") or "") != target:
            continue
        if _registered_session_entry_matches(entry, path, master_path):
            return entry
        return None
    return None


def _is_registered_session_path(
    path: Path,
    master_path: Path,
    data_dir: Path | None = None,
) -> bool:
    return _registered_session_entry(path, master_path, data_dir) is not None


def _classify_session_alias(
    alias_path: Path,
    master_path: Path,
    data_dir: Path | None = None,
) -> str:
    if not os.path.lexists(alias_path):
        return "create"
    if alias_path.is_symlink() or not alias_path.is_file():
        return "refuse"
    if not _is_registered_session_path(alias_path, master_path, data_dir):
        return "refuse"
    if _same_file_content(alias_path, master_path):
        return "reuse"
    return "replace"


def _select_session_alias(
    source: Path,
    video_id: str,
    master_path: Path,
    data_dir: Path | None = None,
) -> tuple[Path, str]:
    base_alias = source.parent / f"{source.name} [vid-{video_id}].jpg"
    action = _classify_session_alias(base_alias, master_path, data_dir)
    if action in ("create", "reuse"):
        return base_alias, action

    digest = _file_sha256(master_path)
    for index in range(100):
        suffix = digest[:12] if index == 0 else f"{digest[:12]}-{index}"
        candidate = source.parent / f"{source.name} [{suffix}] [vid-{video_id}].jpg"
        if len(candidate.name.encode("utf-8")) > 240:
            break
        action = _classify_session_alias(candidate, master_path, data_dir)
        if action in ("create", "reuse"):
            return candidate, action
    return base_alias, "refuse"


def _master_session(
    master: str,
    *,
    index_persisted: bool = True,
    warning: str = "",
    pending_blocked: bool = False,
) -> _VideoBridgeSession:
    return _VideoBridgeSession(
        path=str(master),
        index_persisted=index_persisted,
        warning=warning,
        pending_blocked=pending_blocked,
    )


def _recover_pending_session(
    video_id: str,
    entry: dict[str, Any],
    expected_alias: Path,
    data_dir: Path | None = None,
) -> tuple[dict[str, Any], bool]:
    pending = entry.get("session_pending")
    if not isinstance(pending, dict):
        return entry, True

    updated = dict(entry)
    updated.pop("session_pending", None)
    pending_path = Path(str(pending.get("path") or ""))
    identity = str(pending.get("identity") or "")
    content_hash = str(pending.get("content_hash") or "")
    recovered = False
    pending_matches = (
        pending_path.parent == expected_alias.parent
        and _extract_video_bridge_id_from_stem(pending_path.stem) == video_id
    )
    if pending_matches and identity and content_hash:
        try:
            if (
                pending_path.is_file()
                and not pending_path.is_symlink()
                and _file_identity(pending_path) == identity
                and _file_sha256(pending_path) == content_hash
            ):
                updated["session_path"] = str(pending_path)
                updated["session_identity"] = identity
                updated["session_content_hash"] = content_hash
                recovered = True
        except OSError:
            pass
    if not recovered:
        updated["session_path"] = ""
        updated["session_identity"] = ""
        updated["session_content_hash"] = ""
    try:
        save_video_bridge_entry(video_id, updated, data_dir=data_dir)
    except (OSError, DownloaderError):
        return entry, False
    return updated, True


def _write_pending_session(
    video_id: str,
    entry: dict[str, Any],
    alias_path: Path,
    identity: str,
    content_hash: str,
    data_dir: Path | None = None,
) -> bool:
    updated = dict(entry)
    updated["session_pending"] = {
        "path": str(alias_path),
        "identity": identity,
        "content_hash": content_hash,
    }
    updated["session_path"] = ""
    updated["session_identity"] = ""
    updated["session_content_hash"] = ""
    try:
        save_video_bridge_entry(video_id, updated, data_dir=data_dir)
        return True
    except (OSError, DownloaderError):
        return False


def _discard_alias_temp(
    tmp_fd: int | None,
    workspace: _AliasTempWorkspace,
) -> None:
    """Remove only entries that still belong to the temp directory we created."""
    poster_identity = workspace.poster_identity
    if tmp_fd is not None and tmp_fd >= 0:
        try:
            st = os.fstat(tmp_fd)
            poster_identity = (st.st_dev, st.st_ino)
        except OSError:
            pass
        try:
            os.close(tmp_fd)
        except OSError:
            pass
    try:
        try:
            dir_stat = os.fstat(workspace.dir_fd)
        except OSError:
            return
        if (dir_stat.st_dev, dir_stat.st_ino) != workspace.identity:
            return
        for name, expected_identity in (
            ("poster.jpg", poster_identity),
            (ALIAS_TEMP_MARKER_NAME, workspace.marker_identity),
        ):
            if expected_identity is None:
                continue
            try:
                entry_stat = os.stat(
                    name,
                    dir_fd=workspace.dir_fd,
                    follow_symlinks=False,
                )
                if (entry_stat.st_dev, entry_stat.st_ino) != expected_identity:
                    continue
                os.unlink(name, dir_fd=workspace.dir_fd)
            except OSError:
                pass
    finally:
        try:
            os.close(workspace.dir_fd)
        except OSError:
            pass
        try:
            dir_stat = os.stat(
                workspace.dir_name,
                dir_fd=workspace.parent_fd,
                follow_symlinks=False,
            )
            if (dir_stat.st_dev, dir_stat.st_ino) == workspace.identity:
                os.rmdir(workspace.dir_name, dir_fd=workspace.parent_fd)
        except OSError:
            pass
        try:
            os.close(workspace.parent_fd)
        except OSError:
            pass


def _cleanup_stale_alias_temp_dirs(
    parent: Path,
    *,
    now: float | None = None,
) -> None:
    try:
        entries = list(parent.iterdir())
    except OSError:
        return
    current = time.time() if now is None else now
    for entry in entries:
        try:
            if not entry.name.startswith(ALIAS_TEMP_DIR_PREFIX) or entry.is_symlink() or not entry.is_dir():
                continue
            st = entry.lstat()
            if st.st_uid != os.geteuid() or stat.S_IMODE(st.st_mode) != 0o700:
                continue
            if current - st.st_mtime < ALIAS_TEMP_MAX_AGE_SECONDS:
                continue
            marker = entry / ALIAS_TEMP_MARKER_NAME
            if marker.is_symlink() or not marker.is_file():
                continue
            marker_stat = marker.lstat()
            if (
                marker_stat.st_uid != os.geteuid()
                or stat.S_IMODE(marker_stat.st_mode) != 0o600
                or marker_stat.st_size != len(ALIAS_TEMP_MARKER_CONTENT)
            ):
                continue
            if marker.read_bytes() != ALIAS_TEMP_MARKER_CONTENT:
                continue
            shutil.rmtree(entry)
        except OSError:
            continue


def _create_alias_temp(
    master: Path,
    alias_path: Path,
) -> tuple[Path | None, int, str, str, _AliasTempWorkspace | None]:
    tmp_path: Path | None = None
    tmp_fd: int | None = None
    workspace: _AliasTempWorkspace | None = None
    try:
        parent_fd = os.open(
            alias_path.parent,
            os.O_RDONLY | getattr(os, "O_DIRECTORY", 0),
        )
        workspace = _AliasTempWorkspace("", -1, (0, 0), parent_fd)
        for _ in range(100):
            dir_name = f"{ALIAS_TEMP_DIR_PREFIX}{hashlib.sha256(os.urandom(32)).hexdigest()[:16]}"
            try:
                os.mkdir(dir_name, 0o700, dir_fd=parent_fd)
                break
            except FileExistsError:
                continue
        else:
            raise OSError("Could not allocate video bridge alias temp directory")
        dir_fd = os.open(
            dir_name,
            os.O_RDONLY
            | getattr(os, "O_DIRECTORY", 0)
            | getattr(os, "O_NOFOLLOW", 0),
            dir_fd=parent_fd,
        )
        dir_stat = os.fstat(dir_fd)
        workspace = _AliasTempWorkspace(
            dir_name=dir_name,
            dir_fd=dir_fd,
            identity=(dir_stat.st_dev, dir_stat.st_ino),
            parent_fd=parent_fd,
        )
        tmp_path = alias_path.parent / dir_name / "poster.jpg"
        tmp_fd = os.open(
            "poster.jpg",
            os.O_RDWR | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0),
            0o600,
            dir_fd=dir_fd,
        )
        marker_fd = os.open(
            ALIAS_TEMP_MARKER_NAME,
            os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0),
            0o600,
            dir_fd=dir_fd,
        )
        try:
            marker_stat = os.fstat(marker_fd)
            workspace = workspace._replace(
                marker_identity=(marker_stat.st_dev, marker_stat.st_ino)
            )
            marker = memoryview(ALIAS_TEMP_MARKER_CONTENT)
            while marker:
                written = os.write(marker_fd, marker)
                if written <= 0:
                    raise OSError("Short write while marking video bridge alias temp")
                marker = marker[written:]
        finally:
            os.close(marker_fd)
        with master.open("rb") as src:
            while True:
                chunk = src.read(1024 * 1024)
                if not chunk:
                    break
                view = memoryview(chunk)
                while view:
                    written = os.write(tmp_fd, view)
                    if written <= 0:
                        raise OSError("Short write while preparing video bridge alias")
                    view = view[written:]
        st = os.fstat(tmp_fd)
        identity = f"{st.st_dev}:{st.st_ino}"
        workspace = workspace._replace(poster_identity=(st.st_dev, st.st_ino))
        digest = hashlib.sha256()
        os.lseek(tmp_fd, 0, os.SEEK_SET)
        while True:
            chunk = os.read(tmp_fd, 1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
        content_hash = digest.hexdigest()
        os.lseek(tmp_fd, 0, os.SEEK_SET)
        return tmp_path, tmp_fd, identity, content_hash, workspace
    except OSError:
        if workspace is not None:
            _discard_alias_temp(tmp_fd, workspace)
        return None, -1, "", "", None


def _link_alias_no_overwrite(
    alias_path: Path,
    workspace: _AliasTempWorkspace,
) -> bool:
    try:
        if workspace.poster_identity is None:
            return False
        source_stat = os.stat(
            "poster.jpg",
            dir_fd=workspace.dir_fd,
            follow_symlinks=False,
        )
        if (source_stat.st_dev, source_stat.st_ino) != workspace.poster_identity:
            return False
        os.link(
            "poster.jpg",
            alias_path.name,
            src_dir_fd=workspace.dir_fd,
            dst_dir_fd=workspace.parent_fd,
            follow_symlinks=False,
        )
        return True
    except OSError:
        return False



def _video_bridge_session_path(
    video_path: str,
    bridge_path: str,
    *,
    data_dir: Path | None = None,
    entry: dict[str, Any] | None = None,
) -> _VideoBridgeSession:
    """Expose a bridge as a real file in the source video's folder for DMS.

    DMS derives the cycling folder and the current position from the active
    wallpaper path. A copy beside the source video keeps both the folder and
    the cycling position intact without sharing an inode with the cached
    master. Existing user files are never replaced.
    """
    master = str(bridge_path or "")
    try:
        source = Path(video_path).expanduser().resolve()
        source_dir = source.parent
        bridges_dir = video_bridges_dir(data_dir).resolve()
        if not master:
            return _master_session(master)
        if source_dir == bridges_dir or bridges_dir in source_dir.parents:
            return _master_session(master)
        if "/steamapps/workshop/content/" in str(source_dir):
            return _master_session(master)
        video_id = _extract_video_bridge_id_from_stem(Path(master).stem)
        if not video_id:
            return _master_session(master)
        alias_name = f"{source.name} [vid-{video_id}].jpg"
        # Stay below the common 255-byte filesystem name limit.
        if len(alias_name.encode("utf-8")) > 240:
            return _master_session(master)
        alias_path = source_dir / alias_name
        _cleanup_stale_alias_temp_dirs(source_dir)
        base_entry = dict(entry) if isinstance(entry, dict) else {}
        if not base_entry:
            base_entry = load_video_bridge_index(data_dir).get(video_id, {})
        base_entry, recovery_ok = _recover_pending_session(
            video_id,
            base_entry,
            alias_path,
            data_dir,
        )
        if not recovery_ok:
            return _master_session(
                master,
                index_persisted=False,
                warning="Could not recover pending video bridge alias",
                pending_blocked=True,
            )

        alias_path, action = _select_session_alias(
            source,
            video_id,
            Path(master),
            data_dir,
        )
        if action == "reuse":
            registered = _registered_session_entry(alias_path, Path(master), data_dir)
            if registered is None:
                return _master_session(master)
            return _VideoBridgeSession(
                path=str(alias_path),
                identity=str(registered.get("session_identity") or ""),
                content_hash=str(registered.get("session_content_hash") or ""),
                is_alias=True,
            )
        if action != "create":
            return _master_session(master)
        if not base_entry:
            return _master_session(
                master,
                index_persisted=False,
                warning="Video bridge index entry unavailable",
            )

        tmp_path, tmp_fd, identity, content_hash, workspace = _create_alias_temp(Path(master), alias_path)
        if tmp_path is None or workspace is None:
            return _master_session(
                master,
                index_persisted=False,
                warning="Could not prepare video bridge alias",
            )
        try:
            if not _write_pending_session(
                video_id,
                base_entry,
                alias_path,
                identity,
                content_hash,
                data_dir,
            ):
                return _master_session(
                    master,
                    index_persisted=False,
                    warning="Could not journal video bridge alias",
                )
            if not _link_alias_no_overwrite(alias_path, workspace):
                return _master_session(master)
            try:
                linked = os.stat(alias_path.name, dir_fd=workspace.parent_fd, follow_symlinks=False)
                created = os.fstat(tmp_fd)
            except OSError:
                return _master_session(
                    master,
                    index_persisted=False,
                    warning="Could not verify published video bridge alias",
                    pending_blocked=True,
                )
            if (linked.st_dev, linked.st_ino) != (created.st_dev, created.st_ino):
                return _master_session(
                    master,
                    index_persisted=False,
                    warning="Video bridge alias changed during publication",
                    pending_blocked=True,
                )
            return _VideoBridgeSession(
                path=str(alias_path),
                identity=identity,
                content_hash=content_hash,
                is_alias=True,
            )
        finally:
            _discard_alias_temp(tmp_fd, workspace)
    except (OSError, RuntimeError):
        return _master_session(master)


def cleanup_video_bridge_aliases(
    active_paths: list[str] | None = None,
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    active = {str(Path(p).expanduser()) for p in (active_paths or []) if str(p or "").strip()}
    skipped: list[str] = []
    if not active:
        return {"type": "video_bridge_cleanup", "removed": [], "skipped": skipped}
    bridges_dir = video_bridges_dir(data_dir).resolve()
    for video_id, entry in load_video_bridge_index(data_dir).items():
        session_path = str(entry.get("session_path") or "").strip()
        if not session_path or session_path in active:
            continue
        alias = Path(session_path)
        if not alias.is_file() or alias.is_symlink():
            continue
        if alias.parent == bridges_dir:
            continue
        if _extract_video_bridge_id_from_stem(alias.stem) != video_id:
            continue
        source = Path(str(entry.get("video_path") or "")).expanduser()
        if not source.is_file() or alias.parent != source.resolve().parent:
            continue
        if not _registered_session_entry_matches(entry, alias, Path(str(entry.get("bridge_path") or ""))):
            continue
        # A path in the user's library cannot be unlinked atomically against
        # the inode that was just validated. Leave it in place rather than
        # risk deleting a file another process put there.
        skipped.append(session_path)

    return {"type": "video_bridge_cleanup", "removed": [], "skipped": skipped}


def video_bridge_index_path(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "video-bridge-index.json"


def video_bridge_session_lock_path(
    video_id: str,
    data_dir: Path | None = None,
) -> Path:
    return plugin_data_dir(data_dir) / "locks" / f"video-bridge-{video_id}.lock"


@contextmanager
def _video_bridge_session_transaction(
    video_id: str,
    data_dir: Path | None = None,
    *,
    allow_unavailable: bool = False,
):
    try:
        lock = _locked_file(video_bridge_session_lock_path(video_id, data_dir))
        lock.__enter__()
    except OSError:
        if not allow_unavailable:
            raise
        yield False
        return
    try:
        yield True
    except BaseException as exc:
        lock.__exit__(type(exc), exc, exc.__traceback__)
        raise
    else:
        lock.__exit__(None, None, None)


VIDEO_BRIDGE_STEM_RE = re.compile(
    r"^(?:vid-([0-9a-f]{8,16})|.+ \[vid-([0-9a-f]{8,16})\])$",
    re.IGNORECASE,
)


def _extract_video_bridge_id_from_stem(stem: str) -> str | None:
    match = VIDEO_BRIDGE_STEM_RE.fullmatch(str(stem or ""))
    if not match:
        return None
    vid_id = (match.group(1) or match.group(2) or "").lower()
    return vid_id or None


def load_video_bridge_index(data_dir: Path | None = None) -> dict[str, dict[str, Any]]:
    path = video_bridge_index_path(data_dir)
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            return {}
        return {str(k).lower(): v for k, v in data.items() if isinstance(v, dict)}
    except (OSError, json.JSONDecodeError):
        return {}


def save_video_bridge_entry(
    video_id: str,
    entry: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> None:
    clean_id = str(video_id or "").strip().lower()
    if not re.fullmatch(r"[0-9a-f]{8,16}", clean_id):
        raise DownloaderError("Invalid video bridge ID")
    target = video_bridge_index_path(data_dir)
    with _locked_json_file(target):
        idx = load_video_bridge_index(data_dir)
        idx[clean_id] = entry
        _atomic_write_json(target, idx)


def _apply_session_result(
    video_id: str,
    entry: dict[str, Any],
    result: _VideoBridgeSession,
    *,
    data_dir: Path | None = None,
    suppress_errors: bool = False,
    source_metadata: dict[str, Any] | None = None,
) -> bool:
    if result.pending_blocked:
        return False
    if result.is_alias and not result.index_persisted:
        return False
    updated = dict(entry)
    if source_metadata:
        for key, value in source_metadata.items():
            updated[key] = value
    updated["session_path"] = result.path
    if result.is_alias:
        updated["session_identity"] = result.identity
        updated["session_content_hash"] = result.content_hash
    else:
        updated["session_identity"] = ""
        updated["session_content_hash"] = ""
    updated.pop("session_pending", None)
    if updated == entry:
        return True
    try:
        save_video_bridge_entry(video_id, updated, data_dir=data_dir)
        return True
    except (OSError, DownloaderError):
        if suppress_errors:
            return False
        raise


def prepare_video_bridge(
    video_path: str,
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
) -> dict[str, Any]:
    raw = str(video_path or "").strip()
    if not raw:
        raise DownloaderError("video_path is required")
    if raw.startswith("file://"):
        parsed = urllib.parse.urlparse(raw)
        raw = urllib.parse.unquote(parsed.path)
    src = Path(raw).expanduser()
    if not src.is_file():
        raise DownloaderError(f"Video file not found: {src}")
    ext = src.suffix.lstrip(".").lower()
    if ext not in ("mp4", "webm", "mkv", "mov"):
        raise DownloaderError(f"Unsupported video format: .{ext or 'unknown'}")
    real_path = str(src.resolve())
    st = src.stat()
    video_id = hashlib.sha256(real_path.encode("utf-8")).hexdigest()[:12]

    bridges_dir = video_bridges_dir(data_dir)
    bridges_dir.mkdir(parents=True, exist_ok=True)
    stem_limit = 160
    safe_stem = _sanitize_we_filename(src.stem, max_bytes=stem_limit) or "video"
    bridge_path = bridges_dir / f"{safe_stem} [vid-{video_id}].jpg"

    idx = load_video_bridge_index(data_dir)
    cached = idx.get(video_id)
    if (
        isinstance(cached, dict)
        and cached.get("video_path") == real_path
        and cached.get("mtime_ns") == st.st_mtime_ns
        and cached.get("size") == st.st_size
        and Path(str(cached.get("bridge_path") or "")).is_file()
    ):
        with _video_bridge_session_transaction(
            video_id,
            data_dir,
            allow_unavailable=True,
        ) as lock_acquired:
            if not lock_acquired:
                session = _master_session(
                    str(cached.get("bridge_path") or ""),
                    index_persisted=False,
                    warning="Video bridge session lock unavailable",
                )
                persisted = False
            else:
                latest = load_video_bridge_index(data_dir).get(video_id, cached)
                session = _video_bridge_session_path(
                    real_path,
                    str(cached.get("bridge_path") or ""),
                    data_dir=data_dir,
                    entry=latest,
                )
                latest = load_video_bridge_index(data_dir).get(video_id, latest)
                persisted = _apply_session_result(
                    video_id,
                    latest,
                    session,
                    data_dir=data_dir,
                    suppress_errors=True,
                )
        if not persisted:
            session = _master_session(
                str(cached.get("bridge_path") or ""),
                index_persisted=False,
                warning=session.warning or "Failed to persist video bridge session metadata",
            )
        index_persisted = bool(persisted and (session.index_persisted or not session.is_alias))
        warning = "" if persisted else session.warning
        return {
            "type": "video_bridge",
            "video_id": video_id,
            "video_path": real_path,
            "bridge_path": str(cached["bridge_path"]),
            "session_path": session.path,
            "session_path_is_alias": session.is_alias,
            "session_identity": session.identity if session.is_alias else "",
            "session_content_hash": session.content_hash if session.is_alias else "",
            "master_bridge_dir": str(bridges_dir),
            "cached": True,
            "index_persisted": index_persisted,
            "warning": warning,
        }

    ffmpeg_bin = which("ffmpeg")
    if not ffmpeg_bin:
        raise DownloaderError("ffmpeg is required to extract a static bridge poster for skwd-paper video playback")

    tmp_fd, tmp_name = tempfile.mkstemp(prefix=".vidbridge-", suffix=".jpg", dir=str(bridges_dir))
    os.close(tmp_fd)
    tmp_path = Path(tmp_name)
    try:
        proc = None
        for seek in ("0.5", "0"):
            argv = [
                ffmpeg_bin,
                "-hide_banner",
                "-loglevel",
                "error",
                "-y",
                "-ss",
                seek,
                "-i",
                real_path,
                "-frames:v",
                "1",
                "-vf",
                "scale='min(1920,iw)':-2",
                "-q:v",
                "3",
                str(tmp_path),
            ]
            proc = run_cmd(
                argv,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=15,
                check=False,
            )
            if proc.returncode == 0 and tmp_path.is_file() and tmp_path.stat().st_size > 0:
                break
        if proc is None or proc.returncode != 0 or not tmp_path.is_file() or tmp_path.stat().st_size == 0:
            err_detail = (getattr(proc, "stderr", "") or getattr(proc, "stdout", "") or "").strip()[:240]
            raise DownloaderError(f"Failed to extract video poster frame: {err_detail or 'empty output'}")
        os.replace(str(tmp_path), str(bridge_path))
    finally:
        try:
            tmp_path.unlink(missing_ok=True)
        except OSError:
            pass

    source_metadata = {
        "video_path": real_path,
        "bridge_path": str(bridge_path),
        "mtime_ns": st.st_mtime_ns,
        "size": st.st_size,
    }
    with _video_bridge_session_transaction(video_id, data_dir):
        latest = load_video_bridge_index(data_dir).get(video_id)
        base_entry = dict(latest) if isinstance(latest, dict) else {}
        base_entry.update(source_metadata)
        session = _video_bridge_session_path(
            real_path,
            str(bridge_path),
            data_dir=data_dir,
            entry=base_entry,
        )
        latest = load_video_bridge_index(data_dir).get(video_id)
        if not isinstance(latest, dict):
            latest = {}
        persisted = _apply_session_result(
            video_id,
            latest,
            session,
            data_dir=data_dir,
            source_metadata=source_metadata,
        )
    index_persisted = bool(persisted and (session.index_persisted or not session.is_alias))
    warning = "" if persisted else (session.warning or "Failed to persist video bridge session metadata")
    return {
        "type": "video_bridge",
        "video_id": video_id,
        "video_path": real_path,
        "bridge_path": str(bridge_path),
        "session_path": session.path,
        "session_path_is_alias": session.is_alias,
        "session_identity": session.identity if session.is_alias else "",
        "session_content_hash": session.content_hash if session.is_alias else "",
        "master_bridge_dir": str(bridges_dir),
        "cached": False,
        "index_persisted": index_persisted,
        "warning": warning,
    }


def handle_video_bridge_prepare(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
) -> dict[str, Any]:
    return prepare_video_bridge(
        str(request.get("video_path") or ""),
        data_dir=data_dir,
        which=which,
        run_cmd=run_cmd,
    )


def _handle_video_bridge_resolve_query(
    video_id: str,
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    entry = load_video_bridge_index(data_dir).get(video_id)
    video_path_raw = str(entry.get("video_path") or "").strip() if isinstance(entry, dict) else ""
    if not video_path_raw:
        raise DownloaderError(f"Original video path not found for bridge ID {video_id}")
    video_file = Path(video_path_raw).expanduser()
    if not video_file.is_file():
        raise DownloaderError(f"Original video file not found: {video_file}")
    bridge_path = str(entry.get("bridge_path") or "").strip()
    poster_available = bool(bridge_path and Path(bridge_path).is_file())
    session_path = bridge_path if poster_available else ""
    session_identity = ""
    session_content_hash = ""
    session_path_is_alias = False
    if poster_available:
        candidate = Path(str(entry.get("session_path") or "")).expanduser()
        master = Path(bridge_path)
        try:
            if (
                str(candidate) != str(master)
                and candidate.is_file()
                and not candidate.is_symlink()
                and candidate.parent == video_file.resolve().parent
                and _extract_video_bridge_id_from_stem(candidate.stem) == video_id
                and _registered_session_entry_matches(entry, candidate, master)
            ):
                session_path = str(candidate)
                session_identity = str(entry.get("session_identity") or "")
                session_content_hash = str(entry.get("session_content_hash") or "")
                session_path_is_alias = True
        except OSError:
            pass

    legacy_session_path = ""
    if bridge_path:
        try:
            legacy_dir = Path(video_path_raw).expanduser().resolve().parent / VIDEO_BRIDGE_SESSION_DIR
            if legacy_dir.is_symlink() and legacy_dir.resolve() == video_bridges_dir(data_dir).resolve():
                candidate = legacy_dir / Path(bridge_path).name
                if candidate.is_file():
                    legacy_session_path = str(candidate)
        except OSError:
            pass

    return {
        "type": "video_bridge_resolved",
        "video_id": video_id,
        "video_path": str(video_file.resolve()),
        "bridge_path": bridge_path,
        "master_bridge_dir": str(video_bridges_dir(data_dir)),
        "poster_available": poster_available,
        "session_path": session_path,
        "session_path_is_alias": session_path_is_alias,
        "session_identity": session_identity if session_path_is_alias else "",
        "session_content_hash": session_content_hash if session_path_is_alias else "",
        "legacy_session_path": legacy_session_path,
        "index_persisted": True,
        "warning": "",
        "read_only": True,
    }


def handle_video_bridge_resolve(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    video_id = str(request.get("video_id") or "").strip().lower()
    if not re.fullmatch(r"[0-9a-f]{8,16}", video_id):
        raise DownloaderError("Invalid video bridge ID")
    mode = str(request.get("mode") or "migrate").strip().lower()
    if mode not in ("query", "migrate"):
        raise DownloaderError(f"Invalid video bridge resolve mode: {mode}")
    if mode == "query":
        return _handle_video_bridge_resolve_query(video_id, data_dir=data_dir)
    with _video_bridge_session_transaction(video_id, data_dir):
        entry = load_video_bridge_index(data_dir).get(video_id)
        video_path_raw = str(entry.get("video_path") or "").strip() if isinstance(entry, dict) else ""
        if not video_path_raw:
            raise DownloaderError(f"Original video path not found for bridge ID {video_id}")
        video_file = Path(video_path_raw).expanduser()
        if not video_file.is_file():
            raise DownloaderError(f"Original video file not found: {video_file}")
        bridge_path = str(entry.get("bridge_path") or "").strip()
        poster_available = bool(bridge_path and Path(bridge_path).is_file())
        if poster_available:
            session = _video_bridge_session_path(
                video_path_raw,
                bridge_path,
                data_dir=data_dir,
                entry=entry,
            )
        else:
            session = _master_session("")
        legacy_session_path = ""
        if bridge_path:
            try:
                legacy_dir = Path(video_path_raw).expanduser().resolve().parent / VIDEO_BRIDGE_SESSION_DIR
                if legacy_dir.is_symlink() and legacy_dir.resolve() == video_bridges_dir(data_dir).resolve():
                    candidate = legacy_dir / Path(bridge_path).name
                    if candidate.is_file():
                        legacy_session_path = str(candidate)
            except OSError:
                pass

        persisted = True
        if poster_available:
            latest = load_video_bridge_index(data_dir).get(video_id, entry)
            persisted = _apply_session_result(
                video_id,
                latest,
                session,
                data_dir=data_dir,
                suppress_errors=True,
            )
    index_persisted = bool(persisted and (session.index_persisted or not session.is_alias))
    warning = "" if persisted else (session.warning or "Failed to persist video bridge session metadata")
    return {
        "type": "video_bridge_resolved",
        "video_id": video_id,
        "video_path": str(video_file.resolve()),
        "bridge_path": bridge_path,
        "master_bridge_dir": str(video_bridges_dir(data_dir)),
        "poster_available": poster_available,
        "session_path": session.path,
        "session_path_is_alias": session.is_alias,
        "session_identity": session.identity if session.is_alias else "",
        "session_content_hash": session.content_hash if session.is_alias else "",
        "legacy_session_path": legacy_session_path,
        "index_persisted": index_persisted,
        "warning": warning,
    }


def handle_video_bridge_cleanup(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    active_paths = request.get("active_paths")
    if not isinstance(active_paths, list):
        active_paths = []
    return cleanup_video_bridge_aliases(
        [str(path) for path in active_paths if isinstance(path, str)],
        data_dir=data_dir,
    )


def handle_list_static_wallpapers(
    request: dict[str, Any],
    *,
    dest_dir: Path | None = None,
) -> dict[str, Any]:
    raw_folder = str(request.get("folder") or "").strip()
    if raw_folder.startswith("file://"):
        raw_folder = urllib.parse.unquote(urllib.parse.urlparse(raw_folder).path)
    folder = Path(raw_folder).expanduser() if raw_folder else (dest_dir or _resolve_dest_dir(""))
    if not folder.is_dir():
        return {"type": "static_wallpapers", "folder": str(folder), "files": [], "entries": [], "count": 0}
    recursive = bool(request.get("recursive", False))
    image_exts = frozenset(IMAGE_EXTENSIONS)
    media_exts = image_exts | frozenset(("mp4", "webm", "mkv", "mov", "m4v", "avi", "ogv"))
    if recursive:
        iterator = folder.rglob("*")
    else:
        iterator = folder.iterdir()
    try:
        raw_entries = list(iterator)
    except OSError:
        raw_entries = []
    ordered_entries: list[dict[str, Any]] = []
    for entry in raw_entries:
        if not entry.is_file():
            continue
        if any(part.startswith(".") for part in entry.relative_to(folder).parts):
            continue
        ext = entry.suffix.lstrip(".").lower()
        if ext not in media_exts:
            continue
        stem = entry.stem
        is_static = (
            ext in image_exts
            and _extract_we_bridge_id_from_stem(stem) is None
            and _extract_video_bridge_id_from_stem(stem) is None
        )
        ordered_entries.append({
            "path": str(entry.resolve()),
            "is_static": is_static,
        })
    ordered_entries.sort(key=lambda item: str(item["path"]).lower())
    files = [str(item["path"]) for item in ordered_entries if item["is_static"]]
    return {
        "type": "static_wallpapers",
        "folder": str(folder.resolve()),
        "files": files,
        "entries": ordered_entries,
        "count": len(files),
    }


def skwd_paper_env_state_path(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "skwd-paper-env.json"


WE_SCENE_OPT_DIMENSIONS = (1280, 1920, 2560, 4096)
WE_SCENE_OPT_FPS = (15, 24, 30, 60)
WE_SCENE_EFFECT_PRESETS: dict[str, tuple[int | None, int | None]] = {
    "low": (4, 12),
    "balanced": (8, 24),
    "unlimited": (None, None),
}
WE_SCENE_EFFECT_ORDER: dict[str, int] = {"low": 0, "balanced": 1, "unlimited": 2}
WE_GPU_PREFERENCES = ("auto-igpu", "discrete", "system")
WE_SCENE_OPT_DEFAULT: dict[str, Any] = {
    "max_dimension": 1920,
    "fps": 30,
    "effect_preset": "unlimited",
    "disable_particles": False,
    "idle_seconds": 60,
}


def validate_we_scene_opt_entry(
    raw: Any,
    *,
    allow_inherit: bool = True,
) -> dict[str, Any]:
    if not isinstance(raw, dict):
        return {}
    out: dict[str, Any] = {}

    if "max_dimension" in raw:
        val = raw.get("max_dimension")
        if val is None or val == "" or (isinstance(val, str) and val.strip().lower() == "inherit"):
            if not allow_inherit:
                out["max_dimension"] = WE_SCENE_OPT_DEFAULT["max_dimension"]
        else:
            try:
                num = int(val)
                num = max(256, min(16384, num))
                out["max_dimension"] = num
            except (TypeError, ValueError):
                pass

    if "fps" in raw:
        val = raw.get("fps")
        if val is None or val == "" or (isinstance(val, str) and val.strip().lower() == "inherit"):
            if not allow_inherit:
                out["fps"] = WE_SCENE_OPT_DEFAULT["fps"]
        else:
            try:
                num = int(val)
                num = max(1, min(240, num))
                out["fps"] = num
            except (TypeError, ValueError):
                pass

    if "effect_preset" in raw:
        val = raw.get("effect_preset")
        sval = str(val or "").strip().lower() if val is not None else ""
        if not sval or sval == "inherit":
            if not allow_inherit:
                out["effect_preset"] = WE_SCENE_OPT_DEFAULT["effect_preset"]
        elif sval in WE_SCENE_EFFECT_PRESETS:
            out["effect_preset"] = sval

    if "disable_particles" in raw:
        val = raw.get("disable_particles")
        if val is None or (isinstance(val, str) and val.strip().lower() in ("", "inherit")):
            if not allow_inherit:
                out["disable_particles"] = WE_SCENE_OPT_DEFAULT["disable_particles"]
        elif isinstance(val, bool):
            out["disable_particles"] = val
        elif isinstance(val, (int, float)) and val in (0, 1):
            out["disable_particles"] = bool(val)
        elif isinstance(val, str) and val.strip().lower() in ("true", "false", "1", "0"):
            out["disable_particles"] = val.strip().lower() in ("true", "1")

    if "idle_seconds" in raw:
        val = raw.get("idle_seconds")
        if val is None or val == "" or (isinstance(val, str) and val.strip().lower() == "inherit"):
            if not allow_inherit:
                out["idle_seconds"] = WE_SCENE_OPT_DEFAULT["idle_seconds"]
        else:
            try:
                num = int(val)
                num = max(0, min(3600, num))
                out["idle_seconds"] = num
            except (TypeError, ValueError):
                pass

    return out


def load_we_scene_opt(data_dir: Path | None = None) -> dict[str, dict[str, Any]]:
    path = we_scene_opt_path(data_dir)
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            return {}
        return {
            str(k): validate_we_scene_opt_entry(v, allow_inherit=True)
            for k, v in data.items()
            if isinstance(v, dict)
        }
    except (OSError, json.JSONDecodeError):
        return {}


def save_we_scene_opt(
    workshop_id: str,
    entry: dict[str, Any] | None,
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    clean_id = validate_workshop_id(workshop_id)
    cleaned = validate_we_scene_opt_entry(entry, allow_inherit=True) if entry else {}
    target = we_scene_opt_path(data_dir)
    with _locked_json_file(target):
        all_opts = load_we_scene_opt(data_dir)
        if not cleaned:
            all_opts.pop(clean_id, None)
        else:
            all_opts[clean_id] = cleaned
        _atomic_write_json(target, all_opts)
    return cleaned


def resolve_effective_scene_opt(
    global_opt: dict[str, Any] | None = None,
    per_scene_opt: dict[str, Any] | None = None,
    power_cap: dict[str, Any] | None = None,
) -> dict[str, Any]:
    eff = dict(WE_SCENE_OPT_DEFAULT)
    for layer in (global_opt, per_scene_opt):
        if not layer:
            continue
        for k, v in validate_we_scene_opt_entry(layer, allow_inherit=True).items():
            eff[k] = v
    if power_cap:
        cap = validate_we_scene_opt_entry(power_cap, allow_inherit=True)
        if "max_dimension" in cap:
            eff["max_dimension"] = min(int(eff["max_dimension"]), int(cap["max_dimension"]))
        if "fps" in cap:
            eff["fps"] = min(int(eff["fps"]), int(cap["fps"]))
        if "effect_preset" in cap:
            cur_rank = WE_SCENE_EFFECT_ORDER.get(str(eff["effect_preset"]), 1)
            cap_rank = WE_SCENE_EFFECT_ORDER.get(str(cap["effect_preset"]), 1)
            if cap_rank < cur_rank:
                eff["effect_preset"] = cap["effect_preset"]
        if cap.get("disable_particles"):
            eff["disable_particles"] = True
        if "idle_seconds" in cap:
            cap_idle = int(cap["idle_seconds"])
            cur_idle = int(eff["idle_seconds"])
            if cap_idle > 0:
                eff["idle_seconds"] = cap_idle if cur_idle == 0 else min(cur_idle, cap_idle)
    return eff


def merge_scene_policies(
    opts_list: list[dict[str, Any]],
    *,
    assets_dir: str = "",
) -> tuple[dict[str, Any], int | None]:
    scene_policy: dict[str, Any] = {}
    if assets_dir:
        scene_policy["assets_dir"] = assets_dir
    if not opts_list:
        return scene_policy, None
    max_dims = [int(o["max_dimension"]) for o in opts_list if "max_dimension" in o]
    if max_dims:
        scene_policy["max_dimension"] = min(max_dims)
    fps_vals = [int(o["fps"]) for o in opts_list if "fps" in o]
    if fps_vals:
        scene_policy["fps"] = min(fps_vals)
    chains_vals: list[int] = []
    passes_vals: list[int] = []
    for o in opts_list:
        preset = str(o.get("effect_preset") or "unlimited")
        ch, pa = WE_SCENE_EFFECT_PRESETS.get(preset, (None, None))
        if ch is not None:
            chains_vals.append(ch)
        if pa is not None:
            passes_vals.append(pa)
    if chains_vals:
        scene_policy["max_effect_chains"] = min(chains_vals)
    if passes_vals:
        scene_policy["max_effect_passes"] = min(passes_vals)
    if any(bool(o.get("disable_particles", False)) for o in opts_list):
        scene_policy["disable_particles"] = True
    idle_vals = [int(o.get("idle_seconds", 0)) for o in opts_list]
    positive_idles = [v for v in idle_vals if v > 0]
    merged_idle: int | None
    if positive_idles:
        merged_idle = min(positive_idles)
    elif idle_vals:
        merged_idle = 0
    else:
        merged_idle = None
    return scene_policy, merged_idle


def _merge_idle_seconds(scene_idle: int | None, video_idle: int) -> int:
    if scene_idle is None:
        return video_idle
    if video_idle > 0:
        return min(scene_idle, video_idle) if scene_idle > 0 else video_idle
    return scene_idle


def _default_vulkan_icd_dirs(
    base_env: dict[str, str] | None = None,
) -> tuple[Path, ...]:
    env_map = os.environ if base_env is None else base_env
    raw_dirs: list[str] = [
        "/etc/vulkan/icd.d",
        "/run/opengl-driver/share/vulkan/icd.d",
    ]
    xdg_data_dirs = str(env_map.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share")
    for entry in xdg_data_dirs.split(":"):
        entry = entry.strip()
        if entry:
            raw_dirs.append(os.path.join(entry, "vulkan", "icd.d"))
    raw_dirs.append("/usr/share/vulkan/icd.d")
    seen: set[str] = set()
    out: list[Path] = []
    for raw in raw_dirs:
        norm = os.path.normpath(raw)
        if norm in seen:
            continue
        seen.add(norm)
        out.append(Path(norm))
    return tuple(out)


def _icd_matches_arch(filename_lower: str, arch: str | None = None) -> bool:
    raw_arch = str(arch or platform.machine() or "x86_64").strip().lower()
    host_arch = _ICD_ARCH_SYNONYMS.get(raw_arch, raw_arch)
    stem = filename_lower[:-5] if filename_lower.endswith(".json") else filename_lower
    arch_pattern = r"(?:^|[._-])(x86_64|amd64|i686|i386|aarch64|arm64|armv7l|armv7|riscv64|ppc64le|s390x|icd32|icd64)(?:$|[._-])"
    found = re.findall(arch_pattern, stem)
    if "icd32" in found:
        return host_arch not in _BIT64_ARCHES
    if "icd64" in found:
        return host_arch in _BIT64_ARCHES
    matched_arches = {_ICD_ARCH_SYNONYMS.get(tok, tok) for tok in found if tok in _KNOWN_ICD_ARCHES}
    if not matched_arches:
        return True
    return host_arch in matched_arches


def _icd_matches_token(filename_lower: str, token: str) -> bool:
    stem = filename_lower[:-5] if filename_lower.endswith(".json") else filename_lower
    if stem == token:
        return True
    if stem.startswith(token) and len(stem) > len(token):
        return stem[len(token)] in (".", "_", "-")
    return False


def discover_system_gpus(
    drm_root: Path = Path("/sys/class/drm"),
) -> list[dict[str, Any]]:
    if not drm_root.is_dir():
        return []
    cards: list[tuple[int, Path]] = []
    try:
        for entry in drm_root.iterdir():
            match = _DRM_CARD_RE.fullmatch(entry.name)
            if match:
                cards.append((int(match.group(1)), entry))
    except OSError:
        return []
    cards.sort(key=lambda pair: pair[0])

    raw_gpus: list[dict[str, Any]] = []
    for _idx, card_path in cards:
        dev_path = card_path / "device"
        if not dev_path.exists():
            continue
        driver = ""
        driver_link = dev_path / "driver"
        if driver_link.exists() or driver_link.is_symlink():
            try:
                driver = driver_link.resolve().name.lower()
            except OSError:
                driver = ""
        if driver in _NON_RENDER_DRM_DRIVERS:
            continue

        vendor_id = ""
        vendor_file = dev_path / "vendor"
        if vendor_file.is_file():
            try:
                vendor_id = vendor_file.read_text(encoding="utf-8", errors="ignore").strip().lower()
            except OSError:
                vendor_id = ""

        boot_vga = False
        boot_file = dev_path / "boot_vga"
        if boot_file.is_file():
            try:
                boot_vga = boot_file.read_text(encoding="utf-8", errors="ignore").strip() == "1"
            except OSError:
                boot_vga = False

        on_root_bus = True
        try:
            real_dev = Path(os.path.realpath(dev_path))
            parent_name = real_dev.parent.name
            if _PCI_SLOT_RE.fullmatch(parent_name):
                on_root_bus = False
            elif _PCI_ROOT_BUS_RE.fullmatch(parent_name):
                on_root_bus = True
        except OSError:
            on_root_bus = True

        if vendor_id == "0x8086" or driver in ("i915", "xe"):
            vendor = "intel"
        elif vendor_id == "0x1002" or driver in ("amdgpu", "radeon"):
            vendor = "amd"
        elif vendor_id == "0x10de" or driver in ("nvidia", "nouveau", "nova"):
            vendor = "nvidia"
        elif driver == "asahi":
            vendor = "asahi"
        elif driver in ("panfrost", "panthor"):
            vendor = "panfrost"
        elif driver in ("msm", "freedreno"):
            vendor = "freedreno"
        elif driver in ("v3d", "vc4"):
            vendor = "broadcom"
        elif driver in ("virtio-pci", "virtio_gpu", "virtio"):
            vendor = "virtio"
        else:
            vendor = driver or "unknown"

        raw_gpus.append(
            {
                "card": card_path.name,
                "vendor": vendor,
                "vendor_id": vendor_id,
                "driver": driver,
                "boot_vga": boot_vga,
                "_on_root_bus": on_root_bus,
            }
        )

    # First pass: assign roles that do not depend on sibling GPUs.
    for gpu in raw_gpus:
        vendor = gpu["vendor"]
        if vendor == "nvidia":
            gpu["role"] = "discrete"
        elif vendor == "intel":
            gpu["role"] = "integrated" if gpu["_on_root_bus"] else "discrete"
        elif vendor in ("asahi", "panfrost", "freedreno", "broadcom"):
            gpu["role"] = "integrated"
        elif vendor == "virtio":
            gpu["role"] = "virtual"
        else:
            gpu["role"] = "unknown"

    # Second pass: resolve AMD roles using topology and sibling GPUs.
    amd_gpus = [g for g in raw_gpus if g["vendor"] == "amd"]
    if amd_gpus:
        if len(raw_gpus) == 1:
            amd_gpus[0]["role"] = "integrated" if amd_gpus[0]["_on_root_bus"] else "unknown"
        else:
            others = [g for g in raw_gpus if g["vendor"] != "amd"]
            has_nvidia = any(g["vendor"] == "nvidia" for g in others)
            has_intel_igpu = any(g["vendor"] == "intel" and g["role"] == "integrated" for g in others)
            has_intel_dgpu = any(g["vendor"] == "intel" and g["role"] == "discrete" for g in others)
            if len(amd_gpus) > 1 and not others:
                if any(g["boot_vga"] for g in amd_gpus):
                    for g in amd_gpus:
                        g["role"] = "integrated" if g["boot_vga"] else "discrete"
                else:
                    for idx, g in enumerate(amd_gpus):
                        g["role"] = "integrated" if idx == 0 else "discrete"
            else:
                for g in amd_gpus:
                    if has_nvidia:
                        g["role"] = "integrated"
                    elif has_intel_igpu:
                        g["role"] = "discrete"
                    elif has_intel_dgpu:
                        g["role"] = "integrated"
                    elif len(amd_gpus) > 1:
                        g["role"] = "integrated" if g["boot_vga"] else "discrete"
                    else:
                        g["role"] = "integrated" if g["boot_vga"] else "unknown"

    return [
        {
            "card": g["card"],
            "vendor": g["vendor"],
            "vendor_id": g["vendor_id"],
            "driver": g["driver"],
            "role": g["role"],
            "boot_vga": bool(g["boot_vga"]),
        }
        for g in raw_gpus
    ]


def discover_vulkan_icds_for_vendors(
    vendors: list[str] | tuple[str, ...],
    *,
    icd_dirs: tuple[Path, ...] | list[Path] | None = None,
    arch: str | None = None,
    base_env: dict[str, str] | None = None,
) -> list[str]:
    dirs = _default_vulkan_icd_dirs(base_env) if icd_dirs is None else tuple(icd_dirs)
    existing_entries: list[tuple[str, Path]] = []
    for icd_dir in dirs:
        if not icd_dir.is_dir():
            continue
        try:
            for entry in sorted(icd_dir.iterdir(), key=lambda p: p.name):
                if not entry.is_file() or not entry.name.endswith(".json"):
                    continue
                low = entry.name.lower()
                if "lvp_icd" in low:
                    continue
                if not _icd_matches_arch(low, arch=arch):
                    continue
                existing_entries.append((low, entry))
        except OSError:
            continue

    seen_real: set[str] = set()
    found: list[str] = []
    for vendor in vendors:
        norm_vendor = str(vendor or "").strip().lower()
        tokens = _VENDOR_ICD_TOKENS.get(norm_vendor, ())
        for token in tokens:
            for low, entry in existing_entries:
                if not _icd_matches_token(low, token):
                    continue
                real_key = os.path.realpath(entry)
                if real_key in seen_real:
                    continue
                seen_real.add(real_key)
                found.append(str(entry))
    return found


def _display_vendor_name(vendor: str) -> str:
    labels = {
        "intel": "Intel",
        "amd": "AMD",
        "nvidia": "NVIDIA",
        "asahi": "Apple Asahi",
        "panfrost": "ARM Panfrost",
        "freedreno": "Qualcomm Freedreno",
        "broadcom": "Broadcom",
        "virtio": "VirtIO",
    }
    return labels.get(str(vendor or "").lower(), str(vendor or "Unknown").upper())


def _apply_conflicting_vaapi(
    env: dict[str, str],
    vendor: str,
    *,
    dri_dirs: tuple[Path, ...],
    arch: str | None,
) -> str | None:
    cur_va = str(env.get("LIBVA_DRIVER_NAME") or "").strip().lower()
    if vendor == "nvidia":
        if cur_va in ("ihd", "i965", "radeonsi"):
            env.pop("LIBVA_DRIVER_NAME", None)
        return None
    if vendor == "intel":
        if cur_va in ("radeonsi", "nvidia"):
            vaapi = discover_vaapi_driver("intel", dri_dirs=dri_dirs, arch=arch, base_env=env)
            if vaapi:
                env["LIBVA_DRIVER_NAME"] = vaapi
                return vaapi
            env.pop("LIBVA_DRIVER_NAME", None)
        return None
    if vendor == "amd":
        if cur_va in ("ihd", "i965", "nvidia"):
            vaapi = discover_vaapi_driver("amd", dri_dirs=dri_dirs, arch=arch, base_env=env)
            if vaapi:
                env["LIBVA_DRIVER_NAME"] = vaapi
                return vaapi
            env.pop("LIBVA_DRIVER_NAME", None)
        return None
    return None


def build_skwd_paper_env(
    daemon_env: dict[str, Any] | None,
    *,
    base_env: dict[str, str] | None = None,
    icd_dir: Path | None = None,
    icd_dirs: tuple[Path, ...] | list[Path] | None = None,
    drm_root: Path = Path("/sys/class/drm"),
    dri_dirs: tuple[Path, ...] | list[Path] | None = None,
    arch: str | None = None,
) -> tuple[dict[str, str], str]:
    env = dict(os.environ if base_env is None else base_env)
    cfg = daemon_env if isinstance(daemon_env, dict) else {}
    low_vram = bool(cfg.get("low_vram", True))
    gpu_pref = str(cfg.get("gpu_preference") or "auto-igpu").strip().lower()
    if gpu_pref not in WE_GPU_PREFERENCES:
        gpu_pref = "auto-igpu"

    if icd_dirs is not None:
        effective_icd_dirs = tuple(icd_dirs)
    elif icd_dir is not None:
        effective_icd_dirs = (icd_dir,)
    else:
        effective_icd_dirs = _default_vulkan_icd_dirs(env)
    effective_dri_dirs = (
        _default_dri_dirs(arch=arch, base_env=env) if dri_dirs is None else tuple(dri_dirs)
    )

    if low_vram:
        env["SKWD_PAPER_SCENE_MSAA"] = "0"
        env["SKWD_PAPER_TEX_MIPS"] = "0"
    else:
        env.pop("SKWD_PAPER_SCENE_MSAA", None)
        env.pop("SKWD_PAPER_TEX_MIPS", None)

    gpus = discover_system_gpus(drm_root=drm_root)
    is_hybrid = len(gpus) >= 2
    igpus = [g for g in gpus if g["role"] == "integrated"]
    dgpus = [g for g in gpus if g["role"] == "discrete"]

    if gpu_pref == "auto-igpu":
        if is_hybrid and igpus:
            igpu_vendors = list(dict.fromkeys(g["vendor"] for g in igpus))
            icds = discover_vulkan_icds_for_vendors(
                igpu_vendors,
                icd_dirs=effective_icd_dirs,
                arch=arch,
                base_env=env,
            )
            if icds:
                joined = ":".join(icds)
                env["VK_ICD_FILENAMES"] = joined
                env["VK_DRIVER_FILES"] = joined
            env["SKWD_VK_DEVICE"] = "integrated"
            vaapi = discover_vaapi_driver(
                igpu_vendors[0],
                dri_dirs=effective_dri_dirs,
                arch=arch,
                base_env=env,
            )
            if vaapi:
                env["LIBVA_DRIVER_NAME"] = vaapi
            elif (
                igpu_vendors[0] in ("intel", "amd")
                and str(env.get("LIBVA_DRIVER_NAME") or "").strip().lower() == "nvidia"
            ):
                env.pop("LIBVA_DRIVER_NAME", None)
        elif len(gpus) == 1:
            env.pop("SKWD_VK_DEVICE", None)
            _apply_conflicting_vaapi(
                env,
                gpus[0]["vendor"],
                dri_dirs=effective_dri_dirs,
                arch=arch,
            )
        else:
            if is_hybrid:
                env["SKWD_VK_DEVICE"] = "integrated"
            else:
                env.pop("SKWD_VK_DEVICE", None)
    elif gpu_pref == "discrete":
        env.pop("VK_ICD_FILENAMES", None)
        env.pop("VK_DRIVER_FILES", None)
        env["SKWD_VK_DEVICE"] = "discrete"
        if dgpus:
            _apply_conflicting_vaapi(
                env,
                dgpus[0]["vendor"],
                dri_dirs=effective_dri_dirs,
                arch=arch,
            )
    else:
        env.pop("SKWD_VK_DEVICE", None)

    controlled_keys = (
        "SKWD_PAPER_SCENE_MSAA",
        "SKWD_PAPER_TEX_MIPS",
        "VK_ICD_FILENAMES",
        "VK_DRIVER_FILES",
        "SKWD_VK_DEVICE",
        "LIBVA_DRIVER_NAME",
    )
    controlled_state = {key: env.get(key) for key in controlled_keys}
    fp_payload = json.dumps(
        {"low_vram": low_vram, "gpu_preference": gpu_pref, "env": controlled_state},
        sort_keys=True,
        separators=(",", ":"),
    )
    fingerprint = hashlib.sha256(fp_payload.encode("utf-8")).hexdigest()[:16]
    return env, fingerprint


def describe_gpu_selection(
    gpu_preference: str = "auto-igpu",
    *,
    drm_root: Path = Path("/sys/class/drm"),
    icd_dir: Path | None = None,
    icd_dirs: tuple[Path, ...] | list[Path] | None = None,
    dri_dirs: tuple[Path, ...] | list[Path] | None = None,
    arch: str | None = None,
    base_env: dict[str, str] | None = None,
) -> dict[str, Any]:
    pref = str(gpu_preference or "auto-igpu").strip().lower()
    if pref not in WE_GPU_PREFERENCES:
        pref = "auto-igpu"
    gpus = discover_system_gpus(drm_root=drm_root)
    is_hybrid = len(gpus) >= 2
    env, _fp = build_skwd_paper_env(
        {"low_vram": False, "gpu_preference": pref},
        base_env=base_env,
        icd_dir=icd_dir,
        icd_dirs=icd_dirs,
        drm_root=drm_root,
        dri_dirs=dri_dirs,
        arch=arch,
    )

    if not gpus:
        summary = "No GPU detected"
    elif len(gpus) == 1:
        summary = f"{_display_vendor_name(gpus[0]['vendor'])} (single GPU)"
    else:
        summary = " + ".join(
            f"{_display_vendor_name(g['vendor'])} ({g['role']})" for g in gpus
        )

    parts: list[str] = []
    if pref == "system":
        parts.append("System Default")
    elif pref == "discrete":
        parts.append("Discrete GPU")
    elif is_hybrid and any(g["role"] == "integrated" for g in gpus):
        parts.append("Integrated GPU")
    elif len(gpus) == 1:
        parts.append("Single GPU")
    else:
        parts.append("Auto")

    icd_val = env.get("VK_ICD_FILENAMES") or ""
    if icd_val:
        icd_names = [Path(p).name for p in icd_val.split(":") if p]
        vendors_lbl = []
        for g in gpus:
            if g["role"] == "integrated":
                lbl = _display_vendor_name(g["vendor"])
                if lbl not in vendors_lbl:
                    vendors_lbl.append(lbl)
        if vendors_lbl:
            parts.append(f"{'/'.join(vendors_lbl)} Vulkan ICD ({len(icd_names)})")
        else:
            parts.append(f"Vulkan ICD ({len(icd_names)})")
    else:
        parts.append("System Vulkan ICDs")

    vaapi_val = env.get("LIBVA_DRIVER_NAME") or ""
    if vaapi_val and pref != "system":
        parts.append(f"VAAPI: {vaapi_val}")

    return {
        "gpus": gpus,
        "is_hybrid": is_hybrid,
        "summary": summary,
        "effective_mode": " · ".join(parts),
        "vk_device": env.get("SKWD_VK_DEVICE") or "",
        "vk_icd_files": icd_val,
        "libva_driver_name": vaapi_val,
    }


def _load_skwd_paper_env_fingerprint(data_dir: Path | None = None) -> str:
    path = skwd_paper_env_state_path(data_dir)
    if not path.is_file():
        return ""
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return str(data.get("fingerprint") or "") if isinstance(data, dict) else ""
    except (OSError, json.JSONDecodeError):
        return ""


def _save_skwd_paper_env_fingerprint(
    fingerprint: str,
    *,
    data_dir: Path | None = None,
) -> None:
    _atomic_write_json(skwd_paper_env_state_path(data_dir), {"fingerprint": fingerprint})


def _find_skwd_paper_daemon_pids() -> list[int]:
    my_uid = os.getuid()
    pids: list[int] = []
    proc_root = Path("/proc")
    if not proc_root.is_dir():
        return pids
    try:
        entries = list(proc_root.iterdir())
    except OSError:
        return pids
    for entry in entries:
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        if pid == os.getpid():
            continue
        try:
            st = entry.stat()
            if st.st_uid != my_uid:
                continue
            raw_cmd = (entry / "cmdline").read_bytes()
        except OSError:
            continue
        parts = [p.decode("utf-8", errors="ignore") for p in raw_cmd.split(b"\x00") if p]
        if len(parts) >= 2 and os.path.basename(parts[0]) in ("skwd-paper-v2", "skwd-paper") and "serve" in parts[1:]:
            pids.append(pid)
    return pids


class _SkwdPaperRestartError(RuntimeError):
    """Raised when an existing skwd-paper daemon does not stop for an env update."""


def _restart_skwd_paper_if_env_changed(
    paper_bin: str,
    sock: str,
    fingerprint: str,
    *,
    data_dir: Path | None = None,
    run_cmd: Callable[..., Any] = subprocess.run,
    env: dict[str, str] | None = None,
    wait_fn: Callable[[float], None] = time.sleep,
) -> bool:
    prev_fp = _load_skwd_paper_env_fingerprint(data_dir)
    if prev_fp == fingerprint:
        return False
    restarted = False
    if _is_unix_socket(sock):
        restarted = True
        try:
            run_cmd(
                [paper_bin, "stop"],
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            pass
        for _ in range(5):
            if not _is_unix_socket(sock):
                break
            wait_fn(0.1)
        if _is_unix_socket(sock) and run_cmd is subprocess.run:
            for pid in _find_skwd_paper_daemon_pids():
                try:
                    os.kill(pid, signal.SIGTERM)
                except OSError:
                    continue
            for _ in range(20):
                if not _is_unix_socket(sock):
                    break
                wait_fn(0.1)
        if _is_unix_socket(sock):
            raise _SkwdPaperRestartError(
                "Could not stop existing skwd-paper daemon to apply updated GPU/env settings."
            )
    _save_skwd_paper_env_fingerprint(fingerprint, data_dir=data_dir)
    return restarted


def _restore_preserved_after_restart(
    paper_bin: str,
    preserved: list[dict[str, Any]],
    *,
    policy: dict[str, Any] | None = None,
    run_cmd: Callable[..., Any] = subprocess.run,
    child_env: dict[str, str] | None = None,
) -> bool:
    if not preserved:
        return True
    manifest: dict[str, Any] = {
        "assignments": preserved,
        "replace_all": True,
    }
    if policy:
        manifest["policy"] = policy
    cmd_kwargs: dict[str, Any] = {
        "input": json.dumps(manifest, separators=(",", ":"), ensure_ascii=False),
        "capture_output": True,
        "text": True,
        "timeout": 20,
        "check": False,
    }
    if child_env is not None:
        cmd_kwargs["env"] = child_env
    try:
        proc = run_cmd([paper_bin, "apply", "--manifest", "-"], **cmd_kwargs)
        return proc.returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def load_we_properties(data_dir: Path | None = None) -> dict[str, dict[str, Any]]:
    path = we_properties_path(data_dir)
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            return {}
        return {str(k): v for k, v in data.items() if isinstance(v, dict)}
    except (OSError, json.JSONDecodeError):
        return {}


@contextmanager
def _locked_file(lock_path: Path):
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(str(lock_path), os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(fd, fcntl.LOCK_UN)
    finally:
        os.close(fd)


@contextmanager
def _locked_json_file(target_path: Path):
    with _locked_file(target_path.with_name(f"{target_path.name}.lock")):
        yield


def we_control_lock_path(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "skwd-paper.control.lock"


def save_we_properties(
    workshop_id: str,
    props: dict[str, Any] | None,
    *,
    data_dir: Path | None = None,
) -> None:
    clean_id = validate_workshop_id(workshop_id)
    target = we_properties_path(data_dir)
    with _locked_json_file(target):
        all_props = load_we_properties(data_dir)
        if not props:
            all_props.pop(clean_id, None)
        else:
            all_props[clean_id] = props
        _atomic_write_json(target, all_props)


def remove_we_index(workshop_id: str, *, data_dir: Path | None = None) -> None:
    clean_id = validate_workshop_id(workshop_id)
    target = we_index_path(data_dir)
    with _locked_json_file(target):
        idx = load_we_index(data_dir)
        if clean_id in idx:
            idx.pop(clean_id, None)
            _atomic_write_json(target, idx)


def steamcmd_download_root(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "steamcmd_downloads"


def steamcmd_home_dir(data_dir: Path | None = None) -> Path:
    return plugin_data_dir(data_dir) / "steamcmd_home"


def steamcmd_env_vars(data_dir: Path | None = None) -> dict[str, str]:
    sc_home = steamcmd_home_dir(data_dir)
    for subdir in (
        sc_home,
        sc_home / ".local" / "share",
        sc_home / ".config",
        sc_home / ".cache",
    ):
        subdir.mkdir(parents=True, exist_ok=True)
    os.chmod(sc_home, 0o700)
    return {
        "HOME": str(sc_home),
        "XDG_DATA_HOME": str(sc_home / ".local" / "share"),
        "XDG_CONFIG_HOME": str(sc_home / ".config"),
        "XDG_CACHE_HOME": str(sc_home / ".cache"),
    }


def parse_steam_library_vdf(vdf_path: Path) -> list[Path]:
    """Read Steam libraryfolders.vdf strictly read-only and return existing library paths."""
    try:
        st = vdf_path.stat()
        if not stat.S_ISREG(st.st_mode) or st.st_size > MAX_VDF_BYTES:
            return []
        text = vdf_path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    libraries: list[Path] = []
    for raw_match in VDF_PATH_RE.findall(text):
        cleaned = raw_match.replace("\\\\", "\\").strip()
        if not cleaned or "\x00" in cleaned or not os.path.isabs(cleaned):
            continue
        candidate = Path(cleaned)
        if candidate.is_dir():
            libraries.append(candidate)
    return libraries


def validate_workshop_id(raw_id: Any) -> str:
    value = str(raw_id or "").strip()
    if not WORKSHOP_ID_RE.fullmatch(value) or value.lstrip("0") == "":
        raise DownloaderError("Invalid Steam Workshop ID")
    return value


def extract_workshop_id_query(raw_query: str) -> str | None:
    text = str(raw_query or "").strip()
    if not text:
        return None
    if WORKSHOP_BARE_QUERY_ID_RE.fullmatch(text) and text.lstrip("0"):
        return text
    lower = text.lower()
    if lower.startswith("steam://url/communityfilepage/"):
        tail = text.split("/", 4)[-1].split("?", 1)[0].split("#", 1)[0].strip("/")
        if WORKSHOP_ID_RE.fullmatch(tail) and tail.lstrip("0"):
            return tail
        return None
    if lower.startswith(("http://", "https://")):
        parsed = urllib.parse.urlsplit(text)
        host = _normalize_host(parsed.hostname or "")
        if host not in ("steamcommunity.com", "www.steamcommunity.com"):
            return None
        params = urllib.parse.parse_qs(parsed.query)
        candidate = (params.get("id") or [""])[0].strip()
        if WORKSHOP_ID_RE.fullmatch(candidate) and candidate.lstrip("0"):
            return candidate
        return None
    match = WORKSHOP_URL_ID_RE.fullmatch(text)
    if match:
        candidate = match.group(1)
        if candidate.lstrip("0"):
            return candidate
    return None


def validate_output_name(raw_name: str, *, allow_empty: bool = False) -> str:
    value = str(raw_name or "").strip()
    if not value:
        if allow_empty:
            return ""
        raise DownloaderError("Monitor output name is required")
    if value.startswith("-") or value in (".", "..") or ".." in value or not OUTPUT_NAME_RE.fullmatch(value):
        raise DownloaderError("Invalid monitor output name")
    return value


def validate_steam_username(raw_username: str) -> str:
    username = str(raw_username or "").strip()
    if not username:
        raise DownloaderError(
            "Steam username is required for SteamCMD. Configure it in Settings > Wallpaper Engine."
        )
    if username.lower() == "anonymous":
        raise DownloaderError(
            "Wallpaper Engine Workshop items require your own Steam account (anonymous login is not supported)."
        )
    if username.startswith("-") or username in (".", "..") or ".." in username or not USERNAME_RE.fullmatch(username):
        raise DownloaderError("Invalid Steam username")
    return username


def _with_indexed_query(base_url: str, pairs: list[tuple[str, str]]) -> str:
    encoded = urllib.parse.urlencode(pairs)
    return f"{base_url}?{encoded}" if encoded else base_url


def build_steam_query_pairs(
    *,
    query: str,
    page: int,
    per_page: int,
    filters: dict[str, Any],
) -> list[tuple[str, str]]:
    raw_qtype = filters.get("query_type", 3)
    try:
        qtype = int(raw_qtype)
    except (TypeError, ValueError):
        qtype = 3
    if qtype not in STEAM_QUERY_TYPES:
        qtype = 3

    raw_days = filters.get("trend_days", 7)
    try:
        days = int(raw_days)
    except (TypeError, ValueError):
        days = 7
    if days not in STEAM_TREND_DAYS:
        days = 7

    we_type = str(filters.get("we_type") or "").strip()
    if we_type not in STEAM_TYPES:
        we_type = ""

    resolution = str(filters.get("resolution") or "").strip()
    res_tag = STEAM_RESOLUTION_TAG_MAP.get(resolution, "")

    category = str(filters.get("category") or "").strip()
    if category not in STEAM_CATEGORIES:
        category = ""

    allow_nsfw = bool(filters.get("allow_nsfw"))

    required_tags = [tag for tag in (we_type, res_tag, category) if tag]
    excluded_tags = list(STEAM_UNSUPPORTED_TAGS)
    if not allow_nsfw:
        excluded_tags.extend(STEAM_NSFW_TAGS)

    pairs: list[tuple[str, str]] = [
        ("appid", STEAM_APP_ID),
        ("query_type", str(qtype)),
        ("numperpage", str(max(1, min(per_page, 50)))),
        ("page", str(max(1, page))),
        ("return_previews", "true"),
        ("return_tags", "true"),
        ("return_vote_data", "true"),
        ("match_all_tags", "true"),
    ]
    if query:
        pairs.append(("search_text", query))
    if qtype == 3:
        pairs.append(("days", str(days)))
    for idx, tag in enumerate(required_tags):
        pairs.append((f"requiredtags[{idx}]", tag))
    for idx, tag in enumerate(excluded_tags):
        pairs.append((f"excludedtags[{idx}]", tag))
    return pairs


def _extract_steam_resolution(tag_names: list[str]) -> str:
    for tag in tag_names:
        for label, mapped in STEAM_RESOLUTION_TAG_MAP.items():
            if tag == mapped or tag == label:
                return label
    return ""


def _to_int_safe(value: Any) -> int:
    if isinstance(value, bool):
        return 0
    if isinstance(value, int):
        return max(0, value)
    if isinstance(value, str) and value.strip().isdigit():
        return int(value.strip())
    return 0


def parse_steam_items(
    data: dict[str, Any],
    *,
    requested_page: int,
    per_page: int,
    single_item_id: str | None = None,
) -> dict[str, Any]:
    resp = data.get("response")
    if not isinstance(resp, dict):
        raise DownloaderError("steam: empty response")
    details = resp.get("publishedfiledetails")
    if not isinstance(details, list):
        details = []

    items: list[dict[str, Any]] = []
    for det in details:
        if not isinstance(det, dict):
            continue
        item_id = str(det.get("publishedfileid") or "").strip()
        if not WORKSHOP_ID_RE.fullmatch(item_id) or item_id.lstrip("0") == "":
            continue
        if single_item_id is not None and item_id != single_item_id:
            continue
        result_code = det.get("result")
        if result_code is not None and _to_int_safe(result_code) != 1:
            continue
        app_raw = det.get("consumer_app_id", det.get("consumer_appid"))
        if app_raw is not None and str(app_raw) != STEAM_APP_ID:
            continue

        raw_tags = det.get("tags")
        tag_names: list[str] = []
        if isinstance(raw_tags, list):
            for entry in raw_tags:
                if isinstance(entry, dict):
                    tag_val = str(entry.get("tag") or "").strip()
                elif isinstance(entry, str):
                    tag_val = entry.strip()
                else:
                    tag_val = ""
                if tag_val:
                    tag_names.append(tag_val)

        if "Scene" not in tag_names and "Video" not in tag_names:
            continue

        we_type = "video" if "Video" in tag_names and "Scene" not in tag_names else "scene"
        media_type = "video" if we_type == "video" else "image"
        preview_url = sanitize_source_url("steam", str(det.get("preview_url") or ""))
        title = str(det.get("title") or "").strip() or f"Workshop {item_id}"
        purity = (
            "nsfw"
            if any(tag in STEAM_NSFW_TAGS for tag in tag_names)
            else "sfw"
        )
        items.append(
            {
                "id": item_id,
                "source": "steam",
                "media_type": media_type,
                "we_type": we_type,
                "full_url": preview_url,
                "preview_url": preview_url,
                "thumb_url": preview_url,
                "resolution": _extract_steam_resolution(tag_names),
                "file_size": _to_int_safe(det.get("file_size")),
                "duration": 0,
                "purity": purity,
                "category": ", ".join(tag_names[:6]),
                "title": title,
                "attribution": "",
                "attribution_url": f"https://steamcommunity.com/sharedfiles/filedetails/?id={item_id}",
                "track_url": "",
                "local_workshop": False,
                "downloaded": False,
                "local_path": "",
            }
        )

    if single_item_id is not None:
        return {
            "source": "steam",
            "page": 1,
            "last_page": 1,
            "total": len(items),
            "items": items,
        }

    total = _to_int_safe(resp.get("total"))
    per = max(1, per_page)
    last_page = max(1, math.ceil(total / per)) if total > 0 else max(1, requested_page)
    return {
        "source": "steam",
        "page": max(1, requested_page),
        "last_page": last_page,
        "total": total,
        "items": items,
    }


def _default_steam_roots(
    home: Path | None = None,
    *,
    env: dict[str, str] | None = None,
) -> list[Path]:
    base = Path.home() if home is None else home
    env_map = os.environ if env is None else env
    roots: list[Path] = []
    xdg_data = str(env_map.get("XDG_DATA_HOME") or "").strip()
    if xdg_data:
        roots.append(Path(os.path.expanduser(xdg_data)) / "Steam")
    roots.extend(
        [
            base / ".local" / "share" / "Steam",
            base / ".steam" / "steam",
            base
            / ".var"
            / "app"
            / "com.valvesoftware.Steam"
            / ".local"
            / "share"
            / "Steam",
            base / "snap" / "steam" / "common" / ".local" / "share" / "Steam",
        ]
    )
    return roots


def _default_steam_vdf_paths(
    home: Path | None = None,
    *,
    env: dict[str, str] | None = None,
) -> list[Path]:
    base = Path.home() if home is None else home
    paths: list[Path] = []
    for root in _default_steam_roots(home, env=env):
        paths.append(root / "steamapps" / "libraryfolders.vdf")
        if root.name == "Steam":
            paths.append(root / "config" / "libraryfolders.vdf")
    return paths


def discover_we_assets_dir(
    custom_dir: str = "",
    *,
    vdf_paths: list[Path] | None = None,
    home_dir: Path | None = None,
) -> str | None:
    raw_candidates: list[Path] = []
    if custom_dir and str(custom_dir).strip() and "\x00" not in str(custom_dir):
        expanded = Path(os.path.expanduser(str(custom_dir).strip()))
        for candidate in (expanded, *expanded.parents):
            if candidate.name == "steamapps":
                raw_candidates.append(candidate / "common" / "wallpaper_engine" / "assets")
    for root in _default_steam_roots(home_dir):
        raw_candidates.append(root / "steamapps" / "common" / "wallpaper_engine" / "assets")
    default_vdfs = _default_steam_vdf_paths(home_dir) if vdf_paths is None else vdf_paths
    for vdf_path in default_vdfs:
        for lib_path in parse_steam_library_vdf(vdf_path):
            raw_candidates.append(lib_path / "steamapps" / "common" / "wallpaper_engine" / "assets")
    seen: set[str] = set()
    for candidate in raw_candidates:
        raw = str(candidate)
        if "\x00" in raw:
            continue
        key = str(candidate.resolve()) if candidate.exists() else os.path.abspath(raw)
        if key in seen:
            continue
        seen.add(key)
        if candidate.is_dir() and (candidate / "shaders").is_dir():
            return str(candidate.resolve())
    return None


def candidate_workshop_dirs(
    custom_dir: str = "",
    *,
    data_dir: Path | None = None,
    include_missing: bool = False,
    vdf_paths: list[Path] | None = None,
) -> list[Path]:
    raw_candidates: list[str] = []
    if custom_dir and str(custom_dir).strip():
        raw_candidates.append(str(custom_dir).strip())
    for root in _default_steam_roots():
        raw_candidates.append(str(root / "steamapps" / "workshop" / "content" / STEAM_APP_ID))
    raw_candidates.extend(
        [
            str(steamcmd_download_root(data_dir) / "steamapps" / "workshop" / "content" / STEAM_APP_ID),
            str(
                steamcmd_home_dir(data_dir)
                / ".local"
                / "share"
                / "Steam"
                / "steamapps"
                / "workshop"
                / "content"
                / STEAM_APP_ID
            ),
            str(we_library_dir(data_dir)),
        ]
    )
    default_vdfs = _default_steam_vdf_paths() if vdf_paths is None else vdf_paths
    for vdf_path in default_vdfs:
        for lib_path in parse_steam_library_vdf(vdf_path):
            raw_candidates.append(
                str(lib_path / "steamapps" / "workshop" / "content" / STEAM_APP_ID)
            )
    seen: set[str] = set()
    dirs: list[Path] = []
    for raw in raw_candidates:
        if "\x00" in raw:
            continue
        expanded = Path(os.path.expanduser(raw))
        key = str(expanded.resolve()) if expanded.exists() else os.path.abspath(str(expanded))
        if key in seen:
            continue
        seen.add(key)
        if include_missing or expanded.is_dir():
            dirs.append(expanded)
    return dirs


def safe_subpath(base_dir: Path, rel_path: str) -> Path:
    raw = str(rel_path or "").strip()
    if not raw or "\x00" in raw:
        raise DownloaderError("Invalid project asset path")
    normalized = raw.replace("\\", "/")
    while normalized.startswith("./"):
        normalized = normalized[2:]
    if not normalized or normalized.startswith("/") or re.match(r"^[A-Za-z]:", normalized):
        raise DownloaderError("Absolute project asset path is not allowed")
    parts = [part for part in normalized.split("/") if part not in ("", ".")]
    if not parts or any(part == ".." for part in parts):
        raise DownloaderError("Path traversal in project.json is not allowed")
    base_real = os.path.realpath(str(base_dir))
    target_real = os.path.realpath(os.path.join(base_real, *parts))
    try:
        common = os.path.commonpath([base_real, target_real])
    except ValueError as exc:
        raise DownloaderError("Project asset path escapes item directory") from exc
    if common != base_real:
        raise DownloaderError("Project asset path escapes item directory")
    target = Path(target_real)
    if not target.is_file():
        raise DownloaderError("Project asset file not found")
    return target


def read_we_project(item_dir: Path) -> dict[str, Any]:
    proj_path = safe_subpath(item_dir, "project.json")
    if proj_path.stat().st_size > MAX_PROJECT_JSON_BYTES:
        raise DownloaderError("Wallpaper Engine project.json exceeds size limit")
    raw_bytes = proj_path.read_bytes()
    if len(raw_bytes) > MAX_PROJECT_JSON_BYTES:
        raise DownloaderError("Wallpaper Engine project.json exceeds size limit")
    if raw_bytes.startswith(b"\xef\xbb\xbf"):
        raw_bytes = raw_bytes[3:]
    try:
        doc = json.loads(raw_bytes.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise DownloaderError("Invalid Wallpaper Engine project.json") from exc
    if not isinstance(doc, dict):
        raise DownloaderError("Wallpaper Engine project.json root must be an object")
    return doc


def extract_we_dependency(doc: dict[str, Any]) -> str | None:
    if "dependency" not in doc or doc.get("dependency") is None:
        return None
    raw = doc.get("dependency")
    if isinstance(raw, bool):
        raise DownloaderError("Invalid Wallpaper Engine dependency ID")
    if isinstance(raw, int):
        dep_id = str(raw)
    elif isinstance(raw, str):
        dep_id = raw.strip()
    else:
        raise DownloaderError("Invalid Wallpaper Engine dependency ID")
    return validate_workshop_id(dep_id)


def _find_we_dep_dir(dep_id: str, roots: list[Path]) -> Path | None:
    for root in roots:
        if not root.is_dir():
            continue
        root_real = os.path.realpath(str(root))
        candidate = root / dep_id
        if not (candidate / "project.json").is_file():
            continue
        cand_real = os.path.realpath(str(candidate))
        try:
            common = os.path.commonpath([root_real, cand_real])
        except ValueError:
            continue
        if common == root_real:
            return Path(cand_real)
    return None


def resolve_we_project(item_dir: Path, extra_roots: list[Path]) -> tuple[Path, dict[str, Any]]:
    source = item_dir.resolve()
    visited: set[str] = set()
    roots: list[Path] = []
    if source.parent.is_dir():
        roots.append(source.parent)
    roots.extend(extra_roots)

    for _ in range(MAX_PRESET_DEPTH):
        key = os.path.realpath(str(source))
        if key in visited:
            raise DownloaderError("Wallpaper Engine preset dependency cycle detected")
        visited.add(key)
        doc = read_we_project(source)
        dep_id = extract_we_dependency(doc)
        if dep_id is None:
            return source, doc
        next_dir = _find_we_dep_dir(dep_id, roots)
        if next_dir is None:
            raise DownloaderError(
                f"Wallpaper Engine preset requires Workshop item {dep_id}; download it first."
            )
        source = next_dir
    raise DownloaderError("Wallpaper Engine preset dependency chain is too deep")


def _find_we_preview_path(item_dir: Path, resolved_dir: Path, doc: dict[str, Any]) -> Path | None:
    preview_rel = str(doc.get("preview") or "").strip()
    for base in (item_dir, resolved_dir):
        if preview_rel:
            try:
                return safe_subpath(base, preview_rel)
            except DownloaderError:
                pass
        for fallback in WE_PREVIEW_FALLBACKS:
            try:
                return safe_subpath(base, fallback)
            except DownloaderError:
                continue
    return None


def inspect_we_item(
    item_dir: Path,
    extra_roots: list[Path] | None = None,
) -> dict[str, Any] | None:
    if not item_dir.is_dir():
        return None
    item_id = item_dir.name.strip()
    if not WORKSHOP_ID_RE.fullmatch(item_id) or item_id.lstrip("0") == "":
        return None
    try:
        item_doc = read_we_project(item_dir)
        resolved_dir, doc = resolve_we_project(item_dir, extra_roots or [])
    except DownloaderError:
        return None

    we_type = str(doc.get("type") or item_doc.get("type") or "").strip().lower()
    if we_type not in ("scene", "video"):
        return None

    title = str(item_doc.get("title") or doc.get("title") or "").strip() or f"Workshop {item_id}"
    raw_tags = item_doc.get("tags")
    if not isinstance(raw_tags, list):
        raw_tags = doc.get("tags")
    if not isinstance(raw_tags, list):
        raw_tags = []
    tags = [tag.strip() for tag in raw_tags if isinstance(tag, str) and tag.strip()]
    preview_path = _find_we_preview_path(item_dir, resolved_dir, item_doc)
    if preview_path is None and resolved_dir != item_dir:
        preview_path = _find_we_preview_path(resolved_dir, resolved_dir, doc)

    media_path: Path | None = None
    file_size = 0
    if we_type == "video":
        file_rel = str(doc.get("file") or item_doc.get("file") or "").strip()
        if not file_rel:
            return None
        try:
            media_path = safe_subpath(resolved_dir, file_rel)
            file_size = media_path.stat().st_size
        except (DownloaderError, OSError):
            return None
    else:
        try:
            scene_file = str(doc.get("file") or "").strip()
            if scene_file:
                scene_target = safe_subpath(resolved_dir, scene_file)
                file_size = scene_target.stat().st_size
        except (DownloaderError, OSError):
            file_size = 0

    return {
        "id": item_id,
        "title": title,
        "we_type": we_type,
        "item_dir": str(item_dir.resolve()),
        "resolved_dir": str(resolved_dir.resolve()),
        "media_path": str(media_path) if media_path is not None else "",
        "preview_path": str(preview_path) if preview_path is not None else "",
        "tags": tags,
        "file_size": file_size,
    }


def scan_local_workshop_items(
    custom_dir: str = "",
    *,
    data_dir: Path | None = None,
) -> dict[str, dict[str, Any]]:
    dirs = candidate_workshop_dirs(custom_dir, data_dir=data_dir)
    found: dict[str, dict[str, Any]] = {}
    for root in dirs:
        try:
            children = sorted(root.iterdir(), key=lambda p: p.name)
        except OSError:
            continue
        for child in children:
            if not child.is_dir() or child.name in found:
                continue
            info = inspect_we_item(child, extra_roots=dirs)
            if info is not None:
                found[info["id"]] = info
    return found


def find_local_workshop_dir(
    workshop_id: str,
    custom_dir: str = "",
    *,
    data_dir: Path | None = None,
) -> Path | None:
    clean_id = validate_workshop_id(workshop_id)
    for root in candidate_workshop_dirs(custom_dir, data_dir=data_dir):
        candidate = root / clean_id
        if candidate.is_dir() and (candidate / "project.json").is_file():
            return candidate
    return None


def _atomic_write_json(target_path: Path, payload: dict[str, Any]) -> None:
    target_path.parent.mkdir(parents=True, exist_ok=True)
    raw = json.dumps(payload, indent=2, sort_keys=True).encode("utf-8")
    fd, tmp_path = _open_part_file(target_path.parent, target_path.stem or "we-json", str(os.getpid()))
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(raw)
            handle.flush()
            os.fchmod(handle.fileno(), 0o644)
        os.replace(tmp_path, target_path)
    except Exception:
        try:
            tmp_path.unlink(missing_ok=True)
        except OSError:
            pass
        raise


def load_we_index(data_dir: Path | None = None) -> dict[str, Any]:
    path = we_index_path(data_dir)
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def update_we_index(
    workshop_id: str,
    entry: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> None:
    clean_id = validate_workshop_id(workshop_id)
    target = we_index_path(data_dir)
    with _locked_json_file(target):
        idx = load_we_index(data_dir)
        idx[clean_id] = entry
        _atomic_write_json(target, idx)


def repoint_we_index_media(
    old_paths: set[str],
    new_path: Path,
    *,
    data_dir: Path | None = None,
) -> int:
    if not old_paths:
        return 0
    target = we_index_path(data_dir)
    if not target.is_file():
        return 0
    with _locked_json_file(target):
        idx = load_we_index(data_dir)
        changed = 0
        for wid, meta_entry in idx.items():
            if not isinstance(meta_entry, dict):
                continue
            old_media = str(meta_entry.get("media_path") or "").strip()
            if not old_media:
                continue
            old_candidates = {old_media}
            try:
                old_candidates.add(os.path.realpath(old_media))
            except OSError:
                pass
            if old_candidates & old_paths:
                updated = dict(meta_entry)
                updated["media_path"] = str(new_path)
                updated["updated_at"] = int(time.time())
                idx[wid] = updated
                changed += 1
        if changed > 0:
            _atomic_write_json(target, idx)
        return changed


def _atomic_copy_file(src_path: Path, dst_path: Path, *, max_bytes: int, prefix: str, item_id: str) -> None:
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_path = _open_part_file(dst_path.parent, prefix, item_id)
    total = 0
    try:
        with os.fdopen(fd, "wb") as dst, src_path.open("rb") as src:
            while True:
                chunk = src.read(CHUNK_SIZE)
                if not chunk:
                    break
                total += len(chunk)
                if total > max_bytes:
                    raise DownloaderError("Workshop media file exceeded size limit")
                dst.write(chunk)
            dst.flush()
            os.fchmod(dst.fileno(), 0o644)
        os.replace(tmp_path, dst_path)
    except Exception:
        try:
            tmp_path.unlink(missing_ok=True)
        except OSError:
            pass
        raise


def _detect_we_video_extension(src_path: Path, header: bytes) -> str | None:
    ext = detect_media_extension(header, "video")
    if ext == "webm" and src_path.suffix.lower() == ".mkv":
        return "mkv"
    return ext


def _validate_surface_namespace(value: Any) -> str:
    if value is None or value == "":
        return ""
    if not isinstance(value, str):
        raise DownloaderError("Invalid surface namespace")
    if any(unicodedata.category(ch) == "Cc" for ch in value):
        raise DownloaderError("Invalid surface namespace")
    ns = value.strip()
    if not ns:
        return ""
    if len(ns.encode("utf-8")) > 128:
        raise DownloaderError("Invalid surface namespace")
    return ns


def _validate_surface_pct(value: Any, field: str) -> int:
    if isinstance(value, bool):
        raise DownloaderError(f"Invalid surface {field}")
    try:
        parsed = int(value)
    except (TypeError, ValueError) as exc:
        raise DownloaderError(f"Invalid surface {field}") from exc
    if parsed < 0 or parsed > 100:
        raise DownloaderError(f"Invalid surface {field}")
    return parsed


def _send_skwd_paper_rpc(
    sock_path: str,
    method: str,
    params: dict[str, Any],
    *,
    timeout: float = 3.0,
) -> dict[str, Any]:
    if not _is_unix_socket(sock_path):
        return {"ok": False, "reason": "not_running"}
    payload = json.dumps(
        {"id": 1, "method": method, "params": params},
        separators=(",", ":"),
        ensure_ascii=False,
    ) + "\n"
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(timeout)
            client.connect(sock_path)
            client.sendall(payload.encode("utf-8"))
            buf = bytearray()
            while len(buf) < 65536:
                chunk = client.recv(min(4096, 65536 - len(buf)))
                if not chunk:
                    break
                nl = chunk.find(b"\n")
                if nl != -1:
                    buf.extend(chunk[:nl])
                    break
                buf.extend(chunk)
        if not buf:
            return {"ok": False, "reason": "empty_response"}
        resp = json.loads(buf.decode("utf-8"))
        if not isinstance(resp, dict):
            return {"ok": False, "reason": "invalid_response"}
        return {"ok": "error" not in resp, "response": resp}
    except (OSError, ValueError):
        return {"ok": False, "reason": "rpc_failed"}


def capture_we_scene_preview(
    scene_dir: Path,
    dest_png: Path,
    *,
    assets_dir: str | None = None,
    saved_props: dict[str, Any] | None = None,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
) -> bool:
    paper_bin = find_skwd_paper_bin(data_dir=data_dir, which=which)
    if not paper_bin or not scene_dir.is_dir():
        return False
    try:
        has_pkg = any(
            entry.is_file() and entry.suffix.lower() == ".pkg"
            for entry in scene_dir.iterdir()
        )
    except OSError:
        return False
    if not has_pkg:
        return False

    tmp_path: Path | None = None
    try:
        dest_png.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp_path = _open_part_file(dest_png.parent, "we-cap", str(os.getpid()))
        os.close(fd)
        req_obj: dict[str, Any] = {
            "source": str(scene_dir.resolve()),
            "destination": str(tmp_path.resolve()),
        }
        if saved_props:
            req_obj["properties"] = saved_props
        env = os.environ.copy()
        if assets_dir:
            env["SKWD_WE_ASSETS"] = assets_dir
        proc = run_cmd(
            [paper_bin, "capture-scenes"],
            input=json.dumps(req_obj, separators=(",", ":"), ensure_ascii=False) + "\n",
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
            env=env,
        )
        if proc.returncode != 0:
            return False
        lines = [line.strip() for line in (proc.stdout or "").splitlines() if line.strip()]
        if not lines:
            return False
        resp = json.loads(lines[-1])
        if not isinstance(resp, dict) or resp.get("error") is not None:
            return False
        try:
            st = os.lstat(tmp_path)
        except OSError:
            return False
        if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
            return False
        if st.st_size <= 0 or st.st_size > MAX_IMAGE_BYTES:
            return False
        with tmp_path.open("rb") as handle:
            if not handle.read(8).startswith(b"\x89PNG\r\n\x1a\n"):
                return False
        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, dest_png)
        tmp_path = None
        return True
    except (OSError, ValueError, TypeError, subprocess.SubprocessError, DownloaderError):
        return False
    finally:
        if tmp_path is not None:
            try:
                tmp_path.unlink(missing_ok=True)
            except OSError:
                pass


def prepare_we_item(
    item_dir: Path,
    workshop_id: str,
    dest_dir: Path,
    *,
    extra_roots: list[Path] | None = None,
    data_dir: Path | None = None,
    workshop_dir: str = "",
    assets_dir: str | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    popen: Callable[..., Any] = subprocess.Popen,
    emit: Emitter = emit_event,
    video_optimize: dict[str, Any] | None = None,
    refresh_preview: bool = False,
    force: bool = False,
) -> dict[str, Any]:
    clean_id = validate_workshop_id(workshop_id)
    opt_cfg = validate_video_optimize_config(video_optimize)
    info = inspect_we_item(item_dir, extra_roots=extra_roots)
    if info is None:
        raise DownloaderError(
            "Unsupported or incomplete Wallpaper Engine item (only Scene and Video types are supported)."
        )
    dest_dir.mkdir(parents=True, exist_ok=True)

    if info["we_type"] == "video":
        media_src = Path(info["media_path"])
        with media_src.open("rb") as handle:
            header = handle.read(64)
        ext = _detect_we_video_extension(media_src, header)
        if not ext:
            raise DownloaderError("Workshop video file has an unsupported or invalid format")
        stem = _resolve_we_video_stem(dest_dir, clean_id, info["title"], media_src, data_dir)
        final_path = dest_dir / f"{stem}.{ext}"
        opt_fields: dict[str, Any] = {}
        try:
            if media_src.stat().st_size > MAX_LOCAL_WE_VIDEO_BYTES:
                raise DownloaderError("Workshop video file exceeded size limit")
            src_fp = _file_source_fingerprint(media_src)
            prev_idx_entry = load_we_index(data_dir).get(clean_id)
            if opt_cfg["enabled"]:
                opt_mp4 = dest_dir / f"{stem}.mp4"
                if (
                    not force
                    and opt_mp4.exists()
                    and not opt_mp4.is_symlink()
                    and opt_mp4.is_file()
                    and not _is_samefile(opt_mp4, media_src)
                    and _we_video_source_matches(prev_idx_entry, src_fp, dest_path=opt_mp4) is not False
                ):
                    cached_meta = probe_video_stream(
                        opt_mp4, which=which, run_cmd=run_cmd, detected_ext="mp4"
                    )
                    if cached_meta is not None and not needs_video_optimization(cached_meta, opt_cfg)[0]:
                        _cleanup_legacy_we_video_files(
                            dest_dir, clean_id, opt_mp4, data_dir=data_dir
                        )
                        _update_we_video_index(
                            clean_id, info, opt_mp4, source_fp=src_fp, data_dir=data_dir
                        )
                        return {
                            "type": "done",
                            "id": clean_id,
                            "source": "steam",
                            "media_type": "video",
                            "we_type": "video",
                            "path": str(opt_mp4),
                            "title": info["title"],
                            "optimized": True,
                            "optimization_summary": "Already optimized",
                        }
                legacy_mp4 = dest_dir / f"steam-{clean_id}.mp4"
                if (
                    not force
                    and legacy_mp4.name != opt_mp4.name
                    and not opt_mp4.exists()
                    and not opt_mp4.is_symlink()
                    and legacy_mp4.exists()
                    and not legacy_mp4.is_symlink()
                    and legacy_mp4.is_file()
                    and not _is_samefile(legacy_mp4, media_src)
                    and _we_video_source_matches(prev_idx_entry, src_fp, dest_path=legacy_mp4) is not False
                ):
                    legacy_meta = probe_video_stream(
                        legacy_mp4, which=which, run_cmd=run_cmd, detected_ext="mp4"
                    )
                    if legacy_meta is not None and not needs_video_optimization(legacy_meta, opt_cfg)[0]:
                        os.replace(str(legacy_mp4), str(opt_mp4))
                        _cleanup_legacy_we_video_files(
                            dest_dir, clean_id, opt_mp4, data_dir=data_dir
                        )
                        _update_we_video_index(
                            clean_id, info, opt_mp4, source_fp=src_fp, data_dir=data_dir
                        )
                        return {
                            "type": "done",
                            "id": clean_id,
                            "source": "steam",
                            "media_type": "video",
                            "we_type": "video",
                            "path": str(opt_mp4),
                            "title": info["title"],
                            "optimized": True,
                            "optimization_summary": "Already optimized",
                        }
                try:
                    src_meta = probe_video_stream(
                        media_src, which=which, run_cmd=run_cmd, detected_ext=ext
                    )
                    should_opt, _reason = needs_video_optimization(src_meta, opt_cfg)
                    if should_opt:
                        enc_info = detect_video_encoder(
                            opt_cfg["encoder"], which=which, run_cmd=run_cmd
                        )
                        _require_video_encoder(enc_info, opt_cfg)
                        opt_res = optimize_video_file(
                            media_src,
                            opt_mp4,
                            src_meta,
                            opt_cfg,
                            enc_info,
                            item_id=clean_id,
                            emit=emit,
                            which=which,
                            popen=popen,
                        )
                        _cleanup_sibling_files(
                            dest_dir, stem, "mp4", OPTIMIZABLE_VIDEO_EXTENSIONS
                        )
                        _cleanup_legacy_we_video_files(
                            dest_dir, clean_id, opt_mp4, data_dir=data_dir
                        )
                        _update_we_video_index(
                            clean_id, info, opt_mp4, source_fp=src_fp, data_dir=data_dir
                        )
                        return {
                            "type": "done",
                            "id": clean_id,
                            "source": "steam",
                            "media_type": "video",
                            "we_type": "video",
                            "path": str(opt_mp4),
                            "title": info["title"],
                            "optimized": True,
                            "optimization_summary": opt_res["summary"],
                        }
                except Exception as exc:
                    if _is_cancelled_error(exc):
                        raise
                    opt_fields = {
                        "optimized": False,
                        "optimization_warning": str(exc),
                    }
            if final_path.is_symlink() and not final_path.exists():
                try:
                    final_path.unlink(missing_ok=True)
                except OSError:
                    pass
            final_fresh = False
            if final_path.is_symlink():
                try:
                    final_fresh = (
                        final_path.exists()
                        and not force
                        and final_path.resolve() == media_src.resolve()
                    )
                except OSError:
                    final_fresh = False
            elif final_path.exists() and final_path.is_file():
                if _is_samefile(final_path, media_src):
                    final_fresh = True
                elif not force:
                    final_fresh = (
                        _we_video_source_matches(prev_idx_entry, src_fp, dest_path=final_path) is True
                    )
            if not final_fresh:
                legacy_same = dest_dir / f"steam-{clean_id}.{ext}"
                can_migrate_legacy = False
                if not force and legacy_same.name != final_path.name:
                    if legacy_same.is_symlink():
                        try:
                            can_migrate_legacy = (
                                legacy_same.exists()
                                and legacy_same.resolve() == media_src.resolve()
                            )
                        except OSError:
                            can_migrate_legacy = False
                    elif legacy_same.is_file():
                        can_migrate_legacy = _is_samefile(legacy_same, media_src)
                if can_migrate_legacy:
                    os.replace(str(legacy_same), str(final_path))
                else:
                    tmp_link = dest_dir / f".steam-{clean_id}.{os.getpid()}.link"
                    linked = False
                    try:
                        os.link(media_src, tmp_link)
                        os.replace(tmp_link, final_path)
                        linked = True
                    except OSError:
                        try:
                            tmp_link.unlink(missing_ok=True)
                        except OSError:
                            pass
                    if not linked:
                        try:
                            os.symlink(str(media_src.resolve()), tmp_link)
                            os.replace(tmp_link, final_path)
                            linked = True
                        except OSError:
                            try:
                                tmp_link.unlink(missing_ok=True)
                            except OSError:
                                pass
                    if not linked:
                        _atomic_copy_file(
                            media_src,
                            final_path,
                            max_bytes=MAX_LOCAL_WE_VIDEO_BYTES,
                            prefix="steam",
                            item_id=clean_id,
                        )
            _cleanup_legacy_we_video_files(dest_dir, clean_id, final_path, data_dir=data_dir)
            _update_we_video_index(
                clean_id, info, final_path, source_fp=src_fp, data_dir=data_dir
            )
        except OSError as exc:
            raise DownloaderError(f"Failed to prepare Workshop video: {exc}") from exc
        return {
            "type": "done",
            "id": clean_id,
            "source": "steam",
            "media_type": "video",
            "we_type": "video",
            "path": str(final_path),
            "title": info["title"],
            **opt_fields,
        }

    safe_title = _sanitize_we_filename(info["title"], max_bytes=120)
    scene_stem = f"{safe_title} [we-{clean_id}]" if safe_title else f"we-{clean_id}"
    png_bridge = dest_dir / f"{scene_stem}.png"
    resolved_assets = discover_we_assets_dir(workshop_dir) if assets_dir is None else (assets_dir or None)
    png_ready = False
    if not refresh_preview and png_bridge.is_file() and not png_bridge.is_symlink():
        try:
            with png_bridge.open("rb") as handle:
                png_ready = handle.read(8).startswith(b"\x89PNG\r\n\x1a\n")
        except OSError:
            png_ready = False
    if not refresh_preview and not png_ready:
        legacy_png = dest_dir / f"we-{clean_id}.png"
        if legacy_png.name != png_bridge.name and legacy_png.is_file() and not legacy_png.is_symlink():
            try:
                with legacy_png.open("rb") as handle:
                    legacy_ok = handle.read(8).startswith(b"\x89PNG\r\n\x1a\n")
                if legacy_ok:
                    os.replace(str(legacy_png), str(png_bridge))
                    png_ready = True
            except OSError:
                png_ready = False
    if not png_ready:
        png_ready = capture_we_scene_preview(
            Path(info["resolved_dir"]),
            png_bridge,
            assets_dir=resolved_assets,
            saved_props=load_we_properties(data_dir).get(clean_id, {}),
            data_dir=data_dir,
            which=which,
            run_cmd=run_cmd,
        )

    if png_ready:
        bridge_path = png_bridge
    else:
        if not info["preview_path"]:
            raise DownloaderError("Workshop scene is missing a preview image")
        preview_src = Path(info["preview_path"])
        with preview_src.open("rb") as handle:
            header = handle.read(64)
        ext = detect_media_extension(header, "image")
        if not ext:
            raise DownloaderError("Workshop scene preview is not a supported image format")
        bridge_path = dest_dir / f"{scene_stem}.{ext}"
        _atomic_copy_file(
            preview_src,
            bridge_path,
            max_bytes=MAX_IMAGE_BYTES,
            prefix="we",
            item_id=clean_id,
        )
    _cleanup_legacy_we_scene_files(
        dest_dir, clean_id, scene_stem, bridge_path, data_dir=data_dir
    )
    update_we_index(
        clean_id,
        {
            "we_type": "scene",
            "scene_dir": info["item_dir"],
            "title": info["title"],
            "bridge_path": str(bridge_path),
            "updated_at": int(time.time()),
        },
        data_dir=data_dir,
    )
    return {
        "type": "done",
        "id": clean_id,
        "source": "steam",
        "media_type": "scene",
        "we_type": "scene",
        "path": str(bridge_path),
        "scene_dir": info["item_dir"],
        "title": info["title"],
    }


def _local_we_to_result(info: dict[str, Any], existing_map: dict[str, str]) -> dict[str, Any]:
    item_id = info["id"]
    preview_uri = Path(info["preview_path"]).as_uri() if info["preview_path"] else ""
    key = f"steam:{item_id}"
    local_path = existing_map.get(key, info["media_path"] or info["preview_path"])
    return {
        "id": item_id,
        "source": "steam",
        "media_type": "video" if info["we_type"] == "video" else "image",
        "we_type": info["we_type"],
        "full_url": preview_uri,
        "preview_url": preview_uri,
        "thumb_url": preview_uri,
        "resolution": _extract_steam_resolution(info["tags"]),
        "file_size": info["file_size"],
        "duration": 0,
        "purity": "sfw",
        "category": ", ".join(info["tags"][:6]),
        "title": info["title"],
        "attribution": "",
        "attribution_url": f"https://steamcommunity.com/sharedfiles/filedetails/?id={item_id}",
        "track_url": "",
        "local_workshop": True,
        "downloaded": True,
        "local_path": local_path,
    }


def handle_steam_local_search(
    *,
    dest_dir: Path,
    query: str,
    page: int,
    per_page: int,
    filters: dict[str, Any],
    workshop_dir: str = "",
    data_dir: Path | None = None,
) -> dict[str, Any]:
    local_map = scan_local_workshop_items(workshop_dir, data_dir=data_dir)
    existing_map = scan_downloaded_files(dest_dir, data_dir=data_dir)
    needle = query.strip().lower()
    we_type_filter = str(filters.get("we_type") or "").strip().lower()
    category_filter = str(filters.get("category") or "").strip().lower()
    res_filter = str(filters.get("resolution") or "").strip().lower()

    matched: list[dict[str, Any]] = []
    for info in local_map.values():
        if we_type_filter and info["we_type"] != we_type_filter:
            continue
        tags_lower = [t.lower() for t in info["tags"]]
        if category_filter and category_filter not in tags_lower:
            continue
        if res_filter:
            mapped_res = STEAM_RESOLUTION_TAG_MAP.get(
                str(filters.get("resolution") or "").strip(), ""
            ).lower()
            if res_filter not in tags_lower and (not mapped_res or mapped_res not in tags_lower):
                continue
        if needle:
            hay = " ".join([info["id"], info["title"], *info["tags"]]).lower()
            if needle not in hay:
                continue
        matched.append(_local_we_to_result(info, existing_map))

    matched.sort(key=lambda item: item["title"].lower())
    total = len(matched)
    per = max(1, min(per_page, 50))
    last_page = max(1, math.ceil(total / per)) if total > 0 else 1
    current_page = min(max(1, page), last_page)
    start = (current_page - 1) * per
    return {
        "type": "result",
        "source": "steam",
        "page": current_page,
        "last_page": last_page,
        "total": total,
        "items": matched[start : start + per],
    }


def handle_steam_search(
    request: dict[str, Any],
    *,
    dest_dir: Path,
    query: str,
    api_key: str,
    page: int,
    per_page: int,
    filters: dict[str, Any],
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    workshop_dir = str(filters.get("workshop_dir") or request.get("workshop_dir") or "").strip()
    view = str(filters.get("view") or "online").strip().lower()
    if view == "local":
        return handle_steam_local_search(
            dest_dir=dest_dir,
            query=query,
            page=page,
            per_page=per_page,
            filters=filters,
            workshop_dir=workshop_dir,
            data_dir=data_dir,
        )

    item_id = extract_workshop_id_query(query)
    if item_id is not None:
        if page > 1:
            return {
                "type": "result",
                "source": "steam",
                "page": page,
                "last_page": 1,
                "total": 0,
                "items": [],
            }
        data: dict[str, Any] | None = None
        if api_key:
            url = _with_indexed_query(
                STEAM_GET_DETAILS_URL,
                [
                    ("key", api_key),
                    ("publishedfileids[0]", item_id),
                    ("includetags", "true"),
                    ("includepreviews", "true"),
                    ("includevotes", "true"),
                ],
            )
            try:
                data = read_json_guarded(url, "steam", resolve_host=resolve_host, opener=opener)
            except DownloaderError:
                data = None
        if data is None:
            form_body = urllib.parse.urlencode(
                [("itemcount", "1"), ("publishedfileids[0]", item_id)]
            ).encode("utf-8")
            data = read_json_guarded(
                STEAM_ITEM_DETAILS_URL,
                "steam",
                headers={"Content-Type": "application/x-www-form-urlencoded"},
                method="POST",
                data=form_body,
                resolve_host=resolve_host,
                opener=opener,
            )
        parsed = parse_steam_items(data, requested_page=1, per_page=1, single_item_id=item_id)
    else:
        if not api_key:
            raise DownloaderError(
                "Steam Web API key required for online search (get a free key at steamcommunity.com/dev/apikey). "
                "You can still paste a Workshop URL/ID directly or browse Installed (Local)."
            )
        pairs = [("key", api_key)] + build_steam_query_pairs(
            query=query,
            page=page,
            per_page=per_page,
            filters=filters,
        )
        url = _with_indexed_query(STEAM_QUERY_FILES_URL, pairs)
        data = read_json_guarded(url, "steam", resolve_host=resolve_host, opener=opener)
        parsed = parse_steam_items(data, requested_page=page, per_page=min(per_page, 50))

    existing_map = scan_downloaded_files(dest_dir, data_dir=data_dir)
    local_map = scan_local_workshop_items(workshop_dir, data_dir=data_dir)
    for item in parsed["items"]:
        key = f"steam:{item['id']}"
        has_local_ws = item["id"] in local_map
        item["local_workshop"] = has_local_ws
        local_path = existing_map.get(key, "")
        if not local_path and has_local_ws:
            local_info = local_map[item["id"]]
            local_path = local_info["media_path"] or local_info["preview_path"]
        item["downloaded"] = bool(existing_map.get(key) or has_local_ws)
        item["local_path"] = local_path

    return {"type": "result", **parsed}


def find_steamcmd_bin(
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
) -> str | None:
    local_sh = steamcmd_dir(data_dir) / "steamcmd.sh"
    if local_sh.is_file() and os.access(local_sh, os.X_OK):
        return str(local_sh)
    on_path = which("steamcmd")
    if on_path:
        return on_path
    for candidate in (Path("/usr/games/steamcmd"), Path("/usr/bin/steamcmd")):
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    return None


def find_skwd_paper_bin(
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
) -> str | None:
    for name in ("skwd-paper-v2", "skwd-paper"):
        found = which(name)
        if found:
            return found
    for candidate in (
        Path.home() / ".local" / "bin" / "skwd-paper-v2",
        plugin_data_dir(data_dir) / "bin" / "skwd-paper-v2",
    ):
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    return None


def skwd_paper_socket_path() -> str:
    override = os.environ.get("SKWD_PAPER_V2_SOCKET", "").strip()
    if override:
        return override
    runtime = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if runtime:
        return str(Path(runtime) / "skwd-paper-v2" / "paper.sock")
    return str(Path("/tmp") / f"skwd-paper-v2-{os.geteuid()}" / "paper.sock")


def _pid_is_desktop_steam(pid: int, *, proc_root: Path, expected_uid: int) -> bool:
    if pid <= 0:
        return False
    proc_dir = proc_root / str(pid)
    try:
        if proc_dir.stat().st_uid != expected_uid:
            return False
        comm = (proc_dir / "comm").read_text(encoding="utf-8", errors="replace").strip()
        if comm != "steam":
            return False
        cmdline = (proc_dir / "cmdline").read_bytes().lower()
        return b"steamcmd" not in cmdline
    except OSError:
        return False


def is_steam_client_running(
    *,
    pid_files: list[Path] | None = None,
    proc_root: Path = Path("/proc"),
    uid: int | None = None,
) -> bool:
    expected_uid = os.getuid() if uid is None else uid
    candidates = (
        [
            Path.home() / ".steam" / "steam.pid",
            Path.home() / ".var" / "app" / "com.valvesoftware.Steam" / ".steam" / "steam.pid",
            Path.home() / "snap" / "steam" / "common" / ".steam" / "steam.pid",
        ]
        if pid_files is None
        else pid_files
    )
    for pid_file in candidates:
        try:
            raw = pid_file.read_text(encoding="utf-8", errors="replace").strip()
            if raw.isdigit() and _pid_is_desktop_steam(
                int(raw), proc_root=proc_root, expected_uid=expected_uid
            ):
                return True
        except OSError:
            continue
    try:
        for entry in proc_root.iterdir():
            if entry.name.isdigit() and _pid_is_desktop_steam(
                int(entry.name), proc_root=proc_root, expected_uid=expected_uid
            ):
                return True
    except OSError:
        return False
    return False


def handle_steam_status(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    steam_running: bool | None = None,
    vdf_paths: list[Path] | None = None,
    home_dir: Path | None = None,
) -> dict[str, Any]:
    workshop_dir = str(request.get("workshop_dir") or "").strip()
    steamcmd_bin = find_steamcmd_bin(data_dir=data_dir, which=which)
    paper_bin = find_skwd_paper_bin(data_dir=data_dir, which=which)
    dirs = candidate_workshop_dirs(workshop_dir, data_dir=data_dir)
    local_items = scan_local_workshop_items(workshop_dir, data_dir=data_dir)
    videos = sum(1 for item in local_items.values() if item["we_type"] == "video")
    scenes = sum(1 for item in local_items.values() if item["we_type"] == "scene")
    running = is_steam_client_running() if steam_running is None else bool(steam_running)
    assets_dir = discover_we_assets_dir(workshop_dir, vdf_paths=vdf_paths, home_dir=home_dir)
    return {
        "type": "steam_status",
        "steamcmd_ready": steamcmd_bin is not None,
        "steamcmd_path": steamcmd_bin or "",
        "steam_client_running": running,
        "skwd_paper_ready": paper_bin is not None,
        "skwd_paper_path": paper_bin or "",
        "we_assets_ready": assets_dir is not None,
        "we_assets_dir": assets_dir or "",
        "workshop_dirs": [str(path) for path in dirs],
        "local_total": len(local_items),
        "local_videos": videos,
        "local_scenes": scenes,
    }


class _BoundedStream:
    """Wraps a streaming decompressor and enforces a hard cap on bytes read."""

    def __init__(self, stream: Any, max_bytes: int):
        self._stream = stream
        self._max_bytes = max_bytes
        self._read_bytes = 0

    def read(self, size: int = -1) -> bytes:
        remaining = self._max_bytes - self._read_bytes
        if remaining < 0:
            raise DownloaderError("SteamCMD archive exceeded extracted size limit")
        to_read = remaining + 1 if (size is None or size < 0 or size > remaining + 1) else size
        chunk = self._stream.read(to_read)
        if chunk:
            self._read_bytes += len(chunk)
            if self._read_bytes > self._max_bytes:
                raise DownloaderError("SteamCMD archive exceeded extracted size limit")
        return chunk


def _safe_extract_steamcmd_tarball(tar_path: Path, stage_dir: Path) -> None:
    stage_real = os.path.realpath(str(stage_dir))
    total_extracted = 0
    entry_count = 0
    stream_limit = MAX_STEAMCMD_EXTRACTED_BYTES + (2 * 1024 * 1024)
    with gzip.GzipFile(filename=str(tar_path), mode="rb") as gz_stream:
        bounded = _BoundedStream(gz_stream, stream_limit)
        with tarfile.open(fileobj=bounded, mode="r|") as tf:
            for member in tf:
                entry_count += 1
                if entry_count > MAX_STEAMCMD_FILES:
                    raise DownloaderError("SteamCMD archive contains too many entries")
                name = member.name
                if not name or "\x00" in name:
                    raise DownloaderError("SteamCMD archive contains an invalid entry name")
                if name.startswith("/") or name.startswith("\\") or re.match(r"^[A-Za-z]:", name):
                    raise DownloaderError("SteamCMD archive contains an absolute path")
                parts = [part for part in name.replace("\\", "/").split("/") if part not in ("", ".")]
                if not parts:
                    continue
                if any(part == ".." for part in parts):
                    raise DownloaderError("SteamCMD archive contains path traversal")
                if not (member.isreg() or member.isdir()):
                    raise DownloaderError("SteamCMD archive contains a disallowed non-regular entry")
                if member.size < 0 or member.size > MAX_STEAMCMD_EXTRACTED_BYTES:
                    raise DownloaderError("SteamCMD archive contains an invalid or oversized file")
                if member.isreg():
                    if total_extracted + member.size > MAX_STEAMCMD_EXTRACTED_BYTES:
                        raise DownloaderError("SteamCMD archive exceeded extracted size limit")
                    dest_path = Path(os.path.join(stage_real, *parts))
                    parent_real = os.path.realpath(str(dest_path.parent))
                    if os.path.commonpath([stage_real, parent_real]) != stage_real:
                        raise DownloaderError("SteamCMD archive entry escapes target directory")
                    dest_path.parent.mkdir(parents=True, exist_ok=True)
                    parent_real = os.path.realpath(str(dest_path.parent))
                    if os.path.commonpath([stage_real, parent_real]) != stage_real:
                        raise DownloaderError("SteamCMD archive entry escapes target directory")
                    src = tf.extractfile(member)
                    if src is None:
                        raise DownloaderError("Failed to read file from SteamCMD archive")
                    file_written = 0
                    with src, dest_path.open("wb") as out:
                        while True:
                            chunk = src.read(CHUNK_SIZE)
                            if not chunk:
                                break
                            file_written += len(chunk)
                            total_extracted += len(chunk)
                            if total_extracted > MAX_STEAMCMD_EXTRACTED_BYTES:
                                raise DownloaderError("SteamCMD archive exceeded extracted size limit")
                            if file_written > member.size:
                                raise DownloaderError("SteamCMD archive entry exceeded declared size")
                            out.write(chunk)
                    os.chmod(dest_path, 0o755 if (member.mode & 0o111) else 0o644)
                else:
                    dest_dir = Path(os.path.join(stage_real, *parts))
                    if os.path.commonpath([stage_real, os.path.abspath(str(dest_dir))]) != stage_real:
                        raise DownloaderError("SteamCMD archive directory escapes target directory")
                    dest_dir.mkdir(parents=True, exist_ok=True)


def handle_steam_install_steamcmd(
    *,
    data_dir: Path | None = None,
    emit: Emitter = emit_event,
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
) -> dict[str, Any]:
    base_dir = plugin_data_dir(data_dir)
    base_dir.mkdir(parents=True, exist_ok=True)
    target_dir = steamcmd_dir(data_dir)
    stage_root = Path(tempfile.mkdtemp(prefix="steamcmd-stage-", dir=str(base_dir)))
    tar_path = stage_root / "steamcmd_linux.tar.gz"
    extract_dir = stage_root / "extracted"
    backup_dir = base_dir / f".steamcmd-backup-{os.getpid()}"
    extract_dir.mkdir(parents=True, exist_ok=True)
    try:
        emit({"type": "progress", "percent": 0.0, "stage": "Downloading official SteamCMD..."})
        resp, _ = fetch_guarded(
            STEAMCMD_INSTALL_URL,
            "steam",
            allowed_hosts=STEAMCMD_ALLOWED_HOSTS,
            resolve_host=resolve_host,
            opener=opener,
        )
        content_len = 0
        resp_headers = getattr(resp, "headers", None)
        if resp_headers is not None:
            raw_len = resp_headers.get("Content-Length")
            if raw_len and str(raw_len).isdigit():
                content_len = int(raw_len)
        downloaded = 0
        last_emit = 0.0
        try:
            with tar_path.open("wb") as handle:
                while True:
                    chunk = resp.read(CHUNK_SIZE)
                    if not chunk:
                        break
                    downloaded += len(chunk)
                    if downloaded > MAX_STEAMCMD_TARBALL_BYTES:
                        raise DownloaderError("Official SteamCMD tarball exceeded size limit")
                    handle.write(chunk)
                    now = time.monotonic()
                    if content_len > 0 and (now - last_emit >= PROGRESS_INTERVAL):
                        last_emit = now
                        emit(
                            {
                                "type": "progress",
                                "percent": round(min(0.85, (downloaded / content_len) * 0.85), 4),
                                "stage": "Downloading official SteamCMD...",
                            }
                        )
        finally:
            if hasattr(resp, "close"):
                resp.close()

        emit({"type": "progress", "percent": 0.9, "stage": "Verifying and extracting SteamCMD..."})
        try:
            _safe_extract_steamcmd_tarball(tar_path, extract_dir)
        except (tarfile.TarError, gzip.BadGzipFile, EOFError, OSError) as exc:
            raise DownloaderError(f"Invalid SteamCMD tarball: {exc}") from exc

        steamcmd_sh = extract_dir / "steamcmd.sh"
        if not steamcmd_sh.is_file():
            raise DownloaderError("SteamCMD archive did not contain steamcmd.sh")
        os.chmod(steamcmd_sh, 0o755)
        inner_bin = extract_dir / "linux32" / "steamcmd"
        if inner_bin.is_file():
            os.chmod(inner_bin, 0o755)

        if backup_dir.exists():
            shutil.rmtree(backup_dir, ignore_errors=True)
        moved_old = False
        if target_dir.exists():
            target_dir.rename(backup_dir)
            moved_old = True
        try:
            extract_dir.rename(target_dir)
        except Exception:
            if moved_old and backup_dir.exists() and not target_dir.exists():
                backup_dir.rename(target_dir)
            raise
        if backup_dir.exists():
            shutil.rmtree(backup_dir, ignore_errors=True)

        emit({"type": "progress", "percent": 1.0, "stage": "Official SteamCMD installed"})
        return {"type": "done", "steamcmd_path": str(target_dir / "steamcmd.sh")}
    finally:
        shutil.rmtree(stage_root, ignore_errors=True)


def _find_terminal_command(
    steamcmd_bin: str,
    username: str,
    *,
    env_vars: dict[str, str] | None = None,
    which: Callable[[str], str | None] = shutil.which,
) -> tuple[str, list[str]]:
    if env_vars:
        env_bin = which("env") or "/usr/bin/env"
        login_argv = [
            env_bin,
            *[f"{k}={v}" for k, v in env_vars.items()],
            steamcmd_bin,
            "+login",
            username,
            "+quit",
        ]
    else:
        login_argv = [steamcmd_bin, "+login", username, "+quit"]
    candidates: list[str] = []
    env_term = os.environ.get("TERMINAL", "").strip()
    if env_term:
        candidates.append(env_term)
    candidates.extend(
        [
            "xdg-terminal-exec",
            "kitty",
            "alacritty",
            "foot",
            "wezterm",
            "ghostty",
            "konsole",
            "gnome-terminal",
            "ptyxis",
            "xfce4-terminal",
            "tilix",
            "xterm",
        ]
    )
    term_path = ""
    for candidate in candidates:
        resolved = which(candidate)
        if resolved:
            term_path = resolved
            break
    if not term_path:
        raise DownloaderError(
            f"No terminal emulator found. Run manually: {steamcmd_bin} +login {username} +quit"
        )
    base = Path(term_path).name.lower()
    if base == "kitty":
        return base, [term_path, "--title", "SteamCMD Login (Official Valve CLI)", "--hold", *login_argv]
    if base == "konsole":
        return base, [term_path, "--hold", "-e", *login_argv]
    if base == "wezterm":
        return base, [term_path, "start", "--", *login_argv]
    if base in ("gnome-terminal", "ptyxis"):
        return base, [term_path, "--", *login_argv]
    if base == "xfce4-terminal":
        return base, [term_path, "-x", *login_argv]
    if base == "xdg-terminal-exec":
        return base, [term_path, *login_argv]
    return base, [term_path, "-e", *login_argv]


def handle_steam_launch_login(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    popen: Callable[..., Any] = subprocess.Popen,
) -> dict[str, Any]:
    username = validate_steam_username(str(request.get("username") or ""))
    steamcmd_bin = find_steamcmd_bin(data_dir=data_dir, which=which)
    if not steamcmd_bin:
        raise DownloaderError(
            "SteamCMD is not installed. Click 'Download Official SteamCMD' first."
        )
    env_vars = steamcmd_env_vars(data_dir)
    term_name, argv = _find_terminal_command(
        steamcmd_bin, username, env_vars=env_vars, which=which
    )
    popen(
        argv,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return {
        "type": "done",
        "terminal": term_name,
        "command": f"{steamcmd_bin} +login {username} +quit",
    }


def build_steamcmd_args(username: str, install_root: Path, workshop_id: str) -> list[str]:
    clean_user = validate_steam_username(username)
    clean_id = validate_workshop_id(workshop_id)
    return [
        "+force_install_dir",
        str(install_root),
        "+login",
        clean_user,
        "+workshop_download_item",
        STEAM_APP_ID,
        clean_id,
        "+quit",
    ]


def extract_steamcmd_percent(line: str) -> float | None:
    idx = line.find("%")
    if idx == -1:
        return None
    before = line[:idx].rstrip()
    start = len(before)
    while start > 0 and (before[start - 1].isdigit() or before[start - 1] == "."):
        start -= 1
    token = before[start:]
    if not token:
        return None
    try:
        val = float(token)
    except ValueError:
        return None
    if not math.isfinite(val):
        return None
    return max(0.0, min(1.0, val / 100.0))


def is_steamcmd_auth_error(line: str) -> bool:
    markers = (
        "Cached credentials not found",
        "Login Failure",
        "password:",
        "Two-factor code",
        "Steam Guard",
    )
    return any(marker in line for marker in markers)


def _run_steamcmd_for_item(
    steamcmd_bin: str,
    username: str,
    install_root: Path,
    workshop_id: str,
    *,
    emit: Emitter,
    data_dir: Path | None = None,
    popen: Callable[..., Any] = subprocess.Popen,
) -> tuple[int, bool]:
    global _active_child
    install_root.mkdir(parents=True, exist_ok=True)
    proc_env = {**os.environ, **steamcmd_env_vars(data_dir)}
    args = [steamcmd_bin, *build_steamcmd_args(username, install_root, workshop_id)]
    emit(
        {
            "type": "progress",
            "id": workshop_id,
            "percent": 0.0,
            "stage": "Starting official SteamCMD...",
        }
    )
    child = popen(
        args,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
        start_new_session=True,
        env=proc_env,
    )
    _active_child = child
    auth_error = False
    try:
        stdout = getattr(child, "stdout", None)
        if stdout is not None:
            for line in stdout:
                pct = extract_steamcmd_percent(line)
                if pct is not None:
                    emit(
                        {
                            "type": "progress",
                            "id": workshop_id,
                            "percent": round(pct, 4),
                            "stage": f"Downloading Workshop item {workshop_id}...",
                        }
                    )
                if is_steamcmd_auth_error(line):
                    auth_error = True
        rc = child.wait()
        if rc is None:
            rc = getattr(child, "returncode", 0)
    finally:
        if _active_child is child:
            _active_child = None
    return (int(rc) if rc is not None else 1, auth_error)


def _next_missing_we_item(
    start_id: str,
    workshop_dir: str,
    *,
    data_dir: Path | None = None,
) -> str | None:
    clean_start = validate_workshop_id(start_id)
    start_dir = find_local_workshop_dir(clean_start, workshop_dir, data_dir=data_dir)
    if start_dir is None:
        return clean_start
    source = start_dir.resolve()
    roots: list[Path] = []
    if source.parent.is_dir():
        roots.append(source.parent)
    roots.extend(candidate_workshop_dirs(workshop_dir, data_dir=data_dir))
    visited: set[str] = set()
    for _ in range(MAX_PRESET_DEPTH):
        key = os.path.realpath(str(source))
        if key in visited:
            raise DownloaderError("Wallpaper Engine preset dependency cycle detected")
        visited.add(key)
        doc = read_we_project(source)
        dep_id = extract_we_dependency(doc)
        if dep_id is None:
            return None
        next_dir = _find_we_dep_dir(dep_id, roots)
        if next_dir is None:
            return dep_id
        source = next_dir
    raise DownloaderError("Wallpaper Engine preset dependency chain is too deep")


def handle_steam_prepare(
    request: dict[str, Any],
    *,
    emit: Emitter = emit_event,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    popen: Callable[..., Any] = subprocess.Popen,
) -> dict[str, Any]:
    workshop_id = validate_workshop_id(request.get("id"))
    dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))
    workshop_dir = str(request.get("workshop_dir") or "").strip()
    force = bool(request.get("force", False))
    local_dir = find_local_workshop_dir(workshop_id, workshop_dir, data_dir=data_dir)
    if local_dir is None:
        raise DownloaderError(
            "Workshop item is not downloaded locally yet. Subscribe in Steam or switch to SteamCMD mode."
        )
    roots = candidate_workshop_dirs(workshop_dir, data_dir=data_dir)
    return prepare_we_item(
        local_dir,
        workshop_id,
        dest_dir,
        extra_roots=roots,
        data_dir=data_dir,
        workshop_dir=workshop_dir,
        which=which,
        run_cmd=run_cmd,
        popen=popen,
        emit=emit,
        video_optimize=request.get("video_optimize"),
        force=force,
    )


def handle_steam_download(
    request: dict[str, Any],
    *,
    emit: Emitter = emit_event,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    popen: Callable[..., Any] = subprocess.Popen,
    steam_running: bool | None = None,
) -> dict[str, Any]:
    workshop_id = validate_workshop_id(request.get("id"))
    dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))
    workshop_dir = str(request.get("workshop_dir") or "").strip()
    force = bool(request.get("force", False))
    mode = str(request.get("mode") or "steamcmd").strip().lower()
    video_optimize = request.get("video_optimize")

    if not force:
        first_missing = _next_missing_we_item(workshop_id, workshop_dir, data_dir=data_dir)
        if first_missing is None:
            existing_local = find_local_workshop_dir(workshop_id, workshop_dir, data_dir=data_dir)
            if existing_local is None:
                raise DownloaderError(f"Workshop item {workshop_id} could not be located")
            roots = candidate_workshop_dirs(workshop_dir, data_dir=data_dir)
            return prepare_we_item(
                existing_local,
                workshop_id,
                dest_dir,
                extra_roots=roots,
                data_dir=data_dir,
                workshop_dir=workshop_dir,
                which=which,
                run_cmd=run_cmd,
                popen=popen,
                emit=emit,
                video_optimize=video_optimize,
                force=False,
            )
        to_fetch = first_missing
    else:
        to_fetch = workshop_id

    if mode == "auto":
        running = is_steam_client_running() if steam_running is None else bool(steam_running)
        if running:
            return {
                "type": "open_in_steam",
                "id": workshop_id,
                "reason": "steam_client_running",
            }

    username = validate_steam_username(str(request.get("username") or ""))
    steamcmd_bin = find_steamcmd_bin(data_dir=data_dir, which=which)
    if not steamcmd_bin:
        raise DownloaderError(
            "SteamCMD is not installed. Click 'Download Official SteamCMD' in Settings > Wallpaper Engine."
        )

    install_root = steamcmd_download_root(data_dir)
    fetched: set[str] = set()
    for _ in range(MAX_WE_DEPENDENCY_DOWNLOADS):
        if to_fetch in fetched:
            raise DownloaderError("Wallpaper Engine preset dependency cycle detected")
        fetched.add(to_fetch)

        rc, auth_error = _run_steamcmd_for_item(
            steamcmd_bin,
            username,
            install_root,
            to_fetch,
            emit=emit,
            data_dir=data_dir,
            popen=popen,
        )
        if auth_error:
            return {
                "type": "error",
                "code": "steam_auth_required",
                "message": (
                    "SteamCMD login required. Click 'Sign in with SteamCMD' in Settings > "
                    "Wallpaper Engine (runs once via official Valve SteamCMD), then retry."
                ),
            }
        if rc != 0:
            raise DownloaderError(
                f"SteamCMD failed to download Workshop item {to_fetch} (exit {rc}). "
                "Existing local files were preserved."
            )
        item_dir = find_local_workshop_dir(to_fetch, workshop_dir, data_dir=data_dir)
        if item_dir is None:
            raise DownloaderError(
                f"SteamCMD did not download Workshop item {to_fetch}. Verify that your Steam "
                "account owns Wallpaper Engine and is logged in to SteamCMD."
            )
        next_missing = _next_missing_we_item(workshop_id, workshop_dir, data_dir=data_dir)
        if next_missing is None:
            break
        to_fetch = next_missing
    else:
        if _next_missing_we_item(workshop_id, workshop_dir, data_dir=data_dir) is not None:
            raise DownloaderError("Wallpaper Engine preset dependency chain exceeded download limit")

    final_dir = find_local_workshop_dir(workshop_id, workshop_dir, data_dir=data_dir)
    if final_dir is None:
        raise DownloaderError(f"Downloaded Workshop item {workshop_id} could not be located")
    roots = candidate_workshop_dirs(workshop_dir, data_dir=data_dir)
    return prepare_we_item(
        final_dir,
        workshop_id,
        dest_dir,
        extra_roots=roots,
        data_dir=data_dir,
        workshop_dir=workshop_dir,
        which=which,
        run_cmd=run_cmd,
        popen=popen,
        emit=emit,
        video_optimize=video_optimize,
        force=force,
    )


def _is_unix_socket(path: str) -> bool:
    try:
        return stat.S_ISSOCK(os.stat(path).st_mode)
    except OSError:
        return False


def _we_vec_to_hex(raw: Any) -> str:
    if isinstance(raw, str):
        parts = raw.strip().split()
    elif isinstance(raw, list):
        parts = raw
    else:
        return "#000000"
    if len(parts) < 3:
        return "#000000"
    rgb: list[int] = []
    for part in parts[:3]:
        try:
            val = float(part)
        except (TypeError, ValueError):
            return "#000000"
        if not math.isfinite(val):
            return "#000000"
        rgb.append(max(0, min(255, int(round(max(0.0, min(1.0, val)) * 255.0)))))
    return f"#{rgb[0]:02x}{rgb[1]:02x}{rgb[2]:02x}"


def _hex_to_we_vec(raw: Any) -> str:
    text = str(raw or "").strip()
    if WE_COLOR_HEX_RE.fullmatch(text):
        r = int(text[1:3], 16) / 255.0
        g = int(text[3:5], 16) / 255.0
        b = int(text[5:7], 16) / 255.0
        return f"{r:.3f} {g:.3f} {b:.3f}"
    parts = text.split()
    if len(parts) == 3:
        vals: list[float] = []
        for part in parts:
            try:
                num = float(part)
            except ValueError as exc:
                raise DownloaderError("Invalid color value") from exc
            if not math.isfinite(num):
                raise DownloaderError("Invalid color value")
            vals.append(max(0.0, min(1.0, num)))
        return f"{vals[0]:.3f} {vals[1]:.3f} {vals[2]:.3f}"
    raise DownloaderError("Color must be #RRGGBB or three floats in 0..1")


def _clean_we_label(name: str, raw_text: Any) -> str:
    text = str(raw_text or "").strip()
    if text == "ui_browse_properties_scheme_color":
        return "Scheme Color"
    if text.startswith("ui_browse_properties_"):
        text = text[len("ui_browse_properties_") :]
    stripped = WE_HTML_TAG_RE.sub(" ", text)
    collapsed = " ".join(stripped.split()).strip()
    if collapsed:
        return collapsed[:80]
    return name.replace("_", " ").replace("-", " ").title()[:80]


def _resolve_we_scene_dir(
    workshop_id: str,
    workshop_dir: str = "",
    *,
    data_dir: Path | None = None,
) -> tuple[str, list[Path]]:
    roots = candidate_workshop_dirs(workshop_dir, data_dir=data_dir)
    idx = load_we_index(data_dir)
    scene_dir_str = ""
    entry = idx.get(workshop_id)
    if isinstance(entry, dict):
        raw_scene_dir = str(entry.get("scene_dir") or "").strip()
        if raw_scene_dir:
            candidate = Path(raw_scene_dir)
            if candidate.is_dir() and (candidate / "project.json").is_file():
                cand_real = os.path.realpath(str(candidate))
                for root in roots:
                    root_real = os.path.realpath(str(root))
                    try:
                        if os.path.commonpath([root_real, cand_real]) == root_real:
                            scene_dir_str = cand_real
                            break
                    except ValueError:
                        continue
    if not scene_dir_str:
        local_dir = find_local_workshop_dir(workshop_id, workshop_dir, data_dir=data_dir)
        if local_dir is not None:
            scene_dir_str = str(local_dir.resolve())
    return scene_dir_str, roots


def _parse_declared_we_properties(doc: dict[str, Any]) -> dict[str, dict[str, Any]]:
    general = doc.get("general")
    if not isinstance(general, dict):
        return {}
    raw_props = general.get("properties")
    if not isinstance(raw_props, dict):
        return {}
    return {
        str(k): v
        for k, v in raw_props.items()
        if isinstance(k, str)
        and k.strip()
        and len(k) <= MAX_SCENE_PROPERTY_NAME
        and isinstance(v, dict)
    }


def _to_finite_float(value: Any, default: float) -> float:
    if isinstance(value, bool):
        return default
    try:
        num = float(value)
    except (TypeError, ValueError):
        return default
    return num if math.isfinite(num) else default


def _extract_combo_options(meta: dict[str, Any]) -> list[dict[str, str]]:
    raw_opts = meta.get("options")
    if not isinstance(raw_opts, list):
        return []
    out: list[dict[str, str]] = []
    for entry in raw_opts:
        if not isinstance(entry, dict) or "value" not in entry:
            continue
        val = entry.get("value")
        val_str = str(val) if not isinstance(val, bool) else ("true" if val else "false")
        label = _clean_we_label(val_str, entry.get("label") or val_str)
        out.append({"label": label, "value": val_str})
    return out


def handle_steam_properties_get(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    workshop_id = validate_workshop_id(request.get("id"))
    workshop_dir = str(request.get("workshop_dir") or "").strip()
    scene_dir_str, roots = _resolve_we_scene_dir(workshop_id, workshop_dir, data_dir=data_dir)
    if not scene_dir_str:
        raise DownloaderError(f"Wallpaper Engine scene {workshop_id} not found locally")
    info = inspect_we_item(Path(scene_dir_str), extra_roots=roots)
    if info is None or info["we_type"] != "scene" or info["id"] != workshop_id:
        raise DownloaderError(f"Workshop item {workshop_id} is not a valid Scene wallpaper")
    _, doc = resolve_we_project(Path(scene_dir_str), roots)
    declared = _parse_declared_we_properties(doc)
    saved_overrides = load_we_properties(data_dir).get(workshop_id, {})

    rows: list[dict[str, Any]] = []
    for name, meta in declared.items():
        ptype = str(meta.get("type") or "").strip().lower()
        if ptype not in ("bool", "slider", "combo", "color", "textinput"):
            continue
        order = int(_to_finite_float(meta.get("order"), 9999.0))
        label = _clean_we_label(name, meta.get("text"))
        default_raw = meta.get("value")
        has_override = name in saved_overrides
        effective_raw = saved_overrides[name] if has_override else default_raw

        if ptype == "bool":
            row = {
                "name": name,
                "label": label,
                "type": "bool",
                "order": order,
                "value": bool(effective_raw),
                "default": bool(default_raw),
                "overridden": has_override,
            }
        elif ptype == "slider":
            pmin = _to_finite_float(meta.get("min"), 0.0)
            pmax = _to_finite_float(meta.get("max"), 100.0)
            if pmax < pmin:
                pmin, pmax = pmax, pmin
            is_fraction = bool(meta.get("fraction", False))
            raw_step = _to_finite_float(meta.get("step"), 0.1 if is_fraction else 1.0)
            step = raw_step if raw_step > 0 else (0.1 if is_fraction else 1.0)
            precision = int(max(0, min(4, _to_finite_float(meta.get("precision"), 2 if is_fraction else 0))))
            val = _to_finite_float(effective_raw, _to_finite_float(default_raw, pmin))
            val = max(pmin, min(pmax, val))
            default_val = max(pmin, min(pmax, _to_finite_float(default_raw, pmin)))
            row = {
                "name": name,
                "label": label,
                "type": "slider",
                "order": order,
                "value": round(val, precision) if precision > 0 else int(round(val)),
                "default": round(default_val, precision) if precision > 0 else int(round(default_val)),
                "min": pmin,
                "max": pmax,
                "step": step,
                "precision": precision,
                "overridden": has_override,
            }
        elif ptype == "combo":
            options = _extract_combo_options(meta)
            if not options:
                continue
            allowed_vals = [opt["value"] for opt in options]
            def_str = str(default_raw) if default_raw is not None else allowed_vals[0]
            eff_str = str(effective_raw) if effective_raw is not None else def_str
            if eff_str not in allowed_vals:
                eff_str = def_str if def_str in allowed_vals else allowed_vals[0]
            row = {
                "name": name,
                "label": label,
                "type": "combo",
                "order": order,
                "value": eff_str,
                "default": def_str if def_str in allowed_vals else allowed_vals[0],
                "options": options,
                "overridden": has_override,
            }
        elif ptype == "color":
            row = {
                "name": name,
                "label": label,
                "type": "color",
                "order": order,
                "value": _we_vec_to_hex(effective_raw),
                "default": _we_vec_to_hex(default_raw),
                "overridden": has_override,
            }
        else:  # textinput
            row = {
                "name": name,
                "label": label,
                "type": "textinput",
                "order": order,
                "value": str(effective_raw if effective_raw is not None else "")[:512],
                "default": str(default_raw if default_raw is not None else "")[:512],
                "overridden": has_override,
            }
        rows.append(row)

    rows.sort(key=lambda r: (r["order"], r["name"].lower()))
    rows = rows[:MAX_SCENE_PROPERTIES]
    return {
        "type": "steam_properties",
        "id": workshop_id,
        "title": info["title"],
        "has_overrides": bool(saved_overrides),
        "properties": rows,
    }


def handle_steam_properties_set(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    workshop_id = validate_workshop_id(request.get("id"))
    if bool(request.get("reset", False)):
        save_we_properties(workshop_id, None, data_dir=data_dir)
        return {
            "type": "done",
            "action": "steam_properties_set",
            "id": workshop_id,
            "reset": True,
            "properties": {},
        }

    raw_values = request.get("properties")
    if not isinstance(raw_values, dict):
        raise DownloaderError("Properties payload must be an object")
    if len(raw_values) > MAX_SCENE_PROPERTIES:
        raise DownloaderError("Too many scene properties")

    workshop_dir = str(request.get("workshop_dir") or "").strip()
    scene_dir_str, roots = _resolve_we_scene_dir(workshop_id, workshop_dir, data_dir=data_dir)
    if not scene_dir_str:
        raise DownloaderError(f"Wallpaper Engine scene {workshop_id} not found locally")
    info = inspect_we_item(Path(scene_dir_str), extra_roots=roots)
    if info is None or info["we_type"] != "scene" or info["id"] != workshop_id:
        raise DownloaderError(f"Workshop item {workshop_id} is not a valid Scene wallpaper")
    _, doc = resolve_we_project(Path(scene_dir_str), roots)
    declared = _parse_declared_we_properties(doc)

    validated: dict[str, Any] = {}
    for key, val in raw_values.items():
        if key not in declared:
            raise DownloaderError(f"Undeclared scene property: {key}")
        meta = declared[key]
        ptype = str(meta.get("type") or "").strip().lower()
        default_raw = meta.get("value")
        if ptype == "bool":
            if not isinstance(val, bool):
                raise DownloaderError(f"Property '{key}' must be a boolean")
            if val != bool(default_raw):
                validated[key] = val
        elif ptype == "slider":
            pmin = _to_finite_float(meta.get("min"), 0.0)
            pmax = _to_finite_float(meta.get("max"), 100.0)
            if pmax < pmin:
                pmin, pmax = pmax, pmin
            if isinstance(val, bool):
                raise DownloaderError(f"Property '{key}' must be a number")
            try:
                fval = float(val)
            except (TypeError, ValueError) as exc:
                raise DownloaderError(f"Property '{key}' must be a number") from exc
            if not math.isfinite(fval):
                raise DownloaderError(f"Property '{key}' must be finite")
            fval = max(pmin, min(pmax, fval))
            is_fraction = bool(meta.get("fraction", False))
            precision = int(max(0, min(4, _to_finite_float(meta.get("precision"), 2 if is_fraction else 0))))
            out_val: int | float = round(fval, precision) if is_fraction or precision > 0 else int(round(fval))
            def_num = _to_finite_float(default_raw, pmin)
            if abs(float(out_val) - def_num) > 1e-6:
                validated[key] = out_val
        elif ptype == "combo":
            options = _extract_combo_options(meta)
            allowed = {opt["value"] for opt in options}
            sval = str(val) if not isinstance(val, bool) else ("true" if val else "false")
            if sval not in allowed:
                raise DownloaderError(f"Invalid option for property '{key}'")
            def_str = str(default_raw) if default_raw is not None else ""
            if sval != def_str:
                validated[key] = sval
        elif ptype == "color":
            vec = _hex_to_we_vec(val)
            def_hex = _we_vec_to_hex(default_raw)
            if _we_vec_to_hex(vec) != def_hex:
                validated[key] = vec
        elif ptype == "textinput":
            if not isinstance(val, str) or "\x00" in val:
                raise DownloaderError(f"Invalid text for property '{key}'")
            sval = val[:512]
            def_str = str(default_raw if default_raw is not None else "")[:512]
            if sval != def_str:
                validated[key] = sval
        else:
            raise DownloaderError(f"Unsupported property type for '{key}'")

    save_we_properties(workshop_id, validated or None, data_dir=data_dir)
    return {
        "type": "done",
        "action": "steam_properties_set",
        "id": workshop_id,
        "reset": False,
        "properties": validated,
    }


def _build_preserved_paper_assignments(
    paper_bin: str,
    target_output: str,
    *,
    run_cmd: Callable[..., Any] = subprocess.run,
) -> list[dict[str, Any]] | None:
    try:
        status_proc = run_cmd(
            [paper_bin, "status"],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        if status_proc.returncode != 0:
            return None
        payload = json.loads((status_proc.stdout or "").strip() or "{}")
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        return None
    if not isinstance(payload, dict):
        return None
    result = payload.get("result")
    if not isinstance(result, dict):
        return None
    raw_assignments = result.get("assignments")
    if not isinstance(raw_assignments, list):
        return None
    if target_output == "*":
        return []
    seen_outputs: set[str] = {target_output}
    preserved: list[dict[str, Any]] = []
    allowed_keys = ("fill_mode", "background", "mute", "volume", "system_audio", "layer")
    for item in raw_assignments:
        if not isinstance(item, dict):
            continue
        src = item.get("source")
        if not isinstance(src, dict):
            continue
        raw_outputs = item.get("outputs")
        if not isinstance(raw_outputs, list):
            continue
        kept_outputs: list[str] = []
        for out in raw_outputs:
            try:
                clean_out = validate_output_name(str(out), allow_empty=False)
            except DownloaderError:
                continue
            if clean_out == "*" or clean_out in seen_outputs:
                continue
            seen_outputs.add(clean_out)
            kept_outputs.append(clean_out)
        if not kept_outputs:
            continue
        entry: dict[str, Any] = {"outputs": kept_outputs, "source": src}
        for key in allowed_keys:
            if key in item and item[key] is not None:
                entry[key] = item[key]
        preserved.append(entry)
    return preserved


def _stop_outputs_for_workshop_id(
    workshop_id: str,
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    socket_path: str | None = None,
) -> list[str]:
    sock = socket_path if socket_path is not None else skwd_paper_socket_path()
    if not _is_unix_socket(sock):
        return []
    paper_bin = find_skwd_paper_bin(data_dir=data_dir, which=which)
    if not paper_bin:
        return []
    with _locked_file(we_control_lock_path(data_dir)):
        try:
            status_proc = run_cmd(
                [paper_bin, "status"],
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=5,
                check=False,
            )
            if status_proc.returncode != 0:
                return []
            payload = json.loads((status_proc.stdout or "").strip() or "{}")
        except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
            return []
        assignments = (payload.get("result") or {}).get("assignments") or []
        stopped: list[str] = []
        suffix = f"/{workshop_id}"
        for item in assignments:
            if not isinstance(item, dict):
                continue
            src = item.get("source")
            src_path = str((src or {}).get("path") or "").rstrip("/") if isinstance(src, dict) else ""
            if not src_path.endswith(suffix):
                continue
            for out in item.get("outputs") or []:
                try:
                    clean_out = validate_output_name(str(out), allow_empty=False)
                except DownloaderError:
                    continue
                try:
                    run_cmd(
                        [paper_bin, "stop", clean_out],
                        stdin=subprocess.DEVNULL,
                        capture_output=True,
                        text=True,
                        timeout=10,
                        check=False,
                    )
                    stopped.append(clean_out)
                except (OSError, subprocess.SubprocessError):
                    continue
        return stopped


def handle_steam_delete(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    socket_path: str | None = None,
    vdf_paths: list[Path] | None = None,
) -> dict[str, Any]:
    workshop_id = validate_workshop_id(request.get("id"))
    dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))
    workshop_dir = str(request.get("workshop_dir") or "").strip()

    stopped_outputs = _stop_outputs_for_workshop_id(
        workshop_id,
        data_dir=data_dir,
        which=which,
        run_cmd=run_cmd,
        socket_path=socket_path,
    )

    idx_entry = load_we_index(data_dir).get(workshop_id)
    deleted_files: list[str] = []
    if dest_dir.is_dir():
        dest_resolved = dest_dir.resolve()
        candidates: list[Path] = []
        for ext in (*ALL_MEDIA_EXTENSIONS, "mkv", "mov"):
            candidates.append(dest_dir / f"steam-{workshop_id}.{ext}")
        for ext in IMAGE_EXTENSIONS:
            candidates.append(dest_dir / f"we-{workshop_id}.{ext}")
        image_ext_set = frozenset(IMAGE_EXTENSIONS)
        try:
            for entry in dest_dir.iterdir():
                if entry.name.startswith("."):
                    continue
                if entry.suffix.lstrip(".").lower() not in image_ext_set:
                    continue
                if _extract_we_bridge_id_from_stem(entry.stem) == workshop_id:
                    candidates.append(entry)
        except OSError:
            pass
        if isinstance(idx_entry, dict):
            for field in ("media_path", "bridge_path"):
                raw_path = idx_entry.get(field)
                if isinstance(raw_path, str) and raw_path.strip():
                    candidates.append(Path(raw_path.strip()))
        seen_names: set[str] = set()
        for candidate in candidates:
            name = candidate.name
            if not name or name in (".", "..") or name in seen_names:
                continue
            try:
                if candidate.parent.resolve() != dest_resolved:
                    continue
            except OSError:
                continue
            if candidate.is_symlink() or candidate.is_file():
                seen_names.add(name)
                try:
                    candidate.unlink(missing_ok=True)
                    deleted_files.append(str(candidate))
                except OSError:
                    pass

    remove_we_index(workshop_id, data_dir=data_dir)
    save_we_properties(workshop_id, None, data_dir=data_dir)
    save_we_scene_opt(workshop_id, None, data_dir=data_dir)

    managed_roots = [
        steamcmd_download_root(data_dir) / "steamapps" / "workshop" / "content" / STEAM_APP_ID,
        steamcmd_home_dir(data_dir) / ".local" / "share" / "Steam" / "steamapps" / "workshop" / "content" / STEAM_APP_ID,
        we_library_dir(data_dir),
    ]
    deleted_dirs: list[str] = []
    for root in managed_roots:
        if root.is_symlink() or not root.is_dir():
            continue
        target = root / workshop_id
        if target.is_symlink():
            try:
                target.unlink(missing_ok=True)
                deleted_dirs.append(str(target))
            except OSError:
                pass
        elif target.is_dir():
            root_real = os.path.realpath(str(root))
            target_real = os.path.realpath(str(target))
            try:
                common = os.path.commonpath([root_real, target_real])
            except ValueError:
                continue
            if common == root_real and target_real != root_real:
                shutil.rmtree(target_real)
                deleted_dirs.append(str(target))

    still_local = False
    for root in candidate_workshop_dirs(workshop_dir, data_dir=data_dir, vdf_paths=vdf_paths):
        if (root / workshop_id / "project.json").is_file():
            still_local = True
            break

    return {
        "type": "done",
        "action": "steam_delete",
        "id": workshop_id,
        "deleted_files": deleted_files,
        "deleted_dirs": deleted_dirs,
        "stopped_outputs": stopped_outputs,
        "steam_subscribed": still_local,
    }


def _extract_workshop_id_from_source_path(src_path: str) -> str:
    clean = str(src_path or "").rstrip("/")
    if not clean:
        return ""
    base = os.path.basename(clean)
    if WORKSHOP_ID_RE.fullmatch(base) and base.lstrip("0") != "":
        return base
    return ""


def _dir_size_bytes(path: Path) -> int:
    pkg = path / "scene.pkg"
    if pkg.is_file():
        try:
            return pkg.stat().st_size
        except OSError:
            pass
    total = 0
    try:
        for entry in path.iterdir():
            if entry.is_file():
                try:
                    total += entry.stat().st_size
                except OSError:
                    continue
    except OSError:
        return 0
    return total


def handle_we_scene_opt_list(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    workshop_dir = str(request.get("workshop_dir") or "").strip()
    global_opt = request.get("scene_opt") if isinstance(request.get("scene_opt"), dict) else {}
    saved_opts = load_we_scene_opt(data_dir)
    saved_props = load_we_properties(data_dir)
    local_items = scan_local_workshop_items(workshop_dir, data_dir=data_dir)
    index = load_we_index(data_dir)

    scenes: list[dict[str, Any]] = []
    for item_id, info in sorted(local_items.items(), key=lambda kv: (kv[1].get("title") or kv[0]).lower()):
        if info.get("we_type") != "scene":
            continue
        item_dir = Path(str(info.get("item_dir") or ""))
        pkg_size = int(info.get("file_size") or 0)
        if pkg_size <= 0 and item_dir.is_dir():
            pkg_size = _dir_size_bytes(item_dir)
        has_props = False
        try:
            resolved_dir = Path(str(info.get("resolved_dir") or item_dir))
            doc = read_we_project(resolved_dir)
            general = doc.get("general")
            if isinstance(general, dict) and isinstance(general.get("properties"), dict):
                has_props = len(general["properties"]) > 0
        except (DownloaderError, OSError):
            has_props = False
        overrides = saved_opts.get(item_id, {})
        effective = resolve_effective_scene_opt(global_opt, overrides, None)
        idx_entry = index.get(item_id) if isinstance(index.get(item_id), dict) else {}
        preview_path = str(idx_entry.get("bridge_path") or info.get("preview_path") or "")
        scenes.append({
            "id": item_id,
            "title": str(info.get("title") or f"Workshop {item_id}"),
            "preview_path": preview_path,
            "pkg_size_bytes": pkg_size,
            "has_properties": has_props,
            "has_prop_overrides": bool(saved_props.get(item_id)),
            "has_opt_override": bool(overrides),
            "overrides": overrides,
            "effective": effective,
        })

    gpu_preference = str(request.get("gpu_preference") or "auto-igpu").strip().lower()
    gpu_info = describe_gpu_selection(gpu_preference)

    return {
        "type": "we_scene_opt_list",
        "total": len(scenes),
        "custom_count": sum(1 for s in scenes if s["has_opt_override"]),
        "scenes": scenes,
        "gpu_info": gpu_info,
    }


def handle_we_scene_opt_set(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
) -> dict[str, Any]:
    workshop_id = validate_workshop_id(request.get("id"))
    if bool(request.get("reset", False)):
        save_we_scene_opt(workshop_id, None, data_dir=data_dir)
        return {
            "type": "done",
            "action": "we_scene_opt_set",
            "id": workshop_id,
            "reset": True,
            "overrides": {},
        }
    raw_overrides = request.get("overrides") if isinstance(request.get("overrides"), dict) else {}
    saved = save_we_scene_opt(workshop_id, raw_overrides, data_dir=data_dir)
    return {
        "type": "done",
        "action": "we_scene_opt_set",
        "id": workshop_id,
        "reset": False,
        "overrides": saved,
    }


def handle_we_control(
    request: dict[str, Any],
    *,
    data_dir: Path | None = None,
    which: Callable[[str], str | None] = shutil.which,
    run_cmd: Callable[..., Any] = subprocess.run,
    socket_path: str | None = None,
    assets_dir: str | None = None,
) -> dict[str, Any]:
    command = str(request.get("command") or "").strip().lower()
    sock = socket_path if socket_path is not None else skwd_paper_socket_path()

    if command == "stop":
        output = validate_output_name(str(request.get("output") or ""), allow_empty=True)
        if not _is_unix_socket(sock):
            return {"type": "done", "stopped": False, "reason": "not_running"}
        paper_bin = find_skwd_paper_bin(data_dir=data_dir, which=which)
        if not paper_bin:
            return {"type": "done", "stopped": False, "reason": "skwd_paper_missing"}
        argv = [paper_bin, "stop", output] if output else [paper_bin, "stop"]
        with _locked_file(we_control_lock_path(data_dir)):
            if not _is_unix_socket(sock):
                return {"type": "done", "stopped": False, "reason": "not_running"}
            proc = run_cmd(
                argv,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
        return {
            "type": "done",
            "stopped": proc.returncode == 0,
            "output": output,
            "returncode": proc.returncode,
        }

    if command == "surface":
        surface_namespace = _validate_surface_namespace(request.get("surface_namespace"))
        if not surface_namespace:
            raise DownloaderError("Surface namespace is required")
        blur = _validate_surface_pct(request.get("blur", 0), "blur")
        dim = _validate_surface_pct(request.get("dim", 0), "dim")
        with _locked_file(we_control_lock_path(data_dir)):
            rpc_res = _send_skwd_paper_rpc(
                sock,
                "paper.surface.set",
                {"namespace": surface_namespace, "blur": blur, "dim": dim},
            )
        return {
            "type": "done",
            "updated": bool(rpc_res.get("ok")),
            "surface_namespace": surface_namespace,
            "blur": blur,
            "dim": dim,
        }

    if command == "reapply_active":
        paper_bin = find_skwd_paper_bin(data_dir=data_dir, which=which)
        if not paper_bin:
            return {"type": "done", "reapplied": False, "reason": "skwd_paper_missing"}
        if not _is_unix_socket(sock):
            return {"type": "done", "reapplied": False, "reason": "not_running"}
        workshop_dir = str(request.get("workshop_dir") or "").strip()
        global_scene_opt = request.get("scene_opt") if isinstance(request.get("scene_opt"), dict) else None
        power_scene_cap = request.get("power_scene_cap") if isinstance(request.get("power_scene_cap"), dict) else None
        daemon_env_cfg = request.get("daemon_env") if isinstance(request.get("daemon_env"), dict) else None
        video_max_fps_raw = request.get("video_max_fps")
        video_idle_raw = request.get("video_idle_seconds")
        child_env, env_fp = build_skwd_paper_env(daemon_env_cfg) if daemon_env_cfg is not None else (None, "")
        resolved_assets_dir = (
            (discover_we_assets_dir(workshop_dir) or "")
            if assets_dir is None
            else str(assets_dir).strip()
        )
        surface_namespace = _validate_surface_namespace(request.get("surface_namespace"))
        saved_scene_opts = load_we_scene_opt(data_dir)
        saved_props_all = load_we_properties(data_dir)

        with _locked_file(we_control_lock_path(data_dir)):
            try:
                status_proc = run_cmd(
                    [paper_bin, "status"],
                    stdin=subprocess.DEVNULL,
                    capture_output=True,
                    text=True,
                    timeout=5,
                    check=False,
                )
                payload = json.loads((status_proc.stdout or "").strip() or "{}") if status_proc.returncode == 0 else {}
            except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
                payload = {}
            raw_assignments = ((payload.get("result") or {}).get("assignments")) if isinstance(payload, dict) else None
            if not isinstance(raw_assignments, list) or not raw_assignments:
                return {"type": "done", "reapplied": False, "reason": "no_active_assignments"}

            rebuilt: list[dict[str, Any]] = []
            we_opts_list: list[dict[str, Any]] = []
            output_fps: dict[str, int] = {}
            allowed_keys = ("fill_mode", "background", "mute", "volume", "system_audio", "layer")
            for item in raw_assignments:
                if not isinstance(item, dict) or not isinstance(item.get("source"), dict):
                    continue
                src = dict(item["source"])
                outs = [str(o) for o in (item.get("outputs") or []) if str(o).strip()]
                if not outs:
                    continue
                kind = str(src.get("kind") or "").lower()
                if kind == "we":
                    wid = _extract_workshop_id_from_source_path(str(src.get("path") or ""))
                    if wid:
                        if saved_props_all.get(wid):
                            src["properties"] = saved_props_all[wid]
                        else:
                            src.pop("properties", None)
                    if global_scene_opt is not None or wid in saved_scene_opts or power_scene_cap is not None:
                        eff = resolve_effective_scene_opt(global_scene_opt, saved_scene_opts.get(wid), power_scene_cap)
                        we_opts_list.append(eff)
                        for o in outs:
                            output_fps[o] = int(eff["fps"])
                elif kind == "video" and video_max_fps_raw is not None:
                    try:
                        vfps = int(video_max_fps_raw)
                        if vfps > 0:
                            for o in outs:
                                output_fps[o] = max(1, min(240, vfps))
                    except (TypeError, ValueError):
                        pass
                entry: dict[str, Any] = {"outputs": outs, "source": src}
                for key in allowed_keys:
                    if key in item and item[key] is not None:
                        entry[key] = item[key]
                rebuilt.append(entry)

            if not rebuilt:
                return {"type": "done", "reapplied": False, "reason": "no_valid_assignments"}

            policy: dict[str, Any] = {}
            if we_opts_list:
                scene_policy, merged_idle = merge_scene_policies(we_opts_list, assets_dir=resolved_assets_dir)
                if scene_policy:
                    policy["scene"] = scene_policy
                if merged_idle is not None:
                    policy["idle_seconds"] = merged_idle
            elif resolved_assets_dir and any(str(a["source"].get("kind") or "").lower() == "we" for a in rebuilt):
                policy["scene"] = {"assets_dir": resolved_assets_dir}
            has_video = any(str(a["source"].get("kind") or "").lower() == "video" for a in rebuilt)
            if video_idle_raw is not None and has_video:
                try:
                    vidle = max(0, min(3600, int(video_idle_raw)))
                    policy["idle_seconds"] = _merge_idle_seconds(policy.get("idle_seconds"), vidle)
                except (TypeError, ValueError):
                    pass
            if output_fps:
                policy["output_fps"] = output_fps
            if surface_namespace:
                surface_blur = _validate_surface_pct(request.get("surface_blur", 0), "blur")
                surface_dim = _validate_surface_pct(request.get("surface_dim", 0), "dim")
                policy["surface"] = {
                    "namespace": surface_namespace,
                    "blur": surface_blur,
                    "dim": surface_dim,
                }

            restarted = False
            if daemon_env_cfg is not None:
                try:
                    restarted = _restart_skwd_paper_if_env_changed(
                        paper_bin, sock, env_fp, data_dir=data_dir, run_cmd=run_cmd, env=child_env
                    )
                except _SkwdPaperRestartError as exc:
                    return {
                        "type": "error",
                        "code": "skwd_paper_restart_failed",
                        "command": "reapply_active",
                        "message": str(exc),
                    }

            manifest: dict[str, Any] = {"assignments": rebuilt, "replace_all": True}
            if policy:
                manifest["policy"] = policy
            cmd_kwargs: dict[str, Any] = {
                "input": json.dumps(manifest, separators=(",", ":"), ensure_ascii=False),
                "capture_output": True,
                "text": True,
                "timeout": 25,
                "check": False,
            }
            if child_env is not None:
                cmd_kwargs["env"] = child_env
            try:
                proc = run_cmd([paper_bin, "apply", "--manifest", "-"], **cmd_kwargs)
            except (OSError, subprocess.SubprocessError) as exc:
                proc = subprocess.CompletedProcess(
                    args=[paper_bin, "apply", "--manifest", "-"],
                    returncode=1,
                    stdout="",
                    stderr=str(exc),
                )
            if proc.returncode != 0:
                err_detail = (proc.stderr or proc.stdout or "").strip()[:300]
                return {
                    "type": "error",
                    "code": "skwd_paper_apply_failed",
                    "command": "reapply_active",
                    "message": f"skwd-paper failed ({proc.returncode}): {err_detail or 'unknown error'}",
                }
            return {
                "type": "done",
                "reapplied": True,
                "count": len(rebuilt),
                "daemon_restarted": restarted,
            }

    if command == "apply_video":
        output = validate_output_name(str(request.get("output") or ""), allow_empty=False)
        layer = str(request.get("layer") or "background").strip().lower()
        if layer not in WE_LAYERS:
            layer = "background"
        mute = bool(request.get("mute", True))
        workshop_dir = str(request.get("workshop_dir") or "").strip()
        video_id = str(request.get("video_id") or "").strip().lower()
        video_path_raw = str(request.get("video_path") or "").strip()
        if not video_path_raw and video_id:
            entry = load_video_bridge_index(data_dir).get(video_id)
            if isinstance(entry, dict):
                video_path_raw = str(entry.get("video_path") or "").strip()
        if not video_path_raw:
            raise DownloaderError(f"Video path not found for bridge ID {video_id or 'empty'}")
        if video_path_raw.startswith("file://"):
            video_path_raw = urllib.parse.unquote(urllib.parse.urlparse(video_path_raw).path)
        video_file = Path(video_path_raw).expanduser()
        if not video_file.is_file():
            raise DownloaderError(f"Video file not found: {video_file}")
        real_video_path = str(video_file.resolve())

        global_scene_opt = request.get("scene_opt") if isinstance(request.get("scene_opt"), dict) else None
        power_scene_cap = request.get("power_scene_cap") if isinstance(request.get("power_scene_cap"), dict) else None
        daemon_env_cfg = request.get("daemon_env") if isinstance(request.get("daemon_env"), dict) else None
        child_env, env_fp = build_skwd_paper_env(daemon_env_cfg) if daemon_env_cfg is not None else (None, "")
        max_fps_raw = request.get("max_fps", 30)
        try:
            video_max_fps = max(0, min(240, int(max_fps_raw)))
        except (TypeError, ValueError):
            video_max_fps = 30
        idle_raw = request.get("idle_seconds", 60)
        try:
            video_idle_sec = max(0, min(3600, int(idle_raw)))
        except (TypeError, ValueError):
            video_idle_sec = 60

        paper_bin = find_skwd_paper_bin(data_dir=data_dir, which=which)
        if not paper_bin:
            return {
                "type": "error",
                "code": "skwd_paper_missing",
                "command": "apply_video",
                "output": output,
                "video_id": video_id,
                "video_path": real_video_path,
                "message": "skwd-paper-v2 is not installed; falling back to native DMS video playback.",
            }

        saved_scene_opts = load_we_scene_opt(data_dir)
        resolved_assets_dir = (
            (discover_we_assets_dir(workshop_dir) or "")
            if assets_dir is None
            else str(assets_dir).strip()
        )
        surface_namespace = _validate_surface_namespace(request.get("surface_namespace"))
        overview_live_blur = bool(request.get("overview_live_blur", False))

        def _build_video_policy(
            extra_assignments: list[dict[str, Any]] | None = None,
            include_target: bool = True,
        ) -> dict[str, Any]:
            pol: dict[str, Any] = {}
            out_fps: dict[str, int] = {}
            if include_target and video_max_fps > 0:
                out_fps[output] = video_max_fps
            we_opts: list[dict[str, Any]] = []
            for ex in extra_assignments or []:
                ex_src = ex.get("source") if isinstance(ex.get("source"), dict) else {}
                ex_kind = str(ex_src.get("kind") or "").lower()
                if ex_kind == "we":
                    ex_id = _extract_workshop_id_from_source_path(str(ex_src.get("path") or ""))
                    ex_eff = resolve_effective_scene_opt(global_scene_opt, saved_scene_opts.get(ex_id), power_scene_cap)
                    we_opts.append(ex_eff)
                    for ex_out in ex.get("outputs") or []:
                        out_fps[str(ex_out)] = int(ex_eff["fps"])
                elif ex_kind == "video" and video_max_fps > 0:
                    for ex_out in ex.get("outputs") or []:
                        out_fps[str(ex_out)] = video_max_fps
            has_video = include_target or any(
                str((ex.get("source") or {}).get("kind") or "").lower() == "video"
                for ex in extra_assignments or []
            )
            if we_opts:
                scene_pol, merged_idle = merge_scene_policies(we_opts, assets_dir=resolved_assets_dir)
                if scene_pol:
                    pol["scene"] = scene_pol
                if has_video:
                    pol["idle_seconds"] = _merge_idle_seconds(merged_idle, video_idle_sec)
                elif merged_idle is not None:
                    pol["idle_seconds"] = merged_idle
            elif has_video:
                pol["idle_seconds"] = video_idle_sec
            if out_fps:
                pol["output_fps"] = out_fps
            if surface_namespace:
                blur_val = _validate_surface_pct(request.get("surface_blur", 0), "blur") if overview_live_blur else 0
                dim_val = _validate_surface_pct(request.get("surface_dim", 0), "dim") if overview_live_blur else 0
                pol["surface"] = {
                    "namespace": surface_namespace,
                    "blur": blur_val,
                    "dim": dim_val,
                }
            return pol

        def _invoke_video_apply(
            extra_assignments: list[dict[str, Any]] | None = None,
            replace_all: bool = False,
        ) -> Any:
            pol = _build_video_policy(extra_assignments)
            target_assignment: dict[str, Any] = {
                "outputs": [output],
                "source": {"kind": "video", "path": real_video_path},
                "fill_mode": "fill",
                "mute": mute,
                "volume": 0,
                "layer": layer,
            }
            manifest: dict[str, Any] = {
                "assignments": [*(extra_assignments or []), target_assignment],
                "replace_all": bool(replace_all),
            }
            if pol:
                manifest["policy"] = pol
            cmd_kwargs: dict[str, Any] = {
                "input": json.dumps(manifest, separators=(",", ":"), ensure_ascii=False),
                "capture_output": True,
                "text": True,
                "timeout": 20,
                "check": False,
            }
            if child_env is not None:
                cmd_kwargs["env"] = child_env
            try:
                return run_cmd([paper_bin, "apply", "--manifest", "-"], **cmd_kwargs)
            except (OSError, subprocess.SubprocessError) as exc:
                return subprocess.CompletedProcess(
                    args=[paper_bin, "apply", "--manifest", "-"],
                    returncode=1,
                    stdout="",
                    stderr=str(exc),
                )

        with _locked_file(we_control_lock_path(data_dir)):
            daemon_restarted = False
            preserved_before_restart: list[dict[str, Any]] | None = None
            if daemon_env_cfg is not None:
                prev_fp = _load_skwd_paper_env_fingerprint(data_dir)
                if prev_fp != env_fp and _is_unix_socket(sock):
                    preserved_before_restart = _build_preserved_paper_assignments(
                        paper_bin, output, run_cmd=run_cmd
                    )
                    if preserved_before_restart is None:
                        return {
                            "type": "error",
                            "code": "skwd_paper_status_failed",
                            "command": "apply_video",
                            "output": output,
                            "video_id": video_id,
                            "message": "Could not read active skwd-paper assignments before restarting daemon; aborting to preserve other monitors.",
                        }
                try:
                    daemon_restarted = _restart_skwd_paper_if_env_changed(
                        paper_bin, sock, env_fp, data_dir=data_dir, run_cmd=run_cmd, env=child_env
                    )
                except _SkwdPaperRestartError as exc:
                    return {
                        "type": "error",
                        "code": "skwd_paper_restart_failed",
                        "command": "apply_video",
                        "output": output,
                        "video_id": video_id,
                        "message": str(exc),
                    }
            if daemon_restarted and preserved_before_restart:
                proc = _invoke_video_apply(extra_assignments=preserved_before_restart, replace_all=True)
            else:
                proc = _invoke_video_apply()
            if (
                proc.returncode != 0
                and "changing renderer policy requires replace_all"
                in (proc.stderr or proc.stdout or "").lower()
                and _is_unix_socket(sock)
            ):
                preserved = _build_preserved_paper_assignments(paper_bin, output, run_cmd=run_cmd)
                if preserved is not None:
                    proc = _invoke_video_apply(extra_assignments=preserved, replace_all=True)
                else:
                    try:
                        run_cmd(
                            [paper_bin, "stop", output],
                            stdin=subprocess.DEVNULL,
                            capture_output=True,
                            text=True,
                            timeout=10,
                            check=False,
                        )
                    except (OSError, subprocess.SubprocessError):
                        pass
                    proc = _invoke_video_apply(replace_all=False)
            if proc.returncode != 0:
                other_outputs_restored = False
                if daemon_restarted and preserved_before_restart:
                    other_outputs_restored = _restore_preserved_after_restart(
                        paper_bin,
                        preserved_before_restart,
                        policy=_build_video_policy(preserved_before_restart, include_target=False),
                        run_cmd=run_cmd,
                        child_env=child_env,
                    )
                err_detail = (proc.stderr or proc.stdout or "").strip()[:300]
                err_resp: dict[str, Any] = {
                    "type": "error",
                    "code": "skwd_paper_apply_failed",
                    "command": "apply_video",
                    "output": output,
                    "video_id": video_id,
                    "message": f"skwd-paper video failed ({proc.returncode}): {err_detail or 'unknown error'}",
                }
                if daemon_restarted:
                    err_resp["daemon_restarted"] = True
                    if preserved_before_restart:
                        err_resp["other_outputs_restored"] = other_outputs_restored
                        err_resp["preserved_outputs"] = sorted(
                            {str(out) for entry in preserved_before_restart for out in (entry.get("outputs") or []) if out}
                        )
                return err_resp
        return {
            "type": "done",
            "applied": True,
            "kind": "video",
            "output": output,
            "video_id": video_id,
            "video_path": real_video_path,
            "surface_namespace": surface_namespace,
            "daemon_restarted": daemon_restarted,
        }

    if command == "apply":
        output = validate_output_name(str(request.get("output") or ""), allow_empty=False)
        workshop_id = validate_workshop_id(request.get("workshop_id"))
        layer = str(request.get("layer") or "background").strip().lower()
        if layer not in WE_LAYERS:
            layer = "background"
        mute = bool(request.get("mute", True))
        workshop_dir = str(request.get("workshop_dir") or "").strip()
        global_scene_opt = request.get("scene_opt") if isinstance(request.get("scene_opt"), dict) else None
        power_scene_cap = request.get("power_scene_cap") if isinstance(request.get("power_scene_cap"), dict) else None
        daemon_env_cfg = request.get("daemon_env") if isinstance(request.get("daemon_env"), dict) else None
        child_env, env_fp = build_skwd_paper_env(daemon_env_cfg) if daemon_env_cfg is not None else (None, "")

        paper_bin = find_skwd_paper_bin(data_dir=data_dir, which=which)
        if not paper_bin:
            return {
                "type": "error",
                "code": "skwd_paper_missing",
                "command": "apply",
                "output": output,
                "workshop_id": workshop_id,
                "message": (
                    "Optional skwd-paper is not installed. Scene wallpapers require skwd-paper "
                    "(Video items play natively in DMS)."
                ),
            }

        scene_dir_str, roots = _resolve_we_scene_dir(workshop_id, workshop_dir, data_dir=data_dir)
        if not scene_dir_str:
            raise DownloaderError(f"Wallpaper Engine scene {workshop_id} not found locally")

        info = inspect_we_item(Path(scene_dir_str), extra_roots=roots)
        if info is None or info["we_type"] != "scene" or info["id"] != workshop_id:
            raise DownloaderError(f"Workshop item {workshop_id} is not a valid Scene wallpaper")

        saved_props = load_we_properties(data_dir).get(workshop_id, {})
        saved_scene_opts = load_we_scene_opt(data_dir)
        per_scene_override = saved_scene_opts.get(workshop_id)
        use_scene_opt = global_scene_opt is not None or per_scene_override is not None or power_scene_cap is not None
        target_eff_opt = (
            resolve_effective_scene_opt(global_scene_opt, per_scene_override, power_scene_cap)
            if use_scene_opt
            else None
        )
        resolved_assets_dir = (
            (discover_we_assets_dir(workshop_dir) or "")
            if assets_dir is None
            else str(assets_dir).strip()
        )
        surface_namespace = _validate_surface_namespace(request.get("surface_namespace"))

        def _build_policy(
            extra_assignments: list[dict[str, Any]] | None = None,
            include_target: bool = True,
        ) -> dict[str, Any]:
            pol: dict[str, Any] = {}
            we_opts: list[dict[str, Any]] = []
            out_fps: dict[str, int] = {}
            if include_target and target_eff_opt is not None:
                we_opts.append(target_eff_opt)
                out_fps[output] = int(target_eff_opt["fps"])
            for ex in extra_assignments or []:
                ex_src = ex.get("source") if isinstance(ex.get("source"), dict) else {}
                if str(ex_src.get("kind") or "").lower() == "we":
                    ex_id = _extract_workshop_id_from_source_path(str(ex_src.get("path") or ""))
                    if global_scene_opt is not None or ex_id in saved_scene_opts or power_scene_cap is not None:
                        ex_eff = resolve_effective_scene_opt(global_scene_opt, saved_scene_opts.get(ex_id), power_scene_cap)
                        we_opts.append(ex_eff)
                        for ex_out in ex.get("outputs") or []:
                            out_fps[str(ex_out)] = int(ex_eff["fps"])
            if we_opts:
                scene_pol, merged_idle = merge_scene_policies(we_opts, assets_dir=resolved_assets_dir)
                if scene_pol:
                    pol["scene"] = scene_pol
                if merged_idle is not None:
                    pol["idle_seconds"] = merged_idle
            elif resolved_assets_dir:
                pol["scene"] = {"assets_dir": resolved_assets_dir}
            if out_fps:
                pol["output_fps"] = out_fps
            if surface_namespace:
                surface_blur = _validate_surface_pct(request.get("surface_blur", 0), "blur")
                surface_dim = _validate_surface_pct(request.get("surface_dim", 0), "dim")
                pol["surface"] = {
                    "namespace": surface_namespace,
                    "blur": surface_blur,
                    "dim": surface_dim,
                }
            return pol

        def _invoke_apply(
            extra_assignments: list[dict[str, Any]] | None = None,
            replace_all: bool = False,
        ) -> Any:
            policy = _build_policy(extra_assignments)
            if policy or replace_all or extra_assignments:
                source_obj: dict[str, Any] = {"kind": "we", "path": info["item_dir"]}
                if saved_props:
                    source_obj["properties"] = saved_props
                target_assignment: dict[str, Any] = {
                    "outputs": [output],
                    "source": source_obj,
                    "mute": mute,
                    "layer": layer,
                }
                manifest: dict[str, Any] = {
                    "assignments": [*(extra_assignments or []), target_assignment],
                    "replace_all": bool(replace_all),
                }
                if policy:
                    manifest["policy"] = policy
                cmd_kwargs: dict[str, Any] = {
                    "input": json.dumps(manifest, separators=(",", ":"), ensure_ascii=False),
                    "capture_output": True,
                    "text": True,
                    "timeout": 20,
                    "check": False,
                }
                if child_env is not None:
                    cmd_kwargs["env"] = child_env
                try:
                    return run_cmd(
                        [paper_bin, "apply", "--manifest", "-"],
                        **cmd_kwargs,
                    )
                except (OSError, subprocess.SubprocessError) as exc:
                    return subprocess.CompletedProcess(
                        args=[paper_bin, "apply", "--manifest", "-"],
                        returncode=1,
                        stdout="",
                        stderr=str(exc),
                    )

            argv = [
                paper_bin,
                "apply",
                output,
                info["item_dir"],
                "--kind",
                "we",
                "--layer",
                layer,
                "--mute",
                "true" if mute else "false",
            ]
            if saved_props:
                argv.extend(
                    ["--properties", json.dumps(saved_props, separators=(",", ":"), ensure_ascii=False)]
                )
            cmd_kwargs = {
                "stdin": subprocess.DEVNULL,
                "capture_output": True,
                "text": True,
                "timeout": 20,
                "check": False,
            }
            if child_env is not None:
                cmd_kwargs["env"] = child_env
            try:
                return run_cmd(argv, **cmd_kwargs)
            except (OSError, subprocess.SubprocessError) as exc:
                return subprocess.CompletedProcess(
                    args=argv,
                    returncode=1,
                    stdout="",
                    stderr=str(exc),
                )

        with _locked_file(we_control_lock_path(data_dir)):
            daemon_restarted = False
            preserved_before_restart: list[dict[str, Any]] | None = None
            if daemon_env_cfg is not None:
                prev_fp = _load_skwd_paper_env_fingerprint(data_dir)
                if prev_fp != env_fp and _is_unix_socket(sock):
                    preserved_before_restart = _build_preserved_paper_assignments(
                        paper_bin, output, run_cmd=run_cmd
                    )
                    if preserved_before_restart is None:
                        return {
                            "type": "error",
                            "code": "skwd_paper_status_failed",
                            "command": "apply",
                            "output": output,
                            "workshop_id": workshop_id,
                            "message": "Could not read active skwd-paper assignments before restarting daemon; aborting to preserve other monitors.",
                        }
                try:
                    daemon_restarted = _restart_skwd_paper_if_env_changed(
                        paper_bin, sock, env_fp, data_dir=data_dir, run_cmd=run_cmd, env=child_env
                    )
                except _SkwdPaperRestartError as exc:
                    return {
                        "type": "error",
                        "code": "skwd_paper_restart_failed",
                        "command": "apply",
                        "output": output,
                        "workshop_id": workshop_id,
                        "message": str(exc),
                    }
            if daemon_restarted and preserved_before_restart:
                proc = _invoke_apply(extra_assignments=preserved_before_restart, replace_all=True)
            else:
                proc = _invoke_apply()
            if (
                proc.returncode != 0
                and _build_policy()
                and "changing renderer policy requires replace_all"
                in (proc.stderr or proc.stdout or "").lower()
                and _is_unix_socket(sock)
            ):
                preserved = _build_preserved_paper_assignments(
                    paper_bin, output, run_cmd=run_cmd
                )
                if preserved is not None:
                    proc = _invoke_apply(extra_assignments=preserved, replace_all=True)
                else:
                    try:
                        run_cmd(
                            [paper_bin, "stop", output],
                            stdin=subprocess.DEVNULL,
                            capture_output=True,
                            text=True,
                            timeout=10,
                            check=False,
                        )
                    except (OSError, subprocess.SubprocessError):
                        pass
                    proc = _invoke_apply(replace_all=False)

            if proc.returncode != 0:
                other_outputs_restored = False
                if daemon_restarted and preserved_before_restart:
                    other_outputs_restored = _restore_preserved_after_restart(
                        paper_bin,
                        preserved_before_restart,
                        policy=_build_policy(preserved_before_restart, include_target=False),
                        run_cmd=run_cmd,
                        child_env=child_env,
                    )
                elif _is_unix_socket(sock):
                    try:
                        run_cmd(
                            [paper_bin, "stop", output],
                            stdin=subprocess.DEVNULL,
                            capture_output=True,
                            text=True,
                            timeout=10,
                            check=False,
                        )
                    except (OSError, subprocess.SubprocessError):
                        pass
                err_detail = (proc.stderr or proc.stdout or "").strip()[:300]
                err_resp: dict[str, Any] = {
                    "type": "error",
                    "code": "skwd_paper_apply_failed",
                    "command": "apply",
                    "output": output,
                    "workshop_id": workshop_id,
                    "message": f"skwd-paper failed ({proc.returncode}): {err_detail or 'unknown error'}",
                }
                if daemon_restarted:
                    err_resp["daemon_restarted"] = True
                    if preserved_before_restart:
                        err_resp["other_outputs_restored"] = other_outputs_restored
                        err_resp["preserved_outputs"] = sorted(
                            {str(out) for entry in preserved_before_restart for out in (entry.get("outputs") or []) if out}
                        )
                return err_resp
        return {
            "type": "done",
            "applied": True,
            "output": output,
            "workshop_id": workshop_id,
            "assets_dir": resolved_assets_dir,
            "surface_namespace": surface_namespace,
            "daemon_restarted": daemon_restarted,
            "effective_scene_opt": target_eff_opt,
        }

    raise DownloaderError(f"Unsupported we_control command: {command or 'empty'}")


def dispatch(
    request: dict[str, Any],
    *,
    emit: Emitter = emit_event,
    resolve_host: HostResolver = default_resolve_host,
    opener: Any | None = None,
) -> dict[str, Any]:
    action = str(request.get("action") or "").strip().lower()
    if action == "search":
        return handle_search(request, resolve_host=resolve_host, opener=opener)
    if action == "collections":
        return handle_collections(request, resolve_host=resolve_host, opener=opener)
    if action == "scan":
        dest_dir = _resolve_dest_dir(str(request.get("dest_dir") or ""))
        return {"type": "scan", "files": scan_downloaded_files(dest_dir)}
    if action == "download":
        return download_media(request, emit=emit, resolve_host=resolve_host, opener=opener)
    if action == "steam_status":
        return handle_steam_status(request)
    if action == "steam_install_steamcmd":
        return handle_steam_install_steamcmd(
            emit=emit, resolve_host=resolve_host, opener=opener
        )
    if action == "steam_launch_login":
        return handle_steam_launch_login(request)
    if action == "steam_prepare":
        return handle_steam_prepare(request, emit=emit)
    if action == "steam_download":
        return handle_steam_download(request, emit=emit)
    if action == "video_opt_status":
        return handle_video_opt_status(request)
    if action == "video_opt_batch":
        return handle_video_opt_batch(request, emit=emit)
    if action == "steam_delete":
        return handle_steam_delete(request)
    if action == "steam_properties_get":
        return handle_steam_properties_get(request)
    if action == "steam_properties_set":
        return handle_steam_properties_set(request)
    if action == "we_scene_opt_list":
        return handle_we_scene_opt_list(request)
    if action == "we_scene_opt_set":
        return handle_we_scene_opt_set(request)
    if action == "video_bridge_prepare":
        return handle_video_bridge_prepare(request)
    if action == "video_bridge_resolve":
        return handle_video_bridge_resolve(request)
    if action == "video_bridge_cleanup":
        return handle_video_bridge_cleanup(request)
    if action == "list_static_wallpapers":
        return handle_list_static_wallpapers(request)
    if action == "we_control":
        return handle_we_control(request)
    raise DownloaderError(f"Unsupported action: {action or 'empty'}")


def _handle_sigterm(_signum: int, _frame: Any) -> None:
    child = _active_child
    if child is not None:
        try:
            pid = getattr(child, "pid", None)
            if isinstance(pid, int) and pid > 0:
                os.killpg(pid, signal.SIGTERM)
            else:
                child.terminate()
        except OSError:
            pass
    raise DownloaderError("Download cancelled")


def main() -> int:
    signal.signal(signal.SIGTERM, _handle_sigterm)
    if len(sys.argv) > 1 and sys.argv[1] == "--stop-we-all":
        try:
            handle_we_control({"command": "stop", "output": ""})
        except Exception:
            pass
        return 0
    api_key_secret = ""
    try:
        raw_line = sys.stdin.readline()
        if not raw_line.strip():
            raise DownloaderError("Empty stdin request")
        request = json.loads(raw_line)
        if not isinstance(request, dict):
            raise DownloaderError("Request payload must be a JSON object")
        api_key_secret = str(request.get("api_key") or "").strip()
        result = dispatch(request, emit=emit_event)
        emit_event(result)
        return 0
    except json.JSONDecodeError:
        emit_event({"type": "error", "message": "Invalid JSON request"})
        return 1
    except Exception as exc:
        safe_msg = scrub_secrets(str(exc), [api_key_secret] if api_key_secret else [])
        emit_event({"type": "error", "message": safe_msg})
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
