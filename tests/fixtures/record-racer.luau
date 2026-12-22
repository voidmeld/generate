--!strict

local fs = require "@std/fs"
local process = require "@std/process"
local task = require "@std/task"
local Roblox = require "../../src/roblox"

local root, name, rounds = process.args[2], process.args[3], tonumber(process.args[4])
local store = Roblox.permissionStore.files { fs = fs }
fs.writeStringToFile(("%s/%s.ready"):format(root, name), "")
for _ = 1, 30000 do
	if fs.exists(root .. "/start") then
		break
	end
	task.wait(0.001)
end
local won: { string } = {}
for round = 1, assert(rounds) do
	local created, reason = store.create(("%s/%d.json"):format(root, round), name)
	if created then
		table.insert(won, tostring(round))
	else
		assert(string.find(reason, "already exists", 1, true), reason)
	end
end
print(table.concat(won, ","))
