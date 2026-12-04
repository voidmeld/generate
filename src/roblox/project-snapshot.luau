--!strict
local Mounts = require "./project-mounts"

export type Files = { files: { [string]: string }, directories: { [string]: boolean } }
export type Memo = { read: { [string]: string | false }, mounted: { [string]: Files } }
type Entry = { read name: string, read type: string }
export type Host = {
	read: (string) -> string?,
	exists: (string) -> boolean,
	list: (string) -> { Entry },
	decode: (string) -> unknown,
}

local function capture(project: string, extra: { string }, root: string?, host: Host, memo: Memo?): Files
	local result: Files = { files = {}, directories = {} }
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
	local function collect(path: string, target: Files)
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
				collect(child, target)
			elseif entry.type == "file" then
				addFile(child, target)
			end
		end
	end
	for _, path in extra do
		result.files[path] = read(path)
	end
	local manifest = read(project)
	result.files[project] = manifest
	if not manifest then
		return result
	end
	local ok, value = pcall(host.decode, manifest)
	if not ok then
		return result
	end
	local paths = {}
	Mounts.mounts(value, paths)
	for _, mount in paths do
		local key = prefix .. mount
		local held = if memo then memo.mounted[key] else nil
		local mounted: Files = held or { files = {}, directories = {} }
		if not held then
			collect(mount, mounted)
			if memo then
				memo.mounted[key] = mounted
			end
		end
		for path, bytes in mounted.files do
			result.files[path] = bytes
		end
		for path in mounted.directories do
			result.directories[path] = true
		end
	end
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

local function track(read: (string) -> string?)
	local inputs: { [string]: string } = {}
	local function sample(path: string): string?
		local bytes = read(path)
		if bytes ~= nil then
			if inputs[path] ~= nil and inputs[path] ~= bytes then
				return nil
			end
			inputs[path] = bytes
		end
		return bytes
	end
	local function changed(): string?
		for path, bytes in inputs do
			if read(path) ~= bytes then
				return path
			end
		end
		return nil
	end
	return { read = sample, changed = changed }
end

return { capture = capture, digest = digest, track = track }
