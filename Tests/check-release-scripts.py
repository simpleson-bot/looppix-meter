#!/usr/bin/env python3
"""Run build.sh and package.sh in a throwaway repository with stand-ins for Apple's programs.

Needs only bash, git and Python. It shows that the scripts refuse what they should. It says nothing about
whether the app compiles, is really signed or opens."""
import os, shutil, stat, subprocess, sys, tempfile, zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
bash = shutil.which('bash')
count, failures = 0, []


def check(valid, message):
    global count
    count += 1
    if not valid:
        failures.append(message)


# "$PY" is this Python. Every stand-in does just enough for the scripts to go on.
STAND_INS = {
    'swift': """case "$*" in
  *--show-bin-path*) echo "$PWD/.build/release" ;;
  build*) mkdir -p .build/release; printf '%s\\n' '#!/bin/bash' "# $LEAK" 'exit 0' > .build/release/LooppixMeter; chmod +x .build/release/LooppixMeter ;;
esac""",
    'iconutil': 'printf icon > "${@: -1}"',
    'strip': 'exit 0',
    'codesign': 'exit "${BAD_SIGNATURE:-0}"',
    'lipo': 'echo "${ARCHS:-arm64}"',
    'plutil': '"$PY" -c "import plistlib,sys; print(plistlib.load(open(sys.argv[2], \'rb\'))[sys.argv[1]])" "$2" "$4"',
    'ditto': """if [[ "$1" == -c ]]; then
  "$PY" -c "import pathlib,sys,zipfile
app = pathlib.Path(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], 'w') as z:
    for p in app.rglob('*'):
        if p.is_file(): z.write(p, app.name + '/' + p.relative_to(app).as_posix())" "$5" "$6"
else cp -R "$1" "$2"; fi""",
    'hdiutil': 'printf image > "${@: -1}"',
    'ln': 'exit 0',
    'mktemp': 'if [[ "$2" == -t ]]; then exec "$REAL_MKTEMP" -d "${TMPDIR:-/tmp}/$3.XXXXXX"; else exec "$REAL_MKTEMP" "$@"; fi',
    'python3': 'exec "$PY" "$@"',
}
SCRIPTS = ['Scripts/build.sh', 'Scripts/package.sh', 'Scripts/release-guards.sh', 'Scripts/finish-package.py']
CONTENT = ['Assets/place-names.json', 'Assets/place-names-zh-Hant.json',
           'Assets/i18n/zh-Hans.json', 'Assets/i18n/zh-Hant.json', 'Assets/i18n/en.json', 'Windows/Assets/hosting-asns.bin', 'Windows/Assets/Notices/ipverse-as-metadata.txt',
           'README.md', 'Docs/隐私说明.md']

