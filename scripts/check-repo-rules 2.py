#!/usr/bin/env python3
"""Check source conventions that do not need an SDK, Logos, or a running app."""
import argparse
from contextlib import redirect_stderr, redirect_stdout
import io
import json
import os
import re
import runpy
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit


SOURCES = Path("tweak/Sources")
STRINGS = runpy.run_path(str(Path(__file__).with_name("check-strings.py")))
EN_TABLE = Path(STRINGS["BUNDLE"]).relative_to(STRINGS["ROOT"]) / "en.lproj/Localizable.strings"
ONBOARDING = SOURCES / "App/Onboarding/Onboarding.h"
LAYERS = {"Headers": -1, "Core": 0, "Diagnostics": 0, "Settings": 1,
          "Shared": 2, "Native": 3, "Redesigned": 3, "App": 4}
PAGE_HEADERS = {Path("NativeDownloads/src/UI") / name for name in
                ("SpotifyPageContract.h", "PixiePageNavigation.h")}
SOURCE_SUFFIXES = {".h", ".hpp", ".m", ".mm", ".x", ".xm", ".inc", ".c", ".cpp", ".swift"}
KEY_EXCEPTIONS = {
    "Core/SGPrefs.h": {"SGKeyDriverTokenRotated": "vitrine.private.driver.token.rotated"},
    "Redesigned/Player/Player.h": {
        "SGRKeyVisualiserStyle": "spotifyglass.visualizer.shader",
        "SGRKeyVisualiserShuffle": "spotifyglass.visualizer.shuffle",
        "SGRKeyVisualiserShuffleHome": "spotifyglass.visualizer.shuffle.home",
        "SGRKeyVisualiserIgnoreHeat": "spotifyglass.visualizer.ignoreHeat",
        "SGRKeyVisualiserParams": "spotifyglass.visualizer.params",
    },
    # Notification payload fields and a Keychain service, not preferences.
    "Redesigned/Home/Home.h": {"SGRHomeFollowingListKey": "followingList"},
    "Shared/AnimatedArtwork/SGAlbumCovers.h": {
        "SGAlbumCoverChangedURIsKey": "uris", "SGAlbumCoverChangeKindKey": "kind",
        "SGAlbumCoverChangeKeys": "keys",
    },
    "Shared/WireGuard/SGWGCredentials.h": {"SGWGKeychainService": "Vitrine.WireGuard"},
}
CROSS_THREAD = {"NSUserDefaultsDidChangeNotification", "AVAudioSessionRouteChangeNotification"}
FLAG_PREAMBLES = {
    "Redesigned/Album/AlbumField.x", "Redesigned/Home/HomeSections.x", "Redesigned/Kit/SGRGlassDesign.x",
    "Redesigned/Player/PlayerField.x", "Redesigned/Playlist/PlaylistField.x",
}
IMPORT = re.compile(r'(?m)^[ \t]*#\s*(?:include|import)\s*["<]([^">]+)[">]')
LEXEME = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"""[\s\S]*?"""|"(?:\\[\s\S]|[^"\\])*"|'
                    r"'(?:\\[\s\S]|[^'\\])*'")


def _blank(s):
    if "\n" not in s:
        return " " * len(s)
    return "\n".join(" " * len(line) for line in s.split("\n"))


def mask(text, keep_strings=False):
    if keep_strings:
        return LEXEME.sub(lambda m: _blank(m[0]) if m[0][0] == "/" else m[0], text)
    return LEXEME.sub(lambda m: _blank(m[0]), text)


def mask_both(text):
    code_parts = []
    uncommented_parts = []
    pos = 0
    for m in LEXEME.finditer(text):
        start, end = m.start(), m.end()
        if start > pos:
            chunk = text[pos:start]
            code_parts.append(chunk)
            uncommented_parts.append(chunk)
        s = m[0]
        blank = _blank(s)
        code_parts.append(blank)
        uncommented_parts.append(blank if s[0] == "/" else s)
        pos = end
    if pos < len(text):
        tail = text[pos:]
        code_parts.append(tail)
        uncommented_parts.append(tail)
    return "".join(code_parts), "".join(uncommented_parts)


def visible(code, position):
    """The source before this use, excluding closed sibling scopes."""
    scopes = [[]]
    start = 0
    for m in re.finditer(r"[{}]", code[:position]):
        scopes[-1].append(code[start:m.start()])
        if m[0] == "{":
            scopes.append([])
        elif len(scopes) > 1:
            scopes.pop()
            scopes[-1].append(";")
        start = m.end()
    scopes[-1].append(code[start:position])
    return "{".join("".join(scope) for scope in scopes)


