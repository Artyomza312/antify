# antify

![Platform](https://img.shields.io/badge/platform-Linux-06b6d4?style=flat-square)
![Language](https://img.shields.io/badge/written%20in-Blood%200.0.23-22d3ee?style=flat-square)
![RAM](https://img.shields.io/badge/memory-~36%20MB%20RSS-0891b2?style=flat-square)
![Status](https://img.shields.io/badge/status-early%20development-f59e0b?style=flat-square)
![License](https://img.shields.io/badge/license-MIT-94a3b8?style=flat-square)

> **🚧 Early Development:** antify is just getting started and is actively being built.
> Things are evolving quickly — expect rough edges, frequent updates, and breaking changes.

**antify** is an ultra-lightweight Linux music player (~**36 MB RSS**, ~**30 MB PSS** idle) built on top of **[awesamarth/bloodify](https://github.com/awesamarth/bloodify)** (MIT) and my own **Linux port** of it. On top of that foundation, antify connects effortlessly to the **Antigravity CLI (`agy`)** so you can ask an AI agent right inside your player to discover music, curate playlists tailored to your taste and play counts, download compact tagged audio with covers and lyrics, and play everything instantly offline.

---

## One-Command Install (Linux — Prebuilt Binary)

No compiler required! Installs the latest prebuilt release binary, desktop entry, and icon:

```bash
curl -fsSL https://raw.githubusercontent.com/Artyomza312/antify/main/install.sh | bash
```

Then just launch:

```bash
antify
```

### AppImage

Download **`Antify-x86_64.AppImage`** from [GitHub Releases](https://github.com/Artyomza312/antify/releases/latest), make it executable, and run it:

```bash
chmod +x Antify-x86_64.AppImage
./Antify-x86_64.AppImage
```

### Build From Source

```bash
curl -fsSL https://raw.githubusercontent.com/Artyomza312/antify/main/install.sh | bash -s -- --from-source
```

Or clone and run `./install.sh --from-source`.

### Prerequisites

Install the Linux build dependencies for your distro:

- **Arch / Manjaro:**
  ```bash
  sudo pacman -S --needed git clang pkgconf pipewire glib2 harfbuzz curl python ffmpeg yt-dlp
  ```
- **Ubuntu / Debian:**
  ```bash
  sudo apt update && sudo apt install -y git clang pkg-config libpipewire-0.3-dev libglib2.0-dev libharfbuzz-dev curl python3 ffmpeg yt-dlp
  ```
- **Fedora:**
  ```bash
  sudo dnf install -y git clang pkgconf-pkg-config pipewire-devel glib2-devel harfbuzz-devel curl python3 ffmpeg yt-dlp
  ```

You also need the **Blood compiler** (`blood` 0.0.23+) on `PATH` (or in `~/.blood/bin`).

### Optional: Enable Ask AI & Downloads

Local playback works out of the box without any AI tools. To unlock the built-in **Ask AI** chat & auto-downloader:

1. Install **Antigravity CLI (`agy`)**, `yt-dlp`, and `ffmpeg`.
2. Sign in once:
   ```bash
   agy login
   ```
3. Open **Ask AI** in the sidebar and ask for a track, vibe, or playlist (in English or Persian!).

---

## Highlights

- **Built on Bloodify + Custom Linux Port:** Keeps Bloodify's native, zero-Electron speed and **~36.5 MB RSS (0.9% RAM)** footprint (`~30 MB PSS` measured on Arch Linux) with PipeWire audio and MPRIS2 integration.
- **Built-in Antigravity (`agy`) Agent Chat:**
  - Headless agent workspace (`agent-workspace/`) with structured taste memory (`taste/profile.md`, `taste/feedback.md`) and vendored MIT DJ skills.
  - **Live real-time progress** inside the chat UI via `agy --print --output-format stream-json` (`scripts/antify-stream.py`).
  - Automatic library rescan after downloads complete.
- **Compact Downloads, Native Pure-Blood Playback:**
  - Parallel batch downloader (`scripts/antify-dl.py`) fetches **OGG Vorbis (`-q:a 4`, 44.1 kHz stereo)** with embedded cover art, metadata tags, and synced `.lrc` lyrics (plus `.m3u` playlists).
  - Decoded natively in pure Blood (`vorbis.Decoder`) with **exact OGG granule binary-search seeking** (zero linear-interpolation overshoot).
- **Spotify-Inspired Comfort in LearnPad Slate Minimal Theme:**
  - Clean 3-zone bottom player bar with centered seek bar, always-visible timestamps, equalizer toggle, and zero clipping on smaller windows.
  - **Persistent local likes** (`file:` tracks saved in `state.json` and shown immediately in **Liked Songs** even offline / guest mode).
  - Native **`.m3u` / `.m3u8` playlists** in the sidebar with auto-scan of `agent-workspace/library` on first launch.
  - Subtle **PLAYS** count column on wide windows.
- **Ultra-Lightweight Play & Skip Tracking:**
  - Stores `plays`, `skips`, and `last_played_epoch` in a tiny, human/agent-readable TSV (`agent-workspace/taste/plays.tsv`, ~65–95 bytes per track — ~80 KB for 1,000 songs).
  - Counts real listening time (anti-scrub) and feeds straight back into `agy` when curating future playlists (favorites as anchors, fresh 0-play rotation, avoiding high-skip tracks).
- **Built-in Proxy / VPN Controls (In-App + Auto-Detect):**
  - Toggle proxy **On / Off** and change **Host** & **Port** (default `127.0.0.1:12334`) directly inside **Settings → Proxy / VPN** with live TCP reachability status (**Listening / Unreachable / Disabled / Invalid**).
  - Applies immediately across `librespot`/Spotify, cover fetches, Ask AI (`agy`), `scripts/antify-dl.py`, `yt-dlp`, and `curl` (`ALL_PROXY=socks5h://` for remote DNS; credentials are never logged).
  - Also supports `ANTIFY_PROXY_URL` / `ANTIFY_PROXY_PORT` env overrides.
- **English Default + Full Persian Support:**
  - English is the default UI language, with an optional `English / فارسی` toggle in Settings.
  - Ships OFL **Arad** font + a self-contained UAX #9 HarfBuzz BiDi run-splitting interposer (`app/bloodify/linux/bidi_hb.c`) so mixed Persian + English text renders naturally.

---

## Architecture

```text
+--------------------+     std.sys.Process     +------------------------+
|  antify Player UI  | ----------------------> | scripts/antify-ask.sh  |
|  ("Ask AI" page)   |  live stream-json poll  | scripts/antify-stream.py
+--------------------+                         +-----------+------------+
          ^                                                |
          | live steps + News.ChatReply                    | cd agent-workspace/
          | + auto library & .m3u rescan                   v
+---------+----------+                         +------------------------+
|  Local Library &   |                         |   Antigravity (`agy`)  |
|  Play Tracker      | <---------------------- |   --print (headless)   |
|  (plays.tsv + .m3u)|   reads taste/plays.tsv +-----------+------------+
+--------------------+                                     |
                                                           v
                                               +------------------------+
                                               | scripts/antify-dl.py   |
                                               | yt-dlp + ffmpeg +      |
                                               | LRCLIB + cover art     |
                                               +------------------------+
```

### Key Paths

| Component | Path | Purpose |
| --- | --- | --- |
| One-command installer | `install.sh` | Checks deps, builds release bundle, links `antify` & desktop entry |
| Linux build script | `app/bloodify/build-linux.sh` | Builds `out/antify-linux/antify` and syncs fonts & scripts |
| Player & OGG seek | `app/bloodify/player.blood` | Pure-Blood `vorbis.Decoder` + granule binary-search seeking |
| Play/skip counter | `app/bloodify/plays.blood` | Atomic TSV persistence to `agent-workspace/taste/plays.tsv` |
| Ask AI worker & UI | `app/bloodify/chat.blood`, `app/bloodify/draw/chat.blood` | Async bridge, live step card, composer |
| BiDi interposer | `app/bloodify/linux/bidi_hb.c` | UAX #9 mixed Persian + English shaping with zero-alloc ASCII fast path |
| Ask AI bridge | `scripts/antify-ask.sh`, `scripts/antify-stream.py` | Proxy setup, session tracking, live NDJSON streaming |
| Batch downloader | `scripts/antify-dl.py` | Parallel OGG Vorbis downloader with embedded covers, tags & `.lrc` |
| Agent workspace | `agent-workspace/` | `AGENTS.md`, `SKILL.md`, `taste/plays.tsv`, vendored MIT skills |

---

## Testing Memory Usage

```bash
ps -C antify -o pid,rss,pcpu,pmem,comm
```

Or for accurate proportional memory (`PSS`):

```bash
grep -E "^(Rss|Pss|Private_Dirty):" /proc/$(pgrep -x antify)/smaps_rollup
```

---

## Roadmap (Early Development)

- [x] Linux port (PipeWire, MPRIS2, file decoding, auto-proxy)
- [x] Antigravity (`agy`) Ask AI chat with live `stream-json` progress
- [x] Parallel compact OGG Vorbis downloads with covers & `.lrc` lyrics
- [x] Spotify-inspired player bar, sidebar search, `.m3u` playlists, local likes
- [x] Exact OGG granule binary-search seeking
- [x] Lightweight play/skip count tracking integrated with AI curation
- [x] One-command Linux installer (`install.sh`)
- [x] Prebuilt Linux release tarball & AppImage (`scripts/build-appimage.sh`)
- [x] In-app Proxy / VPN toggle, custom host/port & live reachability test
- [ ] Create & edit custom local playlists directly in the UI
- [ ] Multi-line RTL paragraph wrapping polish in `pkg/ui`
- [ ] Keyboard shortcut & drag-to-reorder polish for local queues
- [ ] Additional AI CLI backends beyond `agy`

---

## Attribution & License

- **Base project:** All credit for the original player, Blood-language `librespot` / `vorbis` / `sound` / `visuals` stack, and design goes to **[awesamarth/bloodify](https://github.com/awesamarth/bloodify)** (MIT License).
- **Linux port & antify:** Linux platform layer, Ask AI bridge, parallel OGG downloader, play-count tracking, local likes, Spotify-style UI polish, auto-proxy, and Persian/BiDi support by **[Artyomza312](https://github.com/Artyomza312/antify)**.
- **Font:** Arad font (SIL Open Font License — see `app/bloodify/fonts/Arad-OFL.txt`).
- **Vendored AI skills:** MIT-licensed skills under `agent-workspace/skills/` (each preserves its original `LICENSE` and `VENDORED.md`).

Released under the **MIT License** — see [LICENSE](LICENSE) and [NOTICE](NOTICE).
