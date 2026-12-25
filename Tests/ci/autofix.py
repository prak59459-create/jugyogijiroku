#!/usr/bin/env python3
"""部分ごとに組み立て、足りない public と import を足していく（一時的なもの）"""
import collections, os, re, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import parts as P

all_parts = P.parts()
modules = tempfile.mkdtemp()
started = time.time()
edits = []
owner = {f: p for p in all_parts for f in p.files}
above = {p.name: [q for q in all_parts if q.name in p.needs] for p in all_parts}
DECL = re.compile(r'^(\s*)((?:@\w+(?:\([^)]*\))?\s+)*)((?:(?:public|private|fileprivate|internal|open)(?:\(set\))?\s+|(?:static|class|final|override|mutating|nonisolated|lazy|weak|indirect|required|convenience|prefix|postfix|unowned)(?:\(\w+\))?\s+)*)(struct|class|enum|actor|protocol|typealias|func|var|let|init|subscript)\b(.*)$')

def rel(path): return os.path.relpath(path, P.ROOT)

def publish(path, row, why):
    """row 行の宣言に public を付ける"""
    lines = open(path, encoding='utf-8').read().split('\n')
    m = DECL.match(lines[row - 1])
    if not m: return f'{rel(path)}:{row} 宣言が読めない: {lines[row - 1].strip()[:80]}'
    if re.search(r'\b(public|open)\b(?!\(set\))', m.group(3)): return None
    if re.search(r'\b(private|fileprivate)\b(?!\(set\))', m.group(3)): return f'{rel(path)}:{row} private: {lines[row - 1].strip()[:80]}'
    lines[row - 1] = m.group(1) + m.group(2) + 'public ' + m.group(3) + m.group(4) + m.group(5)
    open(path, 'w', encoding='utf-8').write('\n'.join(lines))
    edits.append(('public', rel(path), row, why))
    return True

def add_import(path, module):
    lines = open(path, encoding='utf-8').read().split('\n')
    if f'import {module}' in lines: return None
    at = [i for i, l in enumerate(lines) if re.match(r'(@\w+(\(\w+\))? )?import \w', l)]
    place = at[-1] + 1 if at else 0
    lines.insert(place, f'import {module}')
    if not at: lines.insert(1, '')
    open(path, 'w', encoding='utf-8').write('\n'.join(lines))
    edits.append(('import', rel(path), 0, module))
    return True

def find(name, places):
    """部分の外から見える名前の宣言"""
    for part in places:
        for path in part.files:
            for row, line in enumerate(open(path, encoding='utf-8').read().split('\n'), 1):
                m = DECL.match(line)
                if m and re.match(rf'\s+`?{re.escape(name)}`?\b', m.group(5)) and (not m.group(1) or m.group(4) in ('struct', 'class', 'enum', 'actor', 'typealias', 'protocol')):
                    return part, path, row
    return None

def compile_part(part):
    out = os.path.join(modules, 'out')
    os.makedirs(out, exist_ok=True)
    return subprocess.run(['swiftc', '-emit-module', '-wmo', '-diagnostic-style', 'llvm', *P.flags(part, modules), '-module-cache-path', os.path.join(modules, 'cache'),
                           '-emit-module-path', os.path.join(modules, part.name + '.swiftmodule'), *part.files], cwd=out, capture_output=True, text=True, errors='replace')

