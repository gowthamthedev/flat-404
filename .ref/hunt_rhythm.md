Roblox co-op horror game Flat 404. Read AGENTS.md and docs/CORE_CONCEPT.md first (locked; follow it). Files: src/ServerScriptService/Modules/{Ghost,RoutineManager,Scares,GameManager,Hide}.luau, src/StarterPlayer/StarterPlayerScripts/ClientModules/{Scares,HUD}.luau, src/ReplicatedStorage/Shared/Config.luau.

THE OWNER'S WORDS: "the scares don't work the way we intended... sometimes when putting the kolam the ghost comes at us often. Maybe tell the players to go hide inside the bed (the cot), then they can see that scare too. Every scare should happen in a flow."

THE PROBLEM (found by Claude):
- After the Clock step, Ghost.setHunting(true) (RoutineManager ~line 568) turns on free hunting for the rest of the night. From then on she roams, sees and chases at any time, so she interrupts the Kolam, Washing and Oil steps.
- The story beats can't play while she's busy or the player is hiding: client Scares canShowScare() returns false while Hidden, BreathSearch, SearchIncoming, Struggling or Downed. The server Scares also skips scares while the ghost is busy. So beats 6-8 get missed or only play their weak fallback, and the player never sees the scare as designed.

BUILD "HUNT RHYTHM" (from the Clock step on, every step after it follows the same beat, so the night has a rhythm):
1. STEP WINDOW, she holds back: while a guided step is the current objective and its story beat hasn't finished, she does NOT chase, grab or search anyone. She may stalk far away and flicker lights. The beat plays exactly as designed (footprints on the kolam, peek from the balcony doorway, beero mirror).
2. "SHE'S COMING" right after each beat ends (Kolam, Washing, Oil; also right after the Clock door slam = the first hunt):
   - Warning for about 6 s (Config): anklets running toward the flat, one light flicker, a door creak.
   - Set UrgentObjective: the FIRST time, "Hide! Under the cot in the bedroom" (or the nearest hide spot by name). After that, only "Hide!". This is a functional control hint, which CORE_CONCEPT allows; no story text.
   - Show a short arrow or marker to the nearest hide spot the first time only.
3. THE HUNT MOMENT: she comes in, roams the rooms, and searches the hide spots (the existing Search flow: her hand under the cot, hold-breath, Config.Catch rules, the guaranteed search on one hidden player). She leaves after about 25-40 s (Config) or after the search ends. Then the UrgentObjective clears and the next step's objective appears. If a player stays in the open, the existing wind-up, warning grab (before 10 PM) and struggle (from 10 PM) apply: never an instant kill.
4. Hiding IS a scare: make sure being under the cot during her search is felt (her steps close, her hand reaching, breath), seen with the eyes, and visible to teammates who are hiding nearby.
5. Phases: before 10 PM the hunt moments come only after beats. From 10 PM (Config.Phases) she may also wander between steps, but still never inside a step window. The Lamp finale stays the full hunt climax.
6. Co-op: the step window and the hunt moment are shared by the team. Everyone gets the warning and the "Hide!" line; the beat plays for the player doing the step.
7. All timings go in Config, in ONE new table Config.HuntRhythm (WarnSeconds, HuntMinSeconds, HuntMaxSeconds, FirstHideText, HideText...). Never define a Config table twice.
8. Admin: keep "ghostAway"; add an admin command "huntNow" that starts a hunt moment, for testing.
9. Update docs/NIGHT1_FLOW.md (timeline: step -> beat -> she's coming -> hide -> she leaves -> next step), GUIDE.md (simple English: where to tune it in Explorer: ReplicatedStorage -> Shared -> Config -> HuntRhythm) and AGENTS.md.
10. luau-compile --null on every changed .luau file; python3 tools/build_place.py must pass.

THEN PUSH AND TEST (you are the only agent in Studio; studio_id 610b8728-2bb1-4184-aa6e-298532df1958):
- Studio in Edit mode. Push SCRIPTS ONLY, never the map. For each changed file: Studio Source must equal git HEAD (hash h=(h*31+byte)%2147483647). If it differs, a teammate changed it: merge, never overwrite. Check the hash after each push.
- Playtest solo: workspace:SetAttribute("StudioServerMode","Game"); start play; client: wait for GameState Phase=="Playing", then Remotes.AdminCommand:FireServer("godMode", true) (the true is needed), then "skipTV". Play Key, Milk, Clock, Kolam, Washing, Oil in order (teleport to Markers when needed). Confirm and screen_capture to .ref/shots/rhythm_*.jpg:
  a) the clock door slam, then "Hide! Under the cot", then her search while you're under the cot;
  b) the kolam footprint beat with NO ghost interruption, then the hunt moment;
  c) the washing peek; d) the beero mirror face.
  Report any console errors from our scripts.
- Clean up: StudioServerMode nil, delete Workspace ZZ_*, stop play, save_place. Do not commit.
REPORT: what changed (files), the new timeline, the push hash table, shots, errors, save version.
