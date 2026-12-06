# Guided Night 1 acceptance test

Use the cloud place **Flat 404** after agy hands off the guided build. Record the build, date, player count, selected chore sequence, clock, outcome and screenshot for each check. Start a fresh Studio session for film coverage and fresh rounds for tests that spend a player's first struggle. Mark each check Pass, Fail or Not exercised. Label runs using shortcuts **assisted**. Do one full unassisted win per player count and keep its timing separate.

The [roadmap](NIGHT1_ROADMAP.md) defines the guided target. [NIGHT1_FLOW.md](NIGHT1_FLOW.md) supplies earlier mechanics and [NIGHT1_STORY.md](NIGHT1_STORY.md) supplies beat coverage. The [story review](STORY_REVIEW_CODEX.md) explains the proposed original canon and replayable clues. The local snapshot still shows legacy broadcast copy and a multi-chore objective list. Use the handed-off build to judge Batch B. Confirm its approved broadcast name, lift cue and chore order before sign-off. Record legacy wording as a canon mismatch if it survives the rename. A routine absent from the curated route needs a separate coverage run if reachable, or a scope confirmation from the owner.

## Studio setup and evidence

Open **View → Explorer** and **View → Output**. Use **Test → Play** for solo and **Test → Clients and Servers** with the indicated client count for co-op. Start in game-server mode. Wait for `Phase = "Playing"`. Capture the client view named in each check and save the matching Output trace. Capture a short clip for sound, timing, visible motion or two events that share a frame. Note the client's clock in the filename or test log.

Run this read-only snippet with `execute_luau` in the live **server** context. The local ghost model uses the internal name `Workspace → Mohini`. If the guided build renames it, find the model by its `BrainState` attribute and record the new path.

```luau
local rs = game:GetService("ReplicatedStorage")
local gs = rs:WaitForChild("GameState")
local map = workspace:WaitForChild("Map")
local tv = map.Interact.TVScreen
local ghost = workspace:FindFirstChild("Mohini")
local function dump(instance)
    if not instance then return end
    for key, value in pairs(instance:GetAttributes()) do
        print(instance:GetFullName(), key, value)
    end
end
print("Server time", workspace:GetServerTimeNow())
dump(gs)
dump(tv)
dump(ghost)
for _, p in game:GetService("Players"):GetPlayers() do
    local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
    print(p.Name, root and root.Position)
    dump(p)
end
```

For short events, attach `AttributeChanged` listeners **before** the action. For example, add the following to the same snippet. Keep the observer running through the event and stop the session when done.

```luau
local function watch(instance)
    instance.AttributeChanged:Connect(function(key)
        print(workspace:GetServerTimeNow(), instance:GetFullName(), key, instance:GetAttribute(key))
    end)
end
watch(gs)
watch(tv)
for _, p in game:GetService("Players"):GetPlayers() do watch(p) end
if ghost then watch(ghost) end
workspace.ChildAdded:Connect(function(child)
    if child.Name == "Mohini" then watch(child) end
end)
```

Each command in the tables means the following call in the **target player's client**. If the tool only executes on the server, use its server context for the read-only trace and press **F2** in the target client to use the corresponding admin control. Commands require `LocalPlayer.IsAdmin = true` (the attribute `IsAdmin` under **Players → player**). Exact command names come from **ServerScriptService → Modules → Admin**.

```luau
local cmd = game:GetService("ReplicatedStorage"):WaitForChild("Remotes"):WaitForChild("AdminCommand")
cmd:FireServer("teleport", "Spawn_Hall") -- example, replace with the requested command
```

`addMinutes` takes an integer from 1 to 240. Use the current `Clock` to calculate the difference and wait for the server tick. Targets are 1245, 1260, 1280, 1320, 1380, 1410 and 1440 for 8:45, 9:00, 9:20, 10:00, 11:00, 11:30 and midnight. `skipTV` advances to 9:00 if needed, then skips playback. Use it after the opening buffer for isolated post-TV checks. `giveItems` and `completeRoutines` bypass real chores. `godMode` changes `AdminGod`, and `ghostFreeze` changes `DebugGhostFrozen`. Turn both off before catch, search or finale checks. `win` and `lose` are ending smoke tests only.

