# 🕯️ Flat 404 — Beginner's Guide to Roblox Studio

Welcome to **Flat 404**! This is a 1–4 player co-op horror game with an original Tamil-apartment mystery story. Night 1 plays as one guided step-by-step story from arrival to the pooja lamp finale.

---

## 🎮 How Night 1 Plays

1. **Corridor & Intermission:** Players spawn in the apartment corridor while a short countdown runs.
2. **8:45 PM — Power Cut:** After the opening film (about 28 s buffer before 8:45 starts ticking), players get ~1 minute to explore the dark corridor and Flat 404. Only the corridor lights stay on.
3. **9:00 PM — Nizhal TV:** The front door bolts and everyone is brought into the hall. Watch *Pudhu Veedu*, a 38-second black-and-white film on the CRT. The camera gently leans toward the screen for about two seconds. Press **Space** to skip that movement. After the picture cuts to static, check behind the sofa, including through the phone camera.
4. **Guided Chores (One Step at a Time) & Ghost Arc:** After the TV, Valli's chores unlock **one at a time** in a fixed Night 1 story order (`Config.Story.StepOrder` — 6 chores solo, up to 9 in 4-player co-op). Your HUD shows only your current step (plus urgent interruptions like a torn TV picture or incoming rain). Each step triggers its own scripted horror beat and leaves a clue pointing to the next step. Early on (Steps 1–3), Valli only stalks and watches from the dark; once you reset the stopped wall clock at Step 3, she starts actively hunting!
5. **10:00 PM & 11:00 PM Escalation:** As the night goes on, she gets faster, hears further, searches hiding spots more often, and tube lights begin flickering around the flat.
6. **Find 3 Lamp Items (Shared Team Inventory):**
   - **Pooja Room Key (Step 1):** Always inside the **fridge** behind curdled milk.
   - **Lamp Oil (Final Chore Step):** Spawns in the store room, kitchen, or balcony.
   - **Matchbox:** Becomes collectible after the oil chore. It spawns in 1 of 4 spots. Its location is written in kumkum red on the hall wall — **visible through your phone camera (`C`)**.
7. **Win or Lose:** Finish her chores to unlock the pooja room (she will start patrolling near it once you have all 3 items!) and hold **E** for 4 seconds on the lamp before **12:00 AM** to win. Holding the lamp alerts her across the entire flat, so lure her away first! You lose if everyone is caught or midnight arrives.

**Solo order:** Key → Milk → Clock → Kolam → Washing → Oil → Matchbox → Lamp. At the clock, use C to read the clue, tap E to turn the hands and hold R to confirm 8:30. Co-op teams add Garland (2–4 players), TV picture (3–4), and Fuse (4).

To edit the order, open **ReplicatedStorage → Shared → Config** in Explorer and find `Config.Story`. Chore scripts are under **ServerScriptService → Modules → Routines**.

### Controls & Co-op Rules
| Action | Key (PC) | Notes |
| --- | --- | --- |
| **Torch** | `F` | Lights your way, but makes you visible from further away. |
| **Phone Camera** | `C` | Reveals the ghost and hidden wall writing. Drains battery faster and slows you down. |
| **Run** | `Shift` | Uses stamina and makes loud noise the ghost can hear. |
| **Interact** | `E` | Open doors, pick up items, hide, or light the lamp. |
| **Hold breath** | `Space` (or the round button) | When she comes to your hiding spot you see her walk up and stand outside (about 1.6 s, `Config.Breath.StandSeconds`), then she bends over your spot (your view turns to her, and a faint cold light shows her only to you) and her own arm reaches in and feels around your spot (sweeping, patting, wrist twisting; `Config.Ghost.Pose.Search`): hold it while her hand is in. Your breath only drains while her hand is in AND you hold, and refills while it is out, so holding the whole time is safe too. Let go while her hand is in and she finds you. |
| **Break free** | Mash `E` (or tap button on mobile) | When she reaches for you (`Config.Catch.WindupSeconds`), run or dodge at once to escape. Before 10:00 PM, her grab only flashes her face, shoves you back and stuns you briefly, then she vanishes. From 10:00 PM, your first grab (or being found hiding) gives you ~2.5 s to mash `E` (or tap the mobile button) to break free; later grabs down you. |
| **Revive** | `REVIVE` button | When she catches you, you are dead. Press REVIVE to come back in the hall. It costs Robux once `Config.Player.ReviveProductId` is set (0 = free, for testing). If everyone is dead, you have 15 s. |

*(First-person camera is locked. Touch buttons on mobile and controller bindings are built in.)*

