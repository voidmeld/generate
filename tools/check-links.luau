--!strict

local fs = require "@std/fs"
local Destination = require "@verify/src/checks/markdown-destination"
local Repository = require "@verify/src/checks/repository"

local cache: { [string]: { [string]: boolean } } = {}

local function check(source: string, target: string)
	local ok, problem = pcall(Destination.check, source, target, cache, fs.exists)
	if not ok then error("generate links: " .. string.gsub(tostring(problem), "^[^\n]-:%d+: ", ""), 0) end
end

for _, path in Repository.selected { untracked = true, suffixes = { ".md" } } do
	local fenced = false
	for line in string.gmatch(fs.readFileToString(path) .. "\n", "([^\r\n]*)\r?\n") do
		if string.match(line, "^%s*```") or string.match(line, "^%s*~~~") then
			fenced = not fenced
		elseif not fenced then
			for target in string.gmatch(line, "%b[]%(([^%)]+)%)") do
				check(path, target)
			end
			local reference = string.match(line, "^%s*%[[^]]+%]:%s*(%S+)")
			if reference ~= nil then check(path, reference) end
		end
	end
end
print "links: tracked Markdown relative links and anchors resolve"
