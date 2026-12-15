#!/usr/bin/env python3
"""Keeps the mod's translations in step with its sources (docs/tweaks.md, Localization).

  scripts/check-strings.py          check, exit 1 on a problem
  scripts/check-strings.py --sync   also rewrite en.lproj from Retrine's SGL(...) and Pixie's SAPL(...) calls

Checks: every SGL(@"key", @"English") key is well formed and stands for one English text; en.lproj holds exactly
those keys and texts; every other .lproj has the same keys, and each translation reads the same format specifiers
(kind and number, in argument order; %2$@ may reorder them); the bundle's Info.plist and tables lint; and the
source files pass no new untranslated text to a row, section, alert, label or title list (scripts/strings-allow.txt
lists the deliberate exceptions, such as brand names)."""
import base64, datetime, os, plistlib, re, subprocess, sys, shutil
import xml.etree.ElementTree as ET
from xml.parsers.expat import ExpatError

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SOURCES = os.path.join(ROOT, 'tweak', 'Sources')
PIXIE_SOURCES = os.path.join(ROOT, 'NativeDownloads', 'src')
BUNDLE = os.path.join(ROOT, 'tweak', 'layout', 'Library', 'Application Support', 'Retrine.bundle')
ALLOW = os.path.join(ROOT, 'scripts', 'strings-allow.txt')
KEY = re.compile(r'^[a-z0-9]+(\.[a-z0-9_]+)+$')
problems = []

def problem(msg):
    problems.append(msg)

# --- Objective-C literals --------------------------------------------------------------------------------------
LITERAL_TOKEN = re.compile(
    r'//[^\n]*|/\*[\s\S]*?(?:\*/|\Z)|\'(?:\\[\s\S]|[^\'\\\n])*\'?|(?P<objc>@)?"(?P<content>(?:\\[\s\S]|[^"\\\n])*)"?'
)
NON_WS = re.compile(r'\S')

def literals(text):
    """@"..." literals, adjacent ones joined, comments and char literals skipped: (start, end, raw content)."""
    units, cur = [], None
    for m in LITERAL_TOKEN.finditer(text):
        content = m.group('content')
        if content is None:
            continue
        s, e = m.start(), m.end()
        if cur and NON_WS.search(text, cur[1], s) is None:
            cur = (cur[0], e, cur[2] + content, cur[3])
        else:
            if cur: units.append(cur)
            cur = (s, e, content, m.group('objc') is not None)
    if cur: units.append(cur)
    return [(s, e, t) for s, e, t, objc in units if objc]

def unescape(s):
    if '\\' not in s:
        return s
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            d = s[i + 1]
            if d in 'uU' and re.match(r'[0-9a-fA-F]{4}', s[i + 2:i + 6]):
                out.append(chr(int(s[i + 2:i + 6], 16))); i += 6; continue
            out.append({'n': '\n', 't': '\t', 'r': '\r', '"': '"', '\\': '\\', "'": "'", '0': '\0'}.get(d, d)); i += 2; continue
        out.append(c); i += 1
    return ''.join(out)

def escape(s):
    return s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\t', '\\t')

# --- format specifiers, read the way Core/SGLocalize.m reads them -------------------------------------------------
# A character-by-character port of specifiers() in tweak/Sources/Core/SGLocalize.m, not a pattern: "%" pairs are skipped
# as they come, a position is only the digits followed by "$", then flags and digits, a length modifier, and a conversion
# out of a fixed set; every other "%" is text.
FLAGS = '0123456789.-+#*'
MODIFIERS = 'hlqLzjt'
CONVERSIONS = '@dDiuUxXoOfFeEgGaAcCsSp'

def _in(chars, c):
    """Whether c is a character of the C string `chars`, as the source's strchr() calls see it: a NUL is a member,
    because strchr() finds the terminator."""
    return ord(c) < 128 and (c == '\0' or c in chars)

def _nsi(v):
    """v as an NSInteger: the source's arithmetic is 64-bit and wraps, as it does on the device."""
    return (v + 2 ** 63) % 2 ** 64 - 2 ** 63