In the tables, **GS** means **ReplicatedStorage → GameState**, **P** means **Players → tested player**, **G** means **Workspace → Mohini**, and **TV** means **Workspace → Map → Interact → TVScreen**. Attribute names are case-sensitive. An absent attribute returns nil. Use `Phase` and `Title` for outcome evidence. The local `endNight` uses a private result variable. For chore progress, the local build exposes `Objective`, `UrgentObjective` and `Items`. Verify actual prompt behavior too. On the live server, `require(game.ServerScriptService.Modules.RoutineManager).remaining()` can cross-check the count if the handed-off build retains that method.

## A. Solo run

| Check and steps | Expected and execute_luau evidence | Shortcut for rerun | Screenshot |
| --- | --- | --- | --- |
| A1. Watch the full film, explore the corridor, enter 404, inspect the clock and try the pooja door. | GS `Phase="Playing"`, `Night=1`, `NightPhase=1`, `Clock=1245` while `CutsceneBuffer=true`. Buffer ends once. Then clock advances, `FlatPower=false`, `LockedIn=false`, `TVDone=false`. Torch toggles P `TorchOn`. Corridor lights remain powered. Chores cannot advance. | Full opening at normal speed. | Title card, stopped wall clock and locked pooja door. |
| A2. At 9:00 follow the TV cue. During playback try a chore and check the HUD. Watch the last slide and the first guided prompt. | GS `LockedIn=true`, `TVDone=false`, `Objective` directs to TV and `UrgentObjective=""`. TV `TVState` alternates `"static"` / `"slide"` with `SlideText`. G `BrainState="Idle"`, `Manifest=false`, no attack. At handoff GS `TVDone=true`, TV returns to static, G leaves Idle and one actionable chore appears. | `addMinutes(1260 - Clock)` when positive, after buffer. | CRT slide and first objective after the last slide. |
| A3. Follow each cue, try the next chore early, and complete the active one. Read the matchbox clue with C. Use the chore matrix below for each step. | GS `Objective` advances once per success, retry stays on current step, and `UrgentObjective` belongs to the active experience. GS `Items` changes once per collected lamp item. Phone-only writing is readable, survives lowering C and points to the actual spawn. G starts building pressure only after TV. | `ghostAway` for interaction diagnosis. No per-chore select command. | Before/after HUD and each chore's payoff. |
| A4. After 9:20 hide under the cot and stay hidden. Hold breath when her hand enters, release in the gap, repeat. | P `Hidden=true`, `HideSpot` identifies cot, `SearchIncoming=true` during approach and G `BrainState="Approach"` then `"Search"`. P `BreathSearch=true`, `HandIn` toggles and `Breath` drops then recovers. P stays `Downed=false`, search ends with `BreathSearch=false`, `HandIn=false`, `Breath=nil`. Check first natural search before forcing. | `addMinutes` to 1280 if needed, then `ghostSearchNow` after hiding for replay. | Cot view with hand and breath gauge. |
| A5. Try the pooja room before chores finish and the lamp with a missing item. Finish chores and gather all three. Complete the hold. | Door readiness follows Key and chores. Lamp requires Key, Oil and Matches while inside. GS `Items` lists the three items and `Objective` now directs to lamp. P `LampGraceUntil` appears at hold start. On success GS `Phase="Ended"`, `Title="NIGHT 1 SURVIVED"`, `FlatPower=true`, TV `TVState="off"`. G briefly `Manifest=true` during banish, then disappears. | After TV, `completeRoutines` and `giveItems` for independent hold reruns only. | Rejected attempt, wick catching and win screen. |
| A6. In a fresh run, leave the lamp cold through midnight and let the end screen return to intermission. | GS `Clock=1440`, `Phase="Ended"`, `Title="MIDNIGHT"` and `FlatPower=false`. G `Manifest=true` if present. Next round resets `TVDone`, `LockedIn`, `Items`, `ReviveUntil` and player catch state. | `addMinutes` toward 1410, then 1440 after checking the warning. | 11:30 warning, midnight screen and next round's clean HUD. |

