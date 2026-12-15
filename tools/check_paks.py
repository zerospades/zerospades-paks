#!/usr/bin/env python3
"""Static checks for the paks in this repository.

Checks what can be checked without running the game; PORTING.md explains each
rule. Errors fail the run, warnings are printed for the reviewer.

usage: check_paks.py [--base PATH ...] [--since COMMIT] [--list] [PAK ...]

  --base PATH     base game assets, used to resolve references a pak does not
                  ship itself. PATH can be a Resources directory, a .pak/.zip
                  (paks nested in a zip are read too), or a text file with one
                  path per line. Repeatable.
  --since COMMIT  without PAK, check only the paks whose committed source
                  differs from COMMIT (a commit or a tag).
  --list          print the paks that would be checked, one per line, and
                  check nothing.
  PAK             paks to check: source folders (src/TAG-NAME-AUTHOR), built
                  .pak files, or modpacks (src/PACK-NAME-AUTHOR, for every
                  part of it). Default: everything in src/.

A modpack is a folder src/PACK-NAME-AUTHOR whose sub-folders, each named
after a tag, are its parts: src/PACK-NAME-AUTHOR/SFX is the source of
SFX-NAME-AUTHOR.pak. Each part is checked as the pak it becomes.

Sound channel checks need ffprobe on PATH; they are skipped with a warning
otherwise.
"""
import argparse
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

WEAPON_TAGS = {'SEMI', 'SMG', 'SHOTGUN', 'SPADE', 'GRENADE'}
GUN_TAGS = {'SEMI', 'SMG', 'SHOTGUN'}
TAGS = WEAPON_TAGS | {'FONT', 'SFX', 'VFX'}
NAME_RE = re.compile(r'^([A-Z]+)-([A-Za-z0-9]+)-([A-Za-z0-9]*)$')
PACK_TAG = 'PACK'
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'src')
STRING_RE = re.compile(r'"([^"\n]*)"')
# files ZeroSpades loads by listing a directory rather than by name (only the
# directory's own files, not subdirectories); see Client/Fonts.cpp,
# Client/IFont.cpp, Client/Client.cpp (LoadKillSounds), Gui/StartupScreenHelper.cpp
ENGINE_SCANNED = [re.compile(p, re.I) for p in (
    r'Fonts/[^/]+\.(otf|ttf|ttc)',
    r'Gfx/Fonts/[^/]+\.ospfont',
    r'Sounds/Feedback/Killstreak/[^/]+\.opus',
    r'Locales/.+',
)]
# files nothing loads that a pak may still ship: the licences and credits of
# its assets, in the folder the base game keeps its own in
NOT_LOADED = re.compile(r'Licen[sc]es?/.+', re.I)
ASSET_EXT = ('.kv6', '.png', '.tga', '.jpg', '.opus', '.ogg', '.wav', '.ttf', '.otf', '.as', '.vxl')


def is_pack(path):
    """Whether `path` is a modpack: a folder of parts, each the source of a pak."""
    return os.path.isdir(path) and os.path.basename(os.path.normpath(path)).startswith(PACK_TAG + '-')


def pack_parts(pack):
    return sorted(os.path.join(pack, d) for d in os.listdir(pack) if os.path.isdir(os.path.join(pack, d)))


def pak_name(folder):
    """The name, without .pak, of the pak a source folder becomes. A part takes
    its tag from its own folder and the rest from its modpack:
    PACK-NAME-AUTHOR/SFX becomes SFX-NAME-AUTHOR."""
    folder = os.path.normpath(folder)
    name, parent = os.path.basename(folder), os.path.dirname(folder)
    if is_pack(parent):
        return name + os.path.basename(parent)[len(PACK_TAG):]
    return name


def expand(paths):
    """`paths` with each modpack replaced by its parts."""
    out = []
    for p in paths:
        out.extend(pack_parts(p) if is_pack(p) else [p])
    return out


