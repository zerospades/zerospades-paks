# zerospades-paks

Official mod paks for ZeroSpades. Each pak is a self-contained mod that the
game downloads and mounts as an overlay.

To install: open the main menu in ZeroSpades, go to the Mods tab, and choose
"Download official mods...". Every pak here is fetched into your local `Mods/`
folder. Enable the ones you want; changes take effect on the next launch.

## Layout

- `src/` holds every mod unpacked, one folder per pak: `src/TAG-NAME-AUTHOR/`
  becomes `TAG-NAME-AUTHOR.pak`. Changes to a mod are made here, so a pull
  request shows what changed file by file.
- A modpack, one work that changes several things at once, is a folder of
  parts, `src/PACK-NAME-AUTHOR/`, and becomes one pak per part (see
  [Modpacks](#modpacks)).
- No built pak is committed. Each release builds the paks from `src/`; to
  build them yourself, run `python3 tools/build_paks.py`, which writes them to
  `build/`.
- `Please Update Your Client.pak`, at the root, is empty. Older ZeroSpades
  clients download the paks from the root of `main` instead of from a
  release: it is the only one they now get, and its name tells the player
  what to do.

Most of these mods were not made by the maintainers of this repo. They were
adapted to work on ZeroSpades, with some fixes along the way. Credit stays with
the original authors.

## Releases

Once a day at 03:00 UTC, if the pull requests merged since the last release
added, changed or removed a pak in `src/`, the **Release** GitHub Actions
workflow builds the paks and publishes a new [release](https://github.com/zerospades/zerospades-paks/releases).
It first runs the pak checks on the paks that changed, and publishes nothing
if they fail.

Each release is tagged `vMAJOR.N`, for example `v1.4`, and has every pak in
one zip attached, `zerospades-paks-vMAJOR.N.zip`. Its notes list the merged
pull requests and the paks it contains.

- `MAJOR` is the compatibility version. It changes only on a compatibility
  break: a change that ZeroSpades clients made for the previous `MAJOR` cannot
  use. A ZeroSpades client downloads the latest release whose `MAJOR` it
  supports.
- `N` counts the releases of a `MAJOR`, starting at 0: `v1.0`, `v1.1`, and so
  on. A compatibility break starts again at `v2.0`.

Only a maintainer can start a new major: in the **Actions** tab, open
**Release**, choose **Run workflow** on `main`, and tick **New major**. That
publishes `vMAJOR+1.0`, even if no pak changed. The scheduled run never
changes `MAJOR`.

The first release, `v1.0`, is made the same way: until a maintainer runs
**Release** with **New major** ticked, the scheduled run publishes nothing.

**Run workflow** with **Dry run** ticked builds the zip and shows the version
it would publish, without publishing anything; the zip is kept for 7 days
under the run's artifacts. A pull request that edits the release or check
workflows runs a dry run too.

## Naming standard

Every pak follows a three-field pattern, separated by hyphens:

    TAG-NAME-AUTHOR.pak

Its source folder has the same name without `.pak`: `src/TAG-NAME-AUTHOR/`.

- **TAG** — what the mod changes (see the list below).
- **NAME** — the mod's name, such as the weapon or font it provides.
- **AUTHOR** — the creator's handle. Leave this field empty when the author is
  unknown, but keep the trailing hyphen, for example `SFX-Killsounds-.pak`
  (folder `src/SFX-Killsounds-/`).

Each field is a single token: no spaces and no extra hyphens. Join words with
CamelCase, for example `KRISSVector` or `M4Magpul`. All three fields are always
present, so a pak name always contains exactly two hyphens.

The game reads these fields to lay out each mod in a table: a tag icon, the
name, and the author. A file that does not follow the pattern still works, but
is shown by its raw filename instead.

### Tags

Weapon tags show a matching icon in game:

- `SEMI` — semi-automatic rifle
- `SMG` — submachine gun
- `SHOTGUN` — shotgun
- `SPADE` — spade
- `GRENADE` — grenade

Other tags are shown as plain text:

- `FONT` — replacement UI font
- `SFX` — sound effects
- `VFX` — visual effects

### Modpacks

A modpack is one work that changes several things at once, such as a full
set of replacement sounds, images and weapons under one theme. It is kept
together in `src/`, and published as separate paks, so a player can enable
all of it or only some parts next to other mods.

Its folder is named `PACK-NAME-AUTHOR`, and holds one sub-folder per part,
named after the tag of what that part changes. Each part becomes the pak
`TAG-NAME-AUTHOR.pak`:

    src/PACK-Vietnam-Me/
        SFX/Sounds/...          ->  SFX-Vietnam-Me.pak
        SMG/Models/...          ->  SMG-Vietnam-Me.pak
        SMG/Scripts/...
        SHOTGUN/Models/...      ->  SHOTGUN-Vietnam-Me.pak

- `PACK` only names the folder: no pak carries that tag.
- A part is laid out like any mod, and follows the same rules: it must work
  enabled alone, so it ships every file its scripts load that the base game
  does not have, and the licences of its own assets.
- No two parts ship the same file, so the whole modpack can be enabled
  together, in any order. Licence and credits files in `License/` are the
  exception.
- The modpack folder holds nothing but its parts.
- A part has one tag. Split what a part changes by tag, and put what fits
  none of the tags above under a new one; say so in the pull request, so the
  tag can be added to the list.

## Contributing

Add your mod as a folder in `src/`, named using the standard above, and open
a pull request. A mod that changes several kinds of things goes in as a
[modpack](#modpacks), one part per tag. Commit the unpacked files, not a `.pak`: if your mod is a pak,
unzip it into its folder. Keep the mod self-contained: the layout inside the
folder mirrors the game's resource layout, for example
`src/FONT-MyFont-Me/Gfx/Fonts/OpenSans.ttf` to replace the default font, or
`Sounds/...` for audio.

Porting a weapon mod from OpenSpades? Read [PORTING.md](PORTING.md) first. It
explains each rule below and how to meet it.

### Rules

Every pak:

- Follows the naming standard above.
- Ships sounds as `.opus`, never `.wav`. Sounds other players hear (the ones
  `ThirdPerson.as` plays) are mono; only `FireStereo` and the local player's
  own sounds may be stereo.
- Contains no `.weak` files, no system files, and no unused file. A file is
  used when its scripts load it, when it replaces a base game file, or when
  ZeroSpades loads its whole folder: fonts directly in `Fonts/`, `.ospfont`
  fonts and their images in `Gfx/Fonts/`, and kill sounds in
  `Sounds/Feedback/Killstreak/`. The one exception is the licences and
  credits of the mod's assets: put them in `License/`, in a file named after
  the mod, for example `License/Credits-MyMod.md`.
- Refers to every file by its exact name, including case.
- Names its own images after the mod, under `Gfx/Weapons/<Mod>/`, rather
  than with generic names such as `Gfx/1.png`.

Every weapon pak also:

- Supports left-handed view (`cg_viewWeaponSide`): the whole view weapon is
  mirrored, including every model, the hands and the sights.
- Draws charms when `cg_weaponCharms` is on.
- Supports reflex sights (`cg_reflexScope`) when the gun has iron sights.
- Returns `MuzzlePosition` and `CaseEjectPosition` in eye space, on the
  model, so tracers and casings leave from the gun.
- Keeps the hands on the gun through every animation.

### Checking a pak

The **Check paks** GitHub Actions workflow runs on every pull request and
checks the rules that can be checked without the game, on the paks the pull
request adds or changes. Run it locally with:

    python3 tools/check_paks.py --base <path to zerospades>/Resources src/YOUR-Pak-

It also takes a built `.pak`, or a modpack folder, to check every part of it
and the modpack as a whole.

### Trying a pak before a pull request

`--try-mod` mounts one mod, a folder or a pak, on top of the base game without
touching your enabled mods, so a source folder needs no build.
`--replay-demo` plays your latest demo, following a player.
The block below opens the game once per setting to check; close the game to
go to the next one, or press Ctrl-C to stop. Run it from the directory that
holds the ZeroSpades app (for a source build, `zerospades/build`), and set
`PAK` to your mod's folder. A modpack is tried one part at a time: set `PAK`
to the part's folder, such as `src/PACK-Vietnam-Me/SMG`.

The demo shows the gun of the player it follows. If that is not your mod's
weapon class, set `PLAYER` to the id or name of a player who uses it.

```sh
PAK=path/to/zerospades-paks/src/YOUR-Pak-
PLAYER=
try() {
  local what=$1; shift
  local args=(); for c in "$@"; do args+=(--override-cvar "$c"); done
  local pl=(); [ -n "$PLAYER" ] && pl=(--player "$PLAYER")
  printf '\n\033[1m▶ %s\033[0m  [%s]\n' "$what" "$*"
  ./bin/ZeroSpades.app/Contents/MacOS/ZeroSpades --try-mod "$PAK" --replay-demo "${pl[@]}" "${args[@]}"
}
try "it loads, and looks and sounds right"
try "left-handed: gun, hands, sights and charm mirrored" cg_viewWeaponSide=-1
try "muzzle and case eject axes on the gun; tracers leave the barrel" cg_debugToolSkinAnchors=1
try "no charm" cg_weaponCharms=0
try "reflex mode 0: iron sights, or the optic's own reticle" cg_reflexScope=0
try "reflex mode 1: 3D dot" cg_reflexScope=1
try "reflex mode 2: 3D reticle" cg_reflexScope=2
try "reflex mode 3: 2D dot" cg_reflexScope=3
try "reflex mode 4: 2D reticle" cg_reflexScope=4
try "png scope: the gun hides at full aim, the scope image shows" cg_pngScope=1
try "true aim down sight: the sight lines up with the crosshair" cg_trueAimDownSight=1
```

On macOS the app is `./bin/ZeroSpades.app/Contents/MacOS/ZeroSpades`; on other
systems use your `zerospades` binary instead. A script error stops the game
with a message naming the file and line, and `SystemMessages.log` has the
details. Then go through the checklist in the pull request template.

## Contact

Trouble finding a mod or installing one? Ask in the [ZeroSpades Discord](https://discord.gg/t64rKedpAu).
