#!/usr/bin/env python3
"""antify-dl.py — Fast parallel batch audio downloader for antify.

Downloads tracks into $ANTIFY_LIBRARY_DIR (default: agent-workspace/library) using
yt-dlp (+ deno JS solver), SoundCloud fallback, ffmpeg ID3v2.3 tagging + cover art,
LRCLIB synced lyrics, ffprobe verification, deduplication, and relative .m3u generation.

Usage:
  python3 scripts/antify-dl.py --file taste/playlists/mix.txt --playlist "My Mix"
  python3 scripts/antify-dl.py --track "Tame Impala - Borderline" --track "Hassan Shamaizadeh - Bishtar Bishtar"
  python3 scripts/antify-dl.py --file list.txt --playlist "My Mix" --limit 10 --workers 4
"""
import argparse
import base64
import concurrent.futures
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

AUDIO_EXTS = {".mp3", ".m4a", ".m4b", ".aac", ".flac", ".wav", ".wave", ".aif", ".aiff", ".aifc", ".caf", ".ogg", ".opus"}
BAD_WORDS_RE = re.compile(
    r"\b(karaoke|nightcore|sped\s*up|slowed|reverb|8d\s*audio|reaction|teaser|snippet|tribute|ringtone|tutorial|piano\s+cover|guitar\s+cover)\b",
    re.IGNORECASE,
)


def tcp_open(host: str, port: int, timeout: float = 0.5) -> bool:
    s = socket.socket()
    s.settimeout(timeout)
    try:
        s.connect((host, port))
        s.close()
        return True
    except OSError:
        return False


def build_env() -> dict:
    env = os.environ.copy()
    local_bin = str(Path.home() / ".local" / "bin")
    if local_bin not in env.get("PATH", "").split(":"):
        env["PATH"] = f"{local_bin}:{env.get('PATH', '')}"

    if env.get("ANTIFY_PROXY_OFF", "").strip() == "1":
        for k in ("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy", "FTP_PROXY", "ftp_proxy"):
            env.pop(k, None)
        env.setdefault("NO_PROXY", "localhost,127.0.0.1,::1")
        env.setdefault("no_proxy", env["NO_PROXY"])
        return env

    explicit = env.get("ANTIFY_PROXY_URL", "").strip()
    explicit_host = env.get("ANTIFY_PROXY_HOST", "").strip().strip("[]")
    explicit_port = env.get("ANTIFY_PROXY_PORT", "").strip()
    host = explicit_host or "127.0.0.1"
    port = int(explicit_port) if explicit_port.isdigit() else 12334
    has_proxy = any(env.get(k) for k in ("HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"))
    if explicit:
        for k in ("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy"):
            env[k] = explicit
    elif (explicit_host or explicit_port) and 1 <= port <= 65535:
        url_host = f"[{host}]" if ":" in host else host
        http_url = f"http://{url_host}:{port}"
        socks_url = f"socks5h://{url_host}:{port}"
        for k in ("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy"):
            env[k] = http_url
        for k in ("ALL_PROXY", "all_proxy"):
            env[k] = socks_url
    elif not has_proxy and tcp_open(host, port):
        url_host = f"[{host}]" if ":" in host else host
        http_url = f"http://{url_host}:{port}"
        socks_url = f"socks5h://{url_host}:{port}"
        for k in ("HTTP_PROXY", "http_proxy", "HTTPS_PROXY", "https_proxy"):
            env[k] = http_url
        for k in ("ALL_PROXY", "all_proxy"):
            env[k] = socks_url
    env.setdefault("NO_PROXY", "localhost,127.0.0.1,::1")
    env.setdefault("no_proxy", env["NO_PROXY"])

    for k in ("ALL_PROXY", "all_proxy"):
        v = env.get(k, "")
        if v.startswith("socks://"):
            env[k] = "socks5h://" + v[len("socks://"):]
    return env


def get_http_proxy(env: dict) -> str:
    return env.get("HTTPS_PROXY") or env.get("https_proxy") or env.get("HTTP_PROXY") or env.get("http_proxy") or ""


