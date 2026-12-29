# Vendored Skill: `rachittshah/spotify-llm-mcp` (`skill/spotify-dj`)

- **Source URL:** https://github.com/rachittshah/spotify-llm-mcp (`skill/spotify-dj/`)
- **Commit:** `0a5224517efd29cc287c5f25cb98f5996aecf261` (2026-08-29)
- **Date fetched:** 2026-12-28
- **License:** MIT — `Copyright (c) 2026 Rachitt Shah` (verbatim repo `LICENSE` included in this folder)
- **Integrity:** `skill/spotify-dj/SKILL.md` vendored **whole**, unmodified (Python MCP server in the upstream repo is not vendored because `antify` runs local files only).

## Parts Used in `antify` (Local Flow)

- **Core recommendation workflow:** study existing playlist/library tracks (genres, artists, era, energy, mood), propose up to ~20 real, specific fitting tracks **not already present** (as `{title, artist}` candidates), resolve/verify against real metadata, and transparently report **added/found vs unresolved**.
- **Vibe playlist & "more like this" ideation patterns.**
- **Rule:** never invent track IDs or pretend unresolved tracks succeeded; always surface unresolved picks clearly.

## Parts Dormant / Optional in `antify`

- **Spotify MCP / `spotify_player` / Spotify Premium:** `spotify-llm-mcp` server tools (`now_playing`, `control`, `play`, `resolve_tracks`, `create_playlist_from_tracks`, etc.) and Spotify Premium prerequisites are **dormant/optional**. In `antify`, resolution uses MusicBrainz + `yt-dlp` metadata matching (per `AGENTS.md`), and playlist creation writes local folders + `.m3u` files inside `$ANTIFY_LIBRARY_DIR`.
