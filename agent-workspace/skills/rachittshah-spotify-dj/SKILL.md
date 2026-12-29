---
name: spotify-dj
description: Control Spotify and build LLM-reasoned playlists from the terminal — play/pause/skip/volume, recommend music in the vibe of a playlist, generate mood playlists, and summarize taste. Use when the user wants to control Spotify, get music recommendations, or build/curate playlists. Requires the spotify-llm-mcp MCP server (wraps spotify_player) to be connected.
---

# Spotify DJ

Drive Spotify through the **spotify-llm-mcp** server's tools. You are the recommendation engine: Spotify removed its recommendation API, so recommendations come from **your own music knowledge**, resolved to real tracks by the server.

## Prerequisites (tell the user if missing)

- `spotify_player` installed, authenticated once, running as an active device.
- **Spotify Premium** (required for playback control).
- The `spotify-llm-mcp` MCP server connected (tools appear as `now_playing`, `control`, `create_playlist_from_tracks`, …). If they're absent: `claude mcp add spotify-llm -- spotify-llm-mcp`.

## Tools at a glance

| Intent | Tool |
|--------|------|
| What's playing | `now_playing()` |
| Play/pause/skip/volume/seek/shuffle/repeat | `control(action, value?)` |
| Play a song by description | `play(query)` |
| Play a playlist | `play_playlist(playlist_id, shuffle?)` |
| Search | `search(query, limit?)` |
| Devices | `list_devices()` / `switch_device(name)` |
| Read playlists | `list_playlists()` / `get_playlist_tracks(name_or_id)` |
| Taste | `taste_profile()` |
| Turn song names into tracks | `resolve_tracks([{title, artist}])` |
| Build a playlist from your picks | `create_playlist_from_tracks(name, tracks, description?, public?)` |
| Extend a playlist | `append_to_playlist(playlist_id, tracks)` |

`control` actions: `play, pause, play_pause, next, previous, shuffle, repeat, volume` (0–100), `seek` (ms).

## Core recsys workflow (playlist-based)

When the user says "recommend music like my <playlist>" / "extend <playlist>":

1. `get_playlist_tracks("<playlist>")` — read the actual tracks.
2. Study them: genres, artists, era, energy, mood.
3. From your knowledge, propose **~20** songs that fit the same vibe and are **not already present**, as `[{title, artist}, …]`. Prefer specific, real tracks.
4. `create_playlist_from_tracks(name="<playlist> — extended", tracks=[…])`.
5. Report **added** vs **unresolved** (the server tells you which it couldn't find). Offer to `play_playlist(playlist_id)`.

## Other features

- **Vibe playlist** — "make me a playlist for late-night coding": invent ~20 fitting tracks → `create_playlist_from_tracks`.
- **More like this** — `now_playing()` → propose ~15 similar tracks → build & offer to play.
- **My taste** — `taste_profile()` + `list_playlists()` → a short, insightful summary.
- **Natural-language control** — "turn it down a bit" → `control("volume", 45)`; "skip this" → `control("next")`.

## Rules

- Never invent a Spotify track id. Propose `{title, artist}` and let the server resolve them.
- Always surface **unresolved** picks so the user knows what was skipped.
- Confirm before creating public playlists (`public=true`) — default private.
- If a tool returns `{"error": ...}` mentioning no device/auth, tell the user to start `spotify_player` and ensure a device is active.
