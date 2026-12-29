#!/usr/bin/env bash
# antify-ask.sh — Bridge between antify's chat UI (or CLI test) and the Antigravity (`agy`) CLI.
#
# Usage:
#   scripts/antify-ask.sh [options] "<prompt>"
#   echo "<prompt>" | scripts/antify-ask.sh [options] -
#
# Options:
#   --new, --new-session   Start a fresh agy conversation (do not pass --continue / --conversation).
#   --live <path>          Stream live NDJSON progress (tool steps + partial reply) to <path>.
#   --no-proxy             Explicitly disable proxy (unsets HTTP/HTTPS/ALL_PROXY and sets ANTIFY_PROXY_OFF=1).
#   --proxy-host <host>    Explicit proxy host (default: 127.0.0.1).
#   --proxy-port <port>    Explicit proxy port (1-65535; overrides auto-detection).
#   --check                Verify agy binary and workspace setup without spending quota.
#   --dry-run              Print the exact agy command that would run and exit 0.
#   -h, --help             Show this help message.
#
# Environment variables:
#   ANTIFY_AGENT_WORKSPACE Override path to agent-workspace (default: <repo>/agent-workspace).
#   ANTIFY_LIBRARY_DIR     Override download library path (default: <workspace>/library).
#   ANTIFY_NEW_SESSION=1   Same as --new.
#   ANTIFY_AGY_BIN         Override path/name of agy CLI (default: agy).
#   ANTIFY_PROXY_URL       Optional explicit proxy URL override (e.g. http://127.0.0.1:12334).
#   ANTIFY_PROXY_PORT      Local fallback port to auto-detect if no proxy env is set (default: 12334).
#   HTTPS_PROXY / HTTP_PROXY / ALL_PROXY / NO_PROXY
#                          Honored when already set (`socks://` is normalized to `socks5h://` for remote DNS).
#                          If none are set and 127.0.0.1:<ANTIFY_PROXY_PORT> is listening, exports
#                          HTTP/HTTPS=http://127.0.0.1:<port> and ALL_PROXY=socks5h://127.0.0.1:<port>.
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

if [ -n "${ANTIFY_AGENT_WORKSPACE:-}" ]; then
  WORKSPACE="$ANTIFY_AGENT_WORKSPACE"
elif [ -d "$REPO_ROOT/agent-workspace" ]; then
  WORKSPACE="$REPO_ROOT/agent-workspace"
elif [ -d "$REPO_ROOT/../../agent-workspace" ]; then
  # Handles running out/antify-linux/scripts/antify-ask.sh from outside the repo root.
  WORKSPACE="$(cd "$REPO_ROOT/../../agent-workspace" && pwd)"
elif [ -d "$HOME/.local/share/antify/agent-workspace" ]; then
  WORKSPACE="$HOME/.local/share/antify/agent-workspace"
else
  WORKSPACE="$REPO_ROOT/agent-workspace"
fi
LIBRARY_DIR="${ANTIFY_LIBRARY_DIR:-$WORKSPACE/library}"
AGY_BIN="${ANTIFY_AGY_BIN:-agy}"
NEW_SESSION="${ANTIFY_NEW_SESSION:-0}"
LIVE_FILE=""
PROXY_OFF="${ANTIFY_PROXY_OFF:-0}"
PROXY_HOST="${ANTIFY_PROXY_HOST:-}"
PROXY_PORT="${ANTIFY_PROXY_PORT:-}"
DO_CHECK=0
DRY_RUN=0

# --- Proxy setup (Hiddify / local mixed proxy on 127.0.0.1:12334) ---
redact_proxy() {
  local v="${1:-}"
  if [ -z "$v" ]; then
    printf 'none'
    return
  fi
  printf '%s' "$v" | sed -E 's#(://)[^/@]+@#\1***@#'
}