class Pak:
    """A pak to check: its source folder, or a built .pak."""

    def __init__(self, path):
        self.zip = None
        if os.path.isdir(path):
            self.dir = path
            self.name = pak_name(path)
            self.label = os.path.relpath(path, ROOT).replace(os.sep, '/')
            self.files = sorted(
                os.path.relpath(os.path.join(dp, f), path).replace(os.sep, '/')
                for dp, _, fs in os.walk(path) for f in fs)
        else:
            self.zip = zipfile.ZipFile(path)
            self.label = os.path.basename(path)
            self.name = self.label[:-4] if self.label.lower().endswith('.pak') else self.label
            self.files = [n for n in self.zip.namelist() if not n.endswith('/')]

    def read(self, name):
        if self.zip:
            return self.zip.read(name)
        with open(os.path.join(self.dir, *name.split('/')), 'rb') as f:
            return f.read()


def source_paks(src=SRC):
    """Every source folder of a pak: each mod, and each part of each modpack."""
    return expand(sorted(os.path.join(src, d) for d in os.listdir(src) if os.path.isdir(os.path.join(src, d))))


def git(*args):
    return subprocess.run(['git', '-C', ROOT, *args], capture_output=True)


def same_as_packed(path, base):
    """Whether a source folder holds exactly the files of the .pak of the same
    name that `base` had at the root of the repository, from before the paks
    were unpacked into src/. Unpacking a pak does not make it a changed pak."""
    blob = git('show', f'{base}:{pak_name(path)}.pak')
    if blob.returncode != 0:
        return False
    try:
        with zipfile.ZipFile(io.BytesIO(blob.stdout)) as z:
            packed = {n: z.read(n) for n in z.namelist() if not n.endswith('/')}
    except zipfile.BadZipFile:
        return False
    pak = Pak(path)
    return set(pak.files) == set(packed) and all(pak.read(n) == packed[n] for n in pak.files)


def changed_since(base):
    """The source folders whose committed files differ from `base`."""
    def differs(path):
        rel = os.path.relpath(path, ROOT).replace(os.sep, '/')
        return git('diff', '--quiet', base, 'HEAD', '--', rel).returncode != 0, rel

    out = []
    for path in source_paks():
        changed, rel = differs(path)
        if not changed:
            continue
        if git('cat-file', '-e', f'{base}:{rel}').returncode != 0 and same_as_packed(path, base):
            continue
        out.append(path)
    # a modpack changed outside its parts (a stray file, a part removed) is
    # checked as a whole
    for d in sorted(os.listdir(SRC)):
        pack = os.path.join(SRC, d)
        if is_pack(pack) and differs(pack)[0] and not any(os.path.dirname(p) == pack for p in out):
            out.append(pack)
    return out


def read_zip_names(data_or_path, out):
    with zipfile.ZipFile(data_or_path) as z:
        for n in z.namelist():
            if n.endswith('/'):
                continue
            if n.lower().endswith(('.pak', '.zip')):
                read_zip_names(io.BytesIO(z.read(n)), out)
            else:
                out.add(n)


def load_base(paths):
    names = set()
    for p in paths:
        if os.path.isdir(p):
            for dp, _, fs in os.walk(p):
                for f in fs:
                    full = os.path.join(dp, f)
                    if not os.path.isfile(full):
                        continue  # dangling symlink
                    if f.lower().endswith(('.pak', '.zip')):
                        read_zip_names(full, names)
                    else:
                        names.add(os.path.relpath(full, p).replace(os.sep, '/'))
        elif p.lower().endswith(('.pak', '.zip')):
            read_zip_names(p, names)
        else:
            names.update(l.strip() for l in open(p) if l.strip())
    # a `.weak` file is served under its plain name
    return {n[:-5] if n.endswith('.weak') else n for n in names}


