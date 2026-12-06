# External SFX Shortlist (India-Specific & Non-APM Keys)

Shortlist of external sound effect candidates for **Flat 404** keys in [Config.luau](file:///Volumes/SSD/Flat404/src/ReplicatedStorage/Shared/Config.luau#L9-L41) (plus new keys `PoojaBell` and `Footsteps`) that are poorly covered by Roblox's licensed APM library.

> **Scope & Verification Notes**
> - **Sources checked:** Freesound.org (**CC0** and **CC-BY 4.0** only; `CC-BY 3.0` and `CC-BY-NC` excluded), Pixabay Sound Effects, and Sonniss `#GameAudioGDC` bundles.
> - **No audio downloaded:** All entries below were gathered via web search without downloading audio files. Audition each candidate on its Freesound page before importing into Roblox Studio, and trim/convert non-WAV/OGG files (`.aiff`, `.flac`) where needed so one-shot cues stay under `Config.Audio.KeepLoadedMaxSeconds` (`6 s`).
> - **Pixabay & Sonniss GDC:** Individual Pixabay SFX pages and Sonniss `#GameAudioGDC` per-track manifests (multi-GB annual ZIP archives at `https://sonniss.com/sound-effects/gameaudiogdc`) are not indexed at individual-track URLs in web search, so every direct pick below is from Freesound with a verified page URL (preferring **CC0**).

---

## `Kolusu` — Silver anklet bells jingling as a woman walks (loopable)

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Indian_Gungroos_Ankle_Bells_Improv.wav` | `RutgerMuller` | CC0 | `5:09` | `.wav` (96 kHz, 24-bit stereo) | https://freesound.org/people/RutgerMuller/sounds/365406/ | Authentic Indian ankle bells (*ghungroo* / *kolusu*) shaken and rattled continuously; easy to slice into a seamless walking loop. |
| 2 | `FX Indian Ghungroo Anklet .aif` | `bashrambali` | CC0 | `1:02.131` | `.aiff` (48 kHz, 24-bit stereo) | https://freesound.org/people/bashrambali/sounds/700521/ | Close-miked (MKH416) Indian *ghungroo* anklet movements with natural footstep-like jingles; convert `.aiff` to `.wav`/`.ogg` for Roblox. |
| 3 | `SleighBellsPass1.wav` | `daveincamas` | CC-BY 4.0 | `~0:55` | `.wav` (48 kHz, 16-bit stereo) | https://freesound.org/people/daveincamas/sounds/45045/ | Antique small metallic bells passing by at night; useful as a subtle corridor pass-by backup if trimmed (requires attribution). |

---

## `CookerWhistle` — Indian pressure cooker whistle

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Pressure cooker` | `ThaisMontanari` | CC0 | `0:45.456` | `.wav` (44.1 kHz, 16-bit stereo) | https://freesound.org/people/ThaisMontanari/sounds/812422/ | Domestic indoor pressure cooker (*panela de pressão*) operating with realistic steam hiss and valve cycling; trim a short whistle burst. |
| 2 | `1243_pressure_cooker.wav` | `reinsamba` | CC-BY 4.0 | Not shown in search snippet (short SFX; check page) | `.wav` | https://freesound.org/people/reinsamba/sounds/66364/ | Field recording of steam escaping a pressure cooker safety valve (pitched down in upload; pitch up slightly or layer a sharp whistle peak for an Indian *seeti*, requires attribution). |

> *Gap note:* No verifiable CC0/Pixabay recording of a classic Indian weight-valve 3-whistle *seeti* was indexed with a direct page URL. If Option 1 lacks the sharp Indian *seeti* chirp after auditioning, layer a short pitched steam chirp over `812422` or keep the synthesized `Config.Sounds.CookerWhistle` (`rbxassetid://73281754454155`).

---

## `StoveClick` — Indian LPG gas stove knob click and flame catch

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Stove Range Igniting Clicking.wav` | `baidonovan` | CC0 | `0:03.600` | `.wav` (48 kHz, 16-bit stereo) | https://freesound.org/people/baidonovan/sounds/187344/ | Clean igniter/knob clicks followed by burner flame ignition; 3.6 s length fits `KeepLoadedMaxSeconds = 6`. |
| 2 | `Stove turning on.wav` | `blizzardlady` | CC0 | `0:02.500` | `.wav` (44.1 kHz, 24-bit stereo) | https://freesound.org/people/blizzardlady/sounds/631980/ | Apartment gas stove with starter clicks and the *woof* of the flame catching in 2.5 s (fits `KeepLoadedMaxSeconds = 6`). |

---

## `LampLight` — Match strike + small brass temple bell (lighting a *kuthu vilakku*)

No single CC0 clip combines a match strike and a Hindu *pooja* bell, so pair one of these CC0 match strikes with a single trimmed bell ring from **`PoojaBell`** below (keep total mixed cue ≤ 6 s).

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Lighting a match and burning.wav` | `isohoo` | CC0 | `0:52.635` | `.wav` (44.1 kHz, 16-bit stereo) | https://freesound.org/people/isohoo/sounds/510037/ | Clean indoor match strike and flame catch; trim first ~2–3 s and layer with a `PoojaBell` chime (`42095` or `466652`). |
| 2 | `Striking a match` | `thecoffeehand` | CC0 | `0:42.436` | `.aif` (44.1 kHz, 16-bit mono) | https://freesound.org/people/thecoffeehand/sounds/581561/ | Close-miked Behringer B2 Pro recording of pulling a match from the box and striking it; trim, pair with `PoojaBell`, and export as `.wav`/`.ogg`. |

---

## `PoojaBell` *(new key)* — Temple bell / *pooja* bell

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Indian Temple Bell.WAV` | `ganiket` | CC0 | `0:30.544` | `.wav` (48 kHz, 24-bit stereo) | https://freesound.org/people/ganiket/sounds/466652/ | Authentic Indian temple bell recorded in Himachal Pradesh; isolate a single 3–4 s strike for a crisp *pooja* bell or `LampLight` tail. |
| 2 | `Bells at a Hindu temple 1` | `barryshamir` | CC0 | `1:37.766` | `.wav` (48 kHz, 24-bit stereo) | https://freesound.org/people/barryshamir/sounds/876447/ | Real Hindu temple bells recorded at Shree Kote Mahaganapathi temple, Madikeri (Karnataka); slice out an individual small hand-bell ring. |
| 3 | `Bell Meditation.mp3` | `fauxpress` | CC0 | `~0:30` | `.mp3` | https://freesound.org/people/fauxpress/sounds/42095/ | Single clear stroke of a small singing/hand bell with smooth decay; clean indoor timbre for a flat's *pooja* shelf. |

---

## `RadioSong` — Old Tamil-film-style melody on a valve radio (royalty-free / CC0 instrumental only)

- **Result:** **No verifiable CC0, CC-BY 4.0, or Pixabay royalty-free instrumental** matching an old Tamil-film-style melody was found in search results. *(Freesound recordings of real Bollywood songs such as `Calcuttan`'s street flute were excluded per the no-real-film-songs rule, and `bosone`'s sitar chords were excluded because they are `CC BY-NC`.)*
- **Optional Indian texture fallback (not a film-song melody):** User `luckylittleraven` hosts CC0 Swarmandal (Indian harp) melodies/statements on Freesound (pack: https://freesound.org/people/luckylittleraven/packs/22754/).
- **Recommendation:** Keep the existing original melody in `Config.Sounds.RadioSong` (`rbxassetid://136802398268885`) paired with valve-radio bandpass/static, or compose a short original 1960s–80s South Indian film-style flute/strings loop.

---

## `Footsteps` *(new key)* — Bare wet feet on a terrazzo / stone floor

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Two people's footsteps walking on a wet cement sidewalk.mp3` | `evsecrets` | CC0 | `0:38.466` | `.mp3` | https://freesound.org/people/evsecrets/sounds/334457/ | Wet stone/cement footsteps recorded after rain; isolate single-walker wet steps for damp corridor/balcony stone. |
| 2 | `Footsteps on concrete` | `florianreichelt` | CC0 | `0:19.841` | `.mp3` | https://freesound.org/people/florianreichelt/sounds/459964/ | Clean hard concrete/stone steps; soften sharp shoe transients with gentle high-cut EQ for bare feet on terrazzo. |
| 3 | `Footsteps, Concrete, A.wav` | `InspectorJ` | CC-BY 4.0 | `0:39.802` | `.wav` (44.1 kHz, 16-bit stereo) | https://freesound.org/people/InspectorJ/sounds/336598/ | High-quality indoor concrete floor steps (hard-heeled; requires attribution and softening EQ for barefoot feel). |

---

## `Rain` — Monsoon rain on a balcony with water dripping

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Rain.wav` | `idomusics` | CC0 | `0:54` | `.wav` (44.1 kHz, 24-bit stereo) | https://freesound.org/people/idomusics/sounds/518863/ | Rain recorded directly from a balcony with distinct water dripping and drops; matches the Flat 404 balcony setting. |
| 2 | `Slowly Raining Loop` | `unfa` | CC0 | `1:13.415` | `.flac` | https://freesound.org/people/unfa/sounds/177479/ | Seamless loop of raindrops hitting a 10th-floor apartment balcony floor; great match for a top-floor flat (convert `.flac` to `.wav`/`.ogg`). |
| 3 | `Ambiance - Heavy Rain Loop` | `DWOBoyle` | CC-BY 4.0 | `1:00.000` | `.wav` (48 kHz, 24-bit stereo) | https://freesound.org/people/DWOBoyle/sounds/136971/ | Seamless 1-minute layered heavy downpour loop for intense monsoon squalls or the washing routine (requires attribution). |

---

## `IntercomBuzz` — Old apartment intercom buzzer

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `doorbell1.wav` | `guitarguy1985` | CC0 | `0:05.001` | `.wav` (44.1 kHz, 16-bit stereo) | https://freesound.org/people/guitarguy1985/sounds/69384/ | Old mechanical apartment-style buzzer/bell in rough condition that rattles while closed; authentic aging-flat character and ≤ 6 s. |
| 2 | `buzzer.wav` | `guitarguy1985` | CC0 | `~0:01.9` | `.wav` | https://freesound.org/people/guitarguy1985/sounds/54047/ | Classic fast-alternating electronic buzzer tone (1.9 s); harsh, unmistakable intercom alert. |
| 3 | `buzzer.wav` | `hypocore` | CC0 | `~0:01.53` | `.wav` (44.1 kHz, 16-bit stereo) | https://freesound.org/people/hypocore/sounds/164090/ | Shortened doorbell-buzzer tone (1.53 s) for tight, startling intercom cues. |

---

## `HandReach` — Fingers scratching wood / cloth rustle under a cot

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended — Wood) | `WoodenScratches.wav` | `morgan_meryl` | CC0 | `0:43` | `.wav` (48 kHz, 16-bit stereo) | https://freesound.org/people/morgan_meryl/sounds/674996/ | Fingernails scratching a wooden bedroom door, deepened with subtle reverb; slice a 2–4 s burst for fingers scraping under the cot. |
| 2 (Recommended — Cloth layer) | `Clothes movements (walking foley)` | `xkeril` | CC0 | `~0:49` | `.wav` (48 kHz, 16-bit mono) | https://freesound.org/people/xkeril/sounds/788342/ | Close fabric rustling with no footsteps (use first half only; second half has zipper clicks) to layer cloth movement under `WoodenScratches.wav`. |
| 3 | `Clothing rustles` | `trettfilms` | CC0 | `0:08.533` | `.wav` | https://freesound.org/people/trettfilms/sounds/127167/ | Crisp fabric/clothing rustles suitable for fumbling or reaching movement in tight hiding spaces. |

---

## `Gasp` — Female sharp gasp

| Option | Title | Author | License | Duration | Format | Exact Page URL | Why it fits |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 (Recommended) | `Whimper_Gasp_1_Female` | `Drkvixn91` | CC0 | `0:00.975` | `.wav` (44.1 kHz, 16-bit stereo) | https://freesound.org/people/Drkvixn91/sounds/318078/ | Young adult female whimper ending in a sudden sharp intake of breath (<1 s); fits running out of breath while hiding. |
| 2 | `big-gasp.wav` | `reitanna` | CC0 | `<0:02` (exact seconds not in snippet; check page) | `.wav` | https://freesound.org/people/reitanna/sounds/343878/ | Sharp female vocal gasp by voice actor Reitanna Seishin; crisp shock/breath-runout cue. |
| 3 | `Gasp.` | `bacruz666` | CC0 | `0:01.529` | `.mp3` | https://freesound.org/people/bacruz666/sounds/341908/ | Short, scared single-person gasp (audition pitch/timbre on page to confirm fit). |

---

## CREDITS (Required only if any CC-BY 4.0 option above is used)

All recommended #1 picks above are **CC0** (no attribution legally required). If you choose any **CC-BY 4.0** backup pick, include the matching credit line in game/description credits:

- `SleighBellsPass1.wav` by **daveincamas** — https://freesound.org/people/daveincamas/sounds/45045/ (CC BY 4.0)
- `1243_pressure_cooker.wav` by **reinsamba** — https://freesound.org/people/reinsamba/sounds/66364/ (CC BY 4.0)
- `Footsteps, Concrete, A.wav` by **InspectorJ** — https://freesound.org/people/InspectorJ/sounds/336598/ (CC BY 4.0)
- `Ambiance - Heavy Rain Loop` by **DWOBoyle** — https://freesound.org/people/DWOBoyle/sounds/136971/ (CC BY 4.0)
