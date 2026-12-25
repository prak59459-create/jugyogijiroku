#!/usr/bin/env python3
"""アプリをコンパイルする時の、コンパイラのメモリの動き。

usage: build_measure.py 名前=コミット|now|llm|split ...
split は、エンジン・中身・画面の 3 つに分けてコンパイルする。
"""
import ctypes, glob, os, re, shutil, subprocess, sys, tempfile, time

root = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
work = tempfile.mkdtemp()
sdk = subprocess.run(['xcrun', '--sdk', 'iphoneos', '--show-sdk-path'], capture_output=True, text=True).stdout.strip()
library = ctypes.CDLL('/usr/lib/libproc.dylib')
system = ctypes.CDLL('/usr/lib/libSystem.dylib')
scale = (ctypes.c_uint32 * 2)()
system.mach_timebase_info(scale)

def usage(pid):
    """今のメモリ (MiB) と、使った CPU の秒数"""
    info = (ctypes.c_uint8 * 1024)()
    if library.proc_pid_rusage(pid, 0, ctypes.byref(info)) != 0:
        return None
    values = ctypes.cast(ctypes.byref(info, 16), ctypes.POINTER(ctypes.c_uint64))
    return values[7] / 2 ** 20, (values[0] + values[1]) * scale[0] / scale[1] / 1e9

def build(name, module, files, target='arm64-apple-ios26.0'):
    out = os.path.join(work, 'out')
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    modules = os.path.join(work, 'modules')
    os.makedirs(modules, exist_ok=True)
    common = ['-Onone', '-g', '-sdk', sdk, '-target', target, '-swift-version', '5', '-parse-as-library',
              '-enable-upcoming-feature', 'MemberImportVisibility', '-enable-testing', '-module-name', module,
              '-module-cache-path', os.path.join(work, 'cache'), '-I', modules]
    # Apple の部品の読み込みは、先に済ませておく
    subprocess.run(['swiftc', '-typecheck', *common, *files], cwd=out, capture_output=True)
    log = open(os.path.join(out, 'log'), 'w')
    start = time.time()
    run = subprocess.Popen(['swiftc', '-c', '-wmo', *common, '-emit-module', '-emit-module-path',
                            os.path.join(modules, module + '.swiftmodule'), *files], cwd=out, stdout=log, stderr=log)
    rows = []
    while run.poll() is None:
        time.sleep(0.2)
        for pid in subprocess.run(['pgrep', '-P', str(run.pid)], capture_output=True, text=True).stdout.split():
            row = usage(int(pid))
            if row:
                rows.append(row)
    lines = sum(open(f, encoding='utf-8').read().count('\n') for f in files)
    top = max((r[0] for r in rows), default=0)
    cpu = max((r[1] for r in rows), default=0)
    size = sum(os.path.getsize(f) for f in glob.glob(os.path.join(out, '*.o'))) / 1e6
    cross = next((r[1] for r in rows if r[0] >= 1024), None)
    print(f'== {name} / {module}: {len(files)} files {lines} lines [exit {run.returncode}] {top:.0f} MiB, '
          f'{time.time() - start:.0f} s, CPU {cpu:.0f} s, objects {size:.1f} MB' + (f', 1024 MiB at CPU {cross:.0f} s' if cross else ''))
    step = max(len(rows) // 24, 1)
    print('   ', ' '.join(f'{c:.0f}s:{m:.0f}' for m, c in rows[::step]))
    log.close()
    errors = sorted({line[:260] for line in open(os.path.join(out, 'log'), encoding='utf-8', errors='replace') if 'error:' in line})
    print(''.join(errors[:12]), end='', flush=True)

def swift(folder):
    return sorted(glob.glob(os.path.join(folder, '**', '*.swift'), recursive=True))

for item in sys.argv[1:]:
    name, where = item.split('=')
    if where == 'llm':
        subprocess.run(['git', 'clone', '-q', '--depth', '1', 'https://github.com/prak59459-create/LocalLLM', f'{work}/llm'], check=True)
        build(name, 'AppModule', swift(f'{work}/llm/LocalLLM.swiftpm/Sources'), 'arm64-apple-ios18.0')
        continue
    sources = f'{root}/Minutes.swiftpm/Sources'
    if where not in ('now', 'split'):
        subprocess.run(['git', 'worktree', 'add', '-q', '--detach', f'{work}/{where}', where], cwd=root, check=True)
        sources = f'{work}/{where}/Minutes.swiftpm/Sources'
    if where != 'split':
        extra = f'{work}/module.swift'
        with open(extra, 'w') as file:
            file.write('import Foundation\nextension Bundle { static var module: Bundle { .main } }\n')
        build(name, 'AppModule', swift(sources) + [extra])
        continue
    parts = [('MinutesEngine', ['Engine']), ('MinutesCore', ['Core', 'Audio', 'Summarization', 'Transcription']),
             ('AppModule', ['App', 'Views', 'Recording', 'Keyboard', 'Typing'])]
    done = []
    for module, folders in parts:
        files = []
        for folder in folders:
            for path in swift(f'{sources}/{folder}'):
                copy = os.path.join(work, 'split', os.path.relpath(path, sources))
                os.makedirs(os.path.dirname(copy), exist_ok=True)
                with open(path, encoding='utf-8') as source, open(copy, 'w', encoding='utf-8') as file:
                    file.write(''.join(f'@testable import {m}; ' for m in done) + source.read())
                files.append(copy)
        build(name, module, files)
        done.append(module)