class Report:
    def __init__(self):
        self.errors = 0
        self.warnings = 0

    def error(self, pak, msg):
        self.errors += 1
        print(f'::error file={pak}::{msg}' if os.environ.get('GITHUB_ACTIONS') else f'ERROR   {pak}: {msg}')

    def warn(self, pak, msg):
        self.warnings += 1
        print(f'::warning file={pak}::{msg}' if os.environ.get('GITHUB_ACTIONS') else f'warning {pak}: {msg}')


def strip_comments(src):
    # keep the newlines so reported line numbers match the file
    src = re.sub(r'/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), src, flags=re.S)
    return re.sub(r'//[^\n]*', '', src)


def getter_body(src, name):
    m = re.search(r'Vector3\s+' + name + r'\s*\{', src)
    if not m:
        return None
    depth, i = 0, m.end() - 1
    for j in range(i, len(src)):
        depth += {'{': 1, '}': -1}.get(src[j], 0)
        if depth == 0:
            return src[i:j + 1]
    return src[i:]


def function_body(src, signature):
    m = re.search(signature + r'\s*\([^)]*\)\s*\{', src)
    if not m:
        return None
    depth, i = 0, m.end() - 1
    for j in range(i, len(src)):
        depth += {'{': 1, '}': -1}.get(src[j], 0)
        if depth == 0:
            return src[i:j + 1]
    return src[i:]


def channels(source, name, tmp):
    path = os.path.join(tmp, 'probe' + os.path.splitext(name)[1])
    with open(path, 'wb') as f:
        f.write(source.read(name))
    out = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'a:0', '-show_entries',
                          'stream=channels', '-of', 'csv=p=0', path],
                         capture_output=True, text=True).stdout.strip()
    return int(out) if out.isdigit() else None


def check_pack(pack, report):
    """The rules of a modpack as a whole; its parts are checked as paks."""
    label = os.path.relpath(pack, ROOT).replace(os.sep, '/')
    if not NAME_RE.match(os.path.basename(pack)):
        report.error(label, f'name does not follow {PACK_TAG}-NAME-AUTHOR (see README.md)')
    for f in sorted(os.listdir(pack)):
        if not os.path.isdir(os.path.join(pack, f)):
            report.error(label, f'{f}: a modpack holds only its parts; move the file into the part that needs it')
    parts = [Pak(p) for p in pack_parts(pack)]
    if not parts:
        report.error(label, 'a modpack needs at least one part, a folder named after a tag (see README.md)')
    for part in parts:
        if os.path.isdir(os.path.join(os.path.dirname(pack), part.name)):
            report.error(part.label, f'becomes {part.name}.pak, and so does the folder {part.name}')
    # the parts can all be enabled together, in any order, only if no two of
    # them ship the same file; each part carries the licences of its own assets
    owner = {}
    for part in parts:
        for n in part.files:
            if NOT_LOADED.fullmatch(n):
                continue
            first = owner.setdefault(n.lower(), part)
            if first is not part:
                report.error(part.label, f'{n}: {first.label} ships it too; keep it in one part only')


