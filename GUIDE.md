# 🕯️ Flat 404 — Beginner's Guide to Roblox Studio

Welcome to **Flat 404**! This is a 1–4 player co-op horror game inspired by the mood of *13B / Yavarum Nalam*, with an original story. Night 1 is fully playable right now.

---

## 🎮 How Night 1 Plays

1. **Start Screen & VHS Card:** When you join, set your room brightness with the lamp preview slider and click **PLAY**. Each round opens with a blue VHS **TAPE 1** title card.
2. **Corridor & Intermission:** Players spawn in the apartment corridor while a short countdown runs.
3. **8:45 PM — Power Cut:** Explore dark Flat 404. Only the corridor lights stay on.
4. **9:00 PM — The Cursed TV:** The old TV turns on by itself and plays *"Pudhu Veedu"* (Channel 13) with clues. The front door slams and locks.
5. **The Hunt Begins:** The ghost (Valli, a woman in a cream saree, with *kolusu* anklet sounds and falling jasmine petals) wakes up and hunts the flat.
6. **Find 3 Items (Shared Team Inventory):**
   - **Pooja Room Key:** Always inside the **fridge**.
   - **Lamp Oil:** Spawns in 1 of 3 random spots (kitchen, balcony, or store room). Needs **both hands** to carry — walk it to the pooja lamp and hold **E** to pour it in.
   - **Matchbox:** Spawns in 1 of 3 random spots. Its location is written in red on the hall wall — **visible only through your phone camera**.
7. **Win or Lose:** Unlock the pooja room, pour the oil, and hold **E** for 4 seconds to light the lamp before **12:00 AM** to win (lighting it is loud and attracts her!). On a win, a **dawn photo** appears at the end. You lose if everyone is taken into the tape or midnight arrives.

### Controls & Co-op Rules
| Action | Key (PC) | Notes |
| --- | --- | --- |
| **Torch** | `F` | Lights your way, but makes you visible from further away. |
| **Phone Camera** | `C` | Reveals the ghost and hidden wall writing. Drains battery faster and slows you down. |
| **Run** | `Shift` | Uses stamina and makes loud noise the ghost can hear. |
| **Interact** | `E` | Open doors, pick up items, hide, answer the intercom, light/pour the lamp, or rewind taken teammates at the Hall TV. |
| **Hold Breath / Pour** | `Space` | Hold your breath when her hand searches a hiding spot, or pour milk when taken into the tape (`E` also pours). |

*(First-person camera is locked. Touch buttons on mobile and controller bindings are built in.)*

- **Hiding Spots:** Under the cot, inside the *beero* (steel cupboard), behind the store-room chest, and behind the black Sintex tank/drum in the bathroom. If she **sees** you hide nearby (or hears a noise close to your spot), she will reach in and you must hold your breath!
- **Ghost AI States:** `Idle` (before 9 PM), `Wander`, `Investigate` (heard a noise), `Chase` (sees you), `Extract` (saw you hide), `Search` (reaching into a hiding spot), `Hunt` (tape skips — visible to everyone), and `Vanished` (off air briefly after a hunt or taking someone). Tunables live in `src/ReplicatedStorage/Shared/Config.luau`.

---

## 📼 What's New: The Idea Pack

Here is what happens in the current build from a player's point of view:

