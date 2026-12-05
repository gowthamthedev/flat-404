# Brief for Antigravity (agy): Flat 404 idea pack, your share

Claude and you are building this together. **Claude** owns the ghost, hiding, the "taken" system, the TV,
HUD, GameManager, Config and every other existing Luau file. **You** own only the files listed below.
**Do not edit any other file**, because Claude is editing them at the same time. If you need something changed
outside your files, write it in the "Notes for Claude" section at the end of this file.

Read `AGENTS.md` first (project rules, Rojo naming, map contract). Skip macOS `._*` files.
Luau style: same as the existing modules (plain ModuleScripts, type annotations, no `--!strict` header,
build UI with `Instance.new`). Check every Luau file you write with `luau-compile --null <file>`.
Do **not** run `tools/build_place.py` or commit; Claude does that at the end.

Contracts Claude is adding (you can rely on these):
- `ReplicatedStorage.GameState` attributes: `Phase` ("Intermission" | "Playing" | "Ended"),
  `Result` ("win" | "midnight" | "caught" | ""), `Tape` (number, 1 for now),
  `TapeCard` (string like `"TAPE 1|HER EVENING"`; empty string = hide the card), `Clock` (minutes).
- `Config.Sounds` keys (ids are filled in later; `SoundUtil.make/playOnce` silently skip empty ids):
  `TapeRewind`, `Gasp`, `HandReach`, `MilkPour`, `IntercomBuzz`, `TapeInsert`.
- The ghost model is tagged `"Ghost"` in CollectionService (built in `Ghost.luau`, parts named
  Root/Saree/Torso/Head/HairBack...; Root is invisible).

---

## Task A: six new synthesized sounds (`tools/make_sounds.py`, `assets/audio/README.md`)
Add six generators and **append** them to the END of `SOUND_SPECS` (the seed depends on list position, so
appending keeps the old sounds byte-identical). Same quality bar as the existing generators
(stdlib only, `finalize_audio` normalizes).
| file | length | loop | Config key | sound |
|---|---|---|---|---|
| `tape_rewind.ogg` | 5.0 s | no | `TapeRewind` | VHS tape rewinding: a high warbling whine that speeds up, with clock ticks running BACKWARDS (reversed tick-tock transients) getting faster; ends with a hard mechanical clunk |
| `gasp.ogg` | 0.9 s | no | `Gasp` | Sharp human-like intake of breath (filtered noise burst with a fast formant sweep up) |
| `hand_reach.ogg` | 2.5 s | no | `HandReach` | Slow fabric/skin drag across wood plus faint crackling static, very close and quiet |
| `milk_pour.ogg` | 2.0 s | yes | `MilkPour` | Thick liquid pouring into a steel tumbler: low gurgle, loopable seamlessly |
| `intercom_buzz.ogg` | 1.2 s | no | `IntercomBuzz` | Old apartment intercom: harsh 400 Hz square-ish buzz, two pulses, slight crackle |
| `tape_insert.ogg` | 1.6 s | no | `TapeInsert` | VCR cassette insert: plastic clunk, motor whirr, a soft tracking hum fading in |
Run `python3 tools/make_sounds.py` and check that the six files exist. Add the six rows to `assets/audio/README.md`.

## Task B: start screen (new file `src/StarterPlayer/StarterPlayerScripts/ClientModules/StartScreen.luau`)
A ModuleScript with `StartScreen.init()`. It builds its own `ScreenGui` (`ResetOnSpawn = false`,
`IgnoreGuiInset = true`, `DisplayOrder = 50`) in PlayerGui and shows ONCE per session when the player joins:
- Black background, the title "FLAT 404" (Font Creepster, dark red).
- An icon-like line "🎧 Headphones recommended".
- Content warning: "Jump scares, loud sounds, flashing lights, dark scenes."
- **Brightness slider** with the text "Move the slider until the lamp is barely visible." Show a small preview:
  a dark square with a faint warm lamp-flame shape in the middle that gets brighter/darker with the slider.
  The slider drives a client-only `ColorCorrectionEffect` named `PlayerBrightness` parented to
  `game:GetService("Lighting")` (create it if missing). Brightness range -0.15 to 0.35, default 0.05.
  It must work with mouse AND touch (use `InputBegan/InputChanged` with `MouseButton1` and `Touch`).