def check_pak(path, base, report, have_ffprobe, tmp):
    z = Pak(path)
    pak = z.label
    m = NAME_RE.match(z.name)
    tag = None
    if os.path.isdir(path) and is_pack(os.path.dirname(os.path.normpath(path))):
        tag = os.path.basename(os.path.normpath(path))
        if not re.fullmatch('[A-Z]+', tag) or tag == PACK_TAG:
            report.error(pak, 'a part of a modpack is named after its tag, such as SFX or SMG (see README.md)')
        elif tag not in TAGS:
            report.warn(pak, f'unknown tag {tag}')
    elif not m or m.group(1) == PACK_TAG:
        report.error(pak, 'name does not follow TAG-NAME-AUTHOR (see README.md)')
    else:
        tag = m.group(1)
        if tag not in TAGS:
            report.warn(pak, f'unknown tag {tag}')

    files = z.files
    exact = set(files)
    lower = {n.lower(): n for n in files}
    base_lower = {n.lower() for n in base}

    for n in files:
        low = n.lower()
        if low.endswith('.weak'):
            report.error(pak, f'{n}: .weak files lose to any plain file; remove it')
        elif low.endswith('.wav'):
            report.error(pak, f'{n}: convert sounds to .opus')
        elif os.path.basename(n).startswith('.') or '__MACOSX' in n:
            report.error(pak, f'{n}: stray system file')

    scripts = {n: strip_comments(z.read(n).decode('utf-8', 'replace')) for n in files if n.lower().endswith('.as')}

    # every quoted string that looks like an asset path; a string ending in `/`
    # is a directory the script builds paths in at runtime
    refs, prefixes = {}, []
    for name, src in scripts.items():
        for s in STRING_RE.findall(src):
            if '/' not in s or ' ' in s:
                continue
            if s.endswith('/'):
                prefixes.append(s.lower())
            elif s.lower().endswith(ASSET_EXT):
                refs.setdefault(s, set()).add(name)

    for ref, users in sorted(refs.items()):
        where = ', '.join(sorted(users))
        if ref in exact or ref in base:
            continue
        if ref.lower() in lower:
            report.error(pak, f'{where}: "{ref}" only matches "{lower[ref.lower()]}" by ignoring case; use the exact name')
        elif ref.lower() in base_lower:
            report.warn(pak, f'{where}: "{ref}" only matches a base game file by ignoring case')
        else:
            report.error(pak, f'{where}: "{ref}" is not in the pak or the base game')

    # a file is used when a script names it, a script builds paths in its
    # directory, the engine lists its directory, or it replaces a base game file
    used = {r.lower() for r in refs}
    for n in files:
        if n.lower().endswith('.ospfont'):
            # the engine draws an .ospfont with the image of the same name (.png, else .tga)
            stem = n[:-len('.ospfont')].lower()
            used.add(stem + '.png' if stem + '.png' in lower else stem + '.tga')
    for n in files:
        low = n.lower()
        if low.endswith('.as') or low in used or n in base or low in base_lower:
            continue
        if any(low.startswith(p) for p in prefixes):
            continue
        if any(r.fullmatch(n) for r in ENGINE_SCANNED) or NOT_LOADED.fullmatch(n):
            continue
        report.error(pak, f'{n}: nothing loads it (no script names it, the engine does not '
                          'list its folder, and it replaces no base game file); remove it, '
                          'or move it to License/ if it is a licence or credits file')

    # ZeroSpades builds AngelScript with property accessors (AS_USE_ACCESSORS):
    # arrays have a `length` property and no length() method
    for name, src in scripts.items():
        for m in re.finditer(r'\b\w+\.length\s*\(\s*\)', src):
            line = src.count('\n', 0, m.start()) + 1
            report.error(pak, f'{name}:{line}: "{m.group(0)}" does not compile ("\'length\' evaluates '
                              'to the non-function type \'uint\'"); use the .length property')

    # view weapon rules
    for name, src in scripts.items():
        parts = name.split('/')
        if len(parts) != 4 or parts[:2] != ['Scripts', 'Skin'] or parts[3] != 'View.as':
            continue
        weapon = parts[2]
        if weapon not in ('Rifle', 'SMG', 'Shotgun', 'Spade', 'Grenade', 'Block'):
            continue
        matrix = function_body(src, r'Matrix4\s+GetViewWeaponMatrix')
        if matrix is not None:
            if 'cg_viewWeaponSide' not in matrix or not re.search(r'CreateScaleMatrix\s*\(\s*Vector3\s*\(\s*-1', matrix):
                report.error(pak, f'{name}: GetViewWeaponMatrix() is overridden without the left-handed mirror')
            if 'cg_viewWeaponX' not in matrix:
                report.warn(pak, f'{name}: GetViewWeaponMatrix() ignores cg_viewWeaponX/Y/Z')
        elif weapon in ('Spade', 'Grenade', 'Block') and 'cg_viewWeaponSide' not in src and 'BasicViewWeapon' not in src:
            report.error(pak, f'{name}: does not handle cg_viewWeaponSide')
        for getter in ('MuzzlePosition', 'CaseEjectPosition'):
            body = getter_body(src, getter)
            if body and 'eyeMatrix' in body:
                report.error(pak, f'{name}: {getter} must be in eye space; remove eyeMatrix (see PORTING.md)')
        if weapon in ('Rifle', 'SMG', 'Shotgun'):
            if 'cg_weaponCharms' not in src:
                report.error(pak, f'{name}: weapon charms (cg_weaponCharms) are not drawn')
            if getter_body(src, 'MuzzlePosition') is None and matrix is not None:
                report.warn(pak, f'{name}: no MuzzlePosition; tracers start at the stock gun\'s muzzle')
            if 'cg_reflexScope' not in src:
                if 'DrawReflexSight3D' in src or 'DrawReflexSight2D' in src:
                    report.error(pak, f'{name}: draws a reflex dot but ignores cg_reflexScope; follow its modes '
                                      'like the stock skins (see PORTING.md)')
                else:
                    report.warn(pak, f'{name}: cg_reflexScope is ignored (fine if the gun has its own optic)')
            draw2d = function_body(src, r'void\s+Draw2D')
            if draw2d and 'DrawImage' in draw2d and 'cg_pngScope' not in src:
                report.error(pak, f'{name}: Draw2D draws its own image but ignores cg_pngScope; '
                                  'set scopeImage and let BasicViewWeapon::Draw2D draw it')
        for s in STRING_RE.findall(src):
            if re.fullmatch(r'Gfx/[^/]+\.(png|tga)', s, re.I) and s not in base and s.lower() not in base_lower:
                report.warn(pak, f'{name}: "{s}" is a generic name in Gfx/; prefer Gfx/Weapons/<Mod>/...')

    # what other players hear must be mono, or it plays at full volume map-wide
    tp_sounds = set()
    for name, src in scripts.items():
        if name.endswith('/ThirdPerson.as'):
            tp_sounds.update(s for s in STRING_RE.findall(src) if s.lower().endswith(('.opus', '.ogg', '.wav')))
    for s in sorted(tp_sounds):
        if 'stereo' in os.path.basename(s).lower() or s not in exact:
            continue
        if not have_ffprobe:
            continue
        ch = channels(z, s, tmp)
        if ch and ch > 1:
            report.error(pak, f'{s}: played to other players in 3D but has {ch} channels; downmix to mono')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--base', action='append', default=[])
    ap.add_argument('--since')
    ap.add_argument('--list', action='store_true')
    ap.add_argument('paks', nargs='*')
    args = ap.parse_args()

    if args.paks:
        given = args.paks
    elif args.since:
        if git('rev-parse', '-q', '--verify', args.since + '^{commit}').returncode != 0:
            sys.exit(f'--since: {args.since} is not a commit')
        given = changed_since(args.since)
    else:
        given = source_paks()
    if args.list:
        for p in given:
            print(os.path.relpath(p, ROOT) if os.path.isdir(p) else p)
        return 0
    paks = expand(given)
    # the modpacks given, and those of the parts given
    packs = sorted({p for p in map(os.path.normpath, given) if is_pack(p)}
                   | {d for d in (os.path.dirname(os.path.normpath(p)) for p in paks if os.path.isdir(p)) if is_pack(d)})
    base = load_base(args.base)
    if not base:
        print('warning: no --base given; references to base game files will be reported as missing')
    have_ffprobe = shutil.which('ffprobe') is not None
    if not have_ffprobe:
        print('warning: ffprobe not found; skipping sound channel checks')

    report = Report()
    with tempfile.TemporaryDirectory() as tmp:
        for p in packs:
            check_pack(p, report)
        for p in paks:
            check_pak(p, base, report, have_ffprobe, tmp)
    print(f'{len(paks)} paks checked: {report.errors} errors, {report.warnings} warnings')
    return 1 if report.errors else 0


if __name__ == '__main__':
    sys.exit(main())
