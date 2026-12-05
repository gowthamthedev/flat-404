-- State: the "scoreboard" every client can read.
-- The server writes attributes on ReplicatedStorage.GameState and the
-- clients listen for changes (attributes replicate automatically).
-- It also creates all RemoteEvents used to talk to clients.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local State = {}

local folder = Instance.new("Folder")
folder.Name = "GameState"
folder.Parent = ReplicatedStorage

local remoteFolder = Instance.new("Folder")
remoteFolder.Name = "Remotes"
remoteFolder.Parent = ReplicatedStorage

State.Folder = folder
State.Remotes = {} :: { [string]: RemoteEvent }

-- Client -> Server: TorchToggle(on), Breath(holding), Stared(), Pour(result), LookedBack()
-- Server -> Client: Notify(text, style), Caught(ghostModel), Revived(), Scare(kind, payload)
for _, name in { "TorchToggle", "Notify", "Caught", "Revived", "Scare", "Breath", "Stared", "Pour", "LookedBack" } do
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remoteFolder
	State.Remotes[name] = remote
end

function State.set(key: string, value: any)
	folder:SetAttribute(key, value)
end

function State.get(key: string): any
	return folder:GetAttribute(key)
end

-- Show a message in the middle of the screen.
-- style: "info" | "warn" | "scare"
function State.notifyAll(text: string, style: string?)
	State.Remotes.Notify:FireAllClients(text, style or "info")
end

function State.notify(player: Player, text: string, style: string?)
	State.Remotes.Notify:FireClient(player, text, style or "info")
end

-- Trigger a client-side scare effect:
-- kind = "spotted" | "tv_end" | "phantom" | "extract" | "pickup_all"
function State.scare(player: Player, kind: string, payload: any?)
	State.Remotes.Scare:FireClient(player, kind, payload)
end

function State.scareAll(kind: string, payload: any?)
	State.Remotes.Scare:FireAllClients(kind, payload)
end

-- Defaults
State.set("Phase", "Intermission") -- Intermission | Playing | Ended
State.set("Night", 1)
State.set("Clock", 20 * 60 + 45)
State.set("Objective", "")
State.set("Items", "")
State.set("Title", "")
State.set("Subtitle", "")
State.set("TVDone", false)
State.set("LockedIn", false)
State.set("FlatPower", false) -- written by Lights.setFlatPower; the ceiling fan reads it
State.set("Result", "") -- "win" | "midnight" | "caught" once a tape ends
State.set("Tape", 1)
State.set("TapeCard", "") -- "TAPE 1|HER EVENING" while the VHS title card shows
State.set("HuntWarningUntil", 0) -- server time; clocks tick backwards until then
State.set("Hunting", false)
State.set("HuntTarget", "") -- display name of the player she is hunting (the TV shows it)
-- "RunDir" (Vector3, unset = off): the no-look-back run is on, run this way

return State