def redact_proxy(url: str) -> str:
    if not url:
        return "none"
    return re.sub(r"(://)[^/@]+@", r"\1***@", url)


def norm(text: str) -> str:
    text = text.lower()
    # Fold Arabic/Persian variants and remove combining diacritics for better dedupe matching.
    text = text.translate(str.maketrans({"ي": "ی", "ك": "ک", "ة": "ه", "أ": "ا", "إ": "ا", "آ": "ا"}))
    text = re.sub(r"[\u064b-\u065f\u0670\u200c\u200d]", "", text)
    text = re.sub(r"\([^)]*(official|audio|video|lyrics|hd|4k|remaster|album\s*version)[^)]*\)", " ", text)
    text = re.sub(r"\[[^\]]*(official|audio|video|lyrics|hd|4k|remaster)[^\]]*\]", " ", text)
    text = re.sub(r"[^\w\u0600-\u06FF]+", " ", text, flags=re.UNICODE)
    return re.sub(r"\s+", " ", text).strip()


def safe_filename(text: str, max_len: int = 120) -> str:
    text = re.sub(r'[\\/:*?"<>|\x00-\x1f]+', " ", text)
    text = re.sub(r"\s+", " ", text).strip(" .")
    return (text[:max_len].strip(" .") or "track")


def parse_duration_str(s: str) -> int | None:
    m = re.match(r"^\s*(\d{1,2}):(\d{2})\s*$", s or "")
    if not m:
        return None
    return int(m.group(1)) * 60 + int(m.group(2))


def parse_track_line(line: str) -> dict | None:
    raw = line.strip()
    if not raw or raw.startswith("#"):
        return None
    # Direct URL
    if re.match(r"^https?://", raw) and "open.spotify.com" not in raw:
        return {"artist": "", "title": "", "url": raw, "target_sec": None, "query": raw}

    # Strip leading numbering: "1. ..." or "- ..."
    cleaned = re.sub(r"^\s*(?:\d+[\.\)]\s*|[-*]\s+)", "", raw)
    parts = [p.strip() for p in cleaned.split("|")]
    head = parts[0]
    target_sec = None
    for p in parts[1:]:
        d = parse_duration_str(p)
        if d is not None:
            target_sec = d
            break

    # Remove trailing year parentheses like "(2019, album version)" or "(2025)"
    head_no_year = re.sub(r"\s*\(\s*\d{4}[^)]*\)\s*$", "", head).strip()

    # Split on em-dash / en-dash / " - "
    m = re.split(r"\s+[—–-]\s+", head_no_year, maxsplit=1)
    if len(m) == 2:
        artist, title = m[0].strip(), m[1].strip()
    else:
        artist, title = "", head_no_year.strip()

    if not title or head.lower().startswith("note:"):
        return None
    query = f"{artist} - {title}".strip(" -")
    return {"artist": artist, "title": title, "url": None, "target_sec": target_sec, "query": query}


def index_library(lib_dir: Path) -> dict[str, Path]:
    existing: dict[str, Path] = {}
    if not lib_dir.exists():
        return existing
    for p in lib_dir.rglob("*"):
        if not p.is_file() or p.suffix.lower() not in AUDIO_EXTS:
            continue
        if ".tmp" in p.parts:
            continue
        key = norm(p.stem)
        if key:
            existing[key] = p
    return existing


