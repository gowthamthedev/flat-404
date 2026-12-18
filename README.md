# Flat 404

A first-person Roblox co-op horror game for 1–4 players set in a top-floor apartment in Chennai.

> **8:45 PM. Power cut.** Your family has just moved into Flat 404.
>
> At 9:00 PM, the unplugged TV switches itself on. Nizhal TV is airing *Pudhu Veedu*, a serial nobody else can find. On screen, your fridge opens. Inside is a brass key.
>
> Then you hear the *kolusu* — the jingle of anklets.

Flat 404 draws on the atmosphere of Tamil horror cinema to tell an original story. The broadcast shows what’s about to happen in your flat. To survive, follow its clues, finish Valli’s evening chores and light the pooja lamp before midnight.

## Playing Night 1

- **Follow the broadcast.** Find the key in the fridge, take the milk off the boil and set the wall clock to 8:30 PM. A door slams. Valli starts hunting.
- **Listen for the warning.** From the clock onward, each chore triggers a scare, then a hunt. Get under the cot or inside the *beero* (steel cupboard). If Valli reaches in, hold **Space** to hold your breath. Release between reaches to recover.
- **Finish the chores.** Bring in the washing and collect the lamp oil. Larger groups also hang a garland (2+ players), repair the TV picture (3+) and fit a fuse (4).
- **Light the lamp.** Use the rechargeable phone torch (**F**) to reveal writing on the wall, find the matchbox and gather at the lamp. The flame catches faster when everyone holds together.

## In-game screenshots

Work in progress. These scenes may differ from the local build.

| Arrival | Hiding |
| --- | --- |
| ![Arrival on the fourth floor](docs/media/arrival.jpg) | ![Hiding from Valli](docs/media/hiding.jpg) |
| **Holding your breath** | **Night 1 ending** |
| ![Hold-breath prompt during a search](docs/media/hold-breath.jpg) | ![End of Night 1](docs/media/ending.jpg) |

## How it works

[GameManager.luau](src/ServerScriptService/Modules/GameManager.luau) runs the night on the server. [ClientMain.client.luau](src/StarterPlayer/StarterPlayerScripts/ClientMain.client.luau) starts the controls, camera and effects on each player’s device. [Config.luau](src/ReplicatedStorage/Shared/Config.luau) defines the story order, hunt timing and difficulty changes.

| System | Implementation |
| --- | --- |
| Objectives | [RoutineManager.luau](src/ServerScriptService/Modules/RoutineManager.luau) selects chores by group size and enables prompts and pickups for the active step. Each chore has its own [routine module](src/ServerScriptService/Modules/Routines). |
| Ghost AI and hunts | [Ghost.luau](src/ServerScriptService/Modules/Ghost.luau) uses pathfinding, sight and [noise cues](src/ServerScriptService/Modules/Noise.luau) to investigate sounds and chase players. The routine manager keeps Valli back until each scripted scare finishes. |
| Hiding and breath | [Hide.luau](src/ServerScriptService/Modules/Hide.luau) manages hiding spots and times Valli’s searches. [Breath.luau](src/StarterPlayer/StarterPlayerScripts/ClientModules/Breath.luau) cues players to hold and release as her hand reaches in and withdraws. |
| TV and film | [TV.luau](src/ServerScriptService/Modules/TV.luau) shares the start time and chosen chores. [TVDisplay.luau](src/StarterPlayer/StarterPlayerScripts/ClientModules/TVDisplay.luau) and [TVFilm.luau](src/StarterPlayer/StarterPlayerScripts/ClientModules/TVFilm.luau) render the corresponding scenes on the hall TV using a ViewportFrame. |
| Phone torch | [Phone.luau](src/StarterPlayer/StarterPlayerScripts/ClientModules/Phone.luau) handles the torch and battery. [Effects.luau](src/StarterPlayer/StarterPlayerScripts/ClientModules/Effects.luau) reveals wall writing in the beam or during lightning. |
| Co-op sync | [State.luau](src/ServerScriptService/Modules/State.luau) shares the clock, objectives and items through replicated GameState attributes and creates RemoteEvents for player actions and cues. [LampFinale.luau](src/ServerScriptService/Modules/LampFinale.luau) tracks who is holding the lamp. |
| Admin panel | Authorized testers can press **F2** in [AdminPanel.luau](src/StarterPlayer/StarterPlayerScripts/ClientModules/AdminPanel.luau) to advance time, trigger hunts or test scares. [Admin.luau](src/ServerScriptService/Modules/Admin.luau) checks permissions on the server for each command. |

## Tech stack

- **Game** — Luau and Roblox Studio, with Rojo-style script naming.
- **Build and audio** — Python 3 for place generation and sound synthesis, FFmpeg for Ogg Vorbis encoding.

## Run locally

1. Open [build/Flat404.rbxlx](build/Flat404.rbxlx) in Roblox Studio.
2. Press **Play** for solo play or choose **Test → Clients and Servers** for co-op.

To rebuild from source, run this from the repository root and reopen the place in Studio.

```bash
python3 tools/build_place.py
```

[The build script](tools/build_place.py) overwrites `build/Flat404.rbxlx` with the scripts in [src/](src/) and a Python-generated map. The live Studio map is newer. Keep a separate copy of any Studio edits and avoid publishing the generated map over the live place.

### Sounds

[tools/make_sounds.py](tools/make_sounds.py) synthesizes the bundled [`.ogg` effects](assets/audio/) and encodes them with FFmpeg. To use them in Studio, upload the files to Roblox and enter their asset IDs under **ReplicatedStorage → Shared → Config → Config.Sounds**. Empty IDs stay silent.

See [GUIDE.md](GUIDE.md) for Studio setup, controls, audio uploads and troubleshooting.

## Status

**Night 1 is playable.** Flat 404 is in development.

Built with assistance from Claude Code and Antigravity.