- **Hiding Spots:** Under the cot, inside the *beero* (steel cupboard), behind the store-room chest, and behind the black Sintex tank/drum in the bathroom. If she **sees** you hide nearby, she will drag you out!
- **Scary moments around the flat:** After the TV serial, each player gets their own scripted deck of all 6 small scares (`Door`, `Whisper`, `Anklets`, `Footprints`, `Peek`, `Mirror`) before repeats, so nobody misses out in 4-player co-op. If a scare needs an open door or a mirror, the director helps set it up (cracking a nearby door ajar before `Door`/`Peek`, or triggering `Mirror` when you're near a mirror) and retries if you didn't see it. Nothing fires while she is chasing, dragging, searching, or while you're in a timed chore, and there's always a breathing gap between scares. Tune in `Config.WorldScares`, `Config.Scares`, and `Config.Phases` (`ServerScriptService > Modules > Scares` and `StarterPlayer > StarterPlayerScripts > ClientModules > Scares`).
- **Ghost AI States:** `Idle` (before 9 PM), `Wander`, `Investigate` (heard a noise), `Chase` (sees you), `Extract` (drags you out of hiding), `Struggle` (holding a player while they mash to break free), and `Vanished` (pauses briefly after catching or warning someone). Tunables live in `src/ReplicatedStorage/Shared/Config.luau` (`Config.Ghost`, `Config.Catch`, `Config.Phases`).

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
   - Upload the 12 `.ogg` files from `assets/audio/` via Studio (**View > Asset Manager > Bulk Import**) or on **Creator Hub > Creations > Development Items > Audio > Upload**. *(Note: audio uploads may require an ID-verified Roblox account and have monthly upload limits.)*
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
- `ServerScriptService/Modules/Ghost.luau` — Builds the ghost and runs her 6-state AI and pathfinding.
- `ServerScriptService/Modules/Doors.luau` — Adds hinged door prompts, open/close tweens, and lock checks.
- `ServerScriptService/Modules/Lights.luau` — Controls flat/corridor tube lights, ghost flicker, and pooja lamp glow.
- `ServerScriptService/Modules/Hide.luau` — Manages the 4 hiding spots and enter/exit prompts.
- `ServerScriptService/Modules/Items.luau` — Spawns the key, oil, matches, and camera-only wall clues.
- `ServerScriptService/Modules/Noise.luau` — Tracks loud sounds (running, doors, lamp) so the ghost can hear them.
- `ServerScriptService/Modules/PlayerService.luau` — Owns player torches, spawning, the dead state, and the REVIVE button and its Robux purchase (`ProcessReceipt`).
- `ServerScriptService/Modules/TV.luau` — Runs the 9:00 PM *"Pudhu Veedu"* broadcast on Nizhal TV and static audio.
- `StarterPlayer/StarterPlayerScripts/ClientMain.client.luau` — Client entry point that starts all UI and camera modules.
- `StarterPlayer/StarterPlayerScripts/ClientModules/HUD.luau` — Draws the screen, in the reference video's quiet film style (no panels):
  the next task as one handwritten line at the top middle (hold **J** or tap it for the whole list; it also shows for a few seconds when it changes),
  a small clock top right with a **MENU** pill under it (Reduce flashes, Back to lobby), messages as subtitles at the bottom,
  a thin stamina line, a small phone-battery line bottom left, and the hiding / death screens. Sizes and fonts are at the top of the file.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Phone.luau` — Controls `F` torch, `C` night-vision camera, and shared battery.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Movement.luau` — Handles `Shift` sprinting, stamina, and camera slow-down.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Effects.luau` — Hides `CameraOnly` objects, plays heartbeat, shake, and jumpscare.
- **StarterPlayer → StarterPlayerScripts → ClientModules → TVDisplay** draws the TV picture and handles the brief camera movement. **TVFilm** beside it builds the miniature sets and animates the shots.
- **ReplicatedStorage → Shared → Config** has `Config.TVFilm` for the film, camera movement, and playback settings. Turn off `Enabled` to use the original slides. If a client cannot build or render the film, it falls back to the slides for the rest of the broadcast.
- **ServerScriptService → Modules → Routines → Washing** builds the folded clothes on the balcony line. Wring out the saree to see wet footprints lead through the balcony door. **StarterPlayer → StarterPlayerScripts → ClientModules → PropMotion** animates the cloth.

In Studio, use **Test → Clients and Servers** with two or more clients to check that the TV cuts at the same moments on each screen. Try **Space** during the camera lean, look behind the sofa with the phone, and follow the wet prints inside after wringing the saree. Use the Device Emulator to check that the CRT and footprints are readable at phone size.

**Build Tools:**
- `tools/build_place.py` — Rebuilds `build/Flat404.rbxlx` from `src/` and the Python-defined map (`python3 tools/build_place.py`).
- `tools/make_sounds.py` — Regenerates the 12 `.ogg` sound files in `assets/audio/`.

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
6. `Config.Phases`, `Config.Story`, and `Config.WorldScares` — adjust the guided Night 1 step order (`Config.Story`), ghost speeds, sight/hearing scales, search chances, flicker intervals, and scare gaps across the 3 night phases (`Dread`, `Pressure` at 10 PM, `Panic` at 11 PM).
7. `Config.Catch` — adjust grab wind-up time (`WindupSeconds`), warning stun (`StunSeconds`), shove distance (`ShoveDistance`), struggle time and taps (`StruggleSeconds`, `StruggleTaps`), and grace periods (`GraceSeconds`, `LampStartGraceSeconds`).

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

## Admin panel (for testing)
In Studio (and for the user ids in `Config.Admin.UserIds` in live games) you get a small **ADMIN** button at the top left; **F2** also opens it.
- **TIME:** +10 / +30 / +60 minutes, Skip TV serial (wakes her up straight away).
- **GHOST:** Come to me (if you are hiding she walks to your spot and searches it), Search my spot now, Send her away, Freeze ghost, God mode (she ignores you).
- **SCARES:** Door, Footprints, Anklets, Mirror, Whisper, Peek — does that scare on you right now (Door needs an open door 6–25 studs away; Mirror needs a mirror nearby, then look into it; Peek waits until you walk toward an open doorway 7–22 studs away).
- **TEAM:** Give lamp items, Finish all routines.  **ME:** Kill me, Revive me.  **TELEPORT:** hall and every hiding spot.  **NIGHT:** Win / Lose.
Scripts: `ServerScriptService/Modules/Admin.luau` (every command is checked on the server) and `ClientModules/AdminPanel.luau`.