def score_candidate(cand: dict, artist: str, title: str, target_sec: int | None) -> float:
    ctitle = str(cand.get("title") or "")
    channel = str(cand.get("channel") or cand.get("uploader") or "")
    dur = cand.get("duration")
    if not ctitle:
        return -999.0
    score = 0.0
    full_query = f"{artist} {title}".lower()
    # Reject unwanted variants unless requested
    for m in BAD_WORDS_RE.finditer(ctitle):
        if m.group(0).lower() not in full_query:
            score -= 60.0
    # Avoid live/cover unless requested
    for kw in ("live", "cover", "remix"):
        if re.search(rf"\b{kw}\b", ctitle, re.I) and kw not in full_query:
            score -= 25.0

    n_ct = norm(ctitle)
    n_ch = norm(channel)
    n_a = norm(artist)
    n_t = norm(title)
    if n_t and n_t in n_ct:
        score += 35.0
    if n_a and (n_a in n_ct or n_a in n_ch):
        score += 20.0
    if "topic" in n_ch:
        score += 25.0
    elif "official" in n_ct or "official" in n_ch:
        score += 12.0
    if "audio" in n_ct:
        score += 8.0
    if "vevo" in n_ch:
        score += 10.0

    if isinstance(dur, (int, float)):
        if dur < 45:
            score -= 80.0  # previews / teasers
        elif dur > 1200 and (target_sec is None or target_sec < 900):
            score -= 50.0  # full albums / long mixes
        if target_sec:
            delta = abs(dur - target_sec)
            if delta <= 5:
                score += 30.0
            elif delta <= 15:
                score += 15.0
            elif delta <= 35:
                score += 0.0
            elif delta <= 90:
                score -= 20.0
            else:
                score -= 45.0
    return score


def search_ytdlp(spec: str, env: dict, timeout: int = 35) -> list[dict]:
    cmd = [
        "yt-dlp",
        "--dump-json",
        "--flat-playlist",
        "--no-playlist",
        "--skip-download",
        "--no-warnings",
        "--socket-timeout", "15",
        spec,
    ]
    try:
        r = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return []
    out = []
    for ln in r.stdout.splitlines():
        ln = ln.strip()
        if not ln.startswith("{"):
            continue
        try:
            d = json.loads(ln)
            url = d.get("url") or d.get("webpage_url")
            if url and not str(url).startswith("http"):
                vid = d.get("id")
                if vid:
                    url = f"https://www.youtube.com/watch?v={vid}"
            d["_resolved_url"] = url
            if url:
                out.append(d)
        except json.JSONDecodeError:
            continue
    return out


def ffprobe_ok(path: Path) -> tuple[bool, float, int]:
    cmd = [
        "ffprobe", "-v", "error",
        "-show_entries", "format=duration,bit_rate,size:stream=codec_type",
        "-of", "json",
        str(path),
    ]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
        if r.returncode != 0:
            return False, 0.0, 0
        data = json.loads(r.stdout)
        streams = data.get("streams") or []
        has_audio = any(s.get("codec_type") == "audio" for s in streams)
        fmt = data.get("format") or {}
        dur = float(fmt.get("duration") or 0.0)
        br = int(fmt.get("bit_rate") or 0)
        size = int(fmt.get("size") or 0)
        return (has_audio and dur >= 15.0 and size > 10_000), dur, br
    except Exception:
        return False, 0.0, 0


def fetch_lrclib(artist: str, title: str, env: dict, out_lrc: Path) -> str:
    if not artist or not title:
        return "skipped"
    params = urllib.parse.urlencode({"artist_name": artist, "track_name": title})
    url = f"https://lrclib.net/api/get?{params}"
    proxy = get_http_proxy(env)
    handlers = [urllib.request.ProxyHandler({"http": proxy, "https": proxy})] if proxy else []
    opener = urllib.request.build_opener(*handlers)
    req = urllib.request.Request(url, headers={"User-Agent": "antify/0.1 (local-player)"})
    try:
        with opener.open(req, timeout=12) as resp:
            data = json.loads(resp.read().decode("utf-8", "replace"))
        if data.get("instrumental"):
            return "instrumental"
        synced = (data.get("syncedLyrics") or "").strip()
        if synced:
            out_lrc.write_text(synced + "\n", encoding="utf-8")
            return "synced"
        plain = (data.get("plainLyrics") or "").strip()
        if plain:
            out_lrc.write_text(plain + "\n", encoding="utf-8")
            return "plain"
        return "none"
    except Exception:
        return "none"


# --- Zero-dependency Ogg Vorbis comment + cover art (`METADATA_BLOCK_PICTURE`) writer ---
_OGG_CRC_TABLE = []
for _i in range(256):
    _r = _i << 24
    for _ in range(8):
        _r = ((_r << 1) ^ 0x04C11DB7) & 0xFFFFFFFF if (_r & 0x80000000) else (_r << 1) & 0xFFFFFFFF
    _OGG_CRC_TABLE.append(_r)