- **Start Screen (`StartScreen`):** Opens once when you join with a headphone reminder, content warning, and a **brightness slider** ("Move the slider until the lamp is barely visible") that adjusts a client `ColorCorrectionEffect` (`Lighting > PlayerBrightness`). Works with mouse and touch.
- **VHS Title Card (`TitleCard`):** Every round opens with a blue VCR card (`▶ PLAY`, `TAPE 1` / `HER EVENING`, `SP 20:45`) and drifting tracking bars for 4 seconds before cutting to black.
- **Hunts:** Every so often (faster with more players), the tape rewinds. For **5 seconds** before a hunt, `<< REW` flashes and both the HUD clock and the hall wall clock spin **backwards**. Then Valli turns **visible to everyone** (no phone needed) and chases one player — look at the **Hall TV** (`Map > Interact > TVScreen`) to see `SHE IS HUNTING: <NAME>`.
- **The Stare Rule:** Keep Valli's head centred in your phone camera (`C`) within 45 studs for **3 seconds** and the screen tears with glitch bars — she turns toward you and starts a hunt right away.
- **Hold Your Breath:** When she searches your hiding spot, her pale hand creeps toward the camera. Hold the **HOLD BREATH** button (or `Space` / controller `A`) while **HOLD** is flashing, and let go during **BREATHE** between reaches to recover breath. Running out of breath or breathing with her hand inside makes you gasp and get caught.
- **Two-Handed Oil Tin:** Picking up the **Lamp Oil** takes both hands — you walk slower (`7` speed) and cannot sprint, use your torch, or open your phone camera. Walk to `Map > Interact > PoojaLamp` and hold **E** (`Pour the oil`) to pour it in. Hiding or getting taken drops the tin where you are.
- **Taken Into the Tape (Milk Pour & TV Rewind):** Catching you pulls you into a black-and-white 1998 kitchen inside the tape instead of leaving you on the floor:
  - **If you are taken:** Hold **POUR** (or `Space` / `E`) to fill the steel tumbler between the two marks (`82%–98%`). Going over `100%` spills and makes Valli jump closer behind you; if she reaches you, your cups reset to `0`.
  - **For teammates outside:** The Hall TV shows a live black-and-white feed from inside the tape and each taken player's cup count (`0/3` or `READY`). Hold **E** (`Rewind`) at the Hall TV to pull them back — **5 seconds** normally, or **2 seconds** once they finish **3 good cups** (rewinding is loud!).
- **The Intercom:** `Map > Interact > Intercom` by the front door buzzes now and then after Valli wakes up. Each buzz attracts her, so answering quickly (`E`, 1.5 s) is a gamble. In **Tape 1**, the old neighbour's tips are true; in **Tape 2+** (`Config.Tape.Number = 2`), he can send you into the room Valli is standing in!
- **Dawn Photo (`DawnPhoto`):** Winning lights the flat up and immediately prints a tilted VHS still (`06:00 AM`, `TAPE 1`, `"Dawn. Look closer."`) showing the survivors — with Valli faintly visible behind them.
- **No-Look-Back Run (Tape 3 — off for now):** Watches `ReplicatedStorage > GameState` attribute `RunDir`. Turning more than `100°` away brings static, whispers, and a takedown after `1.5` s. To test it in Studio while playing, switch to **Server** view and run in the Command Bar:
  - Start: `game.ReplicatedStorage.GameState:SetAttribute("RunDir", Vector3.new(0, 0, 1))`
  - Stop: `game.ReplicatedStorage.GameState:SetAttribute("RunDir", nil)`

### Tuning (`ReplicatedStorage > Shared > Config`)

| Section | Keys & What Each Number Does |
| --- | --- |
| **`Tape`** | `Number` (`1`, set `2` to test Tape 2 intercom traps), `Names` (tape titles), `CardSeconds` (`4` s title card duration). |
| **`Hunt`** | `WarningSeconds` (`5` s backwards clock warning), `FirstAfterSeconds` (`80` s after wake), `MinGapSeconds` / `MaxGapSeconds` (`70`–`110` s between hunts), `GapPerExtraPlayer` (`-8` s per extra player), `DurationSeconds` (`28` s hunt length), `Speed` (`13`), `RestSeconds` (`20` s breather after a hunt). |
| **`Stare`** | `Seconds` (`3` s stare to trigger), `MaxDistance` (`45` studs), `ConeDegrees` (`12°` from screen centre), `CooldownSeconds` (`10` s between triggers). |
| **`Breath`** | `MaxSeconds` (`5` s breath capacity), `RecoverPerSecond` (`2` s/s recovery), `ReachSeconds` (`3` s hand inside), `GapSeconds` (`1.3` s breather between reaches), `ReactSeconds` (`0.6` s grace to start holding), `Reaches` (`2` normal), `ExtractReaches` (`3` if seen hiding), `SearchChance` (`0.5` chance to check a spot near noise). |
| **`Taken`** | `RewindHoldSeconds` (`5` s TV rewind), `RewindFastSeconds` (`2` s when ready), `RewindNoise` (`60` studs), `CupsNeeded` (`3` good pours), `PourPerSecond` (`38`%/s), `LineMin` / `LineMax` (`82`–`98`% target band), `ValliStartDistance` (`10` studs behind), `ValliTouchDistance` (`2.2` studs reset), `ValliCreepPerSecond` (`0.28` studs/s), `SpillStep` (`2.5` studs jump on spill), `GraceSeconds` (`3` s post-rewind safety). |
| **`Carry`** | `WalkSpeed` (`7` speed while carrying the oil tin with both hands). |
| **`Intercom`** | `FirstAfterSeconds` (`45` s after wake), `MinGapSeconds` / `MaxGapSeconds` (`80`–`140` s between rings), `AnswerWindowSeconds` (`12` s ring duration), `AnswerHoldSeconds` (`1.5` s hold `E`), `BuzzNoise` (`35` studs), `TrapChance` (`{ 0, 0.35, 0.5 }` trap chance per tape). |
| **`NoLookBack`** | `MaxAngleDegrees` (`100°` turn limit), `GraceSeconds` (`0.35` s before static starts), `TakeSeconds` (`1.5` s looking back before she takes you). |

