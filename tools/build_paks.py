#!/usr/bin/env python3
"""Packs the mods in src/ into .pak files.

Each folder src/TAG-NAME-AUTHOR becomes TAG-NAME-AUTHOR.pak, a zip with the
folder's files at its root. A modpack, src/PACK-NAME-AUTHOR, becomes one pak
per part: its folder SFX becomes SFX-NAME-AUTHOR.pak. The same files always
give the same .pak, byte for byte: entries are sorted and carry no date or
owner.

usage: build_paks.py [-o DIR] [PAK ...]

  -o DIR   where to write the paks (default: build/ at the root of the
           repository, which git ignores).
  PAK      source folders to pack: mods, modpacks, or parts of a modpack
           (default: everything in src/).

To try a mod in game there is nothing to build: `--try-mod` takes the source
folder itself, of a mod or of one part of a modpack.
"""
import argparse
import os
import sys
import zipfile

from check_paks import ROOT, expand, pak_name, source_paks


def build(folder, out_dir):
    name = pak_name(folder)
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

    for f in args.paks:
        if not os.path.isdir(f):
            sys.exit(f'{f}: not a folder')
    folders = expand(args.paks) if args.paks else source_paks()
    names = {}
    for f in folders:
        other = names.setdefault(pak_name(f), f)
        if other != f:
            sys.exit(f'{f} and {other} both become {pak_name(f)}.pak')
    os.makedirs(args.out, exist_ok=True)
    for f in folders:
        out = build(f, args.out)
        print(f'{out}  {os.path.getsize(out) // 1024} KB')
    return 0


if __name__ == '__main__':
    sys.exit(main())