def _ogg_crc(data: bytes) -> int:
    crc = 0
    for b in data:
        crc = ((crc << 8) ^ _OGG_CRC_TABLE[((crc >> 24) ^ b) & 0xFF]) & 0xFFFFFFFF
    return crc


def _ogg_parse_page(buf: bytes, off: int):
    if off + 27 > len(buf) or buf[off:off + 4] != b"OggS" or buf[off + 4] != 0:
        return None
    header_type = buf[off + 5]
    granule = struct.unpack_from("<q", buf, off + 6)[0]
    serial = struct.unpack_from("<I", buf, off + 14)[0]
    seq = struct.unpack_from("<I", buf, off + 18)[0]
    nseg = buf[off + 26]
    if off + 27 + nseg > len(buf):
        return None
    segs = buf[off + 27:off + 27 + nseg]
    body_off = off + 27 + nseg
    body_len = sum(segs)
    if body_off + body_len > len(buf):
        return None
    return (header_type, granule, serial, seq, segs, buf[body_off:body_off + body_len], body_off + body_len)


def _ogg_build_pages(packet: bytes, serial: int, start_seq: int) -> list[bytes]:
    pages = []
    # Split packet into 255-byte lacing segments (terminated by < 255, or trailing 0 if exact multiple).
    segs = []
    rem = len(packet)
    while rem >= 255:
        segs.append(255)
        rem -= 255
    segs.append(rem)

    seg_i = 0
    pkt_off = 0
    seq = start_seq
    while seg_i < len(segs):
        chunk_segs = bytes(segs[seg_i:seg_i + 255])
        body_len = sum(chunk_segs)
        body = packet[pkt_off:pkt_off + body_len]
        hdr_type = 0x01 if seg_i > 0 else 0x00
        hdr = bytearray(struct.pack("<4sBBqIIIB", b"OggS", 0, hdr_type, 0, serial, seq, 0, len(chunk_segs)))
        page = hdr + chunk_segs + body
        struct.pack_into("<I", page, 22, _ogg_crc(page))
        pages.append(bytes(page))
        seg_i += len(chunk_segs)
        pkt_off += body_len
        seq += 1
    return pages


def _build_flac_picture_b64(jpeg_bytes: bytes, mime: str = "image/jpeg") -> str:
    mime_b = mime.encode("ascii")
    desc_b = b"Cover (front)"
    block = struct.pack(">II", 3, len(mime_b)) + mime_b
    block += struct.pack(">I", len(desc_b)) + desc_b
    block += struct.pack(">IIIII", 0, 0, 24, 0, len(jpeg_bytes)) + jpeg_bytes
    return base64.b64encode(block).decode("ascii")


def _build_vorbis_comment_packet(artist: str, title: str, url: str, cover_jpeg: bytes | None) -> bytes:
    vendor = b"antify-dl"
    comments = []
    if title:
        comments.append(f"TITLE={title}".encode("utf-8"))
    if artist:
        comments.append(f"ARTIST={artist}".encode("utf-8"))
    if url:
        comments.append(f"COMMENT=Source: {url}".encode("utf-8"))
    if cover_jpeg:
        comments.append(f"METADATA_BLOCK_PICTURE={_build_flac_picture_b64(cover_jpeg)}".encode("ascii"))
    out = bytearray(b"\x03vorbis")
    out += struct.pack("<I", len(vendor)) + vendor
    out += struct.pack("<I", len(comments))
    for c in comments:
        out += struct.pack("<I", len(c)) + c
    out.append(1)  # framing bit
    return bytes(out)


