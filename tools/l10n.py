#!/usr/bin/env python3
"""Übersetzungen der Mac-App (String Catalogs, Ausgangssprache Deutsch, dazu Englisch).

  tools/l10n.py sync              Xcode-Bau mit Text-Auszug, danach alle Catalogs abgleichen (neue Texte rein, veraltete raus)
  tools/l10n.py missing           Texte ohne englische Fassung auflisten (Ausgabe als JSON-Vorlage)
  tools/l10n.py add <datei.json>  englische Fassungen eintragen: {"deutscher Text": "English text", …}

Ablauf nach neuen Texten: sync → missing > /tmp/en.json → Werte übersetzen → add /tmp/en.json → missing (muss {} sein).
Texte, die nicht im Code stehen (z. B. über String.LocalizationValue(variable)), tragen wir von Hand mit
"extractionState": "manual" ein – sync lässt sie stehen.
"""
import glob, json, os, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
MAC = os.path.join(ROOT, 'hosts/mac')
# Catalog → Ordner der Zwischenergebnisse (Ziel im Xcode-Bau)
CATALOGS = {
    'App/Localizable.xcstrings': 'ScriptX.build',
    'Widget/Localizable.xcstrings': 'ScriptXWidget.build',
    'Sources/ScriptXKit/Localizable.xcstrings': 'ScriptXKit-t.build',
    'Sources/ScriptXWidgetKit/Localizable.xcstrings': 'ScriptXWidgetKit-t.build',
}
DERIVED = os.path.join(ROOT, 'build/L10nDerivedData')


def load(path):
    with open(os.path.join(MAC, path), encoding='utf-8') as f:
        return json.load(f)


def save(path, data):
    with open(os.path.join(MAC, path), 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write('\n')


def sync():
    subprocess.run([sys.executable, os.path.join(ROOT, 'tools/bundle.py')], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(['xcodebuild', '-project', os.path.join(MAC, 'ScriptX.xcodeproj'), '-scheme', 'ScriptX',
                    '-configuration', 'Debug', '-derivedDataPath', DERIVED, 'SWIFT_EMIT_LOC_STRINGS=YES',
                    'CODE_SIGNING_ALLOWED=NO', 'build', '-quiet'], check=True)
    inter = os.path.join(DERIVED, 'Build/Intermediates.noindex/ScriptX.build/Debug')
    for catalog, target in CATALOGS.items():
        files = glob.glob(os.path.join(inter, target, '**/*.stringsdata'), recursive=True)
        if not files:
            print(f'{catalog}: keine .stringsdata gefunden', file=sys.stderr)
            continue
        subprocess.run(['xcrun', 'xcstringstool', 'sync', os.path.join(MAC, catalog), '--stringsdata', *files], check=True)
        data = load(catalog)
        stale = [k for k, v in data['strings'].items() if v.get('extractionState') == 'stale']
        for k in stale:
            del data['strings'][k]
        save(catalog, data)
        print(f'{catalog}: {len(data["strings"])} Texte, {len(stale)} veraltete entfernt')


def missing_entries():
    out = {}
    for catalog in CATALOGS:
        for k, v in load(catalog)['strings'].items():
            if v.get('shouldTranslate') is False or 'en' in v.get('localizations', {}):
                continue
            out[k] = ''
    return out


def add(path):
    with open(path, encoding='utf-8') as f:
        en = json.load(f)
    for catalog in CATALOGS:
        data = load(catalog)
        for k, v in data['strings'].items():
            if v.get('shouldTranslate') is False or 'en' in v.get('localizations', {}):
                continue
            if en.get(k):
                v.setdefault('localizations', {})['en'] = {'stringUnit': {'state': 'translated', 'value': en[k]}}
        save(catalog, data)
    left = missing_entries()
    print(f'noch ohne Englisch: {len(left)}')


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'sync':
        sync()
    elif cmd == 'missing':
        print(json.dumps(missing_entries(), ensure_ascii=False, indent=2))
    elif cmd == 'add' and len(sys.argv) == 3:
        add(sys.argv[2])
    else:
        print(__doc__)
        sys.exit(2)
