# Secondary DJ & Taste Skills (`agent-workspace/skills/`)

These are **secondary** skills consulted by `antify`'s primary DJ law
(`../SKILL.md` and `../AGENTS.md`). Every vendored skill is copied **whole**
with its verbatim upstream `LICENSE` and a `VENDORED.md` recording source URL,
commit hash, fetch date, and used vs. dormant parts.

## Vendored Skills

| Directory | Upstream | Commit | License | Role in `antify` |
| --- | --- | --- | --- | --- |
| `true-taste-playlists/` | [Chetoxs/true-taste-playlists](https://github.com/Chetoxs/true-taste-playlists) | `975ed576` (2026-12-13) | MIT (`Chetoxs`) | Primary taste learning, job playlist rules, feedback loop, MusicBrainz sideways discovery (`scripts/sideways.py`). Spotify connector parts dormant. |
| `robertdhawley-spotify-dj/` | [robertdhawley-si/spotify-dj](https://github.com/robertdhawley-si/spotify-dj) (`skills/spotify-dj/`) | `46b592bf` (2026-12-21) | MIT (`RUD Capital LLC`) | Mood/genre sorting, DJ set pacing arcs (`opener -> build -> peak -> cooldown`), guardrails. Spotify MCP API parts dormant. |
| `rachittshah-spotify-dj/` | [rachittshah/spotify-llm-mcp](https://github.com/rachittshah/spotify-llm-mcp) (`skill/spotify-dj/`) | `0a522451` (2026-08-29) | MIT (`Rachitt Shah`) | LLM recommendation workflow (propose ~20 real tracks not already present, surface unresolved picks). `spotify-llm-mcp` / Premium parts dormant. |

## Evaluated and NOT Vendored (Reference Only)

| Upstream | Commit Checked | License | Why Not Vendored |
| --- | --- | --- | --- |
| [dougsparling/spdj](https://github.com/dougsparling/spdj) | `8897f33d` (2026-10-15) | **No license found** (no `LICENSE` file; no license mention in `README.md` or source) | Default copyright = all rights reserved. Cannot vendor without permission. Referenced only for its session feedback insight (early skips under ~30 s are stronger negative signals than late skips; avoid same artist back-to-back unless asked). |
| [MiniMax-AI/skills](https://github.com/MiniMax-AI/skills) (`skills/minimax-music-playlist/`) | `02853d88` (2026-11-10) | MIT (`MiniMax`) | `SKILL.md` is tightly coupled to MiniMax's cloud `mmx` AI music/image generation workflow (`mmx music generate`, `mmx image generate`, `~/Music/minimax-gen/`), and its helper `data/artist_genre_map.json` is 3.1 MB of bulk static JSON. Not cleanly separable without gutting the skill; MusicBrainz lookup in `true-taste-playlists` already covers artist genre/relation discovery without bloating the repo. |