- A big "PLAY" button (at least 64 px tall, thumb-friendly). Clicking it fades the screen out and destroys it.
- Export `StartScreen.isOpen(): boolean` so other modules can wait.
Plain English, at most 8 words per line. No other file changes (Claude wires it into ClientMain).

## Task C: VHS tape title card (new file `.../ClientModules/TitleCard.luau`)
`TitleCard.init()`. Own ScreenGui, `DisplayOrder = 40`. Listens to `GameState` attribute `TapeCard`.
When it becomes a non-empty `"TAPE 1|HER EVENING"`-style string, show for as long as it stays non-empty
(the server clears it after ~4 s):
- Full-screen VHS blue (`Color3.fromRGB(10, 20, 120)`) that flickers in, "▶ PLAY" top-left (RobotoMono),
  the first part ("TAPE 1") huge in the centre, the second part ("HER EVENING") under it, "SP  20:45" bottom-right.
- 6–10 thin horizontal tracking-noise bars that drift down the screen; a slight horizontal jitter on the text.
- Play `Config.Sounds.TapeInsert` once via `SoundUtil.playOnce(SoundService, "TapeInsert", {Volume = 0.8})`.
- When `TapeCard` becomes empty, cut to black for 0.15 s, then fade out over 0.6 s.

## Task D: dawn photo (new file `.../ClientModules/DawnPhoto.luau`)
`DawnPhoto.init()`. Own ScreenGui, `DisplayOrder = 30` (above the HUD's end screen).
When `GameState.Phase` becomes `"Ended"` and `GameState.Result == "win"`:
1. **Immediately** (the ghost starts fading right away) clone the ghost model (first `CollectionService:GetTagged("Ghost")`),
   and clone every player's character (`character.Archivable = true` before `:Clone()`; skip players with no character).
2. Build a VHS still in a `ViewportFrame` (with a `WorldModel` inside it), about 46 % of the screen width, 16:9,
   bottom-centre, slightly rotated (-2°), with a cream border like a printed still:
   - A simple set: back wall (pale green, darkened), floor, a warm low light (`ViewportFrame.Ambient` and `LightColor`
     warm and dim: dawn through a window).
   - The players standing side by side, facing the camera.
   - Valli **behind** them, slightly off-centre, every part at Transparency 0.72 (Root stays 1). If no ghost is found,
     no Valli. She should be easy to miss at first glance.
   - The camera in front, slight downward tilt, so everyone fits.
3. Overlay on the still: blinking red "● REC" top-left, "06:00 AM" and "TAPE 1" bottom-right (RobotoMono, white),
   faint scanlines, slight chromatic/noise look with a few Frames (cheap, no images needed).
4. Under it, the caption: "Dawn. Look closer." Fade in over 0.8 s after 1.5 s. Remove when `Phase` leaves "Ended".
Keep it cheap: build once, no per-frame work except the REC blink.

## Task E: docs (do this when Claude asks)
Update **only** `GUIDE.md` and `AGENTS.md`. Read the code first; describe what IS there, in simple English for
a beginner (the owner is new to Roblox Studio), with exact Explorer paths.
- `GUIDE.md`: add a section "What's new: the idea pack" explaining, as a player would experience it:
  hunts (clocks run backwards 5 s before, she becomes visible, the Hall TV says who she hunts), hold your breath
  in hiding spots, being taken into the tape (pour her milk, she creeps up behind you, friends hold Rewind at the
  Hall TV: 5 s, or 2 s once your 3 cups are done), the dawn photo, the Tape title card, the start screen
  (brightness), the stare rule, the oil tin needs both hands, the intercom, the no-look-back run (Tape 3, off for
  now, with the Studio command-bar test line). Then a "Tuning" table: the Config sections `Tape`, `Hunt`, `Stare`,
  `Breath`, `Taken`, `Carry`, `Intercom`, `NoLookBack` and what each number does. Then "New sounds to upload"
  listing the six new files + their Config keys. And how to test co-op things (Test → Clients and Servers, 2 players:
  one gets taken, the other rewinds).
- `AGENTS.md`: update the module list (add `ValliModel`, `Tape`, `Intercom` server modules and the client modules
  `Breath`, `Pour`, `NoLookBack`, `StartScreen`, `TitleCard`, `DawnPhoto`), the map contract (`Interact/Intercom`;
  `workspace.TapeSet` is built at runtime by `Tape.luau`, not by `build_place.py`), the player attributes
  (`Carrying`, `BreathSearch`, `HandIn`, `Breath`, `TapeStation`, `TapeCups`, `TapeReady`; `Downed` now means
  "taken into the tape"), GameState attributes (`Tape`, `TapeCard`, `Result`, `HuntWarningUntil`, `Hunting`,
  `HuntTarget`, `RunDir`) and the remotes (`Breath`, `Stared`, `Pour`, `LookedBack`).
Keep both files' existing style and keep them short; don't remove existing sections unless they are now wrong.

---

# Round 2 (after A–D): three more client modules

Same rules as above: create ONLY these three new files, don't edit anything else (Claude wires them into
`ClientMain` and is editing HUD/Effects/Phone/Movement/TVDisplay right now). Each is a ModuleScript in
`src/StarterPlayer/StarterPlayerScripts/ClientModules/` with `X.init()` and its own ScreenGui
(`ResetOnSpawn = false`, `IgnoreGuiInset = true`). Big thumb-friendly buttons (>= 90 px) for mobile; also keyboard
keys. Read `Config.luau` sections `Breath`, `Taken`, `NoLookBack` for numbers (never hard-code them).
Remotes are in `ReplicatedStorage.Remotes`. Compile each with `luau-compile --null`.

