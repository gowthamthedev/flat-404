# Licensed SFX Picks (`Config.Sounds` + `Footsteps`, `Stinger`)

> **Status note:** Live queries to `apis.roblox.com/toolbox-service/v2/assets:search` were blocked in this environment, so the picks below are drawn strictly from the verified snapshot already in [docs/sfx_candidates.md](file:///Volumes/SSD/Flat404/docs/sfx_candidates.md). [tools/find_sfx.py](file:///Volumes/SSD/Flat404/tools/find_sfx.py) has been updated with expanded SFX/album queries, `nextPageToken` pagination, `SoundEffect` vs `Music` classification, and `--discover` creator reporting—run `python3 tools/find_sfx.py --discover` on a machine with Roblox API access to refresh `docs/sfx_candidates.md` for the remaining keys.

## Selected Licensed Picks

| key | asset id | name | duration | why | backup id |
| --- | --- | --- | --- | --- | --- |
| `Heartbeat` | `rbxassetid://9043365842` | `HEARTBEAT 02 96BPM` | 60 s | Epic Score (`Horror Tools`, `Sound Elements/Atmospheres`); steady 96 BPM loopable heartbeat for close-ghost tension | `rbxassetid://9043365727` (`HEARTBEAT 01 96BPM`, 60 s) |
| `Jumpscare` | `rbxassetid://9047014318` | `Beautiful Horror - Stinger 1` | 6 s | `APMOfficial` horror stinger; 6 s fits `Config.Audio.KeepLoadedMaxSeconds` (6 s) for instant phantom-face flash and under-scream layer | `rbxassetid://1846887425` (`Evil Mind 9`, 5 s, Sonoton orchestral hit) |
| `Ambient` | `rbxassetid://1846999385` | `Calm Drone` | 98 s | `APMOfficial` long 98 s drone suitable for looped client background ambience (audition in Studio; description was blank in snapshot) | `rbxassetid://1837172508` (`The Fear Within`, 98 s) |
| `Banish` | `rbxassetid://9043343295` | `REVERSE NOISE HARD END 09` | 4 s | Epic Score (`Horror Tools`, `Sound Elements/Atmospheres`); 4 s reverse noise with hard cut matching the banish riser feel and <= 6 s preload limit | `rbxassetid://9043344382` (`REVERSE NOISE HARD END 26`, 6 s) |
| `ClockChime` | `rbxassetid://1848359009` | `Clock Chimes` | 38 s | `APMOfficial` (`Sound Elements/Atmospheres`, "Twelve bell strikes - Side B"); `SoundUtil.playOnce` plays ~12 s before `Debris` cleanup for pendulum clock strikes | `rbxassetid://1842214068` (`Tubular Bell Sounds (e)`, 11 s) |
| `Rain` | `rbxassetid://1516791621` | `Rain Effect` | 59 s | Official `Roblox` Audio upload; 59 s loopable rain track | `rbxassetid://123280008756933` (current id fallback) |
| `Stinger` | `rbxassetid://1846885853` | `Dead End (b)` | 5 s | New key for quiet world scares; `APMOfficial` (Sonoton Music, "lonely sting"), 5 s fits `KeepLoadedMaxSeconds = 6` | `rbxassetid://9047014318` (`Beautiful Horror - Stinger 1`, 6 s) |

## Keys With No Good Licensed Match (Keep Current ID Until Re-Run)

Run `python3 tools/find_sfx.py --discover` locally to search paginated SFX results for these keys:

- **`Kolusu`** — keep `rbxassetid://90052697207576` (snapshot returned Christmas sleigh bells / glockenspiel holiday music only).
- **`ShelfScrape`** — keep `rbxassetid://94957334121934` (no licensed match in snapshot).
- **`FuseFit`** — keep `rbxassetid://81526819916334` (snapshot only returned `9043366726` `TICK TOCK 08 100BPM`, a clock tick).
- **`TVStatic`** — keep `rbxassetid://135889357983680` (no licensed match in snapshot).
- **`TVOn`** — keep `rbxassetid://122973291652421` (snapshot only returned `1842030541` `Do a Very Silly Thing Each Morning (sting d)`).
- **`JumpscareScream`** — keep `rbxassetid://87567865339238` (no licensed match in snapshot; updated queries target Epic Score `HORROR SCREAM` tracks).
- **`DoorCreak`** — keep `rbxassetid://113782178548900` (snapshot only had 30 s / 62 s multi-door compilations `1840020898` and `1840021100`, too long for single-door `playOnce`).
- **`LampLight`** — keep `rbxassetid://88982256412489` (no licensed match in snapshot).
- **`Pickup`** — keep `rbxassetid://101546289327842` (snapshot returned holiday/comedy music only).
- **`Whisper`** — keep `rbxassetid://79919834214676` (snapshot results like `125232122331607` `CLOSET DOOR C` at 16 s had blank descriptions and are too long for a quick whisper cue; verify `audioType` on re-run).
- **`PhoneCamera`** — keep `rbxassetid://128649160637091` (snapshot returned pop/holiday music only).
- **`StoveClick`** — keep `rbxassetid://86265056460214` (no licensed match in snapshot).
- **`MilkBoilOver`** — keep `rbxassetid://138002509289356` (no licensed match in snapshot).
- **`CookerWhistle`** — keep `rbxassetid://73281754454155` (no licensed match in snapshot).
- **`WindowBang`** — keep `rbxassetid://122722668758257` (snapshot only returned `365551423` `CupboardOpenClose`, not a wooden window slam).
- **`TapWater`** — keep `rbxassetid://116762506785742` (no licensed match in snapshot).
- **`Splash`** — keep `rbxassetid://119994669396537` (no licensed match in snapshot).
- **`BooksFall`** — keep `rbxassetid://129560417703721` (no licensed match in snapshot).
- **`RadioStatic`** — keep `rbxassetid://102275371673679` (snapshot had `1840227840` `Electrical (D)` and `1844574598` `Plattenrauschen Tief` with blank descriptions; audition after re-run).
- **`RadioSong`** — keep `rbxassetid://136802398268885` (not queried in previous snapshot; original film-song style tune).
- **`Thunder`** — keep `rbxassetid://75146351969614` (no licensed match in snapshot).
- **`IntercomBuzz`** — keep `rbxassetid://108350858525995` (snapshot only returned `1840100577` `Printed Circuit (C)`, 20 s).
- **`KnobTurn`** — keep `rbxassetid://75965062413682` (no licensed match in snapshot).
- **`Gasp`** — keep `""` (empty in `Config.luau`; no licensed match in snapshot).
- **`HandReach`** — keep `""` (empty in `Config.luau`; snapshot only returned `1846986649` `Timpani Swells`, 82 s).
- **`Footsteps`** — *(new key, no current id in `Config.luau`)* (no licensed match in snapshot).
