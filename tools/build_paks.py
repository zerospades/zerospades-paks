#!/usr/bin/env python3
"""Packs the mods in src/ into .pak files.

Each folder src/TAG-NAME-AUTHOR becomes TAG-NAME-AUTHOR.pak, a zip with the
folder's files at its root. The same files always give the same .pak, byte for
byte: entries are sorted and carry no date or owner.

usage: build_paks.py [-o DIR] [PAK ...]

  -o DIR   where to write the paks (default: build/ at the root of the
           repository, which git ignores).
  PAK      source folders to pack (default: every folder in src/).

To try a mod in game there is nothing to build: `--try-mod` takes the source
folder itself.
"""
import argparse
import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'src')


def build(folder, out_dir):
    name = os.path.basename(os.path.normpath(folder))
    files = sorted(
        os.path.relpath(os.path.join(dp, f), folder).replace(os.sep, '/')
        for dp, _, fs in os.walk(folder) for f in fs)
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
    ap.add_argument('-o', '--out', default=os.path.join(ROOT, 'build'))
    ap.add_argument('paks', nargs='*')
    args = ap.parse_args()

    folders = args.paks or sorted(
        os.path.join(SRC, d) for d in os.listdir(SRC) if os.path.isdir(os.path.join(SRC, d)))
    for f in folders:
        if not os.path.isdir(f):
            sys.exit(f'{f}: not a folder')
    os.makedirs(args.out, exist_ok=True)
    for f in folders:
        out = build(f, args.out)
        print(f'{out}  {os.path.getsize(out) // 1024} KB')
    return 0


if __name__ == '__main__':
    sys.exit(main())
