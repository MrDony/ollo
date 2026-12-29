#!/usr/bin/env python3
"""
End-to-end test of Ollo's real interface: it presses keys and drags the mouse in the
installed Ollo.app (through scripts/uidrive.swift) and checks the outcome on disk.

    scripts/e2e-ui.py [--shots DIR]

What it needs:
  - Ollo.app installed (scripts/build-app.sh --install)
  - Accessibility permission for the app that runs this script
  - an unlocked, awake screen. Do not use the keyboard or mouse while it runs.

It only sends keys while Ollo is the frontmost app (uidrive refuses otherwise). It restores
the settings it changes, removes the screenshots it takes, and puts back your clipboard text.
With --shots, screenshots of each step are kept in DIR (they show your screen).
"""
import glob
import json
import os
import plistlib
import re
import subprocess
import sys
import time
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOME = os.path.expanduser("~")
LIB = f"{HOME}/Library/Application Support/Ollo/Screenshots"
DOMAIN = "dev.ollo.Ollo"
CLI = f"{HOME}/Applications/Ollo.app/Contents/MacOS/ollo-cli"
UIDRIVE = "/tmp/ollo-uidrive"
SHOTS = None
results = []


def build_driver():
    if not os.path.exists(UIDRIVE) or os.path.getmtime(UIDRIVE) < os.path.getmtime(f"{ROOT}/scripts/uidrive.swift"):
        subprocess.run(["swiftc", "-O", f"{ROOT}/scripts/uidrive.swift", "-o", UIDRIVE], check=True)


def u(*args):
    proc = subprocess.run([UIDRIVE, *map(str, args)], capture_output=True, text=True)
    if proc.returncode != 0:
        raise RuntimeError(f"uidrive {args} failed ({proc.returncode}): {proc.stderr.strip()}")
    return proc.stdout.strip()


def front():
    return u("front")


def shot(name):
    if SHOTS:
        u("shot", f"{SHOTS}/{name}.png")


def defaults(*args):
    return subprocess.run(["defaults", *args], capture_output=True, text=True).stdout.strip()


# Settings the test changes. They are put back exactly as they were.
TOUCHED = ("captureQuality", "extraBlockedApps", "copyModeEnabled", "imageFormat", "showsCursor", "screenshotFolder",
           "shortcut.openOllo", "shortcut.captureScreen", "showsMenuBarIcon")


def read_settings():
    out = subprocess.run(["defaults", "export", DOMAIN, "-"], capture_output=True, check=True).stdout
    return plistlib.loads(out)


def restore_settings(original):
    for key in TOUCHED:
        if key not in original:
            defaults("delete", DOMAIN, key)
    current = read_settings()
    current.update({k: original[k] for k in TOUCHED if k in original})
    subprocess.run(["defaults", "import", DOMAIN, "-"], input=plistlib.dumps(current), check=True)


def library():
    return set(glob.glob(f"{LIB}/*.png"))


def pixels(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path], capture_output=True, text=True).stdout
    return int(re.search(r"pixelWidth: (\d+)", out).group(1)), int(re.search(r"pixelHeight: (\d+)", out).group(1))


def write_png(path, width=800, height=500):
    """A plain grey picture for the editor and library checks."""
    rows = b"".join(b"\x00" + bytes((235, 235, 235)) * width for _ in range(height))

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def check(name, condition, detail=""):
    results.append(bool(condition))
    print(("PASS  " if condition else "FAIL  ") + name + (f"   {detail}" if detail and not condition else ""))


def close_launcher():
    """Leave the launcher closed, whatever state a failed step left it in."""
    for _ in range(4):
        if front() != "dev.ollo.Ollo":
            return
        u("key", "escape")
        time.sleep(0.3)


def neutral_front():
    """Start from a normal state: some other app frontmost, the launcher closed."""
    close_launcher()

    if front() == "dev.ollo.Ollo":
        # Ollo can stay active with no window (for example after a previous failed run).
        subprocess.run(["open", "-b", "com.microsoft.VSCode"])
        time.sleep(1.0)

    return front()


def open_clean():
    """Open the launcher. Cards are picked by number, so the selected one does not matter."""
    u("open")