### Chore matrix for A3, B2 and C2

For each row that appears, attempt it out of order, then perform it when active. The preceding routine must remain active after the early attempt. Capture the named view with the active objective visible. Every row uses GS `Objective` and `UrgentObjective` before, during and after, plus the extra attributes listed. Test the authored scare or prop cue naturally. An assisted `scareNow` can confirm an individual effect, and supplies no evidence that the guided trigger is wired.

| Chore | Steps and expected experience | Extra evidence and screenshot |
| --- | --- | --- |
| Key | Follow the cold clue to the fridge. Search and identify Valli's trace and the brass key. | GS `Items` adds Key. Fridge and pickup. |
| Oil | Find the highlighted tin at the chosen spawn. Check the pickup makes its purpose clear. | GS `Items` adds Oil. Tin in its room. |
| Milk | Light the stove, let one pot boil over, then switch off while milk is rising. Failure resets only this step. | G `BrainState` for response if in range. Rising milk and completion. |
| Cooker | Switch off after whistle three and before four. On a rerun, let four happen and retry. | Count audible whistles in clip. Cooker and retry cue. |
| BrassPot | Fill at the tap and carry to the kitchen. Try a spill on a rerun, then walk it back successfully. | P `Carrying="BrassPot"` then clears, `TorchOn=false` while carrying. Carry HUD and pot at counter. |
| Kolam | Use C to read the dots, choose a wrong dot once, then finish in order. | Numbers with C and finished threshold. |
| Windows | Let one latch expire, then latch all three inside the window. | Timer or reopen and final latch. |
| Clock | Read clue with C. Submit a wrong time, then set correct time and confirm. | GS `ClockTicking=true` after success. Clue and moving pendulum. |
| TVPicture | When active, raise every phone. Repair tracking at TV and raise phones again. | GS `PictureTorn=true→false`. NO SIGNAL and restored camera. |
| Radio | Tune, submit a wrong station on rerun, then confirm the clear original melody. | GS `RadioAt` becomes a position. Dial, with audio clip near and far. |
| Fuse | Collect FuseWire, visit the store, fit it. Watch for the shelf scrape and restored wing. | GS `PoweredWing` names wing. Fuse board and lit wing. |
| Homework | Read the stack order, make one wrong placement, then stack Valli's tuition books. | Camera clue and completed desk. |
| Washing | Pull in all five garments. In another run let the rain soak them, then wring them out. | GS `Raining=true` during downpour, eventually false. Balcony before and after, clip with masked anklets. |
| Garland | Pick jasmine, tap in rhythm, then hang the finished strand. Try one mistimed tap on replay. | Paati's dressed portrait and readable lamp connection. |
| Matches | Read hall writing through C and retrieve the matchbox. Check a second spawn in another round. | GS `Items` adds Matches. Writing and actual pickup location. |

## B. Two players in Test → Clients and Servers

