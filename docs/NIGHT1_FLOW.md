# Flat 404 — Guided Night 1

The opening film holds the clock at 8:45 PM. After the film, the team has about a minute to explore before Nizhal TV starts at 9:00 PM. Four real seconds advance the clock by one game minute.

| Step | What players do | What they experience | What it reveals |
| --- | --- | --- | --- |
| Arrival | Explore floor four and enter Flat 404. Try the neighbours, lift and stopped hall clock. | Doors stay shut, a single anklet taps by the lift and the flat is dark. | The clock marks the 1:30 AM backup power failure on Valli’s last night. |
| Nizhal TV | Watch five slides of *Pudhu Veedu* in the hall. Turn around or raise the camera on the last slide. | The front door bolts. Valli briefly flickers into view behind the sofa and lingers through the phone camera. | The CRT is replaying Valli’s unfinished evening in this flat. |
| Key | Search the fridge. | The light flickers, a nearby door moves where available, and a cold whisper follows the pickup. | A tuition receipt beside the key identifies Valli Miss and Flat 404. The next instruction sends players to the stove. |
| Milk | Light the stove and turn it off when the milk rises. Relight on a failed attempt. | While heating, anklets walk up behind the cook and stop. Look through the phone to catch a brief sighting when there is room. | Boiling milk was part of Valli’s evening before pooja. The hall clock is next. |
| Clock | Read the clue through C. Turn the hands to 8:30 and hold R to confirm. | The clock chimes, the pendulum restarts and a voice whispers “Open.” Valli starts hunting. | 8:30 PM was the last tuition slot. The clock was found stopped at 1:30 AM. |
| Homework | Use C to read the order and stack the notebooks in the study. | The study door moves near the end of the stack, a whisper recalls class and Valli can peek from the open doorway. | Valli taught the building’s children here. |
| TV picture (3–4 players) | Hold E on the tracking knob after the picture tears. | Phones lose their camera feed until the CRT clears. A whisper and a possible camera glimpse follow the repair. | The broadcast reaches beyond the CRT. |
| Washing | Bring in all five pieces. Wring out the already wet saree. | Thunder starts the balcony beat. Wet footprints lead from the line through the balcony doorway and rain can soak the remaining clothes. | Valli ran from the balcony across the flat. She asked for help at 403, and nobody opened. |
| Garland (2–4 players) | Pick jasmine and finish the garland at Paati’s photo. | The lights flicker, a voice repeats Paati’s rule and a mirror or the phone may show Valli. | Valli kept Paati’s Amavasai lamp ritual. |
| Fuse (4 players) | Find wire and fit it in the store room. | A wing’s lights return, a carton can scrape behind a rack and a whisper recalls 1:30 AM. | The flat’s backup circuits failed that night. |
| Oil | Collect Paati’s lamp oil. | A scrape or door movement and a whisper point players toward the missing fire. | The next clue is the matchbox location on the hall wall. |
| Matchbox and lamp | Read the hall wall through C, take the matchbox and hold E at the lamp for four seconds. | Lighting makes noise and gives brief start protection. At success Valli pauses, fades and releases the flat. The bolt at 403 moves again. | Finishing the evening and lighting Paati’s lamp before midnight settles Valli for tonight. |

The shared route is Key → Milk → Clock → Homework → Washing → Oil in solo. Two players add Garland after Washing. Three add TV picture before Washing. Four also add Fuse before Oil. The current step and urgent instructions are shared. Nearby teammates can see or hear the beat, and distant teammates get a sound or notification. During transitions after hunting starts, a nearby door can move before the next step opens.

Before the clock puzzle is finished, Valli can appear and stalk. After it is finished, a grab before 10:00 PM warns and releases the player. At 10:00 PM the first grab can start a struggle, and pressure rises again at 11:00 PM. The guaranteed first hiding search is eligible after 9:20 PM when hunting is active. See [the test plan](NIGHT1_TESTPLAN.md) for the full catch, breath and finale checks.

In Explorer, **ReplicatedStorage → Shared → Config** contains `Config.Story`, `Config.Catch` and `Config.Phases`. **ServerScriptService → Modules → RoutineManager** opens each step, and **ServerScriptService → Modules → Scares** runs its effects.
