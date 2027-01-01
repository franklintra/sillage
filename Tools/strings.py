#!/usr/bin/env python3
"""Writes the two string catalogs from the French texts below. The keys are the English texts.

`--check` only says which texts of the views have no French.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FRENCH = {
    "Chosen": "Choisi",
    "In this app": "Dans l’app",
    "Folder": "Dossier",
    "Measures": "Mesures",
    "Waiting for iCloud": "En attente d’iCloud",
    "Choose a folder in iCloud Drive: the files go there, and their copy on this iPhone is removed once iCloud has them. Workouts are FIT files, and each day of measures is a JSON file.":
        "Choisis un dossier dans iCloud Drive : les fichiers y vont, et leur copie sur cet iPhone s’efface une fois qu’iCloud les a. Les séances sont des fichiers FIT, et chaque jour de mesures est un fichier JSON.",
    "Write everything again": "Tout réécrire",
    "Write every file again?": "Réécrire tous les fichiers ?",
    "The files that did not change stay as they are.": "Les fichiers qui n’ont pas changé restent tels quels.",
    "Sillage has no server and makes no network call. iOS keeps Apple Health closed while the iPhone is locked, so the files follow when you unlock it.":
        "Sillage n’a pas de serveur et ne se connecte jamais au réseau. iOS ferme Apple Santé quand l’iPhone est verrouillé, donc les fichiers suivent au déverrouillage.",
    "Your health data, as files you own": "Tes données de santé, dans tes propres fichiers",
    "Sillage reads Apple Health and writes each workout and each day in a folder of your choice. New data follows on its own.":
        "Sillage lit Apple Santé et écrit chaque séance et chaque jour dans le dossier de ton choix. Les nouvelles données suivent toutes seules.",
    "Allow Apple Health": "Autoriser Apple Santé",
    "Workouts": "Séances",
    "Last export": "Dernier export",
    "Not yet": "Pas encore",
    "Writing workouts: %lld": "Écriture des séances : %lld",
    "Writing the last days": "Écriture des derniers jours",
    "Going back in time: %@": "Retour en arrière : %@",
    "Past days": "Jours passés",
    "The first export takes a while. Keep the app open, or let it go on when the iPhone charges.":
        "Le premier export prend du temps. Garde l’app ouverte, ou laisse-la continuer pendant la charge de l’iPhone.",
    "All past days are written": "Tous les jours passés sont écrits",
    "The folder cannot be opened. Choose it again.": "Le dossier ne s’ouvre pas. Choisis-le à nouveau.",
    "The iPhone was locked. The export goes on at the next unlock.": "L’iPhone était verrouillé. L’export reprend au prochain déverrouillage.",
    "A change applies to the next days that are written.": "Un changement vaut pour les prochains jours écrits.",
}
INFO = {
    "NSHealthShareUsageDescription": "Sillage lit tes séances et tes mesures pour les écrire dans le dossier que tu choisis. Rien n’est envoyé ailleurs.",
    "NSHealthUpdateUsageDescription": "Seule la version de test écrit des données inventées, pour vérifier l’export.",
}


def catalog(texts):
    strings = {k: {"localizations": {"fr": {"stringUnit": {"state": "translated", "value": v}}}} for k, v in sorted(texts.items())}
    return json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"}, ensure_ascii=False, indent=2) + "\n"


code = "\n".join(p.read_text() for p in (ROOT / "App").glob("*View.swift"))
used = set(re.findall(r'(?:Text|Label|Button|LabeledContent|navigationTitle|progress|confirmationDialog)\("((?:[^"\\]|\\.)*)"', code))
used |= {text for pair in re.findall(r'\? "([^"]+)" : "([^"]+)"', code) for text in pair}
used |= set(re.findall(r'case \.\w+: "((?:[^"\\]|\\.)*)"', code))
used = {re.sub(r"\\\(day\)", "%@", re.sub(r"\\\(count\)", "%lld", u)) for u in used}
used.discard("Sillage")     # the name of the app is the same everywhere
missing = sorted(u for u in used if u not in FRENCH and not u.startswith("\\("))
unused = sorted(k for k in FRENCH if k not in used)
if missing or unused:
    sys.exit(f"no French: {missing}\nnot used: {unused}")
if "--check" not in sys.argv:
    (ROOT / "App/Localizable.xcstrings").write_text(catalog(FRENCH))
    (ROOT / "App/InfoPlist.xcstrings").write_text(catalog(INFO))
