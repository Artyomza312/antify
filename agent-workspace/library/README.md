# antify Library Folder Design

## Where Downloads Land

| Environment | Recommended Path | Notes |
| --- | --- | --- |
| **Installed Linux desktop** | `~/Music/antify` (or `$XDG_MUSIC_DIR/antify`) | Follows XDG user directories; survives app upgrades and is easy to back up. |
| **Override via env** | `$ANTIFY_LIBRARY_DIR` | Passed through `scripts/antify-ask.sh` to the agent. |
| **Repo / box spike test** | `agent-workspace/library` | Used for local E2E testing without polluting `~/Music`. |

## Directory Layout

```text
<LIBRARY_DIR>/
├── <Artist>/
│   ├── <Title>.mp3            # Verified audio with ID3v2.3 tags + embedded cover
│   └── <Title>.lrc            # Optional synced lyrics from LRCLIB
├── playlists/
│   └── <PlaylistName>/
│       ├── <PlaylistName>.m3u # #EXTM3U with relative paths
│       └── ...                # Optional copied/symlinked or referenced tracks
└── .tmp/                      # Staging dir for unverified downloads (hidden)
```

> **Note:** antify's scanner ignores dotfiles and hidden directories (like `.tmp/`),
> so partially downloaded or unverified files never appear in the player UI.

## How antify's Library Scan Picks Tracks Up

`app/bloodify/workers.blood` calls `sound.read_folder(dir)` (in `sound/files/folder.blood`):

1. Recursively walks each folder listed in `s.folders` (configured in **Settings ->
   Songs on this computer -> Add a folder**, or via the **Scan library** button on
   the Ask AI page).
2. Skips hidden files and directories starting with `.` (so `.tmp/` and `.gitkeep`
   are ignored).
3. Matches extensions (case-insensitive):
   `mp3`, `m4a`, `m4b`, `aac`, `flac`, `wav`, `wave`, `aif`, `aiff`, `aifc`, `caf`.
4. Scans metadata tags in parallel (`sound.scan(path, false)`): title (or filename
   stem fallback), artist, album, duration (`seconds`), and `has_cover`.
5. On playback / display, `sound.read_tags(path)` extracts embedded cover art bytes
   and embedded lyrics (if present).
6. Populates the `"On This Computer"` local playlist (`LOCAL` URI).

Currently `.m3u` files are written for portability across desktop players (VLC, mpv,
etc.); importing `.m3u` playlists directly as first-class sidebar playlists is on the
roadmap (see `README-antify.md`).