CLOSING_RE = {"(": re.compile(r"[()]"), "{": re.compile(r"[{}]"), "[": re.compile(r"[\[\]]")}
ENCLOSING_RE = {"{}": re.compile(r"[{}]"), "()[]{}": re.compile(r"[()\[\]{}]")}


def closing(code, start):
    char = code[start]
    depth = 0
    for m in CLOSING_RE[char].finditer(code, start):
        depth += 1 if m[0] == char else -1
        if not depth:
            return m.start()
    return len(code)


def enclosing(code, position, delimiters="{}"):
    opens = []
    pattern = ENCLOSING_RE.get(delimiters) or re.compile(f"[{re.escape(delimiters)}]")
    for brace in pattern.finditer(code, 0, position):
        if brace[0] in "([{":
            opens.append(brace.start())
        elif opens:
            opens.pop()
    return opens


def off_value(expr, gate, other):
    """Boolean expression with the mode OFF; unrelated predicates are unknown."""
    expr = expr.strip()
    for operator in ("?", "||", "&&"):
        depth = 0
        for m in re.finditer(r"\(|\)|\|\||&&|\?", expr):
            if m[0] == "(":
                depth += 1
            elif m[0] == ")":
                depth -= 1
            elif not depth:
                if m[0] == operator:
                    if operator == "?":
                        other(expr)
                        return None
                    decisive = operator == "||"
                    left = off_value(expr[:m.start()], gate, other)
                    if left is decisive:
                        return decisive
                    right = off_value(expr[m.end():], gate, other)
                    return decisive if right is decisive else None if None in (left, right) else not decisive
    if expr.startswith("(") and closing(expr, 0) == len(expr) - 1:
        return off_value(expr[1:-1], gate, other)
    if expr.startswith("!"):
        value = off_value(expr[1:], gate, other)
        return None if value is None else not value
    if re.fullmatch(gate + r"\s*\(\s*\)", expr):
        return False
    other(expr)
    return None


def constructors(code, file, report):
    gate = "SGNativeUI" if file.startswith("Native/") else "SGRedesignedUI"
    hook = re.search(r"%hook\b", code)
    ctors = list(re.finditer(r"%ctor\s*\{", code))
    if hook and not ctors:
        report(hook.start(), "hook needs an explicit %ctor")

    def inspect(start, end, reachable):
        if not reachable:
            return
        inits = list(re.compile(r"%init\b").finditer(code, start, end))
        for m in inits:
            report(m.start(), f"%init reachable without {gate}()")
        if inits:
            return
        stmt = code[start:end].strip()
        if not stmt or stmt == "return":
            return
        if file in FLAG_PREAMBLES and re.fullmatch(r"SGRedesignForceFlags\s*\(@\s*,\s*(?:@\{[^(){}]*\}|\w+)\s*\)", stmt, re.S):
            return
        # PlayerField builds the flag dictionary before registering it.
        if file == "Redesigned/Player/PlayerField.x" and (
                re.fullmatch(r"NSMutableDictionary<[^>]+>\s*\*\w+\s*=\s*\[@\{[^(){}]*\}\s*mutableCopy\]", stmt, re.S)
                or re.fullmatch(r"\w+\s*\[\[@\s*stringByAppendingString:\w+\]\]\s*=\s*@(?:NO|YES)", stmt)):
            return
        if (file in FLAG_PREAMBLES or file == "Redesigned/Kit/SGRPlainCheck.x") and re.fullmatch(
                r"(?:const\s+)?\w+\s+\*?\s*\w+\s*=\s*SG(?:Flag|Hidden|Enabled|Int|R\w+Chosen)\s*\([\w\s,-]*\)", stmt):
            return
        report(start, f"constructor work reachable without {gate}()")

    def space(i):
        while i < len(code) and code[i].isspace():
            i += 1
        return i

    def statement(i, reachable):
        if code[i] == "{":
            i = space(i + 1)
            while i < len(code) and code[i] != "}":
                i, reachable = statement(i, reachable)
                i = space(i)
            return i + 1, reachable
        control = re.match(r"(if|for|while|switch)\s*\(", code[i:])
        if control:
            open_at = i + control.end() - 1
            end = closing(code, open_at)
            expr = code[open_at + 1:end].strip()
            def other(atom):
                if (re.search(r"\w+\s*\(|\[|(?<![!=<>])=(?!=)", atom)
                        and not (file == "Redesigned/Player/PlayerField.x" and
                                 re.fullmatch(r"NSString\s*\*\w+\s+in\s+@\[[\s@,]*\]", atom))):
                    report(open_at, f"constructor condition evaluated before {gate}()")
            condition = off_value(expr, gate, other) if reachable else None
            if control[1] != "if":
                after, _ = statement(space(end + 1), reachable and not (control[1] == "while" and condition is False))
                return after, reachable
            i, yes = statement(space(end + 1), reachable and condition is not False)
            no = reachable and condition is not True
            other = re.match(r"\s*else\b", code[i:])
            if other:
                i, no = statement(space(i + other.end()), no)
            return i, yes or no
        start = i
        while i < len(code) and code[i] not in ";}":
            if code[i] in "([{":
                i = closing(code, i)
            i += 1
        inspect(start, i, reachable)
        return i + (i < len(code) and code[i] == ";"), reachable and not re.match(r"return\b", code[start:i])

    for ctor in ctors:
        statement(ctor.end() - 1, True)