## Task F: hold your breath (`Breath.luau`, ScreenGui DisplayOrder 25)
Server contract (see `src/ServerScriptService/Modules/Hide.luau`, `Hide.search`):
- LocalPlayer attributes: `BreathSearch` (bool: she is searching your hiding spot), `HandIn` (bool: her hand is
  in RIGHT NOW: you must hold), `Breath` (0..1 breath left, server-owned), `Hidden` (bool).
- Remote `Breath`: `FireServer(true)` when the player starts holding, `FireServer(false)` when they let go.
  Only send on changes. Also send `false` when `BreathSearch` ends.
What to show while `BreathSearch` is true:
- A huge round "HOLD BREATH" button bottom-centre (touch: hold = InputBegan/InputEnded on the button), and
  keyboard **Space** / gamepad **ButtonA** via `ContextActionService:BindAction` (unbind when the search ends;
  return `Sink` so Space doesn't jump).
- A breath ring/bar that shows `Breath`; it turns red under 30 %.
- While `HandIn` is true: big text "HOLD" pulsing; while false: "BREATHE" (calm) — this teaches: hold when the hand is
  in, let go between reaches.
- **Her hand**: client-only Parts (pale skin `Color3.fromRGB(188, 194, 200)`, SmoothPlastic, Anchored,
  CanCollide/CanQuery/CanTouch false): a palm and four long thin fingers, parented to `workspace.CurrentCamera`.
  While `HandIn` is true, each RenderStepped place it in front of the camera, coming slowly from 4.5 studs away
  to 1.6 studs over `Config.Breath.ReachSeconds`, from the lower-left, fingers spread toward the camera, with a
  small jitter, and flicker its Transparency between 0 and 0.6 a few times a second (tape glitch).
  Pull it back quickly (0.3 s) when `HandIn` turns false; destroy it when the search ends.
- Holding should also feel like it: while holding, darken the screen edges slightly and lower
  `SoundService` volume to 0.6 (restore after).

## Task G: pour her milk inside the tape (`Pour.luau`, ScreenGui DisplayOrder 24)
Server contract (see `src/ServerScriptService/Modules/Tape.luau`):
- You are "taken" when LocalPlayer attribute `Downed` is true AND `TapeStation` is a number (you stand at a counter
  in a black-and-white kitchen, she stands behind you, creeping closer).
- `TapeCups` (number done), `TapeReady` (bool: chore finished, friends can rewind you fast).
- Remote `Pour`: `FireServer("ok")` when a tumbler is filled between the marks, `FireServer("spill")` when it
  overflows. The server ignores pours closer than 1.0 s apart, so after each result wait 1.1 s before the next tumbler.
While taken:
- Black-and-white look: a client `ColorCorrectionEffect` named `TapeGrade` in `Lighting` (Saturation -1,
  Contrast 0.2, slight brightness), plus a VHS overlay: "● REC" top-left (blinking), "1998" bottom-right,
  a few drifting tracking lines.
- The minigame (bottom-centre panel): a tall steel tumbler drawn with Frames; milk fills from the bottom while the
  player HOLDS a big "POUR" button (or **Space**/**E**/ButtonA). Fill speed `Config.Taken.PourPerSecond` % per
  second with a slight random wobble. Two marks on the tumbler at `LineMin` and `LineMax` %.
  Let go between the marks → "ok" (a short "Good." text). Over 100 % → "spill" (milk splash frames, text "Spilled!"),
  shake the panel. Let go under `LineMin` → nothing sent, they can keep pouring (it stays at that level).
  Show cups: "Cups 1/3" from `TapeCups` and `Config.Taken.CupsNeeded`.
- Loop `Config.Sounds.MilkPour` (via `SoundUtil.make(SoundService, "MilkPour", {Looped = true})`) only while pouring.
- When `TapeReady` turns true: hide the minigame, show "Done. Wait at the counter. Your friends can rewind you
  at the TV." When `Downed` turns false: remove everything (TapeGrade too).
- Short helper text above the panel: "Pour her milk. Don't look behind you."

## Task H: no looking back (`NoLookBack.luau`, ScreenGui DisplayOrder 26)
For the Tape 3 run (not used in Tape 1 yet). `GameState` attribute `RunDir` is a `Vector3` (unset/nil = off).
While it is set and LocalPlayer is not `Downed`:
- Every RenderStepped, compare the camera's flat look direction with flat `RunDir`. If the angle is more than
  `Config.NoLookBack.MaxAngleDegrees` for longer than `GraceSeconds`, the player is "looking back".
- While looking back: full-screen static grows (grid of grey Frames like `TVDisplay.luau`, transparency from 1 to 0.1
  over `TakeSeconds`), whispers (`SoundUtil.playOnce(SoundService, "Whisper")` once when it starts).
  Looking forward again fades it out fast.
- If looking back lasts `TakeSeconds`: `Remotes.LookedBack:FireServer()` once (then stop until `RunDir` changes).
- Show a small reminder at the top while active: "DON'T LOOK BACK".
Test hint for the owner (put it as a comment at the top): in Studio, while playing (Server view), run in the
command bar: `game.ReplicatedStorage.GameState:SetAttribute("RunDir", Vector3.new(0, 0, 1))`, and
`:SetAttribute("RunDir", nil)` to stop.

---

## Notes for Claude
(agy: write anything you need from Claude here)

---

## Task M — merge the idea pack into the live Studio code (branch studio-idea-pack)

We are mid-merge (`git merge --no-commit idea-pack` into the Studio snapshot). Three versions of each file:
- `git show studio-snapshot:<path>` = the LIVE Studio code (newer, bigger). Its features ALL stay.
- `git show idea-pack:<path>` = the idea pack (hunts, rewind clock, stare, tape feed, breath...). Its features get ADDED.
- `git show 34974fb:<path>` = the common base both started from.

Edit ONLY these files:
1. `src/StarterPlayer/StarterPlayerScripts/ClientModules/Effects.luau` (12 conflict hunks)
2. `src/StarterPlayer/StarterPlayerScripts/ClientModules/TVDisplay.luau` (8 hunks)
3. `src/StarterPlayer/StarterPlayerScripts/ClientModules/HUD.luau` (3 hunks)
4. `src/ServerScriptService/Modules/Routines/Intercom.luau` (no conflict, new feature)

Rules for 1-3: remove every `<<<<<<<`/`=======`/`>>>>>>>` marker. Inside each hunk keep the Studio (HEAD) side and add
the idea-pack side's NEW behaviour on top (union), never drop a Studio feature (PictureTorn camera blindness, settings,
shaders, SoundUtil, GhostPose, Raining, RadioAt, KnobTurn, tracking knob, etc). Where both sides changed the same line
differently, prefer Studio's helper/API names (e.g. Studio's SoundUtil instead of an older sound helper), and port the
idea-pack logic to use them. `Config.Carry` no longer exists: use `Config.Player.CarryWalkSpeed`.
Idea-pack features that must survive: Effects = rewind warning (GameState `HuntWarningUntil`: clock hands on
`Map.Interact.WallClock` spin backwards, "<< REW" text, `TapeRewind` sound, `HUD.setClockOverride` running backwards),
`updateStare` firing the `Stared` remote, scare kinds "hunt" / "stared" / "tape_touch", fear while `Hunting`.
TVDisplay = `TapeFeed` ViewportFrame mirroring `workspace.TapeSet` (Set clone + characters + Valli copies every 0.1 s)
while anyone has attribute `TapeStation`, and the "SHE IS HUNTING: NAME" label from GameState `HuntTarget`.
HUD = `HUD.formatClock`, `HUD.setClockOverride`, tape label from GameState `Tape`/`TapeCard`, downed banner text
("TAKEN INTO THE TAPE..."), hidden/breath text. If the Studio TV screen has moved/renamed parts, follow Studio's names.

