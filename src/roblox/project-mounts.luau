--!strict
local Wire = require "./wire"
local function mountOf(value: unknown): (string?, boolean)
	if type(value) == "string" then
		return value, false
	end
	local path = Wire.field(value, "optional")
	return if type(path) == "string" then path else nil, true
end

local function collectMounts(value: unknown, out: { string }, optional: { [string]: boolean }?)
	if type(value) ~= "table" then
		return
	end
	for key, child in value do
		if key ~= "$path" then
			collectMounts(child, out, optional)
			continue
		end
		local path, mayBeAbsent = mountOf(child)
		if path ~= nil then
			table.insert(out, path)
			if optional ~= nil then
				optional[path] = mayBeAbsent and optional[path] ~= false
			end
		end
	end
end

local function projectMounts(project: unknown, out: { string }, optional: { [string]: boolean }?)
	local tree = Wire.field(project, "tree")
	local ignores = Wire.field(project, "globIgnorePaths")
	local excludesRoot, includesChildren = false, false
	if type(ignores) == "table" then
		for key, pattern in ignores do
			if key == 1 then
				excludesRoot = pattern == "*"
			end
			if key == 2 then
				includesChildren = pattern == "!*/*"
			end
		end
	end
	if type(tree) == "table" and excludesRoot and includesChildren and Wire.field(tree, "$path") == "." then
		for key, child in tree do
			if key ~= "$path" then
				collectMounts(child, out, optional)
			end
		end
		return
	end
	collectMounts(tree, out, optional)
end
local function reachable(
	projectPath: string,
	project: unknown,
	files: { [string]: string },
	directories: { [string]: boolean }?,
	excluded: (string) -> boolean
): ({ string }, { string })
	local paths: { string } = { projectPath }
	local diagnostics: { string } = {}
	local seen: { [string]: boolean } = { [projectPath] = true }
	local mounts: { string } = {}
	local optional: { [string]: boolean } = {}
	projectMounts(project, mounts, optional)
	table.sort(mounts)
	local function include(path: string)
		if not seen[path] and not excluded(path) then
			seen[path] = true
			table.insert(paths, path)
		end
	end
	for _, mount in mounts do
		if files[mount] ~= nil then
			include(mount)
			continue
		end
		local found = directories ~= nil and directories[mount] == true
		local prefix = mount .. "/"
		for path in files do
			if string.sub(path, 1, #prefix) == prefix then
				found = true
				include(path)
			end
		end
		local missing = ("missing project mount: %s"):format(mount)
		if not found and not optional[mount] and table.find(diagnostics, missing) == nil then
			table.insert(diagnostics, missing)
		end
	end
	table.sort(paths)
	table.sort(diagnostics)
	return paths, diagnostics
end

local function productPaths(paths: { string }, project: string, binding: string): { string }
	local result: { string } = {}
	for _, path in paths do
		if path ~= project and path ~= binding then
			table.insert(result, path)
		end
	end
	table.sort(result)
	return result
end

local function replaceMount(node: unknown, path: string, replacement: string): (unknown, number)
	if type(node) ~= "table" then
		return node, 0
	end
	local count = 0
	local result: { [unknown]: unknown } = {}
	for key, child in node do
		if key == "$path" and mountOf(child) == path then
			result[key] = if type(child) == "table" then { optional = replacement } else replacement
			count += 1
		else
			local nested, changed = replaceMount(child, path, replacement)
			result[key] = nested
			count += changed
		end
	end
	return result, count
end

return { mounts = projectMounts, reachable = reachable, productPaths = productPaths, replaceMount = replaceMount }
