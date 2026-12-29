#!/usr/bin/env python3
"""Rename the engine's helper apps to 司南's own names, and patch the engine binary's
helper-name literals in place.

Why (2026-12-29): macOS names the firewall prompt ("Do you want the application "…"
to accept incoming network connections?") after the bundle directory / executable
the engine launches, not after CFBundleName. The engine (Chromium, prebuilt) carries
seven hard-coded C strings for the helper names — and their lengths are baked into
the code: a shorter name makes every helper fail to launch (engine falls back to
spawning its own main binary). So each literal is replaced byte-for-byte at the
SAME length (all of them are ASCII except the new base name; UTF-8 byte counts are
checked). The bundle directories, executables and CFBundleIdentifier are renamed
with it, so the firewall sees a fresh identity (old ad-hoc-era entries no longer
collide) and the prompt shows "司南 App (Services)".

Usage:
  rename-helpers.py <Cra Framework.framework> [--verify-only] [--allow-partial]

  default         patch literals and rename helpers (idempotent — a copy already
                  renamed is accepted and only checked)
  --verify-only   change nothing; fail unless every helper is renamed and every
                  literal is patched
  --allow-partial tolerate missing helpers/literals (scripts/dev.sh runs on a
                  made-up engine in scripts/test-dev-app.sh that has one helper
                  and no literals). scripts/build.sh never passes this.

Offsets are never hard-coded: literals are matched with NUL boundaries, exactly
once each (the plain name also occurs inside the path template, hence the NULs).
"""
import os
import plistlib
import sys

# (old bundle/executable name, new name, new CFBundleIdentifier)
HELPERS = [
    ("Cra Helper", "司南 App", "cn.sinanbrowser.helper"),
    ("Cra Helper (Renderer)", "司南 App (Renderer)", "cn.sinanbrowser.helper.renderer"),
    ("Cra Helper (GPU)", "司南 App (GPU)", "cn.sinanbrowser.helper.gpu"),
    ("Cra Helper (Alerts)", "司南 App (Alerts)", "cn.sinanbrowser.helper.alerts"),
    ("Cra Helper (Aperitif)", "司南 App (Services)", "cn.sinanbrowser.helper.services"),
    ("Cra Helper (Aperitif Renderer)", "司南 App (Web Page Renderer)", "cn.sinanbrowser.helper.web-renderer"),
    ("Cra Helper (Aperitif GPU)", "司南 App (Graphics GPU)", "cn.sinanbrowser.helper.graphics-gpu"),
    ("Cra Helper (Aperitif Alerts)", "司南 App (Alerts Notifier)", "cn.sinanbrowser.helper.alerts-notifier"),
]

# NUL-delimited C string literals in the engine binary, old -> new. Every pair is
# the same number of UTF-8 bytes (checked below); the "(Renderer)" / "(GPU)" /
# "(Alerts)" suffixes carry no brand and stay as they are.
LITERALS = [
    ("Cra Helper", "司南 App"),
    ("Cra Helper.app/Contents/MacOS/Cra Helper", "司南 App.app/Contents/MacOS/司南 App"),
    (" (Aperitif)", " (Services)"),
    (" (Aperitif Renderer)", " (Web Page Renderer)"),
    (" (Aperitif GPU)", " (Graphics GPU)"),
    (" (Aperitif Alerts)", " (Alerts Notifier)"),
]

for old, new in LITERALS:
    if len(old.encode()) != len(new.encode()):
        raise SystemExit(
            "rename-helpers.py: internal error: %r (%d bytes) -> %r (%d bytes) is not length-preserving"
            % (old, len(old.encode()), new, len(new.encode())))


def find_all(data, needle):
    out, start = [], 0
    while True:
        i = data.find(needle, start)
        if i < 0:
            return out
        out.append(i)
        start = i + 1


def fail(msg):
    print("rename-helpers.py: " + msg, file=sys.stderr)
    raise SystemExit(1)


def resolve_framework(path):
    """Return (framework_dir, version_dir, engine_binary)."""
    fw = os.path.abspath(path)
    if not os.path.isdir(fw):
        fail("no framework directory at " + fw)
    versions = os.path.join(fw, "Versions")
    current = os.path.join(versions, "Current")
    if os.path.islink(current) or os.path.isdir(current):
        ver = os.path.realpath(current)
    else:
        entries = [d for d in os.listdir(versions) if os.path.isdir(os.path.join(versions, d))]
        if len(entries) != 1:
            fail("cannot resolve Versions/Current under " + fw)
        ver = os.path.join(versions, entries[0])
    name = os.path.basename(fw)
    if name.endswith(".framework"):
        name = name[: -len(".framework")]
    binary = os.path.join(ver, name)
    if not os.path.isfile(binary):
        # Framework executable may be named after Info.plist CFBundleExecutable.
        plist = os.path.join(ver, "Resources", "Info.plist")
        if os.path.isfile(plist):
            with open(plist, "rb") as f:
                exe = plistlib.load(f).get("CFBundleExecutable")
            if exe:
                binary = os.path.join(ver, exe)
    if not os.path.isfile(binary):
        fail("no engine framework binary under " + ver)
    return fw, ver, binary