Rules for 4 (Routines/Intercom.luau): keep everything it does now. Change only what the voice says when someone answers:
- Tape 1 (`ctx.State.get("Tape")` = 1): a KIND tip, e.g. where the oil tin is ("The old tenants kept their lamp oil in the
  <room>.") using `ctx.Items.getOilPosition()` (nil = already poured or unknown: use one of the existing VOICES lines).
- Tape 2+: with chance `ctx.Config.Intercom.TrapChance[tape]` (or 0) it is a TRAP: same friendly voice but it names the
  room where SHE is (`require(script.Parent.Parent.Ghost).getGroundPos()`, may be nil -> fall back to a VOICES line),
  e.g. "I heard the oil tin fall in the <room>. Go now, quickly." Otherwise a kind tip.
- Room name helper `roomAt(pos)`: the nearest part under `workspace.Map.Markers` whose name starts with `Writing_`
  (`Writing_Kitchen` -> "kitchen"), or "flat" if none. Do NOT use hard-coded coordinates.
- Check ctx actually has `State`, `Items`, `Config` (read `src/ServerScriptService/Modules/RoutineManager.luau`); if a field
  is missing, `require` the module from `script.Parent.Parent` instead. Keep the single `ctx.complete(player, message)`.

When done: run `luau-compile --null <file>` on all 4 files (must pass), `grep -n '^<<<<<<<\|^>>>>>>>\|^=======' <file>`
must print nothing. Do NOT run git commit/checkout/merge/add, do not touch any other file. Reply with a short list of
what you kept/added per file and anything you were unsure about.