def rewrite_ogg_tags(src_ogg: Path, dst_ogg: Path, artist: str, title: str, url: str, cover_jpeg: bytes | None) -> bool:
    """Rewrites Ogg Vorbis comment header packet cleanly (incl. base64 cover art) with zero external deps."""
    raw = src_ogg.read_bytes()
    p0 = _ogg_parse_page(raw, 0)
    if not p0 or not p0[5].startswith(b"\x01vorbis"):
        return False
    _, _, serial, _, _, _, pos = p0
    # Consume existing comment header packet (\x03vorbis) spanning one or more pages, keep setup packet onward intact.
    comment_done = False
    setup_prefix = b""
    setup_continues = False
    page_idx = 0
    while page_idx < 128 and not comment_done:
        page_idx += 1
        p = _ogg_parse_page(raw, pos)
        if not p:
            return False
        _, _, _, _, segs, body, next_pos = p
        if page_idx == 1 and not body.startswith(b"\x03vorbis"):
            return False
        b_off = 0
        for s_i, sl in enumerate(segs):
            b_off += sl
            if sl < 255:
                comment_done = True
                # If the setup header started on the same page right after comment packet, re-emit it in its own page.
                if s_i + 1 < len(segs):
                    setup_prefix = body[b_off:]
                    setup_continues = (segs[-1] == 255)
                break
        pos = next_pos
    if not comment_done:
        return False

    new_comment_pkt = _build_vorbis_comment_packet(artist, title, url, cover_jpeg)
    new_comment_pages = _ogg_build_pages(new_comment_pkt, serial, 1)
    out = bytearray(raw[:p0[6]])
    for pg in new_comment_pages:
        out += pg
    next_seq = 1 + len(new_comment_pages)

    if setup_prefix:
        # Only pull continuation pages if the setup packet was still open at the end of the shared page.
        setup_pkt = bytearray(setup_prefix)
        while setup_continues and pos < len(raw):
            p = _ogg_parse_page(raw, pos)
            if not p:
                break
            _, _, _, _, segs, body, next_pos = p
            setup_pkt += body
            pos = next_pos
            setup_continues = bool(segs and segs[-1] == 255)
        for pg in _ogg_build_pages(bytes(setup_pkt), serial, next_seq):
            out += pg
            next_seq += 1

    # Re-sequence remaining audio pages (fast header CRC update only, zero audio re-encode).
    while pos < len(raw):
        p = _ogg_parse_page(raw, pos)
        if not p:
            break
        end_pos = p[6]
        page = bytearray(raw[pos:end_pos])
        struct.pack_into("<I", page, 18, next_seq)
        struct.pack_into("<I", page, 22, 0)
        struct.pack_into("<I", page, 22, _ogg_crc(page))
        out += page
        next_seq += 1
        pos = end_pos

    dst_ogg.write_bytes(out)
    return True


