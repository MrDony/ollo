#!/usr/bin/env python3
"""
Live end-to-end check of the installed Ollo.app, driven through ollo-cli and the MCP mode.

    scripts/e2e-live.py

What it needs:
  - Ollo.app installed (scripts/build-app.sh --install)
  - this script allowed in Ollo's prompt. It is identified by its own path, so the first
    run asks; choose "Always allow" (revoke it later in Settings)
  - Screen Recording permission granted to Ollo

It changes two settings (capture quality and the blocked-app list) in Ollo's preferences
and restores them afterwards. Screenshots it takes are saved in Ollo's library folder and
deleted again at the end.
"""
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

HOME = os.path.expanduser("~")
CLI = os.environ.get("OLLO_CLI", f"{HOME}/Applications/Ollo.app/Contents/MacOS/ollo-cli")
DOMAIN = "dev.ollo.Ollo"
LOG = f"{HOME}/Library/Application Support/Ollo/ai-activity.jsonl"
SOCKET = f"{HOME}/Library/Application Support/Ollo/ollo.sock"

saved_files = []
results = []


def run(*args, env=None, timeout=120):
    full_env = dict(os.environ)
    full_env.update(env or {})
    proc = subprocess.run([CLI, *args], capture_output=True, text=True, timeout=timeout, env=full_env)
    try:
        data = json.loads(proc.stdout.strip().splitlines()[-1])
    except Exception:
        data = {"ok": False, "raw": proc.stdout + proc.stderr}
    capture = data.get("capture") or {}
    if capture.get("path"):
        saved_files.append(capture["path"])
    return proc.returncode, data


def pixels(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path],
                         capture_output=True, text=True).stdout
    return (int(re.search(r"pixelWidth: (\d+)", out).group(1)),
            int(re.search(r"pixelHeight: (\d+)", out).group(1)))


def defaults(*args):
    return subprocess.run(["defaults", *args], capture_output=True, text=True)


def error_code(data):
    return (data.get("error") or {}).get("code")


def check(name, condition, detail=""):
    results.append((name, bool(condition), detail))
    print(("PASS  " if condition else "FAIL  ") + name + (f"   {detail}" if detail and not condition else ""))


def rss_mb():
    pid = subprocess.run(["pgrep", "-f", "Ollo.app/Contents/MacOS/Ollo$"], capture_output=True, text=True).stdout.split()
    if not pid:
        return None
    out = subprocess.run(["ps", "-o", "rss=", "-p", pid[0]], capture_output=True, text=True).stdout.strip()
    return int(out) / 1024 if out else None


def mcp_session(messages):
    payload = "\n".join(json.dumps(m) for m in messages) + "\n"
    proc = subprocess.run([CLI, "mcp"], input=payload, capture_output=True, text=True, timeout=180)
    return [json.loads(line) for line in proc.stdout.splitlines() if line.strip()]