def import_target(root, file, name):
    local = Path(os.path.normpath(file.parent / name))
    if name.startswith(".") or (root / local).is_file():
        return local
    return Path(os.path.normpath(SOURCES / name))


KEY_DEFINE = re.compile(r'(?m)^[ \t]*#\s*define\s+(SG(?:\w*Key|R?Hide)\w*)\s+@"([^"]*)"')
HARNESS_CRASH_CALL = re.compile(r"\b(abort|NSAssert|NSCAssert|__builtin_trap|fatalError|assert)\s*\(")
STAGE_CALL = re.compile(r"\bSGPlayerSetStage\s*\(")
FPS_CAP = re.compile(r"\b(?:preferredFramesPerSecond\s*=(?!=)|setPreferredFramesPerSecond\s*:)")


def directives(root, file, text, report):
    relative = file.relative_to(SOURCES)
    layer = relative.parts[0]
    includes = []
    if "#" in text:
        for m in IMPORT.finditer(text):
            target = import_target(root, file, m[1])
            includes.append(target)
            if target.is_relative_to(SOURCES):
                dest = target.relative_to(SOURCES).parts[0]
                forbidden = (layer in LAYERS and dest in LAYERS and
                             (LAYERS[dest] > LAYERS[layer] or {layer, dest} == {"Native", "Redesigned"}))
            else:
                forbidden = target.parts[:1] == ("NativeDownloads",) and not (
                    relative.as_posix() == "Settings/SGPage.m" and target in PAGE_HEADERS)
            if forbidden:
                report(m.start(), f"{layer} cannot import {target}")
        redesign = layer == "Redesigned"
        if layer in LAYERS and layer not in {"Headers", "Diagnostics"}:
            for m in KEY_DEFINE.finditer(text):
                prefix = "spotifyglass.redesign." if redesign else "spotifyglass."
                if not m[2].startswith(prefix) and KEY_EXCEPTIONS.get(relative.as_posix(), {}).get(m[1]) != m[2]:
                    report(m.start(), f"{m[1]} must start with {prefix}")
    return includes


ALIAS = re.compile(r"(?m)^[ \t]*#\s*define\s+(\w+)[ \t]+([^\n]+)")
OBSERVER = re.compile(r"\baddObserverForName:\s*([^;{}]+?)\s+object:\s*[^;{}]*?\s+queue:\s*"
                      r"([^;{}]+?)\s+usingBlock:")


NAME_BINDING = re.compile(r"\{|\b(?P<if>if)\s*\(|\b(?:(?P<type>NSString\s*\*\s*|(?:NSNotificationName|SEL|id|__auto_type)\s+)"
                          r"(?:const\s+)?)?(?P<name>\w+)\s*(?:=(?!=)\s*(?P<value>[^;{}]+);"
                          r"|\bin\s+(?P<items>@\[[^\]]+\]|\w+)\s*\)|(?P<decl>;))")


IF = re.compile(r"if\s*\(")
ELSE = re.compile(r"\s*else\b\s*")
SPACE = re.compile(r"\s*")


def statement_end(code, start):
    if code[start] == "{":
        return closing(code, start) + 1
    condition = IF.match(code, start)
    if condition:
        body = SPACE.match(code, closing(code, condition.end() - 1) + 1).end()
        end = statement_end(code, body)
        other = ELSE.match(code, end)
        return statement_end(code, other.end()) if other else end
    i = start
    while i < len(code) and code[i] not in ";}":
        if code[i] in "([{":
            i = closing(code, i)
        i += 1
    return i + 1


