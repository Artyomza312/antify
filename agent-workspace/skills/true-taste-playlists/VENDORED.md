# Vendored Skill: `true-taste-playlists`

- **Source URL:** https://github.com/Chetoxs/true-taste-playlists
- **Commit:** `975ed57683d8d893ed1a4db911df1e5301b15e3f` (2026-12-13)
- **Date fetched:** 2026-12-28
- **License:** MIT — `Copyright (c) 2026 Chetoxs` (verbatim `LICENSE` included in this folder)
- **Integrity:** Vendored **whole** (excluding `.git/` and `.gitignore`), unmodified.

## Parts Used in `antify` (Local Flow)

- `SKILL.md` — taste learning, job-based playlist building, feedback loop, sideways discovery rules.
- `references/interview.md` — optional 8-question taste intake when user has no profile yet.
- `references/playlist-rules.md` — job templates (`focus`, `commute`, `gym`, `run-steady`, `run-build`, `flight`, `evening`), energy curves, half known / half new rule, sideways discovery, studio-version preference.
- `references/feedback.md` — per-track verdicts (`fire`, `ok`, `skip`, `too slow`, `bad sound`, `off-rhythm`), rules vs `[hypothesis]` distinction, "one skip != dead artist".
- `references/sources.md` — MusicBrainz sideways discovery guidance and optional user-owned history imports.
- `scripts/sideways.py` — stdlib-only MusicBrainz artist relationship / member-project lookup (no API key needed; respects 1 req/s rate limit).
- `templates/taste-profile.md` & `templates/feedback-log.md` — basis for `agent-workspace/taste/profile.md` and `agent-workspace/taste/feedback.md`.
- `examples/lena-steady-run.md` — reference example (do not copy personal data from it into user profiles).

## Parts Dormant / Optional in `antify`

- **Spotify connector / Spotify Premium delivery (Way A & Way C):** `references/spotify.md` and any instruction requiring a Spotify connector, Spotify Premium, or a Spotify developer app are **dormant/optional**. In `antify`, audio is local-only via the primary skill's download & library rules (`AGENTS.md`), and playlist delivery uses `taste/playlists/` text lists plus `$ANTIFY_LIBRARY_DIR/playlists/<Name>/*.m3u`.
- **Interactive first-contact interview:** When a user provides explicit preferences or artists directly in a headless chat prompt (e.g., `scripts/antify-ask.sh`), `antify`'s primary skill directs the agent to proceed immediately on stated preferences rather than stopping to ask all 8 interview questions.