def download_url(url: str, dest_stem: Path, artist: str, title: str, quality: str, fmt: str, env: dict, timeout: int = 120) -> tuple[Path | None, float, str]:
    tmp_dir = dest_stem.parent / ".tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=str(tmp_dir)) as td:
        out_tpl = str(Path(td) / "track.%(ext)s")
        if fmt == "ogg":
            cmd = [
                "yt-dlp",
                "--no-playlist",
                "--no-warnings",
                "--retries", "3",
                "--fragment-retries", "3",
                "--socket-timeout", "20",
                "--extract-audio",
                "--audio-format", "vorbis",
                "--write-thumbnail",
                "--convert-thumbnails", "jpg",
                "--postprocessor-args", f"ffmpeg:-ar 44100 -ac 2 -q:a {quality}",
                "-o", out_tpl,
                url,
            ]
        else:
            cmd = [
                "yt-dlp",
                "--no-playlist",
                "--no-warnings",
                "--retries", "3",
                "--fragment-retries", "3",
                "--socket-timeout", "20",
                "--extract-audio",
                "--audio-format", "mp3",
                "--audio-quality", quality,
                "--embed-thumbnail",
                "--convert-thumbnails", "jpg",
                "--postprocessor-args", "ffmpeg:-id3v2_version 3",
                "--embed-metadata",
                "-o", out_tpl,
                url,
            ]
        try:
            r = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return None, 0.0, "timeout"
        if r.returncode != 0:
            err = (r.stderr or r.stdout or "").strip().splitlines()
            msg = err[-1] if err else f"exit {r.returncode}"
            return None, 0.0, msg[:180]

        ext = ".ogg" if fmt == "ogg" else ".mp3"
        files = list(Path(td).glob(f"*{ext}"))
        if not files:
            return None, 0.0, f"no {ext} produced"
        src = files[0]
        ok, dur, br = ffprobe_ok(src)
        if not ok:
            return None, 0.0, f"ffprobe failed (dur={dur:.1f}s)"
        final_path = dest_stem.with_suffix(ext)

        if fmt == "ogg":
            # Resize thumbnail to compact 500px JPEG (~15 KB) and embed as Vorbis METADATA_BLOCK_PICTURE.
            cover_bytes: bytes | None = None
            thumbs = list(Path(td).glob("*.jpg")) + list(Path(td).glob("*.jpeg")) + list(Path(td).glob("*.png"))
            if thumbs:
                small_jpg = Path(td) / "cover500.jpg"
                cr = subprocess.run(
                    ["ffmpeg", "-y", "-v", "error", "-i", str(thumbs[0]),
                     "-vf", "scale='min(500,iw)':'min(500,ih)':force_original_aspect_ratio=decrease",
                     "-q:v", "4", str(small_jpg)],
                    capture_output=True, text=True, timeout=20,
                )
                if cr.returncode == 0 and small_jpg.exists() and small_jpg.stat().st_size > 1000:
                    cover_bytes = small_jpg.read_bytes()
            tagged = Path(td) / "tagged.ogg"
            if rewrite_ogg_tags(src, tagged, artist, title, url, cover_bytes) and tagged.exists() and tagged.stat().st_size > 10_000:
                ok2, dur2, br2 = ffprobe_ok(tagged)
                use_file = tagged if ok2 else src
                if ok2:
                    dur, br = dur2, br2
            else:
                use_file = src
            shutil.move(str(use_file), str(final_path))
            size_mb = final_path.stat().st_size / (1024 * 1024)
            return final_path, dur, f"{dur:.1f}s {br // 1000}kbps {size_mb:.1f}MB"

        # Enforce clean ID3v2.3 title/artist/comment while keeping cover art intact for MP3.
        tagged = Path(td) / "tagged.mp3"
        tag_cmd = [
            "ffmpeg", "-y", "-v", "error", "-i", str(src),
            "-map", "0", "-c", "copy", "-id3v2_version", "3",
        ]
        if title:
            tag_cmd += ["-metadata", f"title={title}"]
        if artist:
            tag_cmd += ["-metadata", f"artist={artist}"]
        tag_cmd += ["-metadata", f"comment=Source: {url}", str(tagged)]
        tr = subprocess.run(tag_cmd, capture_output=True, text=True, timeout=30)
        use_file = tagged if (tr.returncode == 0 and tagged.exists() and tagged.stat().st_size > 10_000) else src
        shutil.move(str(use_file), str(final_path))
        size_mb = final_path.stat().st_size / (1024 * 1024)
        return final_path, dur, f"{dur:.1f}s {br // 1000}kbps {size_mb:.1f}MB"