def bindings_at(code, pos, resolve):
    """Possible values along the paths reaching pos; declarations shadow only in their own scope."""
    def merge(left, right):
        return {k: left.get(k, set()) | right.get(k, set()) for k in left.keys() | right.keys()}

    def walk(start, end, initial):
        env = initial.copy()
        declared = set()

        def arm(first, after):
            if code[first] == "{":
                return walk(first + 1, after - 1, env)
            return walk(first, after, env)

        i = start
        while m := NAME_BINDING.search(code, i, min(pos, end)):
            i = m.end()
            if m["if"]:
                first = SPACE.match(code, closing(code, i - 1) + 1).end()
                if pos < first:
                    return env
                after = statement_end(code, first)
                if pos < after:
                    return arm(first, after)
                yes = arm(first, after)
                other = ELSE.match(code, after)
                if other:
                    i = statement_end(code, other.end())
                    no = arm(other.end(), i)
                    if pos < i:
                        return no
                else:
                    i, no = after, env
                env = merge(yes, no)
            elif m[0] == "{":
                close = closing(code, m.start())
                child = walk(i, close, env)
                if pos <= close:
                    return child
                # A loop or callback body may never run.
                env = merge(env, child)
                i = close + 1
            elif m["type"] or not m["decl"]:
                key = m["name"]
                if m["type"]:
                    declared.add(key)
                env[key] = resolve(m["value"] or m["items"] or "", env)
        if end < pos:
            for key in declared:
                if key in initial:
                    env[key] = initial[key]
                else:
                    env.pop(key)
        return env

    scopes = enclosing(code, pos)
    return walk(scopes[0] + 1 if scopes else 0, len(code), {})


def observed_names(code, pos, expr, macros):
    def names(value, bindings):
        found = set()
        work = re.findall(r"\b\w+\b", value)
        seen = set()
        while work:
            name = work.pop()
            if name in bindings:
                found.update(bindings[name])
            elif name in macros and name not in seen:
                seen.add(name)
                work.extend(re.findall(r"\b\w+\b", macros[name]))
            elif name in CROSS_THREAD or name == "nil":
                found.add(name)
        return found

    return names(expr, bindings_at(code, pos, names))


def notifications(code, header_aliases, report):
    macros = dict(header_aliases)
    macros.update(ALIAS.findall(code))
    for m in OBSERVER.finditer(code):
        if m[2].strip() == "nil":
            continue
        names = observed_names(code, m.start(), m[1], macros)
        if names:
            report(m.start(2), f"{' or '.join(sorted(names))} must use queue:nil")


def selector_name(code, start, end):
    parts = []
    tokens = re.compile(r"[\[({?:]|\b(\w+)\s*:")
    i = start
    ternaries = 0
    while m := tokens.search(code, i, end):
        i = m.end()
        if m[0] in "([{" and not m[1]:
            i = closing(code, m.start()) + 1
        elif m[0] == "?":
            ternaries += 1
        elif ternaries:
            ternaries -= 1
        elif m[1]:
            parts.append(m[1] + ":")
    return "".join(parts) if parts else re.match(r"\w+", code[start:end])[0]


DARK_SELF = re.compile(r"\bSGPresentDark\s*\(\s*self\s*\)\s*;")


def without_block_bodies(code):
    parts = []
    start = 0
    for literal in re.finditer(r"\^\s*(?:[A-Za-z_][\w\s*<>,]*)?(?=[({])", code):
        if literal.start() < start:
            continue
        brace = literal.end()
        if code[brace] == "(":
            brace = SPACE.match(code, closing(code, brace) + 1).end()
        if code.startswith("{", brace):
            parts.append(code[start:brace + 1])
            start = closing(code, brace)
    return "".join(parts) + code[start:]