ERROR = re.compile(r'^(/.*?\.swift):(\d+):(\d+): (error|warning|note): (.*)$')
for part in all_parts:
    for turn in range(25):
        run = compile_part(part)
        found = []
        for line in (run.stdout + run.stderr).split('\n'):
            m = ERROR.match(line)
            if m: found.append((m.group(1), int(m.group(2)), int(m.group(3)), m.group(4), m.group(5)))
        errors = [f for f in found if f[3] == 'error']
        print(f'[{time.time() - started:.0f}s] {part.name} {turn + 1}: exit {run.returncode}, errors {len(set(errors))}, warnings {len({f for f in found if f[3] == "warning"})}', flush=True)
        if run.returncode == 0:
            for w in sorted({f for f in found if f[3] == 'warning'}): print('   WARN', rel(w[0]), w[1], w[4][:200])
            break
        done, rows, left = 0, set(), []
        for i, (path, row, col, kind, message) in enumerate(found):
            if kind != 'error': continue
            notes = []
            for n in found[i + 1:]:
                if n[3] != 'note': break
                notes.append(n)
            fixed = None
            if 'is inaccessible due to' in message or 'cannot be declared public because' in message or 'cannot be declared open' in message \
                    or 'uses an internal type' in message or 'cannot be referenced from a default argument' in message or 'cannot be used in a default argument' in message:
                for n in notes:
                    if 'declared here' in n[4] and n[0] in owner:
                        key = (n[0], n[1])
                        if key in rows: fixed = True; continue
                        fixed = publish(n[0], n[1], message[:80]); rows.add(key)
                if fixed is None and not notes and (m := re.match(r"'([\w`]+)' is inaccessible due to 'internal'", message)):
                    # 宣言の場所が出ない時は、public な型の中の、同じ名前のもの
                    for other in above[part.name]:
                        for opath in other.files:
                            text = open(opath, encoding='utf-8').read().split('\n')
                            for orow, line in enumerate(text, 1):
                                d = DECL.match(line)
                                if not d or not re.match(rf'\s+`?{re.escape(m.group(1))}`?\b', d.group(5)) or not d.group(1): continue
                                owner_line = next((l for l in reversed(text[:orow - 1]) if (o := DECL.match(l) or re.match(r'^(\s*)(?:public )?extension', l)) and len(o.group(1)) < len(d.group(1))), '')
                                o = DECL.match(owner_line)
                                if 'extension' not in owner_line and not (o and o.group(4) in ('struct', 'class', 'enum', 'actor') and 'public' in owner_line): continue
                                if (opath, orow) in rows: fixed = True; continue
                                if publish(opath, orow, message[:80]) is True: fixed = True
                                rows.add((opath, orow))
            elif 'must be declared public because' in message or 'must be as accessible as' in message or 'must be accessible as' in message:
                key = (path, row)
                fixed = True if key in rows else publish(path, row, message[:80]); rows.add(key)
            elif 'missing import of defining module' in message:
                name = re.search(r"defining module '(\w+)'", message).group(1)
                fixed = add_import(path, name) or True
            elif m := re.match(r"cannot find (?:type )?'(\w+)' in scope", message):
                hit = find(m.group(1), above[part.name])
                if hit:
                    other, opath, orow = hit
                    a = add_import(path, other.name)
                    key = (opath, orow)
                    b = None
                    if key not in rows: b = publish(opath, orow, 'cannot find ' + m.group(1)); rows.add(key)
                    fixed = True if a or b is True or key in rows and b is None and a else None
            if fixed is True: done += 1
            else: left.append((rel(path), row, col, message[:230], fixed, [(rel(n[0]), n[1], n[4][:120]) for n in notes[:2] if n[0].startswith('/')]))
        if not done or turn == 24:
            print('=== 残り', part.name)
            for x in left[:70]: print('   LEFT', x)
            for i, e in enumerate(edits): print('EDIT', *e, sep='\t')
            subprocess.run(['git', 'diff', '--stat'], cwd=P.ROOT)
            sys.exit(1)
        # 下の部分に手を入れた時は、作り直す
        for lower in all_parts:
            if lower is part: break
            again = compile_part(lower)
            if again.returncode != 0:
                text = [l for l in (again.stdout + again.stderr).split('\n') if 'error:' in l]
                more = 0
                for path, row, message in [(m.group(1), int(m.group(2)), m.group(5)) for l in text if (m := ERROR.match(l))]:
                    if 'must be declared public' in message or 'must be as accessible' in message:
                        if publish(path, row, message[:80]) is True: more += 1
                full = [ERROR.match(l) for l in (again.stdout + again.stderr).split('\n')]
                for m in full:
                    if m and m.group(4) == 'note' and 'declared here' in m.group(5) and m.group(1) in owner:
                        if publish(m.group(1), int(m.group(2)), 'lower') is True: more += 1
                again = compile_part(lower)
                if again.returncode != 0:
                    print('=== 下の部分', lower.name)
                    for l in sorted(set(l for l in (again.stdout + again.stderr).split('\n') if ERROR.match(l)))[:60]: print('   LEFT', l[:300])
                    for e in edits: print('EDIT', *e, sep='\t')
                    sys.exit(1)
for e in edits: print('EDIT', *e, sep='\t')
print('全部できた')
