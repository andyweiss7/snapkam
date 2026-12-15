# OSC remote control

SnapKam listens for OSC over UDP on `127.0.0.1:9010`, the same port and
addresses as the Snap Camera OSC controller, so Streamer.bot, TouchOSC,
Companion, a Stream Deck plugin or any other OSC sender keeps working
unchanged. **Réglages → Télécommande OSC** shows whether it is listening, and sets the port.

## Lenses

A Lens is named by its id: the Snap Camera Lens id, which is also the name of its
folder in Snap Camera's `cache\lenses`. Any Lens in that folder can be worn, not only favorites.

| Address | Arguments | Does |
|---|---|---|
| `/snapcam/favorite/<id>` | none | Wears that Lens |
| `/snapcam/lens/<id>` | none | Same |
| `/snapcam/favorite` or `/snapcam/lens` | id (string or int64) | Same |
| `/snapcam/lens/name` | name (string) | Wears the Lens of that name: exact, else the first that contains it, ignoring case |
| `/snapcam/toggle/<id>` | none | Wears that Lens, or takes it off if it is on |
| `/snapcam/clear` | none | Takes the Lens off |
| `/snapcam/random` | none | A random favorite, other than the one on |
| `/snapcam/next`, `/snapcam/previous` | none | The next or previous favorite (the whole library when there are no favorites) |
| `/snapcam/look` | none | The Lens's next look, for Lenses that have several |

Send ids as strings or int64. A 32-bit float cannot hold an 11-digit id exactly.

Buttons that send `1` when pressed and `0` when let go work as they are: on
every address above, a single numeric argument of `0` does nothing.

Several Lenses asked for while one is loading do not pile up: the last one asked
for goes on once the loading one is ready.

## Effects

An effect is named by its file name (`glitch-storm`) or its display name; case,
spaces, `-` and `_` are ignored, so `Glitch Storm`, `glitchstorm` and
`glitch-storm` are the same.

| Address | Arguments | Does |
|---|---|---|
| `/snapcam/effect/<effect>` | none | Switches it on or off |
| `/snapcam/effect/<effect>` | `1` / `0`, `true` / `false`, `"on"` / `"off"` | Switches it on or off |
| `/snapcam/effect/<effect>/amount` | 0 to 1 | Its strength (switches it on) |
| `/snapcam/effect/<effect>/where` | `"everything"`, `"person"`, `"background"` or 0, 1, 2 | Where it goes (switches it on) |
| `/snapcam/effects/clear` | none | Switches all effects off |

At most four effects are on at once, as in the window.

## Virtual camera

| Address | Arguments | Does |
|---|---|---|
| `/snapcam/virtualcam` | none | Starts or stops it |
| `/snapcam/virtualcam` | `1` / `0` | Starts or stops it |

## The favorites file

SnapKam keeps `favorites.json` up to date in its data folder (`%LOCALAPPDATA%\SnapKam\runtime`
on Windows; **⋮ → Open the OSC favorites file** opens the folder), in the Snap Camera
controller's format, for senders that build their buttons from it:

```json
{
    "favorites": [
        { "id": "59344330890", "osc": "/snapcam/favorite/59344330890", "title": "Cartoon Face" }
    ],
    "host": "127.0.0.1",
    "port": 9010
}
```

## Coming from Snap Camera

SnapKam reads the Lenses straight from Snap Camera's cache folder
(`D:\Programmes\Snap Camera\Snap Camera\cache\lenses` by default; **Réglages → Lenses**
changes it). The names and the favorites come from the controller's `favorites.json`
beside the Snap Camera folder, the first time. Close the old controller first: only one
program can listen on port 9010.

## Options

| Option | Does |
|---|---|
| `--osc-port N` | Listens on port N (0 turns OSC off). The saved default is `osc/port` in the settings, else 9010. |
| `--osc-host ADDRESS` | Listens on that address. `0.0.0.0` takes messages from other computers too; the default is `127.0.0.1`, this computer only. |
| `--no-lens` | Starts without a Lens, whatever was on last time. **Réglages → Démarrer sans Lens** does the same for every start. |
| `--minimized` | Starts with the window minimized. |

For example, a shortcut whose target is
`"C:\Program Files\SnapKam\snapkam.exe" --no-lens --minimized` starts the way the
Snap Camera controller did.
