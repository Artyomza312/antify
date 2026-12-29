# antify

**antify** is a lightweight Linux music player with a built-in **Ask AI** chat page.
It builds on the Linux port of [awesamarth/bloodify](https://github.com/awesamarth/bloodify)
(MIT License — see [LICENSE](LICENSE) and [NOTICE](NOTICE)), preserving its tiny
footprint (~16 MB RSS idle measured on Arch Linux) while adding a headless AI music
agent workflow powered in v1 by the **Antigravity CLI (`agy`)**.

> **Attribution:** All credit for the original Bloodify player, Blood-language
> librespot/vorbis/sound/visuals stack, and design goes to `awesamarth/bloodify`
> (MIT). This fork adds the Linux platform layer (upstream spike) and the antify
> agent chat, bridge, and agent workspace.

## Architecture

```text
+--------------------+     std.sys.Process     +-----------------------+
|  antify Player UI  | ----------------------> | scripts/antify-ask.sh |
|  ("Ask AI" page)   |  async background task  |  (session + env/proxy)|
+--------------------+                         +-----------+-----------+
          ^                                                |
          | News.ChatReply / News.ChatChecked              | cd agent-workspace/
          | + automatic folder rescan                      v
+---------+----------+                         +-----------------------+
|  Local Library     |                         |   Antigravity (`agy`) |
|  sound.read_folder | <---------------------- |   --print (headless)  |
|  ("On This Comp.") |   verified audio + tags +-----------+-----------+
+--------------------+   + cover + optional .lrc           |
                                                           v
                                               +-----------------------+
                                               | yt-dlp + ffmpeg       |
                                               | MusicBrainz / LRCLIB  |
                                               | SoundCloud / Bandcamp |
                                               | archive.org           |
                                               +-----------------------+
```

### Key Paths

| Component | Path | Purpose |
| --- | --- | --- |
| Player binary (Linux release) | `out/antify-linux/antify` | Built by `app/bloodify/build-linux.sh` |
| Desktop entry & icon | `packaging/antify.desktop`, `packaging/antify.png` | Validated with `desktop-file-validate` |
| Ask AI state & worker thread | `app/bloodify/chat.blood` | Pure-Blood async worker calling `scripts/antify-ask.sh` |
| Ask AI UI page | `app/bloodify/draw/chat.blood` | Sidebar entry "Ask AI" (`Ctrl+5` / Command Palette) |
| CLI bridge script | `scripts/antify-ask.sh` | Runs `agy --print --output-format text --dangerously-skip-permissions` |
| Agent instructions (primary DJ law) | `agent-workspace/AGENTS.md`, `agent-workspace/SKILL.md` | Routing, local-only rules, metadata-first downloads, verification, tagging, safety |
| Vendored secondary DJ/taste skills | `agent-workspace/skills/` + `.agents/skills.json` | 3 MIT skills vendored whole (2 skipped/referenced — see Skills Structure below) |
| User taste memory | `agent-workspace/taste/profile.md`, `taste/feedback.md`, `taste/playlists/` | User-editable preference memory & dated playlist sheets (`taste.md` is a pointer stub) |
| Library folder design | `agent-workspace/library/README.md` | Real user default `~/Music/antify`; box test uses `agent-workspace/library` |
| Hostile test report | `TEST-REPORT.md` | Full Phase 1/2 results, `ffprobe` audit, taste diff, failures, quota |

### What Is Real vs. Honest v1 Limits in the Chat UI

- **Real:** Spawns `scripts/antify-ask.sh` asynchronously on a background thread;
  passes user prompt and `--new` session flag; reports missing `agy`, auth errors,
  timeouts (5 min cap), and non-zero exit codes cleanly inside the UI without
  crashing; **Scan library** adds the library folder and runs `sound.read_folder`;
  successful replies auto-rescan already-configured folders.
- **Not yet streaming:** v1 uses `std.sys.Process.run_status`, which displays the
  full reply when `agy` finishes (no live token-by-token streaming yet). The UI
  states this explicitly.
- **No headless window proof:** Window layout and chat rendering cannot be visually
  verified on a headless box without Wayland/X11 + Vulkan + `wgpu-native` v29.

## Renames Applied vs. What Stayed

To avoid risky cross-package breakage during this spike:

- **Renamed to `antify`:**
  - Linux release binary & bundle: `out/antify-linux/antify`
  - Window title & welcome screen heading: `"Antify"`
  - Linux XDG data/cache dirs: `~/.local/share/antify`, `~/.cache/antify`
  - Desktop entry & icon: `packaging/antify.desktop`, `packaging/antify.png`
  - MPRIS2 identity, desktop entry, and D-Bus name: `org.mpris.MediaPlayer2.antify`
  - Single-instance lockfile: `antify.lock`
  - Diagnostic header & error prefix: `Antify, Linux (...)`, `antify: ...`
- **Kept as `bloodify` (internal/history):**
  - Blood package name (`name: "bloodify"`), directory `app/bloodify/`, namespace `bloodify`
  - C hook symbol prefix `bl_*`
  - Upstream `app/bloodify/mac/bloodify.m`, macOS paths, and original `packaging/bloodify.{desktop,png}`
  - Internal playlist URI prefixes (`bloodify:local`, `bloodify:liked`, etc.)
  - Upstream attribution URLs (`awesamarth/bloodify`) and `LICENSE`/`NOTICE`

## Skills Structure (Primary + Vendored Secondary)

`agent-workspace/` follows a **PRIMARY + SECONDARY** skill layout (configured via
`agent-workspace/.agents/skills.json`):

- **Primary skill (the antify DJ law):** `agent-workspace/AGENTS.md` + `agent-workspace/SKILL.md`.
  Enforces reading `taste/profile.md` & `taste/feedback.md` before recommending,
  updating them after stated taste/feedback, never presenting already-owned files
  as new, one-line pick reasons, **local files only (no Spotify Premium assumption)**,
  metadata-only Spotify links, and explicit routing to secondary skills and `AGENTS.md`
  §§1–11 download/safety rules.
- **Verified `agy` auto-loading behavior (probed on `agy 1.6.4`):**
  - `AGENTS.md` **is** auto-loaded in full (`<user_rules>`).
  - Secondary `SKILL.md` files under `skills/` are auto-discovered as **metadata only**
    (name, description, path) — their **bodies are NOT auto-loaded**. The agent must
    read them explicitly with tools, which worked reliably in all `brief2` and `brief3`
    runs without extra bridge prompt wiring.

### Vendored Secondary Skills (MIT Verified, Copied Whole)

Each folder includes verbatim upstream `LICENSE` and a `VENDORED.md` documenting
source URL, commit, fetch date, and used vs. dormant parts (details in
`agent-workspace/skills/README.md`):

| Directory | Upstream | Commit | License | Used / Dormant |
| --- | --- | --- | --- | --- |
| `skills/true-taste-playlists/` | `Chetoxs/true-taste-playlists` | `975ed576` | MIT | **Used:** taste learning, job rules, feedback loop, `templates/`, `scripts/sideways.py` (MusicBrainz). **Dormant:** Spotify connector (`references/spotify.md`). |
| `skills/robertdhawley-spotify-dj/` | `robertdhawley-si/spotify-dj` (`skills/spotify-dj/`) | `46b592bf` | MIT | **Used:** mood/genre sorting, `opener -> build -> peak -> cooldown` set arc, guardrails. **Dormant:** Spotify MCP Node server & API tools. |
| `skills/rachittshah-spotify-dj/` | `rachittshah/spotify-llm-mcp` (`skill/spotify-dj/`) | `0a522451` | MIT | **Used:** recommend ~20 real fitting tracks not already owned, surface resolved vs. unresolved. **Dormant:** `spotify-llm-mcp` / Premium tools. |

### Evaluated and NOT Vendored (`agent-workspace/skills/REFERENCES.md`)

- **`dougsparling/spdj`** (`8897f33d`): **No `LICENSE` file or licence notice** anywhere in the repo (all rights reserved) — reference notes only (early skips <30 s, avoid back-to-back same artist).
- **`MiniMax-AI/skills`** (`minimax-music-playlist`, `02853d88`, MIT): Tightly coupled to MiniMax cloud `mmx` music/image generation and ships a 3.1 MB static `artist_genre_map.json`; MusicBrainz lookup in `true-taste-playlists` covers discovery cleanly without bloat.

## Feature Status (The 11 Agent Ideas)

| # | Idea | Status | Where It Lives / Spike Evidence |
| --- | --- | --- | --- |
| 1 | Metadata-first matching (MusicBrainz / Spotify metadata only, candidate scoring, reject live/cover/sped-up/nightcore) | `implemented-in-skill` | `AGENTS.md` §2, `SKILL.md`. **Proven** in `brief1`/`brief2`/`brief3` (incl. `"onedam"` → `ONEDAM` disambiguation & MusicBrainz 503 → iTunes/Incompetech fallback). |
| 2 | Verify downloads (duration check, `fpcalc`/AcoustID if available, retry next candidate, report why) | `implemented-in-skill` | `AGENTS.md` §5. **Proven** across 5 library MP3s (`ffprobe` + full `ffmpeg -f null -` decode). `fpcalc` not installed on spike box. |
| 3 | Rich tags + embedded cover (`ffmpeg`) + lyrics from LRCLIB | `implemented-in-skill` | `AGENTS.md` §6. **Proven:** ID3v2.3 + JPEG cover on 5/5 MP3s; synced Persian `.lrc` written for both ONEDAM tracks; instrumental confirmed on `Heroic Age`/`Clean Soul`. |
| 4 | Dedupe by scanning library first (normalized artist/title + duration, SHA-256 hash) | `implemented-in-skill` | `AGENTS.md` §1. **Proven:** skipped already-owned `Heroic Age`/`Clean Soul`, reused `ONEDAM` & `Heroic Age` appropriately in Phase 2, handled live collision without overwriting. |
| 5 | Source fallback ladder (user link → YouTube official audio → SoundCloud/Bandcamp/archive.org) | `implemented-in-skill` | `AGENTS.md` §3. **Proven** under hostile test: YT bot check → SC official (2/10 downloaded, 3 DRM, 4 previews) → Archive.org (skipped unlicensed rips) → honest failure report. |
| 6 | Quality ladder (best audio ≤ cap, MP3 320, FLAC only if truly lossless, no fake FLAC) | `implemented-in-skill` | `AGENTS.md` §4. **Proven:** stream-copied native 256/320 kbps CC MP3s; flagged lossy AAC 96/160 kbps → MP3 160/192 kbps transcodes honestly (no fake FLAC). |
| 7 | Taste profile (`taste/profile.md` + `taste/feedback.md`: genres/artists/moods, liked/skipped, explicit/language, energy by job/time) | `implemented-in-skill` | `taste/profile.md`, `taste/feedback.md`, `skills/true-taste-playlists/`. **Proven:** kept Focus lyric-free & preserved cross-genre breadth on Night Drive & Workout (`TEST-REPORT.md`). |
| 8 | Playlists as folders + `.m3u`, import pasted Spotify/YouTube links with found/missing/uncertain report | `implemented-in-skill` / `roadmap` (native `.m3u` sidebar import) | `AGENTS.md` §9. **Proven:** 3 valid relative `.m3u` playlists + 6 `taste/playlists/*.txt` sheets written. Player currently scans audio folders into "On This Computer". |
| 9 | Queue prefetch only when asked for a session (respect quota, batch, cache) | `implemented-in-skill` | `AGENTS.md` §11. *(Specified in skill; not yet exercised in a dedicated prefetch test.)* |
| 10 | Chapter splitting of long mixes when asked | `implemented-in-skill` | `AGENTS.md` §8. *(Specified in skill; not yet exercised in a dedicated mix-split test.)* |
| 11 | `loudnorm` off by default (never overwrite original) + safety gates (>20 tracks / >500 MB, no deletes, library-only, proxy env, honest failures) | `implemented-in-skill` + `implemented-in-code` (chat timeout/error/sandbox path env) | `AGENTS.md` §7 & Safety Rules; `scripts/antify-ask.sh` passes proxy env & `ANTIFY_LIBRARY_DIR`. **Proven:** `loudnorm` stayed off; zero overwrites/bypasses. |

Other `implemented-in-code` pieces:
- `Ask AI` sidebar entry, chat view, `Ctrl+5` / palette shortcut, async worker thread, missing-agy/auth error banner, New chat (`--new`), Scan library button.
- `scripts/antify-ask.sh` bridge with `--check`, `--dry-run`, `--new`, session marker handling, and exit codes.
- Automatic local library rescan after successful AI replies (when folders are configured).

Other `roadmap` items:
- Live streaming output in the chat pane (using `--output-format stream-json` + streaming stdout pipe instead of `run_status`).
- Exact per-workspace conversation ID tracking (`--conversation <id>` captured from JSON output) instead of global `--continue`, plus a workspace lockfile in `scripts/antify-ask.sh` to prevent concurrent-run collisions.
- Native `.m3u` playlist import as first-class sidebar playlists.
- Multiple agent CLI backends (Codex, Claude Code) behind the same bridge interface.
- Optional Spotify metadata-only playlist parser helper script to save agent tokens.

## Limits

- **Agent CLI required:** The user must install and authenticate an agent CLI (`agy` in v1). antify does not bundle credentials or call LLM APIs directly.
- **Quota:** Every prompt consumes the user's `agy` quota (e.g., 5-hour / weekly limits). Hostile test + `brief2` proofs consumed several percent of 5-hour quota (`TEST-REPORT.md`).
- **YouTube bot checks (unauthenticated headless):** Commercial searches on `yt-dlp` without user cookies/auth hit `Sign in to confirm you're not a bot`. antify does **not** bypass bot checks.
- **SoundCloud DRM & Go+ previews:** Major-label official SoundCloud uploads frequently return `This video is DRM protected` or 30.0 s previews only. Unlicensed Archive.org rips are skipped.
- **Proxy for YouTube in Iran:** YouTube/yt-dlp access behind filtering requires `HTTPS_PROXY` / `HTTP_PROXY` / `ALL_PROXY` (honored by `scripts/antify-ask.sh`, `yt-dlp`, `curl`, and `libcurl`).
- **Audio quality cap from lossy sources:** YouTube (~128–160 kbps Opus/AAC) and SoundCloud AAC (96–160 kbps in the hostile test) are lossy. Transcoding to MP3 160–320 kbps improves compatibility, not fidelity; true FLAC only comes from lossless sources (never fake FLAC).
- **MusicBrainz availability:** MusicBrainz can return transient `HTTP 503` under load (observed throughout `brief2`/`brief3`); the skill falls back to official artist catalogs, iTunes Search API, and LRCLIB.
- **Catalog explicitness:** iTunes Search API hits for explicit hip-hop tracks often return `cleaned` edits; explicit versions require checking another metadata/source.
- **Optional fingerprinting:** `fpcalc` (Chromaprint/AcoustID) is optional and not installed on the spike test box.
- **Session & concurrency caveat:** `agy --continue` resumes the user's most recent `agy` conversation globally if they also run `agy` in other folders, and `scripts/antify-ask.sh` does not yet lock `agent-workspace/` against simultaneous runs.
- **Skill body loading:** `agy` auto-loads `AGENTS.md` in full, but only loads metadata (not bodies) for secondary `SKILL.md` files; the primary prompt routes the agent to read them explicitly.
- **Headless rendering caveat:** Desktop window opening, Vulkan/`wgpu-native`, and chat page rendering cannot be verified visually on a headless box.
- **Unofficial Spotify client:** Upstream Bloodify's Spotify connection is unofficial; local files work without a Spotify account.

## Open Decisions for Abi

1. **Final name:** Keep `antify` (or pick a different brand name/icon)?
2. **Repository & distribution:** Separate public repo / fork name, release artifacts (AppImage / AUR PKGBUILD / tarball)?
3. **Licence:** Keep MIT (matching upstream `awesamarth/bloodify`), or choose another licence for antify-specific code/skills?
4. **Next agent CLI backends:** Which order to support after `agy` — Codex CLI, Claude Code, Gemini CLI, local Ollama/llama.cpp?
5. **Default user library location:** Confirm `~/Music/antify` vs. XDG music folder detection (`xdg-user-dir MUSIC`).
6. **Live streaming priority:** Worth adding a small C pipe hook in `bloodify.c` for real-time stdout streaming, or wait for Blood `std.sys.Process` streaming?

## Install & test on Arch Linux (laptop)

Prerequisites: Blood 0.0.23 (`~/.blood/bin` on PATH), wgpu-native v29 in
`/usr/local` (headers + `lib/libwgpu_native.so`), clang, git, yt-dlp, ffmpeg,
and the Antigravity CLI (`agy`) signed in (`agy login --status`).
Arch packages: `sudo pacman -S --needed clang git wayland libxkbcommon libxcb freetype2 harfbuzz fontconfig vulkan-icd-loader yt-dlp ffmpeg`
On clang 23 the build already routes through `scripts/clang-linux.sh`, which
re-enables GNU inline asm (`-fgnu-inline-asm`) that Blood disables.
If you are behind a proxy, export `HTTPS_PROXY`/`HTTP_PROXY`/`ALL_PROXY`
(e.g. your local SOCKS5) before running; the Ask AI bridge passes them through.

```bash
git clone https://github.com/Artyomza312/antify.git ~/antify
cd ~/antify
bash app/bloodify/build-linux.sh
./out/antify-linux/antify
```

Ask AI needs `agy` on PATH and signed in; without it the player still runs
and the chat page reports the missing CLI. Downloaded songs land in
`agent-workspace/library/` (gitignored, never committed).
