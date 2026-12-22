#!/bin/bash
# Regenerates core/ChromiumPrivateStrings.swift from the locale.pak files of the Chrome and Brave copies installed on
# this Mac. Reads only those files and each app's Info.plist. Never opens a browser, never reads a profile or a
# preference, writes nothing but standard output.
#
#   tools/chromium-private-strings.sh > core/ChromiumPrivateStrings.swift
#
# Resource IDs change between browser versions, so none is written here: each ID is found by matching the English
# string in en.lproj, and every other locale is aligned with English by that ID. A string that is not found, a
# locale without it, or a template without a single $1 stops the script loudly. The browser version each table came
# from is recorded, and Proxa refuses to read a browser whose installed major version is more than two ahead of it
# (core/PrivateWindow.swift, `chromiumMargin`), so the table must be regenerated with each browser release
# (tools/release-check.sh compares it with the installed browsers).
#
# Edge is not covered: no copy was installed when this script was written, so its English strings could not be
# checked. Proxa refuses every Edge read until an Edge entry is added below and generated from a real copy.
#
# Which Accessibility attribute shows each string is an assumption that a person checks on a real Mac
# (docs/ManualTests.md, "Private window signals"). The strings themselves are the browsers' own, as installed.
set -eu
chrome="${CHROME_APP:-/Applications/Google Chrome.app}"
brave="${BRAVE_APP:-/Applications/Brave Browser.app}"
/usr/bin/python3 -I - "$chrome" "$brave" <<'PY'
import os, plistlib, re, struct, sys, unicodedata

chrome_app, brave_app = sys.argv[1], sys.argv[2]

# Our name for each string, and the English string whose resource ID is looked up in en.lproj. English is compared
# with runs of white space folded to one space, so an ICU plural message matches however it is laid out. A name
# ending in Plural is an ICU plural message: every branch is kept as its own label, with # standing for the count.
def plural(one, other):
    return "{0, plural, =1 {%s} other {%s} }" % (one, other)

browsers = [
    ("chrome", chrome_app, "Google Chrome Framework.framework", [
        ("avatar", "Incognito"),
        ("avatarPlural", plural("Incognito", "Incognito (#)")),
        ("openPlural", plural("Incognito", "# open Incognito windows")),
        ("marker", "(Incognito)"),
        ("badge", "You're Incognito"),
        ("titleTemplate", "$1 (Incognito)"),
        ("guest", "Guest"),
        ("guestPlural", plural("Guest", "Guest (#)")),
        ("guestTemplate", "$1 (Guest)"),
        ("headline", "You\u2019ve gone Incognito"),
        ("guestHeadline", "You're browsing as a Guest"),
    ]),
    ("brave", brave_app, "Brave Browser Framework.framework", [
        ("avatar", "Private"),
        ("avatarPlural", plural("Private", "Private (#)")),
        ("openPlural", plural("Private", "# open Private windows")),
        ("marker", "(Private)"),
        ("badge", "You're Private"),
        ("titleTemplate", "$1 (Private)"),
        ("guest", "Guest"),
        ("guestPlural", plural("Guest", "Guest (#)")),
        ("guestTemplate", "$1 (Guest)"),
        ("headline", "You\u2019ve gone Private"),
        ("window", "Private Window"),
    ]),
]

def load(path):
    # A Chromium data pack: version 4 or 5 header, a table of (resource ID, offset), then the strings.
    with open(path, "rb") as handle:
        data = handle.read()
    version = struct.unpack("<I", data[:4])[0]
    if version == 5:
        encoding = data[4]
        count = struct.unpack("<H", data[8:10])[0]
        offset = 12
    elif version == 4:
        count = struct.unpack("<I", data[4:8])[0]
        encoding = data[8]
        offset = 9
    else:
        sys.exit("Chromium strings: unknown pack version %d in %s" % (version, path))
    entries = [struct.unpack("<HI", data[offset + i * 6:offset + i * 6 + 6]) for i in range(count + 1)]
    out = {}
    for i in range(count):
        rid, start = entries[i]
        end = entries[i + 1][1]
        raw = data[start:end]
        try:
            out[rid] = raw.decode("utf-16-le") if encoding == 2 else raw.decode("utf-8")
        except UnicodeDecodeError:
            continue
    return out

def encode(text):
    # Dashes and invisible characters are written as <U+XXXX>, so the repository holds no dash characters.
    out = []
    for ch in text:
        code = ord(ch)
        invisible = unicodedata.category(ch) in ("Cc", "Cf", "Zs", "Zl", "Zp") and ch != " "
        if invisible or 0x2010 <= code <= 0x2015 or ch in "<>\\":
            out.append("<U+%04X>" % code)
        else:
            out.append(ch)
    return "".join(out)