def styles_returned_self(body):
    body = without_block_bodies(body)
    if not DARK_SELF.search(body):
        return False
    unstyled_return = False

    def walk(i, end, pending):
        # pending contains the possible truth values of self on still-unstyled paths.
        nonlocal unstyled_return
        while pending and (i := SPACE.match(body, i).end()) < end:
            if body[i] == "{":
                close = closing(body, i)
                pending = walk(i + 1, close, pending)
                i = close + 1
                continue
            condition = IF.match(body, i)
            if condition:
                close = closing(body, condition.end() - 1)
                expr = body[condition.end():close].strip()
                while expr.startswith("(") and closing(expr, 0) == len(expr) - 1:
                    expr = expr[1:-1].strip()
                yes = no = pending
                if expr == "self" or re.match(r"self\s*=(?!=)", expr):
                    if expr != "self":
                        pending = {True, False}
                    yes, no = pending & {True}, pending & {False}
                first = SPACE.match(body, close + 1).end()
                i = statement_end(body, first)
                yes = walk(first, i, yes)
                other = ELSE.match(body, i)
                if other:
                    i = statement_end(body, other.end())
                    no = walk(other.end(), i, no)
                pending = yes | no
                continue
            after = statement_end(body, i)
            stmt = body[i:after]
            if DARK_SELF.fullmatch(stmt):
                return set()
            returned = re.fullmatch(r"return\b(.*);", stmt, re.S)
            if returned:
                value = returned[1].strip()
                if value != "nil" and not (value == "self" and pending == {False}):
                    unstyled_return = True
                return set()
            if re.match(r"self\s*=(?!=)", stmt):
                pending = {True, False}
            if re.search(r"\b(?:goto\b|return\b(?!\s+nil\s*;))", stmt):
                unstyled_return = True
            i = after
        return pending

    return not walk(0, len(body), {True, False}) and not unstyled_return


def dark_initializers(code):
    if not DARK_SELF.search(code):
        return
    for impl in re.finditer(r"@implementation\s+(SG\w+)\b(.*?)@end\b", code, re.S):
        body = impl[2]
        for init in re.finditer(r"-\s*\([^)]+\)\s*(init\w*)\b([^;{}]*)\{", body):
            end = closing(body, init.end() - 1)
            if styles_returned_self(body[init.end():end]):
                yield impl[1], selector_name(body, init.start(1), init.end() - 1)


CONTROLLER = re.compile(
    r"\[\s*(?:\[\s*)?(UIAlertController|UINavigationController|SG\w+)\s+"
    r"(?:alloc\s*\]\s*(init\w*)\b|(new)\s*\]|alertControllerWithTitle:|navigationControllerWithRootViewController:)")


def presentations(code, styled, report):
    for m in re.finditer(r"\bpresentViewController:\s*", code):
        expr = code[m.end():]
        name = re.match(r"\w+", expr)
        typed = False
        if name:
            var = name[0]
            before = visible(code, m.start())
            assignments = list(re.finditer(rf"\b{var}\s*=(?!=)", before))
            last = assignments[-1].end() if assignments else 0
            if re.search(rf"(?:^|[;{{}}])\s*SGPresentDark\s*\(\s*{var}\s*\)\s*;", before[last:]):
                continue
            typed = re.search(rf"\bUIAlertController\s*\*\s*{var}\s*[=;]", before)
            expr = before[last:].lstrip() if assignments else expr
        creation = CONTROLLER.match(expr)
        if creation:
            selector = selector_name(expr, creation.start(2), closing(expr, 0)) if creation[2] else "init"
            if (creation[1], selector) in styled:
                continue
        if typed or creation or re.match(r"SAPFallbackPageStack\s*\(", expr):
            report(m.start(), "use SGPresentDark before presenting the mod controller")


ALLOC_SELECTOR = r"(?:@selector\s*\(\s*alloc\s*\)|sel_registerName\s*\(\s*alloc\s*\))"


