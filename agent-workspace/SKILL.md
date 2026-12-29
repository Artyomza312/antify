---
name: antify-dj-primary
description: Primary antify DJ law — routes taste questions, playlist jobs, feedback loops, and local audio downloads to vendored secondary skills and local yt-dlp/ffprobe rules while enforcing local-only safety (no Spotify Premium assumption).
---

# antify DJ Law (Primary Skill)

This is the **primary skill** for `antify`. Full rules live in `./AGENTS.md` in this
workspace — read and follow `./AGENTS.md` on every request.

## Non-Negotiable Rules

1. **Read `./taste/profile.md`, `./taste/feedback.md`, and `./taste/plays.tsv` (when present) before recommending.** Treat `plays.tsv` as read-only (the antify player writes it atomically: `plays\tskips\tlast_played_epoch\tartist\ttitle\turi`). Use it to pick proven high-play anchors, rotate fresh/0-play tracks, avoid high-skip tracks (`skips >= 2 && skips > plays`), and avoid repeating recently played tracks (~24–48 h).
2. **Update `./taste/profile.md` / `./taste/feedback.md` after stated taste or feedback.**
3. **Never recommend already-owned tracks as new** (scan `$ANTIFY_LIBRARY_DIR` / `./library` first).
4. **Explain every pick in one line.**
5. **Local files only — no Spotify Premium assumption.** Spotify API/MCP steps inside vendored skills are dormant/optional.
6. **Never download audio from Spotify** (metadata only).

## Routing

- **Taste profiling, discovery, "what fits me?"** -> Read `skills/true-taste-playlists/SKILL.md` (+ `references/interview.md`, `references/sources.md`, optional `scripts/sideways.py`).
- **Playlist jobs (focus, night drive, workout, run, commute, evening)** -> Read `skills/true-taste-playlists/SKILL.md` (`references/playlist-rules.md`), `skills/robertdhawley-spotify-dj/SKILL.md` (set arc & DJ check-in tone), and `skills/rachittshah-spotify-dj/SKILL.md` (LLM-recsys workflow: propose ~20 real fitting tracks not already present unless capped; surface unresolved picks), plus `./taste/plays.tsv` (anchors / 0-play rotation / skips / recency).
- **Feedback (like / skip / too slow / bad sound / off-rhythm)** -> Read `skills/true-taste-playlists/SKILL.md` (`references/feedback.md`).
- **Download requests** -> Run `python3 ../scripts/antify-dl.py --file "<sheet>.txt" --playlist "<Name>"` (or `--track "Artist - Title"`) immediately when the user asks to download/build tracks (no `>20` stop gate; only confirm >100 tracks / >2 GB), following `AGENTS.md` §§1–11 (dedupe, `ffprobe` verification, ID3v2.3 tags + cover + LRCLIB, `$LIBRARY_DIR` sandbox only).
- **Skipped / unlicenced skills** -> See `skills/REFERENCES.md`.

Always report which primary and secondary skill files you read, and mark failures,
skips, and ambiguous artist resolutions honestly.