def process_track(item: dict, lib_dir: Path, target_dir: Path, existing: dict[str, Path], quality: str, fmt: str, env: dict, fetch_lyrics: bool) -> dict:
    artist = item["artist"]
    title = item["title"]
    query = item["query"]
    target_sec = item["target_sec"]
    label = query or item["url"] or "unknown"

    dedupe_key = norm(f"{artist} {title}") if (artist or title) else ""
    if dedupe_key and dedupe_key in existing:
        return {"status": "SKIP", "label": label, "path": str(existing[dedupe_key]), "dur": 0.0, "detail": "already owned"}

    stem_name = safe_filename(f"{artist} - {title}" if (artist and title) else label)
    dest_stem = target_dir / stem_name
    for ext in (".ogg", ".mp3", ".flac", ".m4a"):
        if dest_stem.with_suffix(ext).exists():
            return {"status": "SKIP", "label": label, "path": str(dest_stem.with_suffix(ext)), "dur": 0.0, "detail": "file exists"}

    # Try sources lazily: direct URL -> YouTube official audio -> YouTube broad -> SoundCloud fallback.
    search_tiers = (
        [("direct", None)]
        if item["url"]
        else [
            ("youtube", f"ytsearch5:{query} official audio"),
            ("youtube", f"ytsearch5:{query}"),
            ("soundcloud", f"scsearch3:{query}"),
        ]
    )

    seen_urls: set[str] = set()
    errors: list[str] = []
    for source, spec in search_tiers:
        if source == "direct":
            tier_urls = [item["url"]]
        else:
            found = search_ytdlp(spec, env)
            if not found:
                continue
            scored = sorted(
                found,
                key=lambda c: score_candidate(c, artist, title, target_sec),
                reverse=True,
            )
            tier_urls = []
            for c in scored[:2]:
                u = c.get("_resolved_url")
                if u and u not in seen_urls and score_candidate(c, artist, title, target_sec) > -60:
                    seen_urls.add(u)
                    tier_urls.append(u)

        for url in tier_urls:
            path, dur, detail = download_url(url, dest_stem, artist, title, quality, fmt, env)
            if path:
                lrc_status = "off"
                if fetch_lyrics and artist and title:
                    lrc_status = fetch_lrclib(artist, title, env, path.with_suffix(".lrc"))
                return {
                    "status": "OK",
                    "label": label,
                    "path": str(path),
                    "dur": dur,
                    "source": source,
                    "url": url,
                    "detail": f"{source} | {detail} | lrc={lrc_status}",
                }
            errors.append(f"{source}: {detail}")

    if not errors:
        return {"status": "FAIL", "label": label, "path": "", "dur": 0.0, "detail": "no matching candidates found"}
    return {"status": "FAIL", "label": label, "path": "", "dur": 0.0, "detail": " ; ".join(errors[:3])}


def write_m3u(lib_dir: Path, playlist_name: str, items: list[dict], results: list[dict]) -> Path | None:
    pl_dir = lib_dir / "playlists" / safe_filename(playlist_name)
    pl_dir.mkdir(parents=True, exist_ok=True)
    m3u_path = pl_dir / f"{safe_filename(playlist_name)}.m3u"

    # Merge with existing valid entries so partial/--track runs never wipe the playlist.
    entries: list[tuple[str, str]] = []
    seen_rel: set[str] = set()
    if m3u_path.exists():
        pending_extinf: str | None = None
        for ln in m3u_path.read_text(encoding="utf-8", errors="replace").splitlines():
            s = ln.strip()
            if not s or s == "#EXTM3U":
                continue
            if s.startswith("#EXTINF:"):
                pending_extinf = s
                continue
            if not s.startswith("#"):
                cand = Path(s) if os.path.isabs(s) else (pl_dir / s)
                if cand.exists() and s not in seen_rel:
                    seen_rel.add(s)
                    entries.append((pending_extinf or f"#EXTINF:-1,{cand.stem}", s))
                pending_extinf = None

    for item, res in zip(items, results):
        if res["status"] not in ("OK", "SKIP") or not res.get("path"):
            continue
        p = Path(res["path"])
        if not p.exists():
            continue
        try:
            rel = os.path.relpath(p, start=pl_dir)
        except ValueError:
            rel = str(p)
        if rel in seen_rel:
            continue
        dur = float(res.get("dur") or 0.0)
        if dur <= 0.0:
            ok, probed_dur, _ = ffprobe_ok(p)
            dur = probed_dur if ok else float(item.get("target_sec") or 0.0)
        secs = int(round(dur)) if dur > 0.0 else -1
        seen_rel.add(rel)
        entries.append((f"#EXTINF:{secs},{res['label']}", rel))

    if not entries:
        return None
    lines = ["#EXTM3U"]
    for extinf, rel in entries:
        lines.append(extinf)
        lines.append(rel)
    m3u_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return m3u_path