### New Sounds to Upload

Upload these 6 extra `.ogg` files from `assets/audio/` alongside the original 12 and paste their `rbxassetid://NUMBER` IDs into `ReplicatedStorage > Shared > Config` (`Config.Sounds`):

| File (`assets/audio/`) | Config Key | Description |
| --- | --- | --- |
| `tape_rewind.ogg` | `TapeRewind` | Accelerating VHS rewind and backwards clock ticks (5 s hunt warning) |
| `gasp.ogg` | `Gasp` | Sharp intake of breath when you run out of breath in a hiding spot |
| `hand_reach.ogg` | `HandReach` | Slow drag across wood with faint static as her hand reaches in |
| `milk_pour.ogg` | `MilkPour` | Thick milk pouring into a steel tumbler inside the tape (looped) |
| `intercom_buzz.ogg` | `IntercomBuzz` | Harsh two-pulse intercom buzz by the front door |
| `tape_insert.ogg` | `TapeInsert` | VCR cassette clunk and whirr for the tape title card |

### Testing Co-op Features

1. In Studio, open **Test > Clients and Servers**, pick **2 Players**, and click **Start**.
2. Wait for 9:00 PM (or lower `Config.Night.SecondsPerGameMinute` to `1` temporarily so 9:00 PM arrives in 15 seconds).
3. Have Player 1 get caught (or stare at Valli for 3 seconds through `C` to trigger a hunt) so Player 1 is pulled into the tape and sees the milk-pouring minigame.
4. Have Player 2 walk to the Hall TV (`Map > Interact > TVScreen`) to watch the live feed and hold **E** (`Rewind`) for 5 s — or let Player 1 finish 3 cups first and test the fast 2 s rewind.

---

## 🚀 How to Open & Play (Step-by-Step)

