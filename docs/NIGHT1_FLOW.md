# Flat 404 — Guided Night 1

The opening film holds the clock at 8:45 PM. After the film, the team has about a minute to explore before Nizhal TV starts at 9:00 PM. Four real seconds advance the clock by one game minute.

| Beat | What players do | What happens |
| --- | --- | --- |
| 1. Corridor arrival | Walk out by the lift on floor four. | A single anklet jingle comes from the lift, then silence. |
| 2. Nizhal TV | Watch *Pudhu Veedu* on the hall CRT. | When the picture cuts to static, a light flicker reveals Valli behind the sofa. She disappears when someone looks at her directly. |
| 3. Key | Take the brass key from the fridge. | A whisper breathes “Mine.” behind the player. |
| 4. Milk | Light the stove and turn it off when the milk rises. | Anklets walk up behind the cook and stop. |
| 5. Clock | Read the gold clue, set the hands to 8:30 PM, and hold R to confirm. | A door slams and Valli starts hunting. The clock was found stopped at 1:30 AM. |
| 6. Kolam | Hold E on the numbered dots in order by the front door. | A wet bare footprint smudges the finished kolam. |
| 7. Washing | Bring in the washing and wring out the wet saree. | The balcony door opens ajar and Valli leans out to watch. |
| 8. Oil | Take Paati’s oil from the store room, then pass the beero. | Valli appears over the player’s shoulder in the beero mirror. |
| 9. Lamp | Illuminate the hall writing with the torch, collect the matchbox, and hold E at the lamp. | Anklets run, doors slam, and Valli rushes the lamp. At success she fades and a bolt slides behind Flat 403. |

Two players add Garland after Washing. Three also repair the TV picture before Washing while the flat’s lights stutter. Four also fit the Fuse before Oil. These chores leave the scare order intact. Nearby players can share the scare and players farther away hear a quiet cue. A quiet creak can fill a gap between steps.

A grab before 10:00 PM warns and releases the player. At 10:00 PM the first grab can start a struggle, and pressure rises again at 11:00 PM. The guaranteed first hiding search is eligible after 9:20 PM when hunting is active. See [the test plan](NIGHT1_TESTPLAN.md) for the catch, breath, and finale checks.

In Explorer, **ReplicatedStorage → Shared → Config** contains `Config.Story`, `Config.Catch`, and `Config.Phases`. **ServerScriptService → Modules → RoutineManager** opens each step, and **ServerScriptService → Modules → Scares** runs the beats.
