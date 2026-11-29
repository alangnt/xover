# xover

A tiny, single-script take on CrossOver: run Windows games and apps on Apple Silicon Macs.

It uses a Wine 10 build and runtime libraries from [Sikarugir](https://github.com/Sikarugir-App). Each app gets its own Wine prefix (a "bottle"), and each bottle uses one of three graphics renderers:

| Renderer   | What it does                                      |
|------------|---------------------------------------------------|
| `d3dmetal` | Apple's D3DMetal, DirectX 11/12 → Metal (default) |
| `dxvk`     | DXVK, DirectX 10/11 → Vulkan → MoltenVK → Metal   |
| `wined3d`  | Wine's own DirectX implementation                 |

## Requirements

- An Apple Silicon Mac
- Rosetta 2: `softwareupdate --install-rosetta --agree-to-license`

## Quick start

```sh
git clone https://github.com/alangnt/xover.git && cd xover
./xover setup              # downloads the engine and runtime, verified by checksum
./xover install-steam      # creates a "steam" bottle and installs Windows Steam
./xover steam              # opens Steam: log in and install your games
```

You can put `xover` on your `PATH` (for example `ln -s "$PWD/xover" /usr/local/bin/xover`) so you can run it as `xover`.

## Adding your games

The repo doesn't ship a game list. Each user keeps their own games file at `~/Library/Application Support/xover/games.conf`.

### With the games window

```sh
xover gui
```

![The xover games window: a list of games with box art and Play buttons, and a form to add a game by name and Steam ID](gui/screenshot.png)

In the window, type a game's name and its Steam ID, then click **Add**. You can also paste the full store link into the ID field. Click **Play** to launch a game, or the trash icon to remove it from the list. The menu next to **Play** sets the game's renderer. The toolbar buttons open Steam and reload the list.

The first time you run `xover gui`, it builds `~/Applications/xover.app` from [`gui/XoverGUI.swift`](gui/XoverGUI.swift). This needs Swift (`xcode-select --install`). After that, you can open the app from Spotlight or the Dock. If the Swift source changes, `xover gui` rebuilds the app.

### From the terminal

```sh
xover add 2988580 Yakuza 0      # adds the game; it gets the short name yakuza-0
xover remove yakuza-0
```

You can also edit the file by hand. Put one line per game; lines starting with `#` are comments:

```text
# name     bottle  steam_app_id  renderer  display name
yakuza0    steam   2988580       d3dmetal  Yakuza 0
```

The Steam app ID is the number in the game's store URL (`store.steampowered.com/app/<id>/`). New games use `d3dmetal`. If a game doesn't start or renders incorrectly, switch it to `dxvk` or `wined3d`, either in the games window or with:

```sh
xover set-renderer yakuza-0 dxvk
```

Then:

```sh
xover play yakuza0         # launches the game through Steam
xover app yakuza0          # makes ~/Applications/Yakuza 0.app with the game's box art
xover games                # shows where your games file is and what's in it
```

To keep the file somewhere else (for example in your dotfiles), set `XOVER_GAMES=/path/to/games.conf`.

## Commands

```text
xover setup                         download the engine (once)
xover install-steam [bottle]        create a bottle (default: steam) and install Windows Steam
xover steam [bottle]                open Steam
xover play <game>                   launch a game from your games file via Steam
xover app <game>                    make a Mac app (Dock/Spotlight) that launches a game
xover games                         show your games file and the games in it
xover add <steam_id> <name>         add a game to your games file
xover remove <game>                 remove a game from your games file
xover set-renderer <game> <name>    change a game's renderer: d3dmetal (default), dxvk, wined3d
xover gui                           open the games window (add, remove and play games)
xover run <bottle> <exe> [args]     run any Windows program in a bottle
xover create <bottle>               create an empty bottle
xover renderer <bottle> [name]      show or set the renderer: d3dmetal (default), dxvk, wined3d
xover config <bottle>               open Wine settings for a bottle
xover stop <bottle>                 kill everything running in a bottle
xover list                          list bottles
xover logs [bottle]                 follow a bottle's log
```

Environment variables:

- `XOVER_HUD=1` shows a performance HUD
- `XOVER_GAMES` sets the path of your games file
- `XOVER_HOME` sets where everything is stored (default: `~/Library/Application Support/xover`)
- `WINEDEBUG=...` turns on Wine debug output

## Why Wine 10?

Apple's Game Porting Toolkit is based on Wine 7.7, and current Steam crashes on it (bcrypt pseudo-handles). On Wine 11, Steam's window stays black, a known macOS regression.