with tempfile.TemporaryDirectory(prefix='looppix-release-check-') as folder:
    repo, tools = Path(folder) / 'repo', Path(folder) / 'tools'
    tools.mkdir()
    for name, body in STAND_INS.items():
        file = tools / name
        file.write_bytes(('#!/bin/bash\n' + body + '\n').encode('utf-8'))
        file.chmod(file.stat().st_mode | stat.S_IXUSR)
    for name in SCRIPTS + CONTENT:
        (repo / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(root / name, repo / name)
    for name in ('LICENSE', 'TRADEMARKS.md'):
        (repo / name).write_bytes(b'fixture only')
    (repo / '.gitignore').write_bytes(b'.build/\ndist/\n*.local\n__pycache__/\n')
    real = subprocess.run([bash, '-c', 'command -v mktemp'], capture_output=True, text=True, check=True).stdout.strip()
    base = dict(os.environ, PY=sys.executable, REAL_MKTEMP=real, PATH=str(tools) + os.pathsep + os.environ['PATH'], LEAK='none',
                PYTHONDONTWRITEBYTECODE='1', GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM='1')

    def git(*args):
        return subprocess.run(['git', '-c', 'user.name=check', '-c', 'user.email=check@example.invalid', *args], cwd=repo, env=base,
                              check=True, capture_output=True).stdout.decode('utf-8').strip()

    def run(script, **extra):
        # Git Bash may prepend /usr/bin (real mktemp, strip and ln) to the supplied PATH.
        command = [bash, script]
        if os.name == 'nt':
            command = [bash, '-c', 'export PATH="$PWD/../tools:$PATH"; source "$0"', script]
        done = subprocess.run(command, cwd=repo, env=dict(base, **extra), capture_output=True)
        return done.returncode, (done.stdout + done.stderr).decode('utf-8', 'replace')

    def guard(command, *args):
        done = subprocess.run([bash, '-c', 'set -euo pipefail; source Scripts/release-guards.sh; ' + command, 'guard', *args], cwd=repo, env=base, capture_output=True)
        return done.returncode, done.stderr.decode('utf-8', 'replace')

    git('init', '-q')
    git('add', '-A')
    git('commit', '-q', '-m', 'one')
    dist, app = repo / 'dist', repo / 'dist/Looppix Meter.app'

    # The search for folder names: found, not found and not readable are three different things.
    (repo / 'a.local').write_bytes(b'\x00\x01/home/somebody/work\x00')
    check(guard('refuse_text "$1" a.local', '-x/nowhere/')[0] == 0, 'a clean program passes')
    code, said = guard('refuse_text "$1" a.local', 'home/somebody/')
    check(code == 1 and 'folder name' in said, 'a folder name stops the build')
    code, said = guard('refuse_text "$1" missing.local', 'home/somebody/')
    check(code == 1 and 'could not be searched' in said, 'a failed search stops the build too: ' + said)

    code, said = run('Scripts/package.sh')
    check(code == 1 and 'build.sh first' in said, 'nothing to package yet')
    # Something left over from an older app must not get into the new one.
    (app / 'Contents/Resources').mkdir(parents=True)
    (app / 'Contents/Resources/old.txt').write_bytes(b'old')
    code, said = run('Scripts/build.sh')
    check(code == 0 and (app / 'Contents/Resources/hosting-asns.bin').is_file(), 'build: ' + said)
    for name in ('LICENSE', 'TRADEMARKS.md'):
        check((app / 'Contents/Resources' / name).read_bytes() == b'fixture only', 'bundled ' + name)
    check(not (app / 'Contents/Resources/old.txt').exists(), 'the app is put together in a new folder')
    check(not list((repo / '.build').glob('app-stage*')), 'the staging folder is gone afterwards')
    before = (dist / 'build-commit.txt').read_bytes()
    code, said = run('Scripts/build.sh', BAD_SIGNATURE='1')
    check(code != 0 and app.is_dir() and (dist / 'build-commit.txt').read_bytes() == before, 'a failed build leaves the last good app alone')

    # A private file that Git ignores, and packages of an older version next to the new ones.
    (repo / 'private.local').write_bytes(b'secret')
    (dist / 'Looppix-Meter-0.9.8-beta-arm64.zip').write_bytes(b'old')
    code, said = run('Scripts/package.sh')
    check(code == 0, 'package: ' + said)
    names = ['Looppix-Meter-0.10.0-beta-arm64.zip', 'Looppix-Meter-0.10.0-source.zip', 'Looppix-Meter-0.10.0-beta-arm64.dmg']
    sums = dist / 'SHA256SUMS.txt'
    listed = [line.split('  ')[1] for line in sums.read_text(encoding='utf-8').splitlines()] if sums.exists() else []
    check(listed == names, f'checksums of exactly these three files: {listed}')
    if code == 0:
        with zipfile.ZipFile(dist / names[1]) as archive:
            packed = {name for name in archive.namelist() if not name.endswith('/')}
        tracked = {'looppix-meter/' + name for name in git('-c', 'core.quotePath=false', 'ls-files').splitlines()}
        check(packed == tracked, f'the source package is the commit: {packed ^ tracked}')

    for extra, word in [({'ARCHS': 'x86_64 arm64'}, 'instead of arm64'), ({'BAD_SIGNATURE': '1'}, 'signature')]:
        code, said = run('Scripts/package.sh', **extra)
        check(code == 1 and word in said, f'{extra}: {said}')
    plist = app / 'Contents/Info.plist'
    good = plist.read_bytes()
    for old, new, word in [(b'0.10.0', b'0.9.8', 'version 0.9.8'), (b'<string>24<', b'<string>22<', 'build 22')]:
        plist.write_bytes(good.replace(old, new))
        code, said = run('Scripts/package.sh')
        check(code == 1 and word in said, f'{word}: {said}')
    plist.write_bytes(good)
    table = app / 'Contents/Resources/place-names.json'
    kept = table.read_bytes()
    for change, word in [(lambda: table.write_bytes(b'{}'), 'differs'), (table.unlink, '0 times')]:
        change()
        # -O would switch off every assert.
        code, said = run('Scripts/package.sh', PYTHONOPTIMIZE='1')
        check(code == 1 and word in said and not sums.exists(), f'{word}: {said}')
    table.write_bytes(kept)
    for resource in ('place-names-zh-Hant.json', 'i18n/zh-Hans.json', 'i18n/zh-Hant.json', 'i18n/en.json'):
        table = app / 'Contents/Resources' / resource
        kept = table.read_bytes()
        table.write_bytes(b'{}')
        code, said = run('Scripts/package.sh', PYTHONOPTIMIZE='1')
        check(code == 1 and 'differs' in said and not sums.exists(), f'{resource}: {said}')
        table.write_bytes(kept)

    for name in ('LICENSE', 'TRADEMARKS.md'):
        (repo / name).unlink()
    git('add', '-A')
    git('commit', '-q', '-m', 'without optional notices')
    check(run('Scripts/build.sh')[0] == 0 and run('Scripts/package.sh')[0] == 0, 'optional notices may both be absent')

    (repo / 'new.txt').write_bytes(b'new')
    code, said = run('Scripts/package.sh')
    check(code == 1 and 'new.txt' in said, 'a new file that is not committed stops the packaging: ' + said)
    run('Scripts/build.sh')
    git('add', '-A')
    git('commit', '-q', '-m', 'two')
    code, said = run('Scripts/package.sh')
    check(code == 1 and 'uncommitted files' in said, 'an app built from uncommitted files is refused: ' + said)
    run('Scripts/build.sh')
    (repo / 'README.md').write_bytes(b'changed')
    code, said = run('Scripts/package.sh')
    check(code == 1 and 'README.md' in said, 'a changed file stops the packaging: ' + said)
    git('commit', '-q', '-a', '-m', 'three')
    code, said = run('Scripts/package.sh')
    check(code == 1 and 'not from the current commit' in said, 'an app from an older commit is refused: ' + said)

    # The start of the program with the folder of this user in it.
    home = subprocess.run([bash, '-c', 'printf %s "$HOME"'], env=base, capture_output=True, check=True).stdout.decode('utf-8')
    code, said = run('Scripts/build.sh', LEAK=home + '/work')
    check(code == 1 and 'folder name' in said, 'the user folder in the program stops the build: ' + said)

if failures:
    print(f'FAIL: {len(failures)}/{count} checks of the release scripts')
    for failure in failures:
        print('  - ' + failure)
    sys.exit(1)
print(f'PASS: {count} checks of the release scripts, with stand-ins for Apple programs')