def patch_literals(binary, allow_partial, verify_only):
    with open(binary, "rb") as f:
        data = f.read()
    patched, already, absent, errors = 0, 0, [], []
    new_offsets = {}
    for old, new in LITERALS:
        ob = b"\0" + old.encode() + b"\0"
        nb = b"\0" + new.encode() + b"\0"
        old_hits = find_all(data, ob)
        new_hits = find_all(data, nb)
        if len(old_hits) > 1:
            errors.append("literal %r occurs %d times (expected 1) — engine layout changed, check by hand"
                          % (old, len(old_hits)))
            continue
        if len(old_hits) == 1:
            if verify_only:
                errors.append("literal %r is still the old name" % old)
                continue
            if len(new_hits) != 0:
                errors.append("literal %r: both old and new present" % old)
                continue
            off = old_hits[0] + 1
            data = data[:off] + new.encode() + data[off + len(old.encode()):]
            patched += 1
            new_offsets[new] = off
        else:
            if len(new_hits) == 1:
                already += 1
                new_offsets[new] = new_hits[0] + 1
            elif len(new_hits) > 1:
                errors.append("new literal %r occurs %d times" % (new, len(new_hits)))
            else:
                if verify_only or not allow_partial:
                    errors.append("literal %r not found (and its new form %r not found either)" % (old, new))
                else:
                    absent.append(old)
    if errors:
        for e in errors:
            print("rename-helpers.py: " + e, file=sys.stderr)
        raise SystemExit(1)
    if patched and not verify_only:
        with open(binary, "r+b") as f:
            f.write(data)
    if verify_only:
        print("helpers: engine literals verified (%d new-name literals)" % len(new_offsets))
    else:
        print("helpers: engine literals patched=%d already=%d absent=%d" % (patched, already, len(absent)))


def rename_helpers(ver, allow_partial, verify_only):
    helpers_dir = os.path.join(ver, "Helpers")
    if not os.path.isdir(helpers_dir):
        fail("no Helpers directory under " + ver)
    errors, handled = [], []
    for old, new, bundle_id in HELPERS:
        old_app = os.path.join(helpers_dir, old + ".app")
        new_app = os.path.join(helpers_dir, new + ".app")
        if os.path.isdir(old_app) and os.path.isdir(new_app):
            errors.append("%s and %s both exist" % (old + ".app", new + ".app"))
            continue
        if verify_only:
            if not os.path.isdir(new_app):
                errors.append("%s.app missing" % new)
                continue
            if os.path.isdir(old_app):
                errors.append("%s.app still present" % old)
                continue
        elif os.path.isdir(old_app):
            macos = os.path.join(old_app, "Contents", "MacOS")
            old_exe = os.path.join(macos, old)
            new_exe = os.path.join(macos, new)
            if not os.path.isfile(old_exe):
                errors.append("%s.app has no executable %s" % (old, old))
                continue
            os.rename(old_exe, new_exe)
            os.rename(old_app, new_app)
        elif not os.path.isdir(new_app):
            if not allow_partial:
                errors.append("%s.app missing (expected to rename %s.app)" % (new, old))
            continue
        # Check/patch the plist whether just renamed or already renamed.
        plist_path = os.path.join(new_app, "Contents", "Info.plist")
        try:
            with open(plist_path, "rb") as f:
                info = plistlib.load(f)
        except Exception as e:  # noqa: BLE001
            errors.append("%s.app Info.plist unreadable: %s" % (new, e))
            continue
        want_exe = new
        want_id = bundle_id
        ok_exe = info.get("CFBundleExecutable") == want_exe
        ok_id = info.get("CFBundleIdentifier") == want_id
        if not (ok_exe and ok_id):
            if verify_only:
                errors.append("%s.app Info.plist: CFBundleExecutable=%r (want %r), CFBundleIdentifier=%r (want %r)"
                              % (new, info.get("CFBundleExecutable"), want_exe,
                                 info.get("CFBundleIdentifier"), want_id))
                continue
            info["CFBundleExecutable"] = want_exe
            info["CFBundleIdentifier"] = want_id
            with open(plist_path, "wb") as f:
                plistlib.dump(info, f, fmt=plistlib.FMT_XML)
        handled.append((new, bundle_id))
    # Anything left over that looks like an old helper must have been handled.
    leftovers = [n for n in os.listdir(helpers_dir) if n.startswith("Cra Helper") and n.endswith(".app")]
    if leftovers and not allow_partial:
        errors.append("old helper apps still in Helpers: %s" % ", ".join(sorted(leftovers)))
    if errors:
        for e in errors:
            print("rename-helpers.py: " + e, file=sys.stderr)
        raise SystemExit(1)
    if verify_only:
        print("helpers: verified %d helpers renamed" % len(handled))
    else:
        print("helpers: renamed/verified %d helpers" % len(handled))
        for name, bundle_id in handled:
            print("  %s.app\t%s" % (name, bundle_id))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = {a for a in sys.argv[1:] if a.startswith("--")}
    unknown = flags - {"--verify-only", "--allow-partial"}
    if unknown or len(args) != 1:
        print(__doc__.strip().split("\n\n")[0], file=sys.stderr)
        print("usage: rename-helpers.py <Cra Framework.framework> [--verify-only] [--allow-partial]", file=sys.stderr)
        raise SystemExit(2)
    verify_only = "--verify-only" in flags
    allow_partial = "--allow-partial" in flags
    fw, ver, binary = resolve_framework(args[0])
    patch_literals(binary, allow_partial, verify_only)
    rename_helpers(ver, allow_partial, verify_only)


if __name__ == "__main__":
    main()
