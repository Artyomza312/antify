# Referenced / Skipped External Skills (Not Vendored)

This file records candidate repositories reviewed on `2026-12-28` that were **intentionally NOT vendored** into `agent-workspace/skills/`.

## 1. `dougsparling/spdj` — Reference Only (No Licence)

- **URL:** https://github.com/dougsparling/spdj
- **Commit inspected:** `8897f33d55bacdb865eca62e7e2ef4edb0adc841` (`2026-10-15 13:29:57 +0800`)
- **Licence check:** **No `LICENSE` / `COPYING` file** and no licence notice found in `README.md`, `go.mod`, or Go source files. Under copyright law, all rights remain reserved by default.
- **Decision:** **NOT vendored.** Zero code or files copied.
- **Ideas noted (conceptual reference only):**
  - Treating early skips (<30 s) as a stronger negative signal than late skips, and treating full playthroughs as mild approval rather than enthusiasm.
  - Keeping a brief DJ flavour note when introducing each track ("who it is, where it comes from, and why it fits or turns the set").
  - Avoiding the same artist twice in a row unless asked.

## 2. `MiniMax-AI/skills` → `skills/minimax-music-playlist` — Skipped (Not Cleanly Separable)

- **URL:** https://github.com/MiniMax-AI/skills (subpath `skills/minimax-music-playlist/`)
- **Commit inspected:** `02853d885acb1abc157477ce00c4d98a8ed14a71` (`2026-11-10 23:35:16 +0800`)
- **Licence check:** **MIT** (`Copyright (c) 2026 MiniMax`).
- **Decision:** **SKIPPED.** Not vendored.
- **Reason:** Its workflow is tightly coupled to MiniMax's proprietary `mmx` CLI AI music/image generation pipeline (`mmx auth login --api-key`, `mmx music generate`, `mmx image generate`, Apple Music `osascript`, Spotify ZIP data exports, and a generated-song `playlist.json` format), and its `data/artist_genre_map.json` is a 3.1 MB pre-mapped blob built for that pipeline. By contrast, `Chetoxs/true-taste-playlists` provides a cleaner, smaller, local-first taste profile, feedback loop, and MusicBrainz sideways discovery without proprietary generation dependencies or a 3.1 MB static JSON blob.