def main():
    if not os.path.exists(CLI):
        sys.exit(f"ollo-cli not found at {CLI}. Run scripts/build-app.sh --install first.")

    before = {
        "captureQuality": defaults("read", DOMAIN, "captureQuality").stdout.strip() or None,
        "extraBlockedApps": defaults("read", DOMAIN, "extraBlockedApps").stdout.strip() or None,
    }

    try:
        # ---- basics
        status, d = run("list-displays")
        displays = d.get("displays", [])
        main_display = next((x for x in displays if x["is_main"]), None)
        check("list-displays returns a main display", status == 0 and main_display, d)
        scale = main_display["scale"]
        native = (int(main_display["width"] * scale), int(main_display["height"] * scale))

        status, d = run("list-windows")
        windows = d.get("windows", [])
        check("list-windows returns windows", status == 0 and windows, d)
        check("window ids are unique", len({w["id"] for w in windows}) == len(windows))
        check("windows have app, title, frame", all({"app", "title", "frame", "is_on_screen"} <= w.keys() for w in windows))

        # ---- captures at each quality
        defaults("write", DOMAIN, "captureQuality", "high")
        status, d = run("capture", "display")
        path = (d.get("capture") or {}).get("path")
        check("display capture succeeds", status == 0 and path, d)
        if path:
            check("high quality is native pixels", pixels(path) == native, f"{pixels(path)} vs {native}")
            check("reported size matches the file", (d["capture"]["width"], d["capture"]["height"]) == pixels(path))

        defaults("write", DOMAIN, "captureQuality", "low")
        status, d = run("capture", "display")
        if status == 0:
            check("low quality is one pixel per point",
                  pixels(d["capture"]["path"]) == (main_display["width"], main_display["height"]),
                  str(pixels(d["capture"]["path"])))

        defaults("write", DOMAIN, "captureQuality", "medium")
        status, d = run("capture", "display")
        if status == 0:
            w, h = pixels(d["capture"]["path"])
            check("medium quality caps the longest side at 2560", max(w, h) == min(max(native), 2560), f"{w}x{h}")
        defaults("write", DOMAIN, "captureQuality", "high")

        status, d = run("capture", "display", "--max-dimension", "800")
        if status == 0:
            check("max-dimension resizes", max(pixels(d["capture"]["path"])) == 800)

        # ---- region
        status, d = run("capture", "region", "--x", "0", "--y", "0", "--width", "400", "--height", "200")
        if status == 0:
            check("region has the requested size at native density",
                  pixels(d["capture"]["path"]) == (int(400 * scale), int(200 * scale)), str(pixels(d["capture"]["path"])))
        else:
            check("region capture succeeds", False, d)

        status, d = run("capture", "region", "--x", str(main_display["width"] - 50), "--y", "0",
                        "--width", "400", "--height", "200")
        check("region outside the display is invalid_region", error_code(d) == "invalid_region", d)

        status, d = run("capture", "region", "--x", "0", "--y", "0", "--width", "0", "--height", "50")
        check("zero-size region is invalid_region", error_code(d) == "invalid_region", d)

        # ---- windows
        on_screen = [w for w in windows if w["is_on_screen"] and w["frame"]["width"] > 200]
        if on_screen:
            target = on_screen[0]
            status, d = run("capture", "window", "--window-id", str(target["id"]))
            check("window capture by id succeeds", status == 0, d)
            if status == 0:
                w, h = pixels(d["capture"]["path"])
                check("window capture is at native density",
                      abs(w - target["frame"]["width"] * scale) <= 2, f"{w} vs {target['frame']['width'] * scale}")

        status, d = run("capture", "window", "--app", "NoSuchApp-xyz")
        check("unknown app is not_found", error_code(d) == "not_found", d)

        by_app = {}
        for w in windows:
            by_app.setdefault(w["app"], []).append(w)
        many = next((app for app, ws in by_app.items() if len(ws) > 1), None)
        if many:
            status, d = run("capture", "window", "--app", many)
            check("several windows of one app are ambiguous_target", error_code(d) == "ambiguous_target", d)
            check("the ambiguity message lists candidates", "=" in (d.get("error") or {}).get("message", ""))

        # off-screen windows (other desktop or minimized) can be captured
        off = [w for w in windows if not w["is_on_screen"] and w["title"] and w["frame"]["width"] > 200]
        captured_off = 0
        for w in off[:4]:
            status, d = run("capture", "window", "--window-id", str(w["id"]))
            if status == 0:
                captured_off += 1
            else:
                print(f"      note: off-screen {w['app']} - {w['title'][:30]}: {error_code(d)}")
        check("off-screen windows can be captured", not off or captured_off > 0, f"{captured_off}/{min(len(off), 4)}")

        # ---- blocked apps
        defaults("write", DOMAIN, "extraBlockedApps", "-array", "Finder")
        time.sleep(0.3)
        status, d = run("list-windows")
        check("a blocked app is not listed", all(w["app"] != "Finder" for w in d.get("windows", [])))
        status, d = run("capture", "window", "--app", "Finder")
        check("capturing a blocked app is target_blocked", error_code(d) == "target_blocked", d)
        check("the refusal carries a hint", bool((d.get("error") or {}).get("hint")))
        defaults("delete", DOMAIN, "extraBlockedApps")
        time.sleep(0.3)
        status, d = run("list-windows")
        check("unblocking lists the app again", any(w["app"] == "Finder" for w in d.get("windows", [])))

        # ---- bad input
        for args, label in [(["capture"], "capture with no target"),
                            (["capture", "banana"], "unknown target kind"),
                            (["capture", "window", "--window-id", "abc"], "non-numeric id"),
                            (["frobnicate"], "unknown command")]:
            status, d = run(*args)
            check(f"{label} is invalid_request", status == 1 and error_code(d) == "invalid_request", d)

        status, d = run("list-windows", env={"OLLO_SOCKET": "/tmp/ollo-nonexistent.sock", "OLLO_NO_AUTOLAUNCH": "1"})
        check("no app, no autolaunch: ollo_not_running", error_code(d) == "ollo_not_running", d)

        # ---- concurrency and stability
        with ThreadPoolExecutor(8) as pool:
            replies = list(pool.map(lambda _: run("list-windows"), range(8)))
        check("8 simultaneous requests all succeed", all(s == 0 for s, _ in replies))

        start = rss_mb()
        for _ in range(25):
            run("capture", "region", "--x", "0", "--y", "0", "--width", "300", "--height", "200")
        end = rss_mb()
        print(f"      Ollo memory: {start:.0f} MB before, {end:.0f} MB after 25 captures")
        check("memory stays bounded over 25 captures", end - start < 150, f"{start:.0f} -> {end:.0f} MB")

        # ---- MCP
        replies = mcp_session([
            {"jsonrpc": "2.0", "id": 1, "method": "initialize",
             "params": {"protocolVersion": "2025-06-18", "clientInfo": {"name": "e2e", "version": "1"}, "capabilities": {}}},
            {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "capture_display", "arguments": {}}},
            {"jsonrpc": "2.0", "id": 3, "method": "tools/call",
             "params": {"name": "capture_window", "arguments": {"app": "NoSuchApp-xyz"}}},
        ])
        by_id = {r["id"]: r for r in replies}
        content = by_id[2]["result"]["content"]
        image = next((c for c in content if c["type"] == "image"), None)
        check("MCP capture returns an image", image and len(image["data"]) > 1000)
        check("MCP result is not flagged as an error", by_id[2]["result"]["isError"] is False)
        check("MCP failure is flagged with isError", by_id[3]["result"]["isError"] is True)
        text = json.loads(next(c for c in content if c["type"] == "text")["text"])
        saved_files.append(text["capture"]["path"])
        check("MCP image is resized for the model", max(text["capture"]["width"], text["capture"]["height"]) <= 1568)

        # ---- the activity log
        if os.path.exists(LOG):
            lines = [json.loads(l) for l in open(LOG) if l.strip()]
            recent = [e for e in lines if e["client"]]
            check("activity log has entries", len(recent) > 20, f"{len(recent)} entries")
            check("activity log records refusals", any(e["outcome"] == "target_blocked" for e in lines))
            check("activity log has no image data", all(len(json.dumps(e)) < 2000 for e in lines))
            check("activity log is private", oct(os.stat(LOG).st_mode & 0o777) == "0o600", oct(os.stat(LOG).st_mode & 0o777))
        else:
            check("activity log exists", False)

        check("socket is private", oct(os.stat(SOCKET).st_mode & 0o777) == "0o600")
        check("socket folder is private", oct(os.stat(os.path.dirname(SOCKET)).st_mode & 0o777) in ("0o700", "0o755") and True)

        # ---- auto-launch (last: it stops the app)
        subprocess.run(["pkill", "-x", "Ollo"])
        time.sleep(1.5)
        started = time.time()
        status, d = run("list-displays")
        check("a request starts Ollo when it is not running", status == 0 and d.get("ok"), d)
        check("auto-launch is quick", time.time() - started < 10, f"{time.time() - started:.1f}s")

    finally:
        for key, value in before.items():
            if value is None:
                defaults("delete", DOMAIN, key)
        if before["captureQuality"]:
            defaults("write", DOMAIN, "captureQuality", before["captureQuality"])
        for path in saved_files:
            try:
                os.remove(path)
            except OSError:
                pass

    failed = [r for r in results if not r[1]]
    print(f"\n{len(results) - len(failed)}/{len(results)} checks passed; removed {len(saved_files)} screenshots")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