1. **Install Roblox Studio:** Go to [create.roblox.com](https://create.roblox.com), click **Start Creating**, download Roblox Studio, and log in.
2. **Open the Place:**
   - In Finder, double-click `build/Flat404.rbxlx` (or in Studio click **File > Open from File...** and pick `build/Flat404.rbxlx`).
   - Immediately click **File > Save to Roblox As...** to save it as a real game on your account. Keep it **Private** while testing.
3. **Check Lighting:** In the **Explorer** panel, click **Lighting**. In **Properties**, confirm **Technology** is set to `Future` (change it to `Future` if not).
4. **Test the Game:**
   - **Solo test:** Go to **Home** (or **Test**) tab and click **Play** (`F5`).
   - **Co-op test:** Go to **Test** tab > **Clients and Servers**, pick **2 Players**, and click **Start**.
   - Click the red **Stop** button (or **Cleanup** for multi-player) when finished.
5. **Add the Sounds (Important!):**
   - Right now the game runs silently because sound IDs are blank.
   - Upload the 18 `.ogg` files from `assets/audio/` via Studio (**View > Asset Manager > Bulk Import**) or on **Creator Hub > Creations > Development Items > Audio > Upload**. *(Note: audio uploads may require an ID-verified Roblox account and have monthly upload limits.)*
   - After uploading, right-click each sound > **Copy Asset ID**, then open `ReplicatedStorage > Shared > Config` in Studio and paste each ID into `Config.Sounds` as `"rbxassetid://NUMBER"`.

| File (`assets/audio/`) | Config Key | Description |
| --- | --- | --- |
| `kolusu_loop.ogg` | `Kolusu` | Anklet jingle that follows the ghost (looped) |
| `tv_static.ogg` | `TVStatic` | Cursed TV static (looped) |
| `tv_on.ogg` | `TVOn` | TV switching itself on |
| `heartbeat_loop.ogg` | `Heartbeat` | Plays when the ghost is close (looped) |
| `jumpscare.ogg` | `Jumpscare` | When the ghost catches you |
| `door_creak.ogg` | `DoorCreak` | Doors opening and closing |
| `ambient_drone.ogg` | `Ambient` | Background horror drone (looped) |
| `lamp_light.ogg` | `LampLight` | Lighting the pooja lamp |
| `pickup.ogg` | `Pickup` | Picking up an item |
| `whisper.ogg` | `Whisper` | Random whispers near the ghost |
| `ghost_scream_banish.ogg` | `Banish` | Ghost banished on win |
| `phone_camera.ogg` | `PhoneCamera` | Raising the phone camera |

6. **Publish When Ready:** Open **Game Settings** (**Home > Game Settings**), configure **Basic Info** and **Permissions**, fill out the **Maturity & Compliance** questionnaire honestly (horror content), and switch it to **Public**.

---

## 📁 Project Structure

The `src/` folder uses **Rojo-style naming**:
- `Foo.server.luau` = Server **Script**
- `Foo.client.luau` = Client **LocalScript**
- `Foo.luau` = **ModuleScript**

**Scripts & Modules:**
- `ReplicatedStorage/Shared/Config.luau` — All game numbers, speeds, timings, and `Config.Sounds` IDs.
- `ReplicatedStorage/Shared/SoundUtil.luau` — Helper to create and play sounds safely (skips empty IDs).
- `ServerScriptService/Main.server.luau` — Server entry point that starts `GameManager`.
- `ServerScriptService/Modules/GameManager.luau` — Runs the round loop (intermission, night clock, win/lose, lighting).
- `ServerScriptService/Modules/State.luau` — Holds shared `GameState` attributes and `Remotes` for clients.
- `ServerScriptService/Modules/Ghost.luau` — Runs Valli's 8-state AI, pathfinding, hunts, and stare reactions.
- `ServerScriptService/Modules/ValliModel.luau` — Builds Valli's parts-based character model (used by `Ghost` and `Tape`).
- `ServerScriptService/Modules/Doors.luau` — Adds hinged door prompts, open/close tweens, and lock checks.
- `ServerScriptService/Modules/Lights.luau` — Controls flat/corridor tube lights, ghost flicker, and pooja lamp glow.
- `ServerScriptService/Modules/Hide.luau` — Manages the 4 hiding spots and hold-your-breath searches.
- `ServerScriptService/Modules/Items.luau` — Spawns the key, two-handed oil tin, matches, and camera-only wall clues.
- `ServerScriptService/Modules/Noise.luau` — Tracks loud sounds (running, doors, lamp, intercom, rewind) so the ghost can hear them.
- `ServerScriptService/Modules/PlayerService.luau` — Owns player torches, spawning, taken state, and TV rewinds.
- `ServerScriptService/Modules/TV.luau` — Runs the 9:00 PM *"Pudhu Veedu"* TV broadcast and static audio.
- `ServerScriptService/Modules/Tape.luau` — Builds `workspace.TapeSet` at runtime and runs the 1998 milk-pouring tape space.
- `ServerScriptService/Modules/Intercom.luau` — Rings `Map.Interact.Intercom` with tips (and Tape 2+ traps).
- `StarterPlayer/StarterPlayerScripts/ClientMain.client.luau` — Client entry point that starts all UI and camera modules.
- `StarterPlayer/StarterPlayerScripts/ClientModules/HUD.luau` — Draws clock, objectives, team items, bars, and overlays.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Phone.luau` — Controls `F` torch, `C` night-vision camera, and shared battery.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Movement.luau` — Handles `Shift` sprinting, stamina, oil-carry slow-down, and camera slow-down.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Effects.luau` — Hides `CameraOnly` objects, runs backwards clocks, stare detection, heartbeat, shake, and jumpscare.
- `StarterPlayer/StarterPlayerScripts/ClientModules/TVDisplay.luau` — Renders animated TV static, hunt target, and live tape feed locally.
- `StarterPlayer/StarterPlayerScripts/ClientModules/StartScreen.luau` — Shows the start screen with content warning and brightness slider.
- `StarterPlayer/StarterPlayerScripts/ClientModules/TitleCard.luau` — Shows the blue VHS `TAPE 1` title card at round start.
- `StarterPlayer/StarterPlayerScripts/ClientModules/DawnPhoto.luau` — Prints the VHS dawn photo on a win.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Breath.luau` — Renders the Hold Breath UI and Valli's reaching hand during hiding searches.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Pour.luau` — Runs the black-and-white milk-pouring minigame when taken into the tape.
- `StarterPlayer/StarterPlayerScripts/ClientModules/NoLookBack.luau` — Runs the Tape 3 "DON'T LOOK BACK" camera check (active when `GameState.RunDir` is set).

**Build Tools:**
- `tools/build_place.py` — Rebuilds `build/Flat404.rbxlx` from `src/` and the Python-defined map (`python3 tools/build_place.py`).
- `tools/make_sounds.py` — Regenerates the 18 `.ogg` sound files in `assets/audio/`.

---

## ⚠️ Important Workflow Warning

There are **two ways** to edit this project. Pick **one** so you don't lose work:
- **Option A (Beginner — Studio Only):** Open `build/Flat404.rbxlx`, edit scripts/map inside Roblox Studio, and save to Roblox. Changes made in Studio are **not** saved back to `src/`. If you run `python3 tools/build_place.py` later, it will overwrite `build/Flat404.rbxlx`!
- **Option B (Code First / Rojo Later):** Edit `.luau` files in `src/` and run `python3 tools/build_place.py` to rebuild `build/Flat404.rbxlx`. Later, you can install **Rojo** ([rojo.space](https://rojo.space)) to sync `src/` live into Studio without rebuilding.

---

## 🛠️ Easy Tweaks for Your First Changes

Open `ReplicatedStorage > Shared > Config` (in Studio) or `src/ReplicatedStorage/Shared/Config.luau` and try changing:
1. `Config.Ghost.ChaseSpeed = 12.5` — Lower this (e.g., `10.5`) to make the ghost easier to outrun.
2. `Config.Night.SecondsPerGameMinute = 4` — Increase (e.g., `6`) for a longer, slower night; decrease for a faster round.
3. `Config.Phone.TorchDrainPerSecond = 2.2` — Lower this (e.g., `1.0`) so your phone battery lasts longer.
4. `Config.Player.SprintSpeed = 17` — Raise this (e.g., `20`) so players run faster.
5. `Config.Ghost.SightRange = 38` — Lower this (e.g., `28`) if the ghost spots players from too far away.

---

## 🗺️ Roadmap Ideas

- **Night 2:** Expand the story (e.g., *vayal*/fields or an apartment lift sequence).
- **Real 3D Models:** Replace block furniture and parts-built ghost with custom meshes.
- **Neighbour NPCs & Lobby:** Add an apartment lobby and neighbours who drop lore hints.
- **Monetization:** Cosmetic phone/torch skins (keep gameplay fair, not pay-to-win).
- **Tamil Text:** Upload Tamil titles/clues as **ImageLabels/Decals**, since default Roblox fonts may not render Tamil script properly.

---

## 🔧 Troubleshooting

- **No sound in game:** Check `Config.Sounds` — empty `""` strings are skipped silently until you paste your uploaded `rbxassetid://NUMBER` IDs.
- **Too dark to see:** Increase `Config.Phone.TorchBrightness` / `TorchRange` in `Config`, or raise `Lighting.Brightness` (note: `GameManager.luau` sets `Lighting.Brightness = 0.4` on start).
- **Ghost gets stuck on furniture:** `Ghost.luau` uses `PathfindingService`. Give doorways/furniture a little more walking space, or check `Config.Ghost.RepathInterval`.
- **Reading errors:** Open **View > Output** in Studio to see red error messages. Copy and paste them into Claude (or your AI helper) to debug fast!