def dynamic_alloc(code, text, report):
    if "objc_msgSend" not in code:
        return
    for literal in re.finditer(r'\bsel_registerName\s*\(\s*("alloc")\s*\)', text):
        if code.startswith("sel_registerName", literal.start()):
            code = code[:literal.start(1)] + " alloc " + code[literal.end(1):]
    if not re.search(ALLOC_SELECTOR, code):
        return
    cast = r"\(\s*\(\s*void\s*\*\s*\(\s*\*\s*\)\s*\(\s*"
    send = r"\)\s*\)\s*objc_msgSend\s*\)\s*\("
    for call in re.finditer(r"\bobjc_msgSend\s*\)?\s*\(", code):
        i = call.end()
        while i < len(code) and code[i] not in ",);":
            if code[i] in "([{":
                i = closing(code, i)
            i += 1
        selector = re.match(rf"\s*({ALLOC_SELECTOR}|\w+)\s*(?=[,)])", code[i + 1:])
        if not selector:
            continue
        if not re.fullmatch(ALLOC_SELECTOR, selector[1]):
            def alloc_values(expr, env):
                expr = expr.strip()
                return {"alloc"} if re.fullmatch(ALLOC_SELECTOR, expr) else env.get(expr, set())
            if not bindings_at(code, call.start(), alloc_values).get(selector[1]):
                continue
        start = max(code.rfind(c, 0, call.start()) for c in ";{}") + 1
        prefix = code[start:i + 1]
        scopes = enclosing(code, call.start())
        if not scopes:
            report(call.start(), "dynamic alloc outside a local ownership scope")
            continue
        alloc = re.search(r"\bvoid\s*\*\s*(\w+)\s*=\s*" + cast + r"Class\s*,\s*SEL\s*" +
                          send + r"[^;]+,\s*$", prefix)
        if alloc:
            tail = code[i + 1 + selector.end():closing(code, scopes[-1])]
            init = re.search(cast + r"void\s*\*\s*,\s*SEL\b[^()]*" + send + r"\s*" + alloc[1] +
                             r"\s*,\s*(?:@selector\s*\(\s*init(?:[A-Z_:]\w*)?|[A-Za-z_]\w*)", tail)
            if init:
                start = max(tail.rfind(c, 0, init.start()) for c in ";{}") + 1
                statement = tail[start:init.start()]
                if re.search(r"\bCFBridgingRelease\s*\(\s*$", statement):
                    continue
                result = re.search(r"\bvoid\s*\*\s*(\w+)\s*=\s*(?:\w+\s*\?\s*)?$", statement)
                if not result:
                    result = re.fullmatch(rf"\s*({alloc[1]})\s*=\s*", statement)
                if result and re.search(rf"\bCFBridgingRelease\s*\(\s*{result[1]}\s*\)", tail[init.end():]):
                    continue
        report(call.start(), "keep dynamic alloc and init on void * and CFBridgingRelease the init result")


def metadata(root, error):
    def read(file):
        try:
            return (root / file).read_text()
        except FileNotFoundError:
            error(file, 1, "missing version metadata")
            return ""

    version = read("version.txt").strip()
    manifest = ".release-please-manifest.json"
    try:
        if json.loads(read(manifest))["."] != version:
            error(manifest, 1, "release version differs from version.txt")
    except (ValueError, KeyError, TypeError):
        error(manifest, 1, "expected a release manifest with a root version")
    header = mask(read(ONBOARDING), keep_strings=True)
    header = re.sub(r"\\\n", " \n", header)
    made = re.search(r'(?m)^[ \t]*#\s*define\s+SGSpotifyMadeFor\s+@"([^"]+)"', header)
    if not made:
        error(ONBOARDING, 1, "missing SGSpotifyMadeFor string")
        return
    versions = []
    for kind in ("Supported", "LikelyWorks"):
        name = f"SGSpotify{kind}Versions"
        m = re.search(r"(?m)^[ \t]*#\s*define\s+" + name + r"\s+@\[(.*?)\]", header, re.S)
        members = set()
        if m:
            for entry in filter(None, (s.strip() for s in m[1].split(","))):
                literal = re.fullmatch(r'@"([^"]+)"', entry)
                if literal:
                    members.add(literal[1])
                elif entry == "SGSpotifyMadeFor":
                    members.add(made[1])
                else:
                    error(ONBOARDING, header.count("\n", 0, m.start()) + 1, f"unknown version {entry} in {name}")
        else:
            error(ONBOARDING, 1, f"missing array {name}")
        versions.append(members)
    if made[1] not in versions[0] or versions[0] & versions[1]:
        error(ONBOARDING, header.count("\n", 0, made.start()) + 1,
              "supported versions must include SGSpotifyMadeFor and not overlap likely-working versions")
    make = read("Makefile")
    ipa = re.search(r"(?m)^IPA\s*\?=\s*\$\(firstword\s+\$\(wildcard\s+ipa/Spotify-([^)$\s]+)\.ipa\)", make)
    if not ipa or ipa[1] != made[1]:
        error("Makefile", make.count("\n", 0, ipa.start()) + 1 if ipa else 1,
              f"primary Spotify IPA must match SGSpotifyMadeFor ({made[1]})")
    pixie = Path("NativeDownloads/tools/pixie_target.py")
    if (root / pixie).is_file():
        stdout, stderr = io.StringIO(), io.StringIO()
        saved_argv = sys.argv
        failed = None
        try:
            sys.argv = [str(root / pixie), "--primary-ipa"]
            with redirect_stdout(stdout), redirect_stderr(stderr):
                runpy.run_path(str(root / pixie), run_name="__main__")
        except SystemExit as exc:
            if exc.code not in (None, 0):
                failed = stderr.getvalue().strip() or (str(exc.code) if not isinstance(exc.code, int) else "")
        except Exception as exc:
            failed = stderr.getvalue().strip() or str(exc)
        finally:
            sys.argv = saved_argv
        if failed is not None:
            error(pixie, 1, f"cannot resolve --primary-ipa: {failed}")
        elif Path(stdout.getvalue().strip()).name != f"Spotify-{made[1]}.ipa":
            error(pixie, 1, f"Pixie primary IPA must match SGSpotifyMadeFor ({made[1]})")
    else:
        for line, statement in enumerate(make.splitlines(), 1):
            if str(pixie) in statement.partition("#")[0]:
                error("Makefile", line, f"missing Pixie primary profile tool {pixie}")
                break