tcp_open() {
  local host="$1" port="$2"
  command -v python3 >/dev/null 2>&1 || return 1
  python3 -c '
import socket, sys
s = socket.socket()
s.settimeout(0.5)
try:
    s.connect((sys.argv[1], int(sys.argv[2])))
    s.close()
    sys.exit(0)
except OSError:
    sys.exit(1)
' "$host" "$port" 2>/dev/null
}

configure_proxy() {
  if [ "$PROXY_OFF" = "1" ]; then
    unset HTTP_PROXY http_proxy HTTPS_PROXY https_proxy ALL_PROXY all_proxy FTP_PROXY ftp_proxy ANTIFY_PROXY_URL
    export ANTIFY_PROXY_OFF=1
    [ -z "${NO_PROXY:-}" ] && export NO_PROXY="localhost,127.0.0.1,::1"
    [ -z "${no_proxy:-}" ] && export no_proxy="$NO_PROXY"
    return
  fi

  local explicit="${ANTIFY_PROXY_URL:-}"
  local host="${PROXY_HOST:-127.0.0.1}"
  host="${host#[}"; host="${host%]}"
  local port="${PROXY_PORT:-12334}"
  local url_host="$host"
  case "$host" in
    *:*) url_host="[$host]" ;;
  esac

  if [ -n "$PROXY_PORT" ] || [ -n "$PROXY_HOST" ]; then
    if ! [[ "$port" =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
      echo "antify-ask: error: invalid proxy port '$port' (expected 1-65535)" >&2
      exit 2
    fi
    export ANTIFY_PROXY_OFF=0
    export ANTIFY_PROXY_HOST="$host"
    export ANTIFY_PROXY_PORT="$port"
    unset ANTIFY_PROXY_URL
    export HTTP_PROXY="http://$url_host:$port"
    export http_proxy="http://$url_host:$port"
    export HTTPS_PROXY="http://$url_host:$port"
    export https_proxy="http://$url_host:$port"
    export ALL_PROXY="socks5h://$url_host:$port"
    export all_proxy="socks5h://$url_host:$port"
    [ -z "${NO_PROXY:-}" ] && export NO_PROXY="localhost,127.0.0.1,::1"
    [ -z "${no_proxy:-}" ] && export no_proxy="$NO_PROXY"
  elif [ -n "$explicit" ]; then
    export HTTP_PROXY="$explicit" http_proxy="$explicit"
    export HTTPS_PROXY="$explicit" https_proxy="$explicit"
    export ALL_PROXY="$explicit" all_proxy="$explicit"
    [ -z "${NO_PROXY:-}" ] && export NO_PROXY="localhost,127.0.0.1,::1"
    [ -z "${no_proxy:-}" ] && export no_proxy="$NO_PROXY"
  elif [ -z "${HTTPS_PROXY:-}${https_proxy:-}${HTTP_PROXY:-}${http_proxy:-}${ALL_PROXY:-}${all_proxy:-}" ]; then
    if tcp_open "$host" "$port"; then
      export HTTP_PROXY="http://$url_host:$port"
      export http_proxy="http://$url_host:$port"
      export HTTPS_PROXY="http://$url_host:$port"
      export https_proxy="http://$url_host:$port"
      export ALL_PROXY="socks5h://$url_host:$port"
      export all_proxy="socks5h://$url_host:$port"
      [ -z "${NO_PROXY:-}" ] && export NO_PROXY="localhost,127.0.0.1,::1"
      [ -z "${no_proxy:-}" ] && export no_proxy="$NO_PROXY"
    fi
  fi

  # Normalize bare socks:// to socks5h:// so curl and yt-dlp resolve DNS remotely instead of hitting poisoned local DNS.
  case "${ALL_PROXY:-}" in
    socks://*) export ALL_PROXY="socks5h://${ALL_PROXY#socks://}" ;;
  esac
  case "${all_proxy:-}" in
    socks://*) export all_proxy="socks5h://${all_proxy#socks://}" ;;
  esac
}

usage() {
  sed -n '2,46p' "$0" | sed 's/^# \{0,1\}//'
}

PROMPT_PARTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --new|--new-session)
      NEW_SESSION=1
      shift
      ;;
    --live)
      LIVE_FILE="${2:-}"
      shift 2
      ;;
    --no-proxy)
      PROXY_OFF=1
      shift
      ;;
    --proxy-host)
      PROXY_HOST="${2:-}"
      shift 2
      ;;
    --proxy-port)
      PROXY_PORT="${2:-}"
      shift 2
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

