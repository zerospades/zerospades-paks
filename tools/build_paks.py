#!/usr/bin/env python3
"""Packs the mods in src/ into .pak files.

Each folder src/TAG-NAME-AUTHOR becomes TAG-NAME-AUTHOR.pak, a zip with the
folder's files at its root. Entries are sorted and carry no date or owner, so
the same files give the same .pak, byte for byte, wherever zlib is the same
version. Files and folders whose name starts with a dot (.DS_Store, .git...)
are left out.

usage: build_paks.py [-o DIR] [PAK ...]

  -o DIR   where to write the paks (default: build/ at the root of the
           repository, which git ignores).
  PAK      source folders to pack (default: every folder in src/; the paks
           in build/ that no folder gives any more are then removed).

To try a mod in game there is nothing to build: `--try-mod` takes the source
folder itself.
"""
import argparse
import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'src')
BUILD = os.path.join(ROOT, 'build')


def source_files(folder):
    """The files of a source folder, as sorted paths with forward slashes;
    nothing whose name starts with a dot, nor anything in such a folder."""
    out = []
    for dp, ds, fs in os.walk(folder):
        ds[:] = [d for d in ds if not d.startswith('.')]
        out += [os.path.relpath(os.path.join(dp, f), folder).replace(os.sep, '/')
                for f in fs if not f.startswith('.')]
    return sorted(out)


def build(folder, out_dir):
    name = os.path.basename(os.path.normpath(folder))
    files = source_files(folder)
    if not files:
        sys.exit(f'{folder}: no files')
    out = os.path.join(out_dir, name + '.pak')
    with zipfile.ZipFile(out, 'w') as z:
        for n in files:
            info = zipfile.ZipInfo(n, date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            with open(os.path.join(folder, *n.split('/')), 'rb') as f:
                z.writestr(info, f.read(), compresslevel=9)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('-o', '--out', default=BUILD)
    ap.add_argument('paks', nargs='*')
    args = ap.parse_args()

    folders = args.paks or sorted(
        os.path.join(SRC, d) for d in os.listdir(SRC)
        if not d.startswith('.') and os.path.isdir(os.path.join(SRC, d)))
    for f in folders:
        if not os.path.isdir(f):
            sys.exit(f'{f}: not a folder')
    os.makedirs(args.out, exist_ok=True)
    # A full build into build/ leaves only what src/ gives: not the pak of a
    # folder since renamed or removed. Any other directory is left alone. They
    # go first, so a folder renamed only in case gets a pak named in its new
    # case where file names ignore case.
    if not args.paks and os.path.realpath(args.out) == os.path.realpath(BUILD):
        expected = {os.path.basename(os.path.normpath(f)) + '.pak' for f in folders}
        for f in sorted(os.listdir(args.out)):
            stale = os.path.join(args.out, f)
            if f.endswith('.pak') and f not in expected and os.path.isfile(stale):
                os.remove(stale)
                print(f'{stale}  removed: no folder in src/')
    for f in folders:
        out = build(f, args.out)
        print(f'{out}  {os.path.getsize(out) // 1024} KB')
    return 0


if __name__ == '__main__':
    sys.exit(main())
