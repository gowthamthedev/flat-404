# Night 1 roadmap — what we are doing and who does it

Goal: Night 1 is ONE story the player lives through, step by step: enter the flat, watch the TV, then each chore
brings its own experience, the ghost grows from watching to hunting, and the pooja lamp ends it. Night 2 waits until
the owner says Night 1 is done.

## Team and how a job flows
- **Claude** — plans, writes each job's spec, checks the result (diff, compile, build), decides, commits, sends the owner screenshots.
- **agy (Antigravity)** — builds: features, fixes, docs; pushes scripts into Studio and runs a playtest at the end of a batch.
- **Codex** — second pair of eyes: reviews agy's code, playtests in Studio, merges teammate changes, separate jobs.
- **Owner** — plays in Studio, says what feels wrong, approves downloads/uploads and Robux products.
- Rules: only ONE agent drives Studio at a time; scripts only, never the Python map; never overwrite a teammate's Studio edit (merge it); every tunable in Config.

Flow of every batch: Claude spec → agy builds + pushes + smoke test → Codex reviews/playtests → agy fixes → Claude checks, commits, sends shots.

## Status
| # | Job | Who | State |
|---|-----|-----|-------|
| 1 | Merge teammate's Config + Noise into ours and push (restores her catching) | Codex | running |
| 2 | Batch B "Guided Night 1" (agy ran out of quota midway; Codex finishing): original canon (rename Channel 13), one step at a time after the TV, a scripted experience per chore, TV slides that come true, ghost arc by story step, co-op cues | agy | queued after 1 |
| 3 | Review + playtest batch B (solo, 2 players, 4 players), bug list | Codex | after 2 |
| 4 | Fix batch B bugs, re-push | agy | after 3 |
| 4b | Batch C: the TV serial becomes a short animated black-and-white film on the TV (foreshadows each chore; final shot: a figure behind the sofa, then it is real) - spec .ref/batchC_tv_film.md | Codex or agy | after 4 |
| 5 | Commit batch A + merge + batch B after checks | Claude | after 4 |
| 6 | Sounds, licensed library: picks in docs/sfx_picks.md | agy (done) → Claude applies | after 5 |
| 7 | Sounds, outside libraries (Freesound CC0/CC-BY, Pixabay, Sonniss) for Indian sounds: shortlist in docs/sfx_external.md | agy → owner approves → download → owner uploads to Roblox → Config ids | after 5 |
| 8 | Feel tuning: grab wind-up, struggle, solo lamp finale beatable, hold-breath fairness, her hand reaching under the cot | Codex playtests, agy tunes | after 5 |
| 9 | Batch C leftovers from NIGHT1_FLOW.md: co-op chore sets, StoreShift first visit, LiftDoor dead code, distinct anklet/footprint cues, free teammate revive, HUD battery text | agy | after 8 |
| 10 | Copy + audio pass: short scary lines, volumes, no repeated reveals | agy, Codex checks | after 9 |
| 11 | Full Night 1 acceptance test: solo / 2 / 4 players, checklist "every feature and story beat seen", one early catch, film skipper, player away from TV | Codex + owner | last |
| 12 | Robux instant revive product | owner creates the Developer Product, Claude wires the id | blocked on owner |