| Check and steps | Expected and execute_luau evidence | Shortcut for rerun | Screenshot |
| --- | --- | --- | --- |
| B1. P1 stays outside at TV start, P2 waits near CRT. Both follow the cue. | GS `LockedIn=true`. P1 root moves near **Workspace → Map → Markers → Spawn_Hall**. Same TV `SlideText`, `TVDone` and first objective on both clients. Door cannot reopen. | P2 uses positive `addMinutes(1260 - Clock)` after buffer. | P1's pulled-in view and P2's same TV slide. |
| B2. P1 reads clues, P2 operates prompts. Swap roles. Both try the active prompt as it completes. | GS `Items` adds each item once, `Objective` advances once, and both see who finished the chore. If drawn, `PictureTorn` and `Raining` sync. No client retains a usable stale prompt. | `ghostAway` for a repeat interaction. Use matrix for actions. | P1's clue and P2's matching completion. |
| B3. P1 hides while P2 stays out. First pass let the search run, second pass try a noise lure when an ordinary search allows it. P2 tries to enter the same spot. | P1 owns `Hidden`, `HideSpot`, `BreathSearch` and `HandIn`; P2 gets no breath HUD and cannot occupy that spot. G `BrainState="Search"` resolves once. A guaranteed or forced search may ignore lure noise. | P1 `ghostSearchNow` for isolated search, natural search for lure. | P1 hand-in view and P2 outside view. |
| B4. Down P1 after 10:00 and leave P2 standing. Try the normal revive UI. If the handoff includes teammate help, test out of range, in range, then repeated help. | P1 `Downed=true→false`, respawns at hall with future `GraceUntil`. GS `ReviveUntil=0` with P2 standing and `Items`/chore progress preserved. A help-up works once, from an eligible standing teammate in range, if shipped. Local baseline has self-revive (`ReviveProductId=0`), with teammate help listed in Batch C. | P1 `kill` creates fixture, then actual UI sends `ReviveRequest`. `revive` only resets fixture. | P1 downed UI, P2's help prompt if shipped, P1 back in hall. |

## C. Four players in Test → Clients and Servers

| Check and steps | Expected and execute_luau evidence | Shortcut for rerun | Screenshot |
| --- | --- | --- | --- |
| C1. Split across the threshold, hall and far rooms as 9:00 approaches. Rejoin for TV. | All share GS `Clock`, `LockedIn`, `TVDone` and TV `TVState`/ `SlideText`. Only players outside need the threshold pull. The far-room player can recover the story through shared cues or props. | `addMinutes` to 1260 after positions are set. | Four clients at handoff with same objective. |
| C2. Cycle leader, clue reader, helper and lookout. Try simultaneous completion and keep one client away for personal scares. | GS `Objective`, `UrgentObjective`, `Items` agree on all four. One shared completion per step. Every client contributes and sees/hears the shared cues. For a client-only scare check G `BrainState` and `Manifest` alongside the recipient view. The visual itself has no GS attribute. | Target client's `scareNow("Whisper")`, `scareNow("Mirror")` or `scareNow("Peek")` for isolation. | Four perspectives showing a shared objective and one personal scare. |
| C3. Split finale roles between holder, spotter, lure and remote teammate. Finish a real hold. | No duplicate lamp resolution. Holder alone has future `LampGraceUntil`. GS `Phase="Ended"`, `Title="NIGHT 1 SURVIVED"`, `FlatPower=true` and TV `TVState="off"` on all. G manifests then fades. | `giveItems`, `completeRoutines` for repeats after real win. | Wick, Valli reaction and remote client's ending. |
| C4. In a fresh run down all four. Revive one through UI before expiry. Repeat and let countdown expire. | All P `Downed=true` sets a single GS `ReviveUntil` about 15 s ahead. Revive clears it to 0 and grants P `GraceUntil`. Expiry yields GS `Phase="Ended"`, `Title="SHE TOOK EVERYONE"`, G `Manifest=true` if present. | Each client uses `kill`, stagger the first three and group the last actions. Use the real countdown and UI. | Countdown from two clients, recovery and wipe result. |

## D. Edge cases

