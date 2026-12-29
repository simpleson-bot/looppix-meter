#!/usr/bin/env python3
"""Offline checks for the Swift calls and the three dictionaries. No Swift SDK needed."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
assets = root / 'Assets'
languages = ('zh-Hans', 'zh-Hant', 'en')


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def unique(items):
    result = dict(items)
    require(len(result) == len(items), 'duplicate resource key')
    return result


def read(path):
    return json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=unique)


def fields(value):
    return sorted(re.findall(r'\{(\w+)\}', value))


tables = [read(assets / 'i18n' / (lang + '.json')) for lang in languages]
base = tables[0]
for language, table in zip(languages, tables):
    require(table.keys() == base.keys(), f'{language}: missing or extra keys')
    for key, value in table.items():
        require(isinstance(value, str) and value.strip(), f'{language}: empty {key}')
        require(fields(value) == fields(base[key]), f'{language}: wrong fields for {key}')
        require(not re.search(r'[{}]', re.sub(r'\{\w+\}', '', value)), f'{language}: malformed field in {key}')
places = read(assets / 'place-names.json')
traditional = read(assets / 'place-names-zh-Hant.json')
for section in ('cities', 'regions'):
    def pairs(resource):
        return {(country, name) for country, names in resource[section].items() for name in names}
    require(pairs(places) == pairs(traditional), 'place mismatch in ' + section)
require(traditional['countries']['NZ'] == '紐西蘭', 'missing Hong Kong country names')

# The index parser deliberately preserves its Chinese prompt patterns and storage markers.
allowed = {
    'I18n.swift': {'--- 繁體中文 ---'},
    'ToolSettings.swift': {'简体中文', '繁體中文'},
    'main.swift': {'纽约', '纽约州', '紐約', '紐約州'},
    'PurityPage.swift': {'国A'},  # line-height measurement
}
calls = re.compile(r'\bI18n\.(t|f|plural)\(')
used = set()
count = 0
for path in sorted((root / 'Sources').glob('*/*.swift')):
    text = path.read_text(encoding='utf-8')
    for number, line in enumerate(text.splitlines(), 1):
        if line.strip().startswith('//') or path.name == 'TaskInstruction.swift':
            continue
        for value in re.findall(r'"([^"\n]*[\u3400-\u9fff][^"\n]*)"', line):
            require(value in allowed.get(path.name, ()), f'{path.name}:{number}: untranslated literal')
    for match in calls.finditer(text):
        start = match.end()
        place = f'{path.name}:{text.count(chr(10), 0, start) + 1}'
        literal = re.match(r'"([\w.-]+)"', text[start:])
        require(literal, f'{place}: use a literal key')
        key = literal[1]
        kind = match[1]
        keys = [key + '.one', key + '.other'] if kind == 'plural' else [key]
        # Keep nested calls independent. Look only at this argument dictionary.
        depth, names = 1, []
        for token in re.finditer(r'"(?:\\.|[^"\\])*"\s*:|"(?:\\.|[^"\\])*"|[()\[\]]', text[start:]):
            part = token[0]
            if part in ('(', '['):
                depth += 1
            elif part in (')', ']'):
                depth -= 1
                if not depth:
                    break
            elif depth == 2 and part.endswith(':'):
                names.append(part.split('"')[1])
        require(depth == 0, f'{place}: unterminated call')
        for name in keys:
            require(name in base, f'{place}: missing {name}')
            require(sorted(names) == fields(base[name]), f'{place}: check fields for {name}: {names}')
            used.add(name)
        count += 1
unused = sorted(key for key in base if key.startswith('mac.') and key not in used)
require(not unused, f'Unused Mac keys: {unused}')
print(f'PASS: {len(base)} keys x 3, {len(used)} referenced keys, {count} Swift calls')