def choose(number):
    """Pick a launcher card: 1 window, 2 this screen, 3 other displays, 4 region."""
    u("key", number)


def region_overlay():
    """Open the launcher and start region selection with the keyboard."""
    open_clean()
    choose("4")
    time.sleep(0.8)


def new_files(before):
    return sorted(library() - before)


def wait_for_new_files(before, timeout=8.0):
    """A capture can take a few seconds the first time, so wait for the file."""
    deadline = time.time() + timeout

    while time.time() < deadline:
        files = new_files(before)

        if files:
            time.sleep(0.3)  # let the file finish being written
            return new_files(before)

        time.sleep(0.2)

    return []


def main():
    global SHOTS
    if "--shots" in sys.argv:
        SHOTS = sys.argv[sys.argv.index("--shots") + 1]
        os.makedirs(SHOTS, exist_ok=True)

    build_driver()
    subprocess.run(["open", "-g", f"{HOME}/Applications/Ollo.app"])
    time.sleep(2)

    start_front = neutral_front()
    original = read_settings()
    clipboard = subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
    created = []

    try:
        close_launcher()

        # Known starting state: Ollo's own folder, PNG, no user-blocked apps.
        for key in ("screenshotFolder", "imageFormat", "extraBlockedApps",
                    "shortcut.openOllo", "shortcut.captureScreen"):
            defaults("delete", DOMAIN, key)

        # Copy Mode off, switched in the app itself because it holds its own copy.
        if defaults("read", DOMAIN, "copyModeEnabled") == "1":
            u("open", "key", "c", "cmd", "wait", 0.3, "key", "escape", "wait", 0.5)

        # ---- opening and closing
        u("open")
        check("the shortcut opens the launcher", front() == "dev.ollo.Ollo")
        shot("launcher")
        u("key", "escape")
        time.sleep(0.4)
        check("Escape closes it and gives focus back", front() == start_front, f"{front()} vs {start_front}")

        u("open", "open")
        time.sleep(0.4)
        check("the shortcut toggles it closed again", front() == start_front, front())

        # ---- settings: Return steps through the choices, Left goes to the side bar
        defaults("write", DOMAIN, "captureQuality", "high")
        u("open", "key", "s", "cmd", "wait", 0.4)
        shot("settings")
        u("key", "return")
        check("Return after High goes round to Low", defaults("read", DOMAIN, "captureQuality") == "low")
        u("key", "return")
        check("Return again gives Medium", defaults("read", DOMAIN, "captureQuality") == "medium")
        u("key", "left", "wait", 0.3)
        shot("settings_side_bar")
        check("Left changes nothing", defaults("read", DOMAIN, "captureQuality") == "medium")
        u("key", "right", "wait", 0.3, "key", "return")
        check("Right goes back into the page", defaults("read", DOMAIN, "captureQuality") == "high")

        # ---- settings: change a shortcut and put it back
        # Count from the very top: the first rows are fixed.
        u(*["key", "up"] * 30, *["key", "down"] * 4)
        u("key", "return", "key", "k", "ctrl", "opt", "wait", 0.4)
        shot("settings_shortcut")
        check("recording saves the new shortcut", defaults("read", DOMAIN, "shortcut.openOllo") != "")
        u("key", "escape", "key", "escape")
        time.sleep(0.4)
        u("hotkey", "k")
        check("the new shortcut opens the launcher", front() == "dev.ollo.Ollo", front())
        u("key", "s", "cmd", "wait", 0.4, *["key", "up"] * 30, *["key", "down"] * 4)
        u("key", "delete", "cmd", "wait", 0.3)
        check("Command-Delete resets the shortcut", defaults("read", DOMAIN, "shortcut.openOllo") == "")
        u("key", "return", "key", "escape", "wait", 0.3)
        check("Escape while recording keeps the launcher open", front() == "dev.ollo.Ollo")

        # ---- settings: the AI activity log is the last row
        u(*["key", "down"] * 30, "key", "return", "wait", 0.6)
        shot("activity")
        u("key", "right", "key", "right", "key", "down", "wait", 0.3)
        shot("activity_failures")
        u("key", "escape", "wait", 0.3)
        check("Escape leaves the activity log but keeps the launcher", front() == "dev.ollo.Ollo")

        # ---- settings: add and remove a blocked app with the keyboard only
        # To "Block an app": go to the last row, then one up. Never count rows from the top;
        # a wrong row can open the folder chooser.
        u(*["key", "down"] * 30, "key", "up")
        u("key", "return", "type", "figma")
        shot("settings_typing")
        u("key", "return")
        blocked = defaults("read", DOMAIN, "extraBlockedApps")
        check("typing a name and pressing Return blocks that app", "figma" in blocked, blocked)

        u("key", "up", "key", "return")
        blocked = defaults("read", DOMAIN, "extraBlockedApps")
        check("Return on a blocked app removes it", "figma" not in blocked, blocked)

        # Removing a row leaves the focus on "Block an app".
        u("key", "return", "type", "abc", "key", "escape")
        check("Escape while typing cancels without adding", "abc" not in defaults("read", DOMAIN, "extraBlockedApps"))
        check("Escape while typing keeps the launcher open", front() == "dev.ollo.Ollo")

        u("key", "escape", "key", "escape")
        time.sleep(0.4)
        check("two more Escapes leave Settings and close the launcher", front() == start_front, front())

        # ---- region selection
        before = library()
        region_overlay()
        shot("region_overlay")
        u("drag", 300, 300, 800, 600, "wait", 0.3)
        shot("region_selected")
        u("key", "return")
        files = wait_for_new_files(before)
        created += files
        check("Return in region selection saves one screenshot", len(files) == 1, files)

        if files:
            check("a 500 x 300 pt region is 1000 x 600 px", pixels(files[0]) == (1000, 600), pixels(files[0]))

        check("the launcher is still open after capturing", front() == "dev.ollo.Ollo")
        shot("after_capture")
        close_launcher()

        before = library()
        region_overlay()
        u("drag", 900, 700, 500, 400, "wait", 0.3, "key", "return")
        files = wait_for_new_files(before)
        created += files
        check("dragging up and to the left works", len(files) == 1 and pixels(files[0]) == (800, 600),
              [pixels(f) for f in files])
        close_launcher()

        before = library()
        region_overlay()
        u("drag", 300, 300, 700, 500, "wait", 0.3, "key", "escape", "wait", 0.5)
        check("Escape cancels the selection and keeps the launcher", front() == "dev.ollo.Ollo")
        check("a cancelled selection saves nothing", not new_files(before))
        close_launcher()

        before = library()
        region_overlay()
        u("drag", 300, 300, 302, 301, "wait", 0.3, "key", "return", "wait", 0.8)
        files = new_files(before)
        created += files
        check("a tiny drag is ignored: Return captures nothing", not files)
        close_launcher()

        before = library()
        region_overlay()
        u("drag", 100, 100, 600, 400, "wait", 0.2, "drag", 700, 500, 1000, 800, "wait", 0.3, "key", "return")
        files = wait_for_new_files(before)
        created += files
        check("a second drag replaces the first selection", len(files) == 1 and pixels(files[0]) == (600, 600),
              [pixels(f) for f in files])
        close_launcher()

        # ---- adjusting a selection instead of drawing it again
        for name, steps, size in (
            ("dragging inside a selection moves it", ["drag", 400, 350, 600, 500], (400, 200)),
            ("dragging a corner resizes the selection", ["drag", 500, 400, 600, 500], (600, 400)),
            ("Option+arrow resizes by keyboard", ["key", "right", "opt", "shift"], (420, 200)),
        ):
            before = library()
            region_overlay()
            u("drag", 300, 300, 500, 400, "wait", 0.3, *steps, "wait", 0.3, "key", "return")
            files = wait_for_new_files(before)
            created += files
            check(name, len(files) == 1 and pixels(files[0]) == size, [pixels(f) for f in files])
            close_launcher()

        # ---- copy mode and the clipboard
        defaults("write", DOMAIN, "copyModeEnabled", "-bool", "false")
        subprocess.run(["pbcopy"], input="ollo-test-clipboard", text=True)
        before = library()
        open_clean()
        u("key", "c", "cmd")
        time.sleep(0.3)
        check("Command-C turns Copy Mode on", defaults("read", DOMAIN, "copyModeEnabled") == "1")
        choose("2")
        files = wait_for_new_files(before)
        created += files
        info = subprocess.run(["osascript", "-e", "clipboard info"], capture_output=True, text=True).stdout
        check("a capture with Copy Mode on is on the clipboard as an image", "PNGf" in info or "TIFF" in info, info)
        u("key", "c", "cmd")
        time.sleep(0.3)
        check("Command-C turns Copy Mode off again", defaults("read", DOMAIN, "copyModeEnabled") == "0")
        close_launcher()

        # ---- the pickers and the library
        open_clean()
        choose("1")
        time.sleep(2.0)
        shot("window_picker")
        check("Return on Window opens the picker", front() == "dev.ollo.Ollo")
        u("key", "escape", "wait", 0.3)
        choose("3")
        time.sleep(1.5)
        shot("display_picker")
        u("key", "escape", "wait", 0.3)
        close_launcher()

        u("open", "key", "r", "cmd", "wait", 1.0)
        shot("library")
        u("key", "down", "key", "down", "key", "up", "wait", 0.3)
        shot("library_navigated")
        check("the library opens and stays responsive", front() == "dev.ollo.Ollo")
        u("key", "escape", "key", "escape")
        time.sleep(0.4)

        # ---- editor, rename and trash, on a picture made for this test
        sample = f"{LIB}/zz-e2e.png"
        edited = f"{LIB}/zz-e2e edited.png"
        renamed = f"{LIB}/zz-e2e-renamed.png"
        write_png(sample)
        created += [sample, edited, renamed]

        u("open", "key", "r", "cmd", "wait", 1.5, "key", "e", "cmd", "wait", 1.5)
        u("drag", 500, 320, 700, 450, "wait", 0.3, "key", "s", "cmd", "shift", "wait", 1.5)
        check("Shift-Command-S in the editor saves a copy", os.path.exists(edited))
        check("the original is left alone", os.path.exists(sample) and pixels(sample) == (800, 500))
        u("key", "escape", "wait", 0.8)

        # The edit is newer, so remove it: the sample must be the selected (newest) file.
        if os.path.exists(edited):
            os.remove(edited)

        close_launcher()
        u("open", "key", "r", "cmd", "wait", 1.5)
        u("key", "n", "cmd", "wait", 0.5, "key", "a", "cmd", "type", "zz-e2e-renamed", "key", "return", "wait", 0.8)
        was_ours = os.path.exists(renamed) and not os.path.exists(sample)
        check("Command-N renames the selected screenshot", was_ours)

        # Only trash once the rename proved that the test's own file is selected.
        if was_ours:
            u("key", "delete", "cmd", "wait", 1.0)
            check("Command-Delete moves it to the Trash", not os.path.exists(renamed))
        u("key", "escape", "key", "escape")
        time.sleep(0.4)

        alive = subprocess.run(["pgrep", "-x", "Ollo"], capture_output=True).returncode == 0
        # ---- going to another app closes the launcher
        u("open", "wait", 1.0, "key", "s", "cmd", "wait", 0.4,
          *["key", "down"] * 30, "key", "return", "wait", 0.6, "key", "o", "cmd")
        time.sleep(3)
        check("showing the log file brings up Finder", front() == "com.apple.finder", front())
        u("open")
        time.sleep(2)
        check("the launcher was closed, so the shortcut opens it", front() == "dev.ollo.Ollo", front())
        close_launcher()

        check("Ollo is still running after all of this", alive)

    finally:
        close_launcher()
        restore_settings(original)
        if original.get("copyModeEnabled"):
            # The running app still has it off; restart so it matches the setting again.
            subprocess.run(["pkill", "-x", "Ollo"])
            time.sleep(1)
            subprocess.run(["open", "-g", f"{HOME}/Applications/Ollo.app"])
        subprocess.run(["pbcopy"], input=clipboard, text=True)
        for path in created:
            try:
                os.remove(path)
            except OSError:
                pass

    print(f"\n{sum(results)}/{len(results)} checks passed; removed {len(created)} screenshots")
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    main()
