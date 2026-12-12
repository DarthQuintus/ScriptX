#!/usr/bin/env python3
# Prüft, dass jedes Paket aus editor/deno.lock in THIRD-PARTY-NOTICES.md steht (Name und Version).
import json, sys, os
root = os.path.join(os.path.dirname(__file__), '..')
lock = json.load(open(os.path.join(root, 'editor/deno.lock')))
notices = open(os.path.join(root, 'THIRD-PARTY-NOTICES.md')).read()
missing = []
for key in lock.get('npm', {}):
    name, ver = key.rsplit('@', 1)
    if name.startswith('@esbuild') or name == 'esbuild':
        continue  # nur Bauwerkzeug, nicht im Editor enthalten
    if f'{name} {ver}' not in notices:
        missing.append(f'{name} {ver}')
if missing:
    print('THIRD-PARTY-NOTICES.md fehlt: ' + ', '.join(missing), file=sys.stderr)
    sys.exit(1)
print('Fremdbausteine: alle', len(lock.get('npm', {})), 'Pakete aufgeführt')
