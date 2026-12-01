#!/usr/bin/env python3
"""Capture App Store screenshots by driving the demo inventory in a simulator.

The UI test `SwiftBoxUITests/StoreScreenshotsUITests` walks through the screens
used on the listing and writes a marker for each one. This script watches the
markers and takes one plain and one masked `simctl` screenshot as soon as a
screen is ready, then merges them with `scripts/island-only.swift` (black
Dynamic Island, square corners, no alpha).

    scripts/capture-store-screenshots.py en
    scripts/capture-store-screenshots.py fr --udid <simulator-udid>

Screenshots land in `docs/screenshots/<locale>/6.3/` (iPhone 17 Pro,
1206 × 2622). Set `SIMULATOR_UDID` instead of `--udid` if you prefer an
environment variable.
"""
import argparse
import glob
import os
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUNDLE = "app.swiftbox.ios.uitests.xctrunner"  # the UI test runner owns the markers
SCREENS = [
    ("01", "01-items"),
    ("02", "02-item"),
    ("03", "03-edit-photos"),
    ("04", "04-locations"),
    ("05", "05-tags"),
]
LOCALES = {"en": ("en", "en_US"), "fr": ("fr", "fr_FR")}

parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
parser.add_argument("locale", choices=LOCALES, help="demo data and app language")
parser.add_argument("--udid", default=os.environ.get("SIMULATOR_UDID"),
                    help="booted iPhone 17 Pro simulator (default: $SIMULATOR_UDID)")
parser.add_argument("--output", help="destination folder (default: docs/screenshots/6.3 for fr, "
                                     "docs/screenshots/en/6.3 for en)")
args = parser.parse_args()
if not args.udid:
    parser.error("pass --udid or set SIMULATOR_UDID")

language, locale = LOCALES[args.locale]
if args.output:
    output = args.output
elif args.locale == "fr":
    output = os.path.join(ROOT, "docs", "screenshots", "6.3")
else:
    output = os.path.join(ROOT, "docs", "screenshots", args.locale, "6.3")
work = os.path.join(os.environ.get("TMPDIR", "/tmp"), "swiftbox-store-screens")
os.makedirs(output, exist_ok=True)
os.makedirs(work, exist_ok=True)
for old in glob.glob(os.path.join(work, "*")):
    os.remove(old)


def data_container():
    """The UI test runner's data container, or None while it is not installed."""
    try:
        path = subprocess.run(["xcrun", "simctl", "get_app_container", args.udid, BUNDLE, "data"],
                              capture_output=True, text=True, timeout=10).stdout.strip()
    except subprocess.TimeoutExpired:
        return None
    return path or None


def marker(name):
    container = data_container()
    if not container:
        return None
    path = os.path.join(container, "Documents", f"screen-{name}")
    return path if os.path.exists(path) else None


container = data_container()
if container:
    for old in glob.glob(os.path.join(container, "Documents", "screen-*")):
        os.remove(old)

subprocess.run(["xcrun", "simctl", "boot", args.udid], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run(["xcrun", "simctl", "bootstatus", args.udid, "-b"], check=True,
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
subprocess.run(["xcrun", "simctl", "status_bar", args.udid, "override", "--time", "9:41",
                "--batteryState", "charged", "--batteryLevel", "100",
                "--cellularBars", "4", "--wifiBars", "3"], check=True)

log_path = os.path.join(work, "xcodebuild.log")
log = open(log_path, "w")
env = dict(os.environ,
           TEST_RUNNER_STORE_SCREENSHOTS="1",
           TEST_RUNNER_STORE_SCREENSHOT_LANGUAGE=language,
           TEST_RUNNER_STORE_SCREENSHOT_LOCALE=locale)
process = subprocess.Popen(
    ["xcodebuild", "test", "-scheme", "SwiftBox",
     "-destination", f"platform=iOS Simulator,id={args.udid}",
     "-only-testing:SwiftBoxUITests/StoreScreenshotsUITests"],
    cwd=ROOT, stdout=log, stderr=subprocess.STDOUT, env=env)

deadline = time.time() + 1200
try:
    for name, file_name in SCREENS:
        while True:
            if marker(name):
                break
            if process.poll() is not None:
                log.close()
                print(f"xcodebuild exited before screen {name}")
                print(open(log_path).read()[-4000:])
                sys.exit(1)
            if time.time() > deadline:
                process.kill()
                print(f"timeout waiting for screen {name}")
                sys.exit(1)
            time.sleep(0.2)
        time.sleep(0.8)
        plain = os.path.join(work, f"{name}-plain.png")
        masked = os.path.join(work, f"{name}-masked.png")
        subprocess.run(["xcrun", "simctl", "io", args.udid, "screenshot", plain], check=True,
                       stdout=subprocess.DEVNULL)
        subprocess.run(["xcrun", "simctl", "io", args.udid, "screenshot", "--mask=black", masked],
                       check=True, stdout=subprocess.DEVNULL)
        destination = os.path.join(output, f"{file_name}.png")
        subprocess.run(["swift", os.path.join(ROOT, "scripts", "island-only.swift"),
                        plain, masked, destination], check=True)
        print("saved", destination, flush=True)
finally:
    if process.poll() is None:
        process.wait()
    log.close()
    subprocess.run(["xcrun", "simctl", "status_bar", args.udid, "clear"], check=False)

if process.returncode != 0:
    print(open(log_path).read()[-4000:])
    sys.exit(process.returncode)