| Check and steps | Expected and execute_luau evidence | Shortcut for rerun | Screenshot |
| --- | --- | --- | --- |
| D1. Skip opening film on P1 as soon as SKIP unlocks. P2 watches through. | P1 regains movement and HUD. GS `CutsceneBuffer` and `Clock=1245` stay shared through the buffer. P2 finishes uninterrupted. Before finale ask P1 why the lamp matters. | Fresh session, real SKIP button. `skipTV` skips the CRT only. | P1 gameplay and P2 film at the same moment. |
| D2. Stay inside a far room during TV, then return after playback. | GS `LockedIn=true`, then `TVDone=true`; no deadlock. Objective points to the route and essential facts can be recovered from a replayable clue. TV `SlideText` proves broadcast ran, client evidence proves comprehension. | `addMinutes` to 1260 while player is away. | Away client's cue and the clue they find later. |
| D3. Disconnect one client mid-chore, then repeat while hidden or carrying. In another round leave as the last standing client while a teammate is down. | Server player list drops the leaver. Others can still finish, shared GS `Items`/ `Objective` persist, and used hide spot or carry item is available/reset. G `BrainState` eventually leaves any abandoned search/struggle. If only downed players remain, GS `ReviveUntil` arms or the documented recovery begins. | `ghostSearchNow` gives a search fixture. `kill` gives a downed fixture. Close only the leaver's client. | Remaining client's HUD before and after departure, plus recovered prompt or countdown. |
| D4. After TV and before 10:00, lure Valli in an open room. First dodge during the wind-up, then let a grab land. Try recontact during grace. | GS `TVDone=true`, `Clock<1320`, `NightPhase=1`. G `ReachAt` appears during the 0.7 s tell, clears on dodge. Successful grab shoves/stuns, P `StunUntil` about +1.5 s and `GraceUntil` about +5 s, `Downed=false`, `Struggling` unset. G enters `"Vanished"` and briefly manifests. Grace prevents an immediate repeat. | `ghostToMe` while standing, after unfreeze and any vanish cooldown. | Reach tell and warning-grab recovery. |
| D5. At or after 10:00 take first grab and mash E. Take a later grab after grace. In a fresh round let first struggle time out. In co-op also try E on the non-victim. | GS `Clock>=1320`, `NightPhase>=2`. G `BrainState="Struggle"`, `Manifest=true`. Victim P `Struggling=true`, `StruggleProgress` starts at 0 and rises with eight accepted taps within about 2.5 s, `StruggleUntil` future. Escape clears all three and grants grace. Next grab or timeout gives `Downed=true`. Other player's inputs cannot rescue the victim through mash. | `addMinutes` to 1320, then `ghostToMe`. Use real input through `StruggleTap`. | Mash HUD mid-progress, escape and downed timeout. |
| D6. Hide and fail a reach by breathing with hand in past reaction allowance. Retry while holding through both reaches without recovering. Do runs on both sides of 10:00. | P `HandIn=true`, `BreathSearch=true`, `Breath` fraction shows depletion on overhold. Found victim exits hiding, clears search attrs and follows same clock-based catch rules as D4/D5. G leaves Search. Movement and view recover after warning, struggle or revive. | `ghostSearchNow` while hidden. `addMinutes` to isolate clock side. | Hand in, failure cue and resulting warning/struggle. |
| D7. With TV picture clear, drain phone using camera and torch. Try C and F at empty, then put both away and retry the matchbox clue after recharge. | HUD shows low/drained state, phone stops at empty and becomes usable after recharge. Battery and camera-up are client locals in **StarterPlayer → StarterPlayerScripts → ClientModules → Phone**. Verify the meter and C view on that client, P `TorchOn=false` at cutout, GS `PictureTorn=false` and stable `Objective`; no battery attribute or admin setter in baseline. | `ghostAway` if needed. Camera alone takes about 22 s from full. | Low meter, cutout, recovered writing. |
| D8. Solo with all items/routines, attempt one hold from a safe approach and one with ghost close. Release early and leave range, then repeat after a catch or revive. | GS stays Playing on a short or interrupted hold. P `LampGraceUntil` clears when hold ends; 3 s start grace does not cover the entire 4 s hold. G can respond to lamp noise from eligible states; existing chase/search or vanish cooldown can affect response. Record G `BrainState` and position at hold start. At least one readable solo approach succeeds live without freeze or god mode. | `giveItems`, `completeRoutines`, `ghostAway` or `ghostToMe` for controlled starting positions. Use real lamp prompt. | Progress at start, ghost approach and uninterrupted flame. |