def harness_headers(root, file, text):
    for directive in IMPORT.finditer(text):
        for base in (file.parent, Path("harness"), Path(".")):
            target = Path(os.path.normpath(base / directive[1]))
            if target.is_relative_to("harness") and target.suffix == ".h" and (root / target).is_file():
                yield root / target
                break


def english_key_order(root, error):
    path = root / EN_TABLE
    text = mask(path.read_text(), keep_strings=True)
    previous = None
    for entry in STRINGS["STR_ENTRY"].finditer(text):
        key = STRINGS["unescape"](entry[1])
        if previous is not None and key <= previous:
            error(EN_TABLE, text.count("\n", 0, entry.start(1)) + 1,
                  f"{key} is not strictly after {previous}; run scripts/check-strings.py --sync")
        previous = key


ACTION = re.compile(r"\[\s*UIContextualAction\s+contextualActionWithStyle\s*:")
ACTION_PART = re.compile(r"[\[({]|\bhandler\s*:\s*\^\s*")
OBJECT_BINDING = re.compile(r"\b(?:(?P<prefix>__weak|__strong)\s+)?(?:typeof\s*\(\s*\w+\s*\)|id\b|\w+\s*\*)"
                            r"\s*(?:(?P<suffix>__weak|__strong)\s+)?(?P<name>\w+)\s*=\s*(?P<value>\w+)\s*;")
CAPTURE = re.compile(OBJECT_BINDING.pattern + r"|\b(?:__typeof__|typeof|selector)\s*\([^()]*\)|"
                     r"(?:->|\.)\s*\w+|\[\s*(?P<super>super)\b|(?P<brace>[{}])|\b(?P<ref>[A-Za-z_]\w*)\b")


def handler_capture(code, action, brace, report):
    aliases = {"self": True}
    for binding in OBJECT_BINDING.finditer(visible(code, action)):
        if binding["value"] in aliases:
            aliases[binding["name"]] = "__weak" not in (binding["prefix"], binding["suffix"])
        else:
            aliases.pop(binding["name"], None)
    scopes = [{name for name, strong in aliases.items() if strong}]
    for token in CAPTURE.finditer(code, brace + 1, closing(code, brace)):
        if token["brace"] == "{":
            scopes.append(scopes[-1].copy())
        elif token["brace"] == "}":
            scopes.pop()
        else:
            scope = scopes[-1]
            ref = token["value"] or token["super"] or token["ref"]
            if ref and (ref in scope or ("self" in scope and (token["super"] or re.match(r"_[a-zA-Z]", ref)))):
                report(token.start("value") if token["value"] else token.start(),
                       f"UIContextualAction captures {ref}; use a weak self alias")
                return
            if token["name"]:
                scope.discard(token["name"])


def contextual_actions(code, report):
    for action in ACTION.finditer(code):
        pos = action.end()
        end = closing(code, action.start())
        while part := ACTION_PART.search(code, pos, end):
            if part[0] in "[({":
                pos = closing(code, part.start()) + 1
                continue
            pos = part.end()
            if code.startswith("(", pos):
                pos = SPACE.match(code, closing(code, pos) + 1).end()
            if code.startswith("{", pos):
                handler_capture(code, action.start(), pos, report)
            break


DOC_LINK = re.compile(r"^ {0,3}(?P<fence>(?P<mark>[`~])(?P=mark){2,})[^\n]*\n"
                      r".*?(?:^ {0,3}(?P=fence)(?P=mark)*[ \t]*$|\Z)|"
                      r"(?P<ticks>`+).*?(?P=ticks)|<!--.*?-->|"
                      r"""\b(?:href|src)\s*=\s*(?P<quote>["'])(?P<html>.*?)(?P=quote)|"""
                      r"(?:\]\(|^ {0,3}\[(?!\^)[^\]\n]+\]:)\s*"
                      r"(?:<(?P<angle>[^>\n]+)>|(?P<bare>(?:\\.|[^\s()\\]|\([^\s()]*\))+))",
                      re.S | re.I | re.M)