def main() -> int:
    ap = argparse.ArgumentParser(description="Fast parallel batch downloader for antify")
    ap.add_argument("--file", help="Path to playlist text file (one track per line)")
    ap.add_argument("--track", action="append", default=[], help="Track query 'Artist - Title' or direct URL")
    ap.add_argument("--playlist", help="Playlist folder name under library/playlists/")
    ap.add_argument("--library", help="Override library directory (default: $ANTIFY_LIBRARY_DIR or agent-workspace/library)")
    ap.add_argument("--workers", type=int, default=4, help="Parallel downloads (default: 4)")
    ap.add_argument("--format", choices=["ogg", "mp3"], default="ogg", help="Audio format (default: ogg — pure-Blood Vorbis, ~52%% smaller than 256k MP3)")
    ap.add_argument("--bitrate", default="4", help="VBR quality 0-9 (default: 4 — Vorbis ~124k / MP3 ~160k) or CBR like 256K")
    ap.add_argument("--limit", type=int, default=0, help="Only download first N tracks (0 = all)")
    ap.add_argument("--no-lyrics", action="store_true", help="Skip LRCLIB lyrics lookup")
    args = ap.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    lib_default = repo_root / "agent-workspace" / "library"
    if not lib_default.parent.exists():
        lib_default = repo_root.parent.parent / "agent-workspace" / "library"
    lib_dir = Path(args.library or os.environ.get("ANTIFY_LIBRARY_DIR") or lib_default).resolve()
    lib_dir.mkdir(parents=True, exist_ok=True)

    target_dir = (lib_dir / "playlists" / safe_filename(args.playlist)) if args.playlist else (lib_dir / "downloads")
    target_dir.mkdir(parents=True, exist_ok=True)

    raw_items: list[dict] = []
    if args.file:
        fp = Path(args.file)
        if not fp.exists():
            print(f"antify-dl: error: file not found: {fp}", file=sys.stderr)
            return 2
        for line in fp.read_text(encoding="utf-8", errors="replace").splitlines():
            t = parse_track_line(line)
            if t:
                raw_items.append(t)
    for t_raw in args.track:
        t = parse_track_line(t_raw)
        if t:
            raw_items.append(t)

    # Dedupe identical lines before spawning workers to avoid race conditions on final_path.
    items: list[dict] = []
    seen_keys: set[str] = set()
    for t in raw_items:
        k = norm(f"{t['artist']} {t['title']}") if (t["artist"] or t["title"]) else (t["url"] or "")
        if k and k in seen_keys:
            continue
        if k:
            seen_keys.add(k)
        items.append(t)

    if not items:
        print("antify-dl: error: no tracks provided (use --file or --track)", file=sys.stderr)
        return 2
    if args.limit > 0:
        items = items[: args.limit]

    env = build_env()
    proxy = redact_proxy(get_http_proxy(env) or env.get("ALL_PROXY", ""))
    print(f"antify-dl: {len(items)} track(s) -> {target_dir} (fmt={args.format}, q={args.bitrate}, workers={args.workers}, proxy={proxy})", flush=True)

    existing = index_library(lib_dir)
    results: list[dict | None] = [None] * len(items)
    tmp_dir = target_dir / ".tmp"
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as ex:
            futs = {
                ex.submit(process_track, item, lib_dir, target_dir, existing, args.bitrate, args.format, env, not args.no_lyrics): idx
                for idx, item in enumerate(items)
            }
            for fut in concurrent.futures.as_completed(futs):
                idx = futs[fut]
                try:
                    res = fut.result()
                except Exception as exc:
                    res = {"status": "FAIL", "label": items[idx]["query"], "path": "", "dur": 0.0, "detail": str(exc)}
                results[idx] = res
                print(f"[{res['status']}] {idx + 1}/{len(items)} {res['label']} — {res.get('detail', '')}", flush=True)
    finally:
        if tmp_dir.exists():
            shutil.rmtree(tmp_dir, ignore_errors=True)

    final_results = [r for r in results if r is not None]
    ok_n = sum(1 for r in final_results if r["status"] == "OK")
    skip_n = sum(1 for r in final_results if r["status"] == "SKIP")
    fail_n = sum(1 for r in final_results if r["status"] == "FAIL")

    if args.playlist:
        m3u = write_m3u(lib_dir, args.playlist, items, final_results)
        if m3u:
            print(f"antify-dl: wrote playlist {m3u}", flush=True)

    print(f"antify-dl: summary: OK={ok_n} SKIP={skip_n} FAIL={fail_n}", flush=True)
    return 0 if (ok_n > 0 or skip_n > 0) else 1


if __name__ == "__main__":
    raise SystemExit(main())
