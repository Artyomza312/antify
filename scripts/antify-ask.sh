#!/usr/bin/env bash
# antify-ask.sh — Bridge between antify's chat UI (or CLI test) and the Antigravity (`agy`) CLI.
#
# Usage:
#   scripts/antify-ask.sh [options] "<prompt>"
#   echo "<prompt>" | scripts/antify-ask.sh [options] -
#
# Options:
#   --new, --new-session   Start a fresh agy conversation (do not pass --continue).
#   --check                Verify agy binary and workspace setup without spending quota.
#   --dry-run              Print the exact agy command that would run and exit 0.
#   -h, --help             Show this help message.
#
# Environment variables:
#   ANTIFY_AGENT_WORKSPACE Override path to agent-workspace (default: <repo>/agent-workspace).
#   ANTIFY_LIBRARY_DIR     Override download library path (default: <workspace>/library).
#   ANTIFY_NEW_SESSION=1   Same as --new.
#   ANTIFY_AGY_BIN         Override path/name of agy CLI (default: agy).
#   HTTPS_PROXY / HTTP_PROXY / ALL_PROXY / NO_PROXY
#                          Passed through untouched for proxy environments (e.g. Iran).
#
# Session handling:
#   - Tracks whether a session has been started in this workspace via a marker file:
#       <workspace>/.antify-session/active
#   - On the FIRST run (or when --new / ANTIFY_NEW_SESSION=1 is passed), invokes `agy --print`
#     WITHOUT `--continue` and creates the marker file once `agy` exits 0.
#   - On subsequent runs, passes `--continue` so `agy` resumes the most recent conversation.
#   - Caveat: `agy --continue` resumes agy's most recent conversation globally for the user
#     if they also run agy in other directories; a future upgrade can capture `conversation_id`
#     from `--output-format json` and pass `--conversation <id>` instead.
#   - Stdout is streamed directly from `agy --print --output-format text`.
#
# Exit codes:
#   0   Success
#   2   Usage / empty prompt error
#   3   Missing workspace directory
#   127 `agy` CLI not installed / not found on PATH
#   *   Non-zero exit code propagated from `agy` (e.g., auth failure, network/proxy error)

set -uo pipefail

# Ensure ~/.local/bin is visible so `agy` and `yt-dlp` resolve even when launched from a desktop file.
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

WORKSPACE="${ANTIFY_AGENT_WORKSPACE:-$REPO_ROOT/agent-workspace}"
LIBRARY_DIR="${ANTIFY_LIBRARY_DIR:-$WORKSPACE/library}"
AGY_BIN="${ANTIFY_AGY_BIN:-agy}"
NEW_SESSION="${ANTIFY_NEW_SESSION:-0}"
DO_CHECK=0
DRY_RUN=0

usage() {
  sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'
}

PROMPT_PARTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --new|--new-session)
      NEW_SESSION=1
      shift
      ;;
    --check)
      DO_CHECK=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        PROMPT_PARTS+=("$1")
        shift
      done
      ;;
    -)
      PROMPT_PARTS+=("$(cat)")
      shift
      ;;
    *)
      PROMPT_PARTS+=("$1")
      shift
      ;;
  esac
done

if ! command -v "$AGY_BIN" >/dev/null 2>&1; then
  echo "antify-ask: error: '$AGY_BIN' CLI not found on PATH." >&2
  echo "Install Antigravity CLI (agy) and sign in with 'agy login' before using Ask AI." >&2
  exit 127
fi

if [ ! -d "$WORKSPACE" ]; then
  echo "antify-ask: error: agent workspace not found: $WORKSPACE" >&2
  exit 3
fi

if [ "$DO_CHECK" -eq 1 ]; then
  ver="$("$AGY_BIN" --version 2>&1 || true)"
  echo "antify-ask: ok"
  echo "  agy:       $(command -v "$AGY_BIN") (${ver:-unknown})"
  echo "  workspace: $WORKSPACE"
  echo "  library:   $LIBRARY_DIR"
  echo "  session:   $([ -f "$WORKSPACE/.antify-session/active" ] && echo active || echo none)"
  exit 0
fi

PROMPT="${PROMPT_PARTS[*]:-}"
if [ -z "$PROMPT" ] && [ ! -t 0 ]; then
  PROMPT="$(cat)"
fi

if [ -z "${PROMPT//[[:space:]]/}" ]; then
  echo "antify-ask: error: empty prompt. Pass a prompt string as an argument or on stdin." >&2
  exit 2
fi

mkdir -p "$LIBRARY_DIR" "$WORKSPACE/.antify-session"
SESSION_FILE="$WORKSPACE/.antify-session/active"

export ANTIFY_LIBRARY_DIR="$LIBRARY_DIR"
export ANTIFY_AGENT_WORKSPACE="$WORKSPACE"

AGY_ARGS=(
  --print "$PROMPT"
  --output-format text
  --dangerously-skip-permissions
  --add-dir "$LIBRARY_DIR"
)

if [ "$NEW_SESSION" != "1" ] && [ -f "$SESSION_FILE" ]; then
  AGY_ARGS+=(--continue)
fi

if [ "$DRY_RUN" -eq 1 ]; then
  printf 'cd %q && ANTIFY_LIBRARY_DIR=%q %q' "$WORKSPACE" "$LIBRARY_DIR" "$AGY_BIN"
  printf ' %q' "${AGY_ARGS[@]}"
  printf '\n'
  exit 0
fi

cd "$WORKSPACE" || exit 3

# Run agy and stream stdout/stderr directly to caller.
"$AGY_BIN" "${AGY_ARGS[@]}"
rc=$?

if [ "$rc" -eq 0 ]; then
  date -u +"%Y-%m-%dT%H:%M:%SZ" > "$SESSION_FILE"
else
  # Provide a concise, actionable hint for common failures without leaking env/credentials.
  echo "antify-ask: agy exited with code $rc. If not signed in, run 'agy login' in a terminal. Behind a firewall/Iran, set HTTPS_PROXY." >&2
fi

exit "$rc"
