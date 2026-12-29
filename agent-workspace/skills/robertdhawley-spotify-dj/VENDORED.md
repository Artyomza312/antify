# Vendored Skill: `robertdhawley-si/spotify-dj`

- **Source URL:** https://github.com/robertdhawley-si/spotify-dj (`skills/spotify-dj/`)
- **Commit:** `46b592bf14d5ea03e7681e0fe5ca7d34025c90c4` (2026-12-21)
- **Date fetched:** 2026-12-28
- **License:** MIT — `Copyright (c) 2026 RUD Capital LLC` (verbatim repo `LICENSE` included in this folder)
- **Integrity:** `skills/spotify-dj/SKILL.md` vendored **whole**, unmodified (MCP Node server code in the upstream repo is not vendored because `antify` runs local files only).

## Parts Used in `antify` (Local Flow)

- **Mood & genre sorting and custom DJ set arc:** grouping tracks cleanly by mood, genre, or tempo flow (`opener -> build -> peak -> cooldown`).
- **Concise DJ response style:** short, upbeat framing of the vibe and opener without dumping noise.
- **Guardrails:** no destructive playlist/library deletions, never print/log credentials, never blast unexpected audio output.

## Parts Dormant / Optional in `antify`

- **Spotify MCP server & Spotify API tools:** All `spotify_*` MCP tools (`spotify_list_devices`, `spotify_play`, `spotify_get_liked_songs`, `spotify_create_playlist`, etc.), device nicknames, home-speaker flags, and `SPOTIFY_CLIENT_ID` / `SPOTIFY_CLIENT_SECRET` / `SPOTIFY_REFRESH_TOKEN` flows are **dormant/optional** in `antify`'s local-file workflow.
- **Spotify Premium requirement:** Not assumed by `antify`.
