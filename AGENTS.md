# Flat 404 — notes for AI assistants (Claude, Antigravity/agy)

Roblox co-op horror game (1–4 players). Setting: a top-floor Chennai apartment, Flat 404.
Mood inspired by the Tamil film *13B / Yavarum Nalam*, but the story, characters and names are ORIGINAL.
Never copy the film's plot, character names or the serial's real name.

The owner is new to Roblox Studio and Luau: explain changes in simple English, give exact Explorer paths.

## Layout
- `src/` — all game code, Rojo naming: `*.server.luau` = Script, `*.client.luau` = LocalScript, `*.luau` = ModuleScript, folders = Folder.
  - `ReplicatedStorage/Shared/Config.luau` — every tunable + sound ids (`rbxassetid://…`, empty = silent).
  - `ServerScriptService/Main.server.luau` → `Modules/GameManager.luau` wires all services:
    `State` (GameState attributes + RemoteEvents), `Noise`, `Doors`, `Lights`, `Hide`, `Items`, `TV`, `PlayerService`, `Ghost`, `StoreShift`, `RoutineManager` (+ `Routines/*.luau`, one per chore), `Settings`, `Party`, `Storm` (the sky), `Scares` (world scares: door, footprints, anklets, mirror, whisper, peek; `Config.WorldScares`), `Admin` (test panel commands). Lobby servers run `Lobby` instead (`ServerMode`).
  - `ReplicatedStorage/Shared/`: `Config`, `SoundUtil`, `MaterialVariants`, `StormClock` (when lightning strikes, same on every client).
  - `StarterPlayer/StarterPlayerScripts/ClientMain.client.luau` → `ClientModules/`: `HUD`, `Phone`, `Movement`, `Effects`, `TVDisplay`, `TVFilm`, `GhostPose`, `PropMotion`, `LightFlicker`, `Shaders`, `Weather` (the storm), `Cutscene` (opening film), `LobbyUI`, `Breath` (hold-breath search), `Scares` (mirror face, whisper, peek around a doorway, from the `WorldScare` remote), `AdminPanel` (F2, Studio/owner only).
- `tools/build_place.py` — builds `build/Flat404.rbxlx` = map (defined in Python, `build_map()`) + everything in `src/`. Run `python3 tools/build_place.py` after any change.
- `tools/make_sounds.py` — synthesizes `assets/audio/*.ogg` (stdlib + ffmpeg).
- `GUIDE.md` — beginner guide for the owner.

## Conventions / contracts
- Map contract (scripts find things by NAME under `workspace.Map`): `Doors/Door_*`, `Lights/Light_*` (`Corridor` in the name = always powered),
  `Interact/{TVScreen,Fridge,Cot,Beero,StoreChest,BathDrum,PoojaLamp,WallClock,LiftDoor,NeighbourDoor_40x}`,
  `Markers/{Spawn_Hall,GhostLair,GhostWP_n,Hide_<Spot>,HideExit_<Spot>,Item_<Item>_<Where>,Writing_<Room>}`, `Signs/<text>`.
  Renaming a part in `build_place.py` means updating the matching Luau.
- All floors are at y = 0; the ghost assumes one floor (`Ghost.toGround`).
- Server owns state; clients read `ReplicatedStorage.GameState` attributes
  (`Phase`, `Night`, `NightPhase`, `Clock`, `CutsceneBuffer`, `Objective`, `UrgentObjective`, `Items`, `Title`, `Subtitle`, `TVDone`, `LockedIn`, `FlatPower`, `Result`, `ReviveUntil`, `Raining`)
  and player attributes (`TorchOn`, `Downed` [dead, waiting for a revive], `Hidden`, `HideSpot`, `GraceUntil`, `LampGraceUntil`, `StunUntil`, `Struggling`, `StruggleProgress`, `StruggleUntil`, `Carrying`, `BreathSearch`, `HandIn`, `SearchIncoming`, `ReduceFlashes`, `IsAdmin`).
  RemoteEvents live in `ReplicatedStorage.Remotes` (`TorchToggle`, `Notify`, `Caught`, `Revived`, `Scare`, `SetSetting`, `BackToLobby`, `Breath`, `ReviveRequest`, `LeaveHide`, `AdminCommand`, `WorldScare` [server->client triggers Mirror/Whisper/Peek; client->server reports `"showing"`/`"done"`/`"missed"` or `"SofaLook"` with the active appearance token], `StruggleTap` [client->server mash while `Struggling`]).