## Story beats seen

Record the player and screenshot or clip for each beat. The wording in parentheses identifies the older story sheet. Check the approved guided version of the same beat.

- [ ] **1. Arrival.** Chennai rain and Amavasai, cheap-rent context, broker's lamp warning, grille apparition or its replacement, kolusu, CRT blip and title.
- [ ] **2. Corridor.** 401's warning, 402's sound/latch, 403's shut door and Valli's plea, threshold decorations and eerie lift/anklet cue. Record any legacy phantom-floor reference.
- [ ] **3. Interrupted evening.** Dark home, stopped 1:30 clock, stove and tuition traces, Paati and dry wick, locked pooja and store scrape.
- [ ] **4. Broadcast.** Pull-in, front bolt, unplugged CRT, Valli's unfinished evening, clues for key/oil/fire, last slide and post-TV awakening. Connect each authored image to the interaction it foreshadows.
- [ ] **5. Lens and opening chores.** Camera reveals traces, cold key, oil, kitchen/hall tasks including kolam, milk, cooker and kudam where drawn.
- [ ] **6. Early dread.** Door closing, personal whisper, single anklet passing and the hand entering the hiding place. Note whether memory anklets sound distinct from the patrolling ghost.
- [ ] **7. House fights back.** TV tracking cuts and restores cameras. Thunder and laundry lead to balcony downpour and muffled anklets.
- [ ] **8. Domestic life.** Clock runs, tuition notebooks stack, original radio tune plays, jasmine reaches Paati's portrait, windows latch and fuse restores a wing. Verify each available chore across runs.
- [ ] **9. Wet trail and peek.** Forward wet footprints appear and fade, and a doorway silhouette retreats when noticed. For isolated reproduction use `scareNow("Footprints")` in an open hall or `scareNow("Peek")` with an open doorway ahead. Record first-person screenshots and G `Manifest`/ `BrainState` to distinguish from a real chase.
- [ ] **10. Pressure at 10.** GS `NightPhase=2`, palpable change and mirror face. For isolated mirror use `scareNow("Mirror")` near glass, face it and capture the reflection. G `Manifest` shows whether the live ghost manifested separately.
- [ ] **11. Panic and theepetti.** GS `NightPhase=3` at 11, louder TV static or late cue at 11:30, hall matchbox and kitchen/bath/bedroom writings. Capture warnings and C view. Check `Clock` plus TV `TVState="static"`; volume is a Sound property, not an attribute.
- [ ] **12. Pooja climax.** Key and completed chores release the door, oil and matches make the wick usable, Valli closes in, flame resolves her unfinished evening.
- [ ] **13. Endings.** Win restores light and silence, Valli visibly settles or banishes, approved tomorrow/403 hook lands. See midnight and everyone-caught endings in separate rounds.

## Feel checklist

- [ ] On the first unassisted run, record TV start/end, each chore start/end, scares, searches, catches and lamp start/end in real seconds. Mark where players chose to pause versus where they had no useful action.
- [ ] Flag any two-minute stretch without a new cue, meaningful action or growing threat. Record the longest quiet stretch and the exact room and objective.
- [ ] Flag overlapping cues that hide a required prompt, clue, breath instruction or wind-up. Check TV handoff, washing/TV tracking, cooker whistles, breath and late static in particular.
- [ ] One active chore is legible, its payoff belongs to Valli's evening, retry feedback makes sense, and the next step arrives only once the current step resolves.
- [ ] Pre-10 warning, post-10 chase/struggle and 11 PM escalation feel distinct. Hold-breath gaps feel usable and the solo lamp feels tense and repeatable.
- [ ] Every player, including the film skipper and distant TV player, can say in their own words who Valli was, what happened at 403 and why they lit Paati's lamp. Ask before explaining.
- [ ] On a repeat route with Reduce Flashes, required instructions and clues remain readable. Note the number of retries and any moment that felt unfair, plus the timestamp and client.