def specifiers(s):
    """{position: type}, '*' for a width or precision read from the arguments; None when one position is read as
    two types (Core/SGLocalize.m then never uses the translation). Port of Core/SGLocalize.m's own specifiers()."""
    found, nxt = {}, 1
    def read(pos, kind):
        before = found.get(pos)
        if before is not None and before != kind: return False
        found[pos] = kind
        return True
    i, length = 0, len(s)
    while i < length:
        if s[i] != '%':
            i += 1; continue
        j = i + 1
        if j < length and s[j] == '%':
            i = j + 1; continue
        position, digits = 0, j
        while digits < length and '0' <= s[digits] <= '9':
            position = _nsi(position * 10 + ord(s[digits]) - ord('0'))
            digits += 1
        if digits > j and digits < length and s[digits] == '$': j = digits + 1
        else: position = 0
        stars = 0
        while j < length and _in(FLAGS, s[j]):
            if s[j] == '*': stars += 1
            j += 1
        start = j
        while j < length and _in(MODIFIERS, s[j]): j += 1
        if j >= length: i += 1; continue
        if not _in(CONVERSIONS, s[j]): i += 1; continue
        if not position:
            for _ in range(stars):
                if not read(nxt, '*'): return None
                nxt = _nsi(nxt + 1)
        elif stars:
            return None   # a positional conversion with a * width: nothing uses one, so it is never trusted
        if not read(position or nxt, s[start:j + 1]): return None
        nxt = _nsi((position or nxt) + 1)
        i = j + 1
    return found

