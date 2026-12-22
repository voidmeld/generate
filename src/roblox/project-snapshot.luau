--!strict
local Mounts = require "./project-mounts"

export type Files = {
	files: { [string]: string },
	directories: { [string]: boolean },
	diagnostics: { string }?,
}
export type Memo = { read: { [string]: string | false }, mounted: { [string]: Files } }
type Entry = { read name: string, read type: string }
export type Host = {
	read: (string) -> string?,
	exists: (string) -> boolean,
	list: (string) -> { Entry },
	decode: (string) -> unknown,
}

local function resolve(from: string, path: string): string?
	local parts: { string } = {}
	for _, part in string.split((string.match(from, "^(.*)/[^/]*$") or "") .. "/" .. path, "/") do
		if part == ".." then
			if #parts == 0 then
				return nil
			end
			table.remove(parts)
		elseif part ~= "" and part ~= "." then
			table.insert(parts, part)
		end
	end
	return table.concat(parts, "/")
end

local function capture(project: string, extra: { string }, root: string?, host: Host, memo: Memo?): Files
	local result: Files = { files = {}, directories = {} }
	local diagnostics: { string } = {}
	result.diagnostics = diagnostics
	local prefix = (root or "") .. "\0"
	local function read(path: string): string?
		if not memo then
			return host.read(path)
		end
		local key = prefix .. path
		local held = memo.read[key]
		if held == nil then
			local value = host.read(path)
			memo.read[key] = value or false
			return value
		end
		return if held == false then nil else held
	end
	local function addFile(path: string, target: Files)
		target.files[path] = assert(read(path), "project closure source is unreadable: " .. path)
	end
	local function collect(path: string, target: Files, unread: { string })
		local absolute = if root and root ~= "" then root .. "/" .. path else path
		if not host.exists(absolute) then
			return
		end
		local listed, entries = pcall(host.list, absolute)
		if not listed then
			addFile(path, target)
			return
		end
		target.directories[path] = true
		for _, entry in entries do
			local child = path .. "/" .. entry.name
			if entry.type == "dir" then
				collect(child, target, unread)
			elseif entry.type == "file" then
				addFile(child, target)
			else
				table.insert(unread, ("%s is a %s and was not read"):format(child, entry.type))
			end
		end
	end
	for _, path in extra do
		result.files[path] = read(path)
	end
	local manifest = read(project)
	result.files[project] = manifest
	if not manifest then
		table.insert(diagnostics, "the project is absent: " .. project)
		return result
	end
	local paths: { string } = {}
	local optional: { [string]: boolean } = {}
	local function mounts(from: string, bytes: string)
		local ok, value = pcall(host.decode, bytes)
		if not ok then
			table.insert(diagnostics, ("the project %s does not decode: %s"):format(from, tostring(value)))
			return
		end
		if from == project then
			Mounts.mounts(value, paths, optional)
			return
		end
		local nested: { string } = {}
		local nestedOptional: { [string]: boolean } = {}
		Mounts.mounts(value, nested, nestedOptional)
		table.sort(nested)
		for _, mount in nested do
			local path = resolve(from, mount)
			if path == nil then
				table.insert(diagnostics, ("the project %s mounts %s outside the checkout"):format(from, mount))
			elseif result.files[path] == nil and not result.directories[path] then
				table.insert(paths, path)
				optional[path] = nestedOptional[mount] and optional[path] ~= false
			end
		end
	end
	mounts(project, manifest)
	local seen: { [string]: boolean } = {}
	local absent: { string } = {}
	local index = 1
	while index <= #paths do
		local mount = paths[index]
		index += 1
		if seen[mount] then
			continue
		end
		seen[mount] = true
		local key = prefix .. mount
		local held = if memo then memo.mounted[key] else nil
		local mounted: Files = held or { files = {}, directories = {} }
		if not held then
			local unread: { string } = {}
			collect(mount, mounted, unread)
			mounted.diagnostics = unread
			if memo then
				memo.mounted[key] = mounted
			end
		end
		local nested: { string } = {}
		local found = false
		for path, bytes in mounted.files do
			found = true
			result.files[path] = bytes
			local name = string.match(path, "[^/]+$")
			if
				path ~= project
				and (name == "default.project.json" or (path == mount and string.find(path, "%.project%.json$")))
			then
				table.insert(nested, path)
			end
		end
		for path in mounted.directories do
			found = true
			result.directories[path] = true
		end
		for _, diagnostic in mounted.diagnostics or {} do
			table.insert(diagnostics, diagnostic)
		end
		if not found then
			table.insert(absent, mount)
		end
		table.sort(nested)
		for _, path in nested do
			mounts(path, result.files[path])
		end
	end
	for _, mount in absent do
		if not optional[mount] then
			table.insert(diagnostics, "missing project mount: " .. mount)
		end
	end
	table.sort(diagnostics)
	return result
end

local function digest(
	files: { [string]: string },
	directories: { [string]: boolean },
	bindings: { string },
	hash: (string) -> string,
	hashes: { [string]: string }?
): string
	local lines: { string } = {}
	for path, bytes in files do
		local held = if hashes then hashes[bytes] else nil
		local fingerprint = held or hash(bytes)
		if hashes then
			hashes[bytes] = fingerprint
		end
		table.insert(lines, "file\0" .. path .. "\0" .. fingerprint)
	end
	for path in directories do
		table.insert(lines, "directory\0" .. path)
	end
	table.sort(lines)
	for _, value in bindings do
		table.insert(lines, value)
	end
	return hash(table.concat(lines, "\n"))
end

return { capture = capture, digest = digest }
