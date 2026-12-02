# 🕯️ Flat 404 — Beginner's Guide to Roblox Studio

Welcome to **Flat 404**! This is a 1–4 player co-op horror game inspired by the mood of *13B / Yavarum Nalam*, with an original story. Night 1 is fully playable right now.

---

## 🎮 How Night 1 Plays

1. **Corridor & Intermission:** Players spawn in the apartment corridor while a short countdown runs.
2. **8:45 PM — Power Cut:** Explore dark Flat 404. Only the corridor lights stay on.
3. **9:00 PM — The Cursed TV:** The old TV turns on by itself and plays *"Pudhu Veedu"* (Channel 13) with clues. The front door slams and locks.
4. **The Hunt Begins:** The ghost (a woman in a white saree, with *kolusu* anklet sounds and falling jasmine petals) wakes up and hunts the flat.
5. **Find 3 Items (Shared Team Inventory):**
   - **Pooja Room Key:** Always inside the **fridge**.
   - **Lamp Oil:** Spawns in 1 of 3 random spots (kitchen, balcony, or store room).
   - **Matchbox:** Spawns in 1 of 3 random spots. Its location is written in red on the hall wall — **visible only through your phone camera**.
6. **Win or Lose:** Unlock the pooja room and hold **E** for 4 seconds to light the lamp before **12:00 AM** to win (lighting it is loud and attracts her!). You lose if everyone is caught or midnight arrives.

### Controls & Co-op Rules
| Action | Key (PC) | Notes |
| --- | --- | --- |
| **Torch** | `F` | Lights your way, but makes you visible from further away. |
| **Phone Camera** | `C` | Reveals the ghost and hidden wall writing. Drains battery faster and slows you down. |
| **Run** | `Shift` | Uses stamina and makes loud noise the ghost can hear. |
| **Interact** | `E` | Open doors, pick up items, hide, light the lamp, or revive teammates (hold 3 s). |

*(First-person camera is locked. Touch buttons on mobile and controller bindings are built in.)*

- **Hiding Spots:** Under the cot, inside the *beero* (steel cupboard), behind the store-room chest, and behind the black Sintex tank/drum in the bathroom. If she **sees** you hide nearby, she will drag you out!
- **Ghost AI States:** `Idle` (before 9 PM), `Wander`, `Investigate` (heard a noise), `Chase` (sees you), `Extract` (drags you out of hiding), and `Vanished` (pauses briefly after catching someone). Tunables live in `src/ReplicatedStorage/Shared/Config.luau`.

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
- `ServerScriptService/Modules/PlayerService.luau` — Owns player torches, spawning, downed state, and 3 s revives.
- `ServerScriptService/Modules/TV.luau` — Runs the 9:00 PM *"Pudhu Veedu"* TV broadcast and static audio.
- `StarterPlayer/StarterPlayerScripts/ClientMain.client.luau` — Client entry point that starts all UI and camera modules.
- `StarterPlayer/StarterPlayerScripts/ClientModules/HUD.luau` — Draws clock, objectives, team items, bars, and overlays.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Phone.luau` — Controls `F` torch, `C` night-vision camera, and shared battery.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Movement.luau` — Handles `Shift` sprinting, stamina, and camera slow-down.
- `StarterPlayer/StarterPlayerScripts/ClientModules/Effects.luau` — Hides `CameraOnly` objects, plays heartbeat, shake, and jumpscare.
- `StarterPlayer/StarterPlayerScripts/ClientModules/TVDisplay.luau` — Renders animated TV static and serial text locally.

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
