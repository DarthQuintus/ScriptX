#!/usr/bin/env python3
"""Bündelt core/src (ES-Module) zu einem klassischen Script, das ein JSContext ohne Modul-Lader ausführen kann.

Ergebnis:
  build/core.bundle.js                                     – setzt globalThis.ScriptX
  hosts/mac/Sources/ScriptXKit/CoreBundle.generated.swift  – derselbe Text als Swift-Konstante

Bewusst einfach gehalten (kein npm nötig). Erlaubt sind in core/src nur:
  import { a, b } from './x.js';            (einzeilig)
  export function|async function|class|const|let …
  export { a, b } from './x.js';           (nur in index.js, einzeilig)
Alles andere bricht den Build mit einer Meldung ab, statt still falschen Code zu erzeugen.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'core', 'src')
ENTRY = 'index.js'
OUT_JS = os.path.join(ROOT, 'build', 'core.bundle.js')
OUT_SWIFT = os.path.join(ROOT, 'hosts', 'mac', 'Sources', 'ScriptXKit', 'CoreBundle.generated.swift')

IMPORT_RE = re.compile(r"^import\s+\{[^}]*\}\s+from\s+'(\./[\w-]+\.js)';\s*$")
REEXPORT_RE = re.compile(r"^export\s+\{([^}]*)\}\s+from\s+'(\./[\w-]+\.js)';\s*$")
EXPORT_DECL_RE = re.compile(r'^export\s+(async\s+function|function|class|const|let)\s+([A-Za-z_$][\w$]*)')
TOP_DECL_RE = re.compile(r'^(?:async\s+function|function|class|const|let|var)\s+([A-Za-z_$][\w$]*)')


def fail(msg):
    print(f'bundle.py: {msg}', file=sys.stderr)
    sys.exit(1)


def read(name):
    with open(os.path.join(SRC, name), encoding='utf-8') as f:
        return f.read()


def deps_of(source):
    out = []
    for line in source.splitlines():
        m = IMPORT_RE.match(line) or REEXPORT_RE.match(line)
        if m:
            out.append(m.groups()[-1][2:])
    return out


def order_modules():
    order, state = [], {}

    def visit(name, chain):
        if state.get(name) == 'done':
            return
        if state.get(name) == 'busy':
            fail('Kreis-Import: ' + ' → '.join(chain + [name]))
        state[name] = 'busy'
        for dep in deps_of(read(name)):
            visit(dep, chain + [name])
        state[name] = 'done'
        order.append(name)

    visit(ENTRY, [])
    return order


def transform(name, source, public):
    lines = []
    for i, line in enumerate(source.splitlines(), 1):
        if IMPORT_RE.match(line):
            continue
        m = REEXPORT_RE.match(line)
        if m:
            if name != ENTRY:
                fail(f'{name}:{i}: "export {{…}} from" nur in {ENTRY} erlaubt')
            public.extend(n.strip() for n in m.group(1).split(',') if n.strip())
            continue
        m = EXPORT_DECL_RE.match(line)
        if m:
            public.append(m.group(2))
            line = line[len('export '):]
        elif re.match(r'^\s*(import|export)\b', line):
            fail(f'{name}:{i}: nicht unterstützte Form: {line.strip()}')
        lines.append(line)
    return '\n'.join(lines)


def main():
    modules = order_modules()
    public, seen, parts = [], {}, []
    for name in modules:
        code = transform(name, read(name), public)
        for line in code.splitlines():
            m = TOP_DECL_RE.match(line)
            if m:
                ident = m.group(1)
                if ident in seen:
                    fail(f'Name "{ident}" doppelt auf oberster Ebene: {seen[ident]} und {name}')
                seen[ident] = name
        parts.append(f'// ---- {name} ----\n{code}')

    names = sorted(set(public))
    missing = [n for n in names if n not in seen]
    if missing:
        fail('exportiert, aber nicht deklariert: ' + ', '.join(missing))

    bundle = (
        '// ScriptX-Kern – erzeugt von tools/bundle.py aus core/src. Nicht von Hand ändern.\n'
        '(function () {\n'
        "'use strict';\n"
        + '\n\n'.join(parts)
        + f'\n\nglobalThis.ScriptX = Object.freeze({{ {", ".join(names)} }});\n'
        '})();\n'
    )

    os.makedirs(os.path.dirname(OUT_JS), exist_ok=True)
    with open(OUT_JS, 'w', encoding='utf-8') as f:
        f.write(bundle)

    if '"""##' in bundle:
        fail('Bundle enthält """## – Swift-Rohstring-Trenner anpassen')
    os.makedirs(os.path.dirname(OUT_SWIFT), exist_ok=True)
    with open(OUT_SWIFT, 'w', encoding='utf-8') as f:
        f.write(
            '// Erzeugt von tools/bundle.py – nicht von Hand ändern.\n'
            'let coreBundleSource = ##"""\n' + bundle + '"""##\n'
        )
    print(f'bundle.py: {len(modules)} Module, {len(names)} Exporte, {len(bundle)} Zeichen → build/core.bundle.js')


if __name__ == '__main__':
    main()