# --- .strings ----------------------------------------------------------------------------------------------------
STR_ENTRY = re.compile(r'\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
def read_strings(path):
    text = open(path, encoding='utf-8').read()
    text = re.sub(r'/\*.*?\*/', '', text, flags=re.S)
    text = re.sub(r'(?m)^\s*//.*$', '', text)
    table, pos = {}, 0
    for m in STR_ENTRY.finditer(text):
        if text[pos:m.start()].strip():
            problem(f'{os.path.relpath(path, ROOT)}: cannot read near {text[pos:m.start()].strip()[:40]!r}')
        key, value = unescape(m.group(1)), unescape(m.group(2))
        if key in table: problem(f'{os.path.relpath(path, ROOT)}: {key} appears twice')
        table[key] = value
        pos = m.end()
    if text[pos:].strip(): problem(f'{os.path.relpath(path, ROOT)}: cannot read near {text[pos:].strip()[:40]!r}')
    return table

def write_strings(path, table, header):
    lines = [header, '']
    group = None
    for key in sorted(table):
        g = '.'.join(key.split('.')[:2])
        if group is not None and g != group: lines.append('')
        group = g
        lines.append(f'"{key}" = "{escape(table[key])}";')
    open(path, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')

# --- sources -----------------------------------------------------------------------------------------------------
LOCALIZE_CALL = re.compile(r'\b(?:SGL|SAPL)\(\s*$')
ROW_CALL = re.compile(r'\bSG(?:Switch|Hide|Shown|Option|Unstable|Flag|Kill|Stat|Action|Warning|Page|Choice|Slider|Menu|Link|StatAction)Row\(|\bSG(?:Noted)?Section\(|SGModPage alloc')
UI_BEFORE = re.compile(
    r'(?:\bSG\w*Row\(|\bSG(?:Noted)?Section\(|\b(?:choice|menu|page|switch|option|hide|flag|kill|stat|action)Row\(|'
    r'initWithTitle:|\bintro:|\bfooter:|alertControllerWithTitle:|\bmessage:|actionWithTitle:|menuWithTitle:|setTitle:|'
    r'SGPickColor\(|\.(?:title|subtitle|text|placeholder|info|warning|choiceFooter|accessibilityLabel|accessibilityHint|'
    r'accessibilityValue|prompt)\s*=)\s*$')
LIST_BEFORE = re.compile(r'(?:@\[|,)\s*$')
LIST_LINE = re.compile(r'Row\(|choiceNotes|\.menu\s*=|SGNotedSection')
ARRAY_TITLES = re.compile(r'\b(?:quickItems|fieldLabels|buttonTitles|tabTitles|itemTitles)\b')
NESTED_ROW_TITLE = re.compile(r'(?:@\[\s*@\[|\]\s*,\s*@\[)\s*$')
PIXIE_UI_BEFORE = re.compile(
    r'(?:\bSAPSettingsCell\([^,\n]+,|\bSAP(?:Download)?Message\(|\bslotMessage:|'
    r'\b(?:title|subtitle|message)\s*=)\s*$')
PIXIE_LIST_LINE = re.compile(r'\b(?:titles|title)\s*=')
LOG_LINE = re.compile(r'SGLog\(|NSLog\(')
PAREN_COMMA_BEFORE = re.compile(r'\)\s*,\s*$')
DOUBLE_ARRAY_BEFORE = re.compile(r'@\[\s*@\[')
TITLE_LIST_VAR = re.compile(r'\b(?:fieldLabels|buttonTitles|tabTitles|itemTitles)\b')
ALPHA_TWO = re.compile(r'[A-Za-z].*[A-Za-z]', re.S)

def source_files():
    for root in (SOURCES, PIXIE_SOURCES):
        for base, _, names in os.walk(root):
            for name in names:
                if name.endswith(('.m', '.x', '.xm', '.mm', '.inc')):
                    yield os.path.join(base, name)

def scan_sources():
    used, ui = {}, []
    for path in sorted(source_files()):
        text = open(path, encoding='utf-8').read()
        pixie = os.path.commonpath((path, PIXIE_SOURCES)) == PIXIE_SOURCES
        rel = os.path.relpath(path, ROOT if pixie else SOURCES)
        units = literals(text)
        for index, (s, e, raw) in enumerate(units):
            before = text[max(0, s - 200):s]
            previous = units[index - 1] if index else None
            if previous and text[previous[1]:s].strip() == ',' and \
               LOCALIZE_CALL.search(text[max(0, previous[0] - 200):previous[0]]):
                key, english = unescape(previous[2]), unescape(raw)
                if not KEY.match(key): problem(f'{rel}: badly formed key {key!r}')
                prev = used.get(key)
                if prev and prev[0] != english:
                    problem(f'{rel}: {key} stands for two texts: {prev[0]!r} ({prev[1]}) and {english!r}')
                used.setdefault(key, (english, rel))
                continue
            if LOCALIZE_CALL.search(before): continue   # the key itself
            line_start = text.rfind('\n', 0, s) + 1
            line_end = text.find('\n', s)
            line = text[line_start:line_end if line_end >= 0 else len(text)]
            if LOG_LINE.search(line): continue
            is_ui = UI_BEFORE.search(before) or (LIST_BEFORE.search(before) and LIST_LINE.search(line)) or \
                    (PAREN_COMMA_BEFORE.search(before) and 'Row(' in line) or \
                    (pixie and (PIXIE_UI_BEFORE.search(before) or
                                (LIST_BEFORE.search(before) and PIXIE_LIST_LINE.search(line))))
            if not is_ui:
                if NESTED_ROW_TITLE.search(before) and ARRAY_TITLES.search(text[max(0, s - 250):s]):
                    is_ui = True
                elif LIST_BEFORE.search(before) and not DOUBLE_ARRAY_BEFORE.search(before) and \
                     TITLE_LIST_VAR.search(text[max(0, s - 250):s]):
                    is_ui = True
            if is_ui:
                text_ = unescape(raw)
                # Words, not identifiers: a space, or a capital first. Flag keys and symbol names have neither.
                if ALPHA_TWO.search(text_) and (' ' in text_.strip() or text_[:1].isupper()):
                    ui.append((rel, text.count('\n', 0, s) + 1, text_))
    return used, ui

PLIST_VALUE_TAGS = frozenset({'dict', 'array', 'string', 'integer', 'real', 'true', 'false', 'date', 'data'})
PLIST_INT_RE = re.compile(r'^[+-]?(?:0[xX][0-9A-Fa-f]+|[0-9]+)\Z')
PLIST_REAL_RE = re.compile(
    r'^(?:[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?|[+-]?(?:inf|infinity)|nan)\Z',
    re.IGNORECASE,
)
PLIST_DATE_RE = re.compile(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\Z')
PLIST_INT_MIN = -(1 << 63)
PLIST_INT_MAX = (1 << 64) - 1

def _validate_plist_element(elem):
    tag = elem.tag
    if tag not in PLIST_VALUE_TAGS:
        raise ValueError(f'unknown plist tag <{tag}>')
    if tag == 'dict':
        if (elem.text or '').strip():
            raise ValueError('unexpected text inside <dict>')
        children = list(elem)
        if len(children) % 2 != 0:
            raise ValueError('<dict> has odd number of children')
        for i in range(0, len(children), 2):
            key_elem, val_elem = children[i], children[i + 1]
            if key_elem.tag != 'key' or len(key_elem) != 0:
                raise ValueError(f'expected leaf <key> in <dict>, found <{key_elem.tag}>')
            if (key_elem.tail or '').strip() or (val_elem.tail or '').strip():
                raise ValueError('unexpected text inside <dict>')
            _validate_plist_element(val_elem)
    elif tag == 'array':
        if (elem.text or '').strip():
            raise ValueError('unexpected text inside <array>')
        for child in elem:
            if (child.tail or '').strip():
                raise ValueError('unexpected text inside <array>')
            _validate_plist_element(child)
    elif tag in ('true', 'false'):
        if len(elem) != 0 or (elem.text or '').strip():
            raise ValueError(f'<{tag}> must be empty')
    else:
        if len(elem) != 0:
            raise ValueError(f'<{tag}> cannot have child elements')
        raw_text = elem.text or ''
        if tag == 'integer':
            text = raw_text.lstrip()
            if not PLIST_INT_RE.match(text):
                raise ValueError(f'invalid <integer> value {raw_text!r}')
            base = 16 if text.lstrip('+-').startswith(('0x', '0X')) else 10
            value = int(text, base)
            if not (PLIST_INT_MIN <= value <= PLIST_INT_MAX):
                raise ValueError(f'<integer> out of 64-bit range: {raw_text!r}')
        elif tag == 'real':
            text = raw_text.lstrip()
            if not PLIST_REAL_RE.match(text):
                raise ValueError(f'invalid <real> value {raw_text!r}')
        elif tag == 'date':
            if not PLIST_DATE_RE.match(raw_text):
                raise ValueError(f'invalid <date> value {raw_text!r}')
            datetime.datetime.strptime(raw_text, '%Y-%m-%dT%H:%M:%SZ')
        elif tag == 'data':
            compact = re.sub(r'\s+', '', raw_text)
            base64.b64decode(compact, validate=True)

def lint_plist_fallback(path):
    """Strict plist check used when macOS plutil is unavailable."""
    with open(path, 'rb') as f:
        raw = f.read()
    if raw.startswith(b'bplist00'):
        data = plistlib.loads(raw, fmt=plistlib.FMT_BINARY)
    else:
        root = ET.fromstring(raw)
        if root.tag != 'plist':
            raise ValueError(f'unexpected root tag <{root.tag}>')
        if (root.text or '').strip() or len(root) != 1 or (root[0].tail or '').strip():
            raise ValueError('<plist> must contain a single root value')
        _validate_plist_element(root[0])
        data = plistlib.loads(raw, fmt=plistlib.FMT_XML)
    if not isinstance(data, dict):
        raise ValueError('Info.plist root is not a dictionary')

def main():
    sync = '--sync' in sys.argv
    used, ui = scan_sources()
    en_path = os.path.join(BUNDLE, 'en.lproj', 'Localizable.strings')
    english = {k: v[0] for k, v in used.items()}
    if sync:
        write_strings(en_path, english, '/* Retrine\'s English, written by scripts/check-strings.py --sync from SGL(...) and SAPL(...) source calls. Historical license and Pixie lookup keys remain stable. */')
    en = read_strings(en_path) if os.path.exists(en_path) else {}
    for k in sorted(set(english) - set(en)): problem(f'en.lproj lacks {k} (run scripts/check-strings.py --sync)')
    for k in sorted(set(en) - set(english)): problem(f'en.lproj has {k}, which no SGL(...) uses (run --sync)')
    for k in sorted(set(en) & set(english)):
        if en[k] != english[k]: problem(f'en.lproj {k} reads {en[k]!r}, the source {english[k]!r} (run --sync)')
    langs = sorted(d for d in os.listdir(BUNDLE) if d.endswith('.lproj') and d != 'en.lproj')
    for lang in langs:
        path = os.path.join(BUNDLE, lang, 'Localizable.strings')
        table = read_strings(path)
        for k in sorted(set(english) - set(table)): problem(f'{lang} lacks {k}: {english[k]!r}')
        for k in sorted(set(table) - set(english)): problem(f'{lang} has {k}, which no SGL(...) uses')
        for k in sorted(set(table) & set(english)):
            read, wanted = specifiers(table[k]), specifiers(english[k])
            if read is None or wanted is None or read != wanted:
                problem(f'{lang} {k}: specifiers {read} differ from the English {wanted}')
            if not table[k].strip(): problem(f'{lang} {k} is empty')
    allowed = set()
    if os.path.exists(ALLOW):
        for line in open(ALLOW, encoding='utf-8'):
            line = line.rstrip('\n')
            if line and not line.startswith('#'):
                allowed.add(tuple(line.split('\t', 1)) if '\t' in line else ('*', line))
    for rel, line, text in ui:
        if ('*', text) in allowed or (rel, text) in allowed: continue
        problem(f'{rel}:{line}: untranslated text {text!r}: wrap it in SGL(@"key", ...) or list it in scripts/strings-allow.txt')
    info_plist = os.path.join(BUNDLE, 'Info.plist')
    if shutil.which('plutil'):
        targets = [info_plist] + [os.path.join(BUNDLE, d, 'Localizable.strings') for d in ['en.lproj'] + langs]
        r = subprocess.run(['plutil', '-lint', *targets], capture_output=True, text=True)
        if r.returncode:
            detail = '\n'.join(
                line for line in (r.stdout + '\n' + r.stderr).splitlines()
                if line.strip() and not line.endswith(': OK')
            )
            problem(f'plutil: {detail or r.stdout.strip() or r.stderr.strip()}')
    else:
        try:
            lint_plist_fallback(info_plist)
        except (OSError, plistlib.InvalidFileException, ET.ParseError, ExpatError, ValueError) as exc:
            problem(f'{os.path.relpath(info_plist, ROOT)}: invalid plist: {exc}')
    for p in problems: print('check-strings:', p, file=sys.stderr)
    print(f'check-strings: {len(english)} keys, {len(langs)} translation(s), {len(problems)} problem(s)')
    sys.exit(1 if problems else 0)

if __name__ == '__main__':
    main()
