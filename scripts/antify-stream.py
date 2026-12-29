#!/usr/bin/env python3
"""antify-stream.py — Runs `agy --print --output-format stream-json`, writes live progress
lines atomically to a file for antify's Ask AI UI to poll, prints the final plain-text
reply to stdout, and saves the workspace conversation_id.
"""
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path


def write_live(path: Path | None, lines: list[str], partial_reply: str) -> None:
    if not path:
        return
    out: list[str] = []
    # Keep the latest 10 status/tool lines so the card stays crisp and readable.
    for ln in lines[-10:]:
        if ln.strip():
            out.append(ln.strip())
    tail = partial_reply.strip()
    if tail:
        if out:
            out.append("")
        # Show the last ~12 lines of streaming assistant text while running.
        tlines = tail.splitlines()[-12:]
        out.extend(tlines)
    content = "\n".join(out) + ("\n" if out else "")
    tmp = path.with_suffix(path.suffix + ".tmp")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp.write_text(content, encoding="utf-8")
        os.replace(tmp, path)
    except OSError:
        pass


def short_val(v: object, limit: int = 90) -> str:
    s = str(v).replace("\n", " ").strip()
    if len(s) > limit:
        return s[: limit - 1] + "…"
    return s


def describe_step(su: dict) -> str:
    stype = str(su.get("step_type") or "").strip()
    state = str(su.get("state") or "").upper()
    if stype in ("", "user_input", "agent_response"):
        return ""
    # Check common structured fields emitted by agy step updates.
    for key in ("tool_summary", "summary", "title", "description"):
        if su.get(key):
            return short_val(su[key])
    tool_name = str(su.get("tool_name") or su.get("name") or "").strip()
    args = su.get("arguments") or su.get("input") or su.get("tool_input") or {}
    if isinstance(args, str):
        try:
            args = json.loads(args)
        except Exception:
            args = {}
    if isinstance(args, dict):
        if args.get("toolSummary"):
            return short_val(args["toolSummary"])
        if args.get("CommandLine"):
            return f"Running: {short_val(args['CommandLine'], 72)}"
        if args.get("Path"):
            p = Path(str(args["Path"])).name
            verb = "Editing" if "edit" in tool_name or "write" in tool_name else "Reading"
            return f"{verb}: {p}"
        if args.get("query"):
            return f"Searching: {short_val(args['query'], 72)}"
    if tool_name:
        suffix = " (done)" if state == "DONE" else "…"
        return f"{tool_name}{suffix}"
    # Fallback to readable step_type label
    label = stype.replace("_", " ").capitalize()
    return f"{label}…" if state != "DONE" else f"{label} (done)"


def main() -> int:
    ap = argparse.ArgumentParser(description="Live stream-json wrapper for agy")
    ap.add_argument("--live", default="", help="Path to atomic live progress file")
    ap.add_argument("--conv-file", default="", help="Path to store captured conversation_id")
    ap.add_argument("--agy-bin", default="agy", help="Path to agy executable")
    ap.add_argument("agy_args", nargs=argparse.REMAINDER, help="Arguments passed after -- to agy")
    args = ap.parse_args()

    agy_args = list(args.agy_args)
    if agy_args and agy_args[0] == "--":
        agy_args = agy_args[1:]

    live_path = Path(args.live) if args.live else None
    conv_file = Path(args.conv_file) if args.conv_file else None

    status_lines: list[str] = ["Starting agy…"]
    step_map: dict[int, int] = {}
    partial_reply: list[str] = []
    final_response = ""
    conv_id = ""
    non_json: list[str] = []
    error_text = ""

    write_live(live_path, status_lines, "")

    cmd = [args.agy_bin] + agy_args
    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
        )
    except OSError as exc:
        print(f"antify-stream: failed to launch {args.agy_bin}: {exc}", file=sys.stderr)
        return 127

    assert proc.stdout is not None
    try:
        for raw_line in proc.stdout:
            line = raw_line.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except json.JSONDecodeError:
                non_json.append(line)
                status_lines.append(short_val(line, 110))
                write_live(live_path, status_lines, "".join(partial_reply))
                continue

            etype = ev.get("event")
            if etype == "init":
                cid = str(ev.get("conversation_id") or "").strip()
                if cid:
                    conv_id = cid
                status_lines = ["Connected — thinking…"]
                write_live(live_path, status_lines, "")
            elif etype == "step_update":
                su = ev.get("step_update") or {}
                if not conv_id and su.get("conversation_id"):
                    conv_id = str(su["conversation_id"])
                stype = str(su.get("step_type") or "")
                idx = int(su.get("step_index") or 0)
                if stype == "agent_response":
                    delta = str(su.get("text_delta") or "")
                    if delta:
                        partial_reply.append(delta)
                        write_live(live_path, status_lines, "".join(partial_reply))
                else:
                    desc = describe_step(su)
                    if desc:
                        if idx in step_map:
                            status_lines[step_map[idx]] = desc
                        else:
                            step_map[idx] = len(status_lines)
                            status_lines.append(desc)
                        write_live(live_path, status_lines, "".join(partial_reply))
            elif etype == "result":
                res = ev.get("result") or {}
                if not conv_id and res.get("conversation_id"):
                    conv_id = str(res["conversation_id"])
                resp = res.get("response")
                if isinstance(resp, str) and resp.strip():
                    final_response = resp
                if str(res.get("status") or "").upper() not in ("", "SUCCESS", "OK"):
                    err = res.get("error") or res.get("message") or res.get("status")
                    error_text = str(err)
                write_live(live_path, status_lines + ["Done."], final_response or "".join(partial_reply))
    finally:
        stderr_out = proc.stderr.read() if proc.stderr else ""
        rc = proc.wait()

    if conv_id and conv_file and rc == 0:
        try:
            conv_file.parent.mkdir(parents=True, exist_ok=True)
            conv_file.write_text(conv_id + "\n", encoding="utf-8")
        except OSError:
            pass

    if stderr_out:
        sys.stderr.write(stderr_out)
        sys.stderr.flush()
    if error_text and rc == 0:
        print(error_text, file=sys.stderr)

    reply = final_response or "".join(partial_reply) or "\n".join(non_json)
    if reply:
        sys.stdout.write(reply)
        if not reply.endswith("\n"):
            sys.stdout.write("\n")
        sys.stdout.flush()

    return rc


if __name__ == "__main__":
    raise SystemExit(main())