configure_proxy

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
  if [ "$PROXY_OFF" = "1" ]; then
    echo "  proxy:     off"
  else
    echo "  proxy:     https=$(redact_proxy "${HTTPS_PROXY:-${https_proxy:-}}") all=$(redact_proxy "${ALL_PROXY:-${all_proxy:-}}")"
  fi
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
CONV_FILE="$WORKSPACE/.antify-session/conversation_id"
STREAM_HELPER="$SCRIPT_DIR/antify-stream.py"

if [ "$NEW_SESSION" = "1" ]; then
  rm -f "$CONV_FILE"
fi

export ANTIFY_LIBRARY_DIR="$LIBRARY_DIR"
export ANTIFY_AGENT_WORKSPACE="$WORKSPACE"

USE_STREAM=0
if [ -n "$LIVE_FILE" ] && [ -f "$STREAM_HELPER" ] && command -v python3 >/dev/null 2>&1; then
  USE_STREAM=1
fi

if [ "$USE_STREAM" -eq 1 ]; then
  AGY_ARGS=(
    --print "$PROMPT"
    --output-format stream-json
    --dangerously-skip-permissions
    --add-dir "$LIBRARY_DIR"
  )
else
  AGY_ARGS=(
    --print "$PROMPT"
    --output-format text
    --dangerously-skip-permissions
    --add-dir "$LIBRARY_DIR"
  )
fi

if [ "$NEW_SESSION" != "1" ]; then
  if [ -s "$CONV_FILE" ]; then
    CONV_ID="$(tr -d '[:space:]' < "$CONV_FILE")"
    if [ -n "$CONV_ID" ]; then
      AGY_ARGS+=(--conversation "$CONV_ID")
    fi
  elif [ -f "$SESSION_FILE" ]; then
    AGY_ARGS+=(--continue)
  fi
fi

if [ "$DRY_RUN" -eq 1 ]; then
  printf 'cd %q && ANTIFY_LIBRARY_DIR=%q HTTPS_PROXY=%q ALL_PROXY=%q %q' \
    "$WORKSPACE" "$LIBRARY_DIR" "$(redact_proxy "${HTTPS_PROXY:-${https_proxy:-}}")" "$(redact_proxy "${ALL_PROXY:-${all_proxy:-}}")" "$AGY_BIN"
  printf ' %q' "${AGY_ARGS[@]}"
  printf '\n'
  exit 0
fi

cd "$WORKSPACE" || exit 3

# Run agy and stream stdout/stderr directly (or via stream-json live progress helper).
if [ "$USE_STREAM" -eq 1 ]; then
  python3 "$STREAM_HELPER" --live "$LIVE_FILE" --conv-file "$CONV_FILE" --agy-bin "$AGY_BIN" -- "${AGY_ARGS[@]}"
  rc=$?
else
  "$AGY_BIN" "${AGY_ARGS[@]}"
  rc=$?
fi

if [ "$rc" -eq 0 ]; then
  date -u +"%Y-%m-%dT%H:%M:%SZ" > "$SESSION_FILE"
else
  # Provide a concise, actionable hint for common failures without leaking env/credentials or triggering false auth matches.
  echo "antify-ask: agy exited with code $rc. Check network/proxy (127.0.0.1:12334) or auth status via 'agy --help'." >&2
fi

exit "$rc"