def documentation_links(root, error):
    for name in ("README.md", "README.en.md", "AGENTS.md"):
        text = (root / name).read_text()
        for link in DOC_LINK.finditer(text):
            target = link["html"] or link["angle"] or link["bare"]
            if not target:
                continue
            url = urlsplit(target)
            if url.scheme or url.netloc or not url.path:
                continue
            path = root / unquote(re.sub(r"\\([()])", r"\1", url.path))
            if not path.resolve().is_relative_to(root.resolve()) or not path.is_file():
                error(name, text.count("\n", 0, link.start()) + 1, f"missing local link target: {target}")


def check(root, *, tweak_only=False):
    errors = []

    def error(path, line, message):
        errors.append(f"{path}:{line}: {message}")

    metadata(root, error)
    english_key_order(root, error)
    if not tweak_only:
        documentation_links(root, error)
    pending = []
    headers = {}
    modals = []
    styled = set()
    roots = [(SOURCES, SOURCE_SUFFIXES)]
    if not tweak_only:
        roots.append((Path("harness"), {".m", ".mm", ".swift"}))
    for base, suffixes in roots:
        files = sorted(p for p in (root / base).rglob("*") if p.suffix in suffixes and p.is_file())
        seen = set()
        for path in files:
            if path in seen:
                continue
            seen.add(path)
            file = path.relative_to(root)
            text = path.read_text()
            code, uncommented = mask_both(text)

            def report(pos, message):
                error(file, code.count("\n", 0, pos) + 1, message)

            if base != SOURCES:
                files.extend(harness_headers(root, file, uncommented))
                for m in HARNESS_CRASH_CALL.finditer(code):
                    report(m.start(), f"GUI harness: report failure without {m[1]}")
                continue
            rel = file.relative_to(SOURCES)
            layer = rel.parts[0]
            includes = directives(root, file, uncommented, report)
            if "UIContextualAction" in code:
                contextual_actions(code, report)
            if path.suffix in {".h", ".hpp", ".inc"}:
                headers[file] = (includes, ALIAS.findall(code))
            if "addObserverForName:" in code:
                pending.append((file, includes, code))
            if layer in {"Native", "Redesigned"} and path.suffix == ".x":
                constructors(code, rel.as_posix(), report)
            if rel.parts[:2] != ("Shared", "Sing") and "SGPlayerSetStage" in code:
                for m in STAGE_CALL.finditer(code):
                    if (rel.as_posix() in {"Shared/Player/SpeedPitch.h", "Shared/Player/SpeedPitch.x"}
                            and re.search(r"\bvoid\s+$", code[:m.start()])):
                        continue
                    report(m.start(), "SGPlayerSetStage is Sing's slot")
            if "PreferredFramesPerSecond" in code or "preferredFramesPerSecond" in code:
                for m in FPS_CAP.finditer(code):
                    if m[0].startswith("set"):
                        scopes = enclosing(code, m.start(), "()[]{}")
                        if not scopes or code[scopes[-1]] != "[":
                            continue
                    report(m.start(), "use preferredFrameRateRange")
            if "SGPresentDark" in code:
                styled.update(dark_initializers(code))
            if "presentViewController:" in code:
                modals.append((file, code))
            dynamic_alloc(code, uncommented, report)

    for file, code in modals:
        presentations(code, styled, lambda pos, msg: error(file, code.count("\n", 0, pos) + 1, msg))
    for file, includes, code in pending:
        aliases = {}
        seen = set()
        stack = includes.copy()
        while stack:
            h = stack.pop()
            if h in headers and h not in seen:
                seen.add(h)
                imported, macros = headers[h]
                aliases.update(macros)
                stack.extend(imported)
        notifications(code, aliases, lambda pos, msg: error(file, code.count("\n", 0, pos) + 1, msg))
    return errors


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--tweak-only", action="store_true",
                        help="check tweak sources and metadata only; skip harness/ and documentation links")
    args = parser.parse_args()
    problems = check(args.root, tweak_only=args.tweak_only)
    for problem in problems:
        print(problem, file=sys.stderr)
    print(f"check-repo-rules: {len(problems)} problem(s)")
    sys.exit(bool(problems))
