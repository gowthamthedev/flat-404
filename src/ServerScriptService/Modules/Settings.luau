-- Settings: options each player picks for themselves (for now only "Reduce flashes").
-- Every setting is a player attribute that client scripts read, e.g.
--   player:GetAttribute("ReduceFlashes") == true
-- The client asks for a change with the SetSetting remote (HUD toggle); the server checks the
-- name and type, sets the attribute and keeps it in a DataStore, so it is still set the next
-- time they play. Names and defaults: Config.Settings.Defaults.
-- In Studio the DataStore only works with Game Settings > Security > "Enable Studio Access to
-- API Services"; without it the setting still works, it just isn't remembered.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local State = require(script.Parent:WaitForChild("State"))

local Settings = {}

local store: DataStore? = nil
local dirty: { [Player]: boolean } = {} -- changed since the last save
local lastChange: { [Player]: number } = {}
local warned = false

local function key(player: Player): string
	return "u_" .. player.UserId
end

local function warnOnce(what: string, err: any)
	if not warned then
		warned = true
		warn("Settings: could not " .. what .. " player settings (" .. tostring(err) .. "). They work, but are not remembered.")
	end
end

local function load(player: Player)
	for name, default in Config.Settings.Defaults do
		if player:GetAttribute(name) == nil then
			player:SetAttribute(name, default)
		end
	end
	if not store then
		return
	end
	local ok, data = pcall(function()
		return (store :: DataStore):GetAsync(key(player))
	end)
	if not ok then
		warnOnce("load", data)
		return
	end
	-- skip if they already changed something while it was loading, or left
	if type(data) ~= "table" or dirty[player] or not player.Parent then
		return
	end
	for name, default in Config.Settings.Defaults do
		if typeof(data[name]) == typeof(default) then
			player:SetAttribute(name, data[name])
		end
	end
end

local function save(player: Player)
	if not store or not dirty[player] then
		return
	end
	dirty[player] = nil
	local data = {}
	for name in Config.Settings.Defaults do
		data[name] = player:GetAttribute(name)
	end
	local ok, err = pcall(function()
		(store :: DataStore):SetAsync(key(player), data)
	end)
	if not ok then
		warnOnce("save", err)
	end
end

function Settings.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.Settings.DataStoreName)
	end)
	if ok then
		store = result
	else
		warnOnce("open the DataStore for", result)
	end

	State.Remotes.SetSetting.OnServerEvent:Connect(function(player, name, value)
		-- only known settings, only the right type, not too often
		if typeof(name) ~= "string" then
			return
		end
		local default = Config.Settings.Defaults[name]
		if default == nil or typeof(value) ~= typeof(default) then
			return
		end
		local now = os.clock()
		if now - (lastChange[player] or 0) < Config.Settings.MinChangeSeconds then
			return
		end
		lastChange[player] = now
		player:SetAttribute(name, value)
		dirty[player] = true
	end)

	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		save(player)
		dirty[player] = nil
		lastChange[player] = nil
	end)
	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			save(player)
		end
	end)
end

return Settings
