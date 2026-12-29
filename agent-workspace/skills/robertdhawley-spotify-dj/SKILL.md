---
name: "Spotify DJ"
description: "Use when the user asks to play, pause, skip, queue, swap playlists, sort music by mood or genre, build custom DJ sets, or control Spotify across devices (including hands-free voice calls and device nicknames like \"car\")."
---
# Spotify DJ

Control Spotify playback, swap playlists on the fly, sort libraries by mood or genre, and build custom DJ sets tailored to the listener's taste.

## Tools (`spotify-dj` MCP server)
- **Devices & nicknames:** `spotify_list_devices`, `spotify_set_device_nickname`, `spotify_remove_device_nickname`
- **Playback:** `spotify_get_playback`, `spotify_play`, `spotify_pause`, `spotify_next`, `spotify_previous`, `spotify_add_to_queue`, `spotify_transfer_playback`
- **Taste & library:** `spotify_get_liked_songs`, `spotify_get_top_tracks`, `spotify_get_top_artists`, `spotify_get_recently_played`, `spotify_search` (limit max 10)
- **Playlists:** `spotify_list_playlists`, `spotify_get_playlist_tracks`, `spotify_create_playlist` (private by default), `spotify_add_tracks_to_playlist`, `spotify_reorder_playlist_tracks`

Every response uses domain shapes (`SpotifyDevice`, `PlaybackState`, `TrackSummary`, `ArtistSummary`, `PlaylistSummary`). Any `device` argument accepts a saved nickname (matched first), exact device name, or device ID. If a nicknamed device is not visible, ask the user to open Spotify on that device instead of guessing another device.

## Voice-call & hands-free DJ mode
When the user calls or asks hands-free to **"play something better"**, **"swap the playlist"**, or **"change the vibe"**:
1. Check `spotify_get_playback` (and `spotify_get_top_tracks` / `spotify_get_liked_songs` if you don't know their taste yet).
2. Immediately switch to a matching playlist or queue 3 to 5 tailored tracks that fit the requested energy, mood, or genre.
3. Keep spoken responses to 2 to 3 upbeat sentences: name the vibe and first track, skip reading long tracklists or URLs aloud, and end with one quick check-in (e.g., whether to keep that energy or pivot).

## Mood & genre sorting and custom DJ sets
When asked to sort music by mood, genre, or energy, or build a custom set (driving, workout, focus, late-night, chill):
1. Pull from `spotify_get_liked_songs`, `spotify_get_top_tracks`, `spotify_get_top_artists`, `spotify_get_recently_played`, and `spotify_list_playlists` to anchor the set in real taste.
2. Group tracks cleanly by mood, genre, or tempo flow (opener, build, peak, cooldown).
3. Create private playlists by default with `spotify_create_playlist`, add tracks with `spotify_add_tracks_to_playlist`, and only reorder an existing playlist after reading `spotify_get_playlist_tracks` and confirming positions if anything is ambiguous.

## Guardrails
1. **Home speakers:** Never start playback on a home speaker (`Speaker`, `CastAudio`, `AVR`, or `TV`) unasked or in the background. Only pass `allowHomeSpeaker: true` after the user explicitly confirms in the current conversation.
2. **No destructive actions:** Never delete, unfollow, or clear playlists, remove tracks, or change account, billing, email, or password settings.
3. **Transfer safely:** `spotify_transfer_playback` defaults to `play: false` so moving devices never blasts audio unexpectedly.
4. **Secrets:** Credentials come strictly from environment variables (`SPOTIFY_CLIENT_ID`, `SPOTIFY_CLIENT_SECRET`, `SPOTIFY_REFRESH_TOKEN`). Never print, log, or paste them. If a tool returns `missing_credentials`, tell the user Spotify setup is incomplete and walk them through connecting it.