- `Config.Scares` is the older phantom-face / spotted-scare timing (GameManager, Ghost); the world scares use `Config.WorldScares`; the guided Night 1 step order and nine scripted beats live in `Config.Story`; the 10:00 PM / 11:00 PM 3-phase escalation numbers live in `Config.Phases`; the hunt rhythm (from the Clock step on: chore -> beat with her held back -> "she's coming" -> hide -> she searches and leaves -> next step; `RoutineManager.runHuntMoment`, admin `huntNow`) lives in `Config.HuntRhythm`; grab wind-up, warning grabs, struggle, and grace timings live in `Config.Catch`. Don't define a Config table twice: the second silently replaces the first.
- Door parts carry attribute `ClosedCFrame` (set by `Doors.luau`): the doorway (X = width, hinge on -X, swings open to -Z). The client peek uses it.
- The phone is a rechargeable torch (F). `Effects` draws `ValliBody` when the ghost's `Manifest` attribute is true, and reveals `WallWriting` in the torch beam or during lightning. Routine clues and traces are visible directly.
- Front of a part = its -Z face; `build_place.py` `FACE` gives the yaw so the Front face points N/S/E/W.
- Skip macOS `._*` files (this project lives on an exFAT drive).

## Guided Night 1
- In Explorer, `ReplicatedStorage → Shared → Config` contains `Config.Story`. Solo story order is Key, Milk, Clock, Kolam, Washing, Oil, then Matchbox and PoojaLamp. Add Garland for 2–4 players, TVPicture for 3–4, and Fuse for 4.
- `ServerScriptService → Modules → RoutineManager` gates prompts, clues and pickups. `Scares` coordinates beats and short transition cues. `Ghost` starts hunting after Clock. The CRT is **Nizhal TV**, playing *Pudhu Veedu*. The clock puzzle’s target is 8:30 PM, the historical outage is 1:30 AM, and midnight is the gameplay deadline.
- The 9:00 PM CRT film is tuned in `Config.TVFilm`. `TV` sets `FilmStartedAt` (server time) and `FilmSteps` (the round's chosen chores) on `Workspace → Map → Interact → TVScreen`. `TVDisplay` and `TVFilm` render it locally, fall back to slides on a rendering error, and free the ViewportFrame and miniature set at static. Space skips the brief camera movement.
- `Washing` builds the folded clothes and `PropMotion` moves the `WashingCloth` panels on each client. `Scares` opens the nearest balcony doorway for the peek, then watches for the beero mirror on Oil. The TV picture repair stutters the flat lights while the picture is torn.
- `StarterPlayer → StarterPlayerScripts → ClientModules → Footsteps` plays floor-specific sounds for all players. Its Studio source is mirrored locally.

## Checks before handing back
- `luau-compile --null <file>` on changed Luau files (syntax).
- `python3 tools/build_place.py` must succeed.
- Playtest in Roblox Studio. Use Test → Clients and Servers for co-op.

## Live Studio place
- The live game is the Studio place "Flat 404" (cloud). Studio's map is NEWER than `build_place.py`'s map: never push the
  Python map into Studio; push scripts only. `src/` mirrors Studio's scripts (last synced byte-for-byte on 2026-12-06): compare local and Studio source hashes before editing, pull and merge any divergence, and check the pre-edit hash again before replacing Studio source.