def marker(template):
    return template.replace("$1", "").strip()

def squash(text):
    return " ".join(text.split())

def branches(message):
    # The text of every branch of an ICU plural message, in order, without duplicates.
    body = message.split("plural,", 1)[1] if "plural," in message else ""
    found = []
    for _, text in re.findall(r"(=?\w+)\s*\{([^{}]*)\}", body):
        text = text.strip()
        if text and text not in found:
            found.append(text)
    return found

rows = []
summary = []
for name, app, framework, keys in browsers:
    info_path = os.path.join(app, "Contents", "Info.plist")
    if not os.path.isfile(info_path):
        sys.exit("Chromium strings: %s not installed at %s" % (name, app))
    with open(info_path, "rb") as handle:
        version = plistlib.load(handle).get("CFBundleShortVersionString", "")
    if not version or not version.split(".")[0].isdigit():
        sys.exit("Chromium strings: %s has no readable version" % name)
    resources = os.path.join(app, "Contents", "Frameworks", framework, "Versions", "Current", "Resources")
    if os.path.basename(os.path.realpath(os.path.dirname(resources))) != version:
        sys.exit("Chromium strings: %s framework version does not match its Info.plist version %s" % (name, version))
    english_path = os.path.join(resources, "en.lproj", "locale.pak")
    if not os.path.isfile(english_path):
        sys.exit("Chromium strings: %s has no en.lproj/locale.pak" % name)
    english = load(english_path)
    ids = {}
    for ours, text in keys:
        found = sorted(rid for rid, value in english.items() if squash(value) == squash(text))
        if not found:
            sys.exit("Chromium strings: %s English string not found for %s: %s" % (name, ours, text))
        ids[ours] = found
    folders = sorted(entry[:-6] for entry in os.listdir(resources) if entry.endswith(".lproj")
                     and os.path.isfile(os.path.join(resources, entry, "locale.pak")))
    problems = []
    browser_rows = []
    fallbacks = []
    base_values = {}
    locales = 0
    for locale in folders:
        table = load(os.path.join(resources, locale + ".lproj", "locale.pak"))
        gendered = any(locale.endswith(suffix) for suffix in ("_FEMININE", "_MASCULINE", "_NEUTER"))
        base = locale.rsplit("_", 1)[0] if gendered else locale
        if not gendered:
            locales += 1
        for ours, _ in keys:
            values = []
            for rid in ids[ours]:
                value = table.get(rid)
                if gendered and value is None:
                    # A grammatical gender pack holds only the strings that differ from its base locale.
                    continue
                if value is None:
                    # The browser shows its English string for an ID a locale pack lacks, so that is what is kept.
                    value = english[rid]
                    fallbacks.append("%s:%s" % (locale, ours))
                if not value.strip():
                    problems.append("%s %s: %s" % (name, locale, ours))
                    continue
                # Kept as the browser shows it, no-break spaces included; Proxa folds white space when it compares.
                value = value.strip()
                if ours.endswith("Template"):
                    if value.count("$1") != 1 or len(marker(value)) < 3:
                        problems.append("%s %s: %s has no single $1 or too short a marker" % (name, locale, ours))
                        continue
                parts = branches(value) if ours.endswith("Plural") else [value]
                if not parts:
                    problems.append("%s %s: %s is not a plural message" % (name, locale, ours))
                    continue
                for part in parts:
                    if part not in values:
                        values.append(part)
            for value in values:
                if gendered and value in base_values.get((base, ours), []):
                    continue
                if not gendered:
                    base_values.setdefault((locale, ours), []).append(value)
                browser_rows.append("%s\t%s\t%s\t%s" % (name, locale, ours, encode(value)))
    if problems:
        sys.exit("Chromium strings: missing or malformed strings: " + "; ".join(problems))
    rows.append("%s\t_version\t_\t%s" % (name, version))
    rows.extend(browser_rows)
    summary.append("%s %s, %d locales, %d English fallbacks (%s)" % (name, version, locales, len(fallbacks), " ".join(fallbacks) or "none"))

print("// Generated by tools/chromium-private-strings.sh from the installed browsers' locale.pak files. Do not edit by hand.")
print("// Each line: browser, locale folder, our name for the string, the string. <U+XXXX> stands for one character.")
print("// A _version line records the browser version the rows came from: " + "; ".join(summary) + ".")
print("// Which Accessibility attribute carries each string is an assumption a person confirms (docs/ManualTests.md).")
print("enum ChromiumPrivateStrings {")
print("    static let table: String = #\"\"\"")
for row in rows:
    print(row)
print("\"\"\"#")
print("}")
PY
