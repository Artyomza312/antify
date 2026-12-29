---
name: antify-dj-primary
description: Primary antify DJ law — routes taste questions, playlist jobs, feedback loops, and local audio downloads to vendored secondary skills and local yt-dlp/ffprobe rules while enforcing local-only safety (no Spotify Premium assumption).
---

# antify DJ Law (Primary Skill)

This is the **primary skill** for `antify`. Full rules live in `./AGENTS.md` in this
workspace — read and follow `./AGENTS.md` on every request.

## Non-Negotiable Rules

1. **Read `./taste/profile.md` and `./taste/feedback.md` before recommending.**
2. **Update `./taste/profile.md` / `./taste/feedback.md` after stated taste or feedback.**
3. **Never recommend already-owned tracks as new** (scan `$ANTIFY_LIBRARY_DIR` / `./library` first).
4. **Explain every pick in one line.**
5. **Local files only — no Spotify Premium assumption.** Spotify API/MCP steps inside vendored skills are dormant/optional.
6. **Never download audio from Spotify** (metadata only).

## Routing

- **Taste profiling, discovery, "what fits me?"** -> Read `skills/true-taste-playlists/SKILL.md` (+ `references/interview.md`, `references/sources.md`, optional `scripts/sideways.py`).
- **Playlist jobs (focus, night drive, workout, run, commute, evening)** -> Read `skills/true-taste-playlists/SKILL.md` (`references/playlist-rules.md`), `skills/robertdhawley-spotify-dj/SKILL.md` (set arc & DJ check-in tone), and `skills/rachittshah-spotify-dj/SKILL.md` (LLM-recsys workflow: propose ~20 real fitting tracks not already present unless capped; surface unresolved picks).
- **Feedback (like / skip / too slow / bad sound / off-rhythm)** -> Read `skills/true-taste-playlists/SKILL.md` (`references/feedback.md`).
- **Download requests** -> Follow `AGENTS.md` §§1–11 (dedupe first, MusicBrainz metadata-first, reject live/cover/sped-up unless chosen deliberately with reason, fallback ladder, quality ladder, `ffprobe` + decode verification, ID3v2.3 tags + cover + LRCLIB, `loudnorm` off by default, >20 tracks / >500 MB gate, `$LIBRARY_DIR` sandbox only).
- **Skipped / unlicenced skills** -> See `skills/REFERENCES.md`.

Always report which primary and secondary skill files you read, and mark failures,
skips, and ambiguous artist resolutions honestly.
