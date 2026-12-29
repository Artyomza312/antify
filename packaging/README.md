# Linux Desktop Packaging Notes

This directory contains freedesktop desktop integration assets for **Antify** (built from the Linux port of upstream [awesamarth/bloodify](https://github.com/awesamarth/bloodify), MIT).

## Files

- `antify.desktop` — freedesktop Desktop Entry v1.5 manifest (`Exec=antify`, `Icon=antify`, `StartupWMClass=antify`, `MimeType=x-scheme-handler/spotify;`). Validated with `desktop-file-validate`.
- `antify.png` — 512×512 RGBA8 application icon (copied from upstream Linux port icon `bloodify.png`, kept for attribution/history).
- `bloodify.desktop` / `bloodify.png` — original Linux port files preserved while internal package names remain `bloodify`.

Install locally for the current user:

```bash
install -Dm644 packaging/antify.desktop ~/.local/share/applications/antify.desktop
install -Dm644 packaging/antify.png ~/.local/share/icons/hicolor/512x512/apps/antify.png
update-desktop-database ~/.local/share/applications 2>/dev/null || true
```

## MPRIS2 (D-Bus Media Controls) Status

Implemented in `app/bloodify/linux/bloodify.c` using GDBus (`gio-2.0`), pending live verification on a desktop session with D-Bus (missing session bus is a graceful no-op).

- Bus name: `org.mpris.MediaPlayer2.antify`
- Object path: `/org/mpris/MediaPlayer2`
- Interfaces:
  - `org.mpris.MediaPlayer2` (`Raise`, `Quit` no-op, `CanQuit=false`, `CanRaise=true`, `HasTrackList=false`, `Identity="Antify"`, `DesktopEntry="antify"`, `SupportedUriSchemes=["spotify"]`)
  - `org.mpris.MediaPlayer2.Player` (`PlayPause`, `Play`, `Pause`, `Stop`, `Next`, `Previous`, `Seek`, `SetPosition`; `Seeked` signal; `PlaybackStatus`, `Metadata` with `mpris:trackid`, `mpris:length`, `xesam:title`, `xesam:artist`, `xesam:album`; `Position`; `PropertiesChanged` emitted on track/state updates)
- `mpris:artUrl` is not yet exported (album art RGBA bytes stay in memory only).
