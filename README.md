# Skull Marker

A World of Warcraft: Forever addon. Target a mob, click the minimap button, and you
get a floating button that finds that mob again and puts a skull on it.

## How it works

1. Target something and **left-click the skull on the minimap**: a floating button
   appears with that name under it.
2. **Left-click the floating button** to target the nearest unit with that exact name
   and mark it with a skull. Click again to cycle to the next one.

**Up to three buttons at once.** Hold a key when you click the minimap button to use
another marker: nothing for the skull, **Alt** for the diamond, **Ctrl** for the circle.
Each button has its own mob and position.

| | Floating button | Minimap button |
|---|---|---|
| Left-click | target + marker | create the button from your target |
| Right-click | | clear the floating button |
| Drag | right button: move it | left button: move it around the minimap |
| Red X | clear it | |

The names and the positions are saved between sessions.

**Mobs at full life first.** The game hides mobs' health from addons, so the button
goes by who is fighting: if some mobs with that name are in combat and others aren't, it
picks one that isn't. This needs enemy nameplates to be shown, and only works while you
are out of combat. Otherwise it targets the nearest one.

**In combat**, the floating button works, but the game doesn't let addons change it.
A new name, or clearing the button, is applied when combat ends.

## Options

In Options > AddOns > Skull Marker, or with `/skm options`:

- **Ping the target when in a group** (off by default): the floating buttons also ping the
  mob for your party or raid.

## Commands

`/skm` or `/skullmarker`:

| Command | |
|---|---|
| `/skm` | create the skull button from your current target |
| `/skm diamond`, `/skm circle` | same for another marker |
| `/skm clear` | clear the skull button |
| `/skm clear diamond`, `/skm clear circle` | clear another one |
| `/skm clear all` | clear them all |
| `/skm reset` | put all the buttons back in their place |
| `/skm minimap` | show or hide the minimap button |
| `/skm options` | open the options panel |

## Use other markers

Change the `mark` numbers in `MARKERS` at the top of `SkullMarker.lua`: 8 is the skull, 7 the cross,
6 the square, 5 the moon, 4 the triangle, 3 the diamond, 2 the circle, 1 the star.

## Development

Clone the repository anywhere, then copy the addon into the game:

```
./install.sh "/path/to/World of Warcraft"
```

Then `/reload` in game. Restart the game after the first install, or when a file was
added. The script needs bash 4 or newer (Linux, or Git Bash on Windows).

Tests run outside the game, against a small fake of its API:

```
lua5.1 tests/run.lua
```

### Release

Pushing a tag runs the tests, builds the zip, creates a GitHub release and uploads
to CurseForge ([BigWigs packager](https://github.com/BigWigsMods/packager)). Until
the two steps below are done, the CurseForge upload is skipped:

1. Create the project on CurseForge and add its id to the `.toc`:
   `## X-Curse-Project-ID: 123456`
2. Create an API token in your CurseForge author settings and save it on GitHub as
   the repository secret `CF_API_TOKEN`.

Then, for each version, update `CHANGELOG.md` and:

```
git tag -a 1.0.1 -m "1.0.1"
git push origin 1.0.1
```

### CurseForge description

The project page text is kept in `docs/curseforge-description.html`. The packager doesn't
update it, so after you change it, paste it into the CurseForge editor by hand: open the
description editor, switch to **Source** mode, replace everything and save.

## License

MIT. Warcraft belongs to Blizzard Entertainment. This is a fan project, not
affiliated with Blizzard.
