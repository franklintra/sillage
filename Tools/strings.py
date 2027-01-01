#!/usr/bin/env python3
"""Writes the string catalogs from Strings/*.json, where the keys are the English texts and the values the French ones.

Each area of the app has its own file. `InfoPlist.json` holds the texts of the permissions.
With `--check` it writes nothing. Both ways it fails when a text of the code has no French.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STRING = r'"((?:[^"\\]|\\.)*)"'
CALLS = r"(?:Text|Label|Button|LabeledContent|Section|Toggle|Picker|Tab|TextField|DatePicker|Stepper|Menu|Link|NavigationLink|ProgressView|Gauge|ContentUnavailableView|ShareLink"
CALLS += r"|navigationTitle|progress|confirmationDialog|alert|accessibilityLabel|accessibilityHint|IntentDescription|LocalizedStringResource|String\(localized:|title: LocalizedStringResource =)"


def catalog(texts):
    strings = {k: {"localizations": {"fr": {"stringUnit": {"state": "translated", "value": v}}}} for k, v in sorted(texts.items())}
    return json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"}, ensure_ascii=False, indent=2) + "\n"


def used(folder):
    found = {}
    for path in (ROOT / folder).rglob("*.swift"):
        code = path.read_text()
        texts = set(re.findall(CALLS + r"\(?\s*" + STRING, code)) | set(re.findall(r'case \.\w+(?:\([^)]*\))?: ' + STRING, code))
        texts |= {t for pair in re.findall(r'\? "([^"]+)" : "([^"]+)"', code) for t in pair}
        for text in texts:
            if re.search(r"[A-Za-z]{2}", re.sub(r"\\\([^)]*\)", "", text)) and not re.fullmatch(r"[a-z0-9_.\-/]+", text):
                found[text] = path.name
    return found


def matches(text, keys):
    """An interpolation stands for any format specifier."""
    if text in keys:
        return True
    parts = re.split(r"\\\((?:[^()]|\([^()]*\))*\)", text)
    pattern = r"%(?:\d+\$)?(?:@|lld|d|lf|f|\.\d+f|#@\w+@)".join(re.escape(p.replace('\\"', '"')) for p in parts)
    return any(re.fullmatch(pattern, k) for k in keys)


files = {p.stem: json.loads(p.read_text()) for p in sorted((ROOT / "Strings").glob("*.json"))}
info = files.pop("InfoPlist")
french = {}
for area, texts in files.items():
    for key, value in texts.items():
        if french.get(key, value) != value:
            sys.exit(f"{area}.json: two French texts for {key!r}")
        french[key] = value
folders = [f for f in ("App", "Widgets") if (ROOT / f).is_dir()]
# Shared holds no catalog: its texts come from that of the app or of the widgets.
missing = sorted(f"{name}: {text}" for f in folders + ["Shared"] for text, name in used(f).items() if text != "Sillage" and not matches(text, french))
if missing:
    sys.exit("no French in Strings/*.json for:\n  " + "\n  ".join(missing))
if "--check" not in sys.argv:
    for f in folders:
        (ROOT / f / "Localizable.xcstrings").write_text(catalog(french))
    (ROOT / "App/InfoPlist.xcstrings").write_text(catalog(info))
