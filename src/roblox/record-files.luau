--!strict

export type FileHandle = { fd: number, err: number }
export type FileSystem = {
	read exists: (path: string) -> boolean,
	read listDirectory: (path: string) -> { read [number]: { read name: string, read type: string } },
	read readFileToString: (path: string) -> string,
	read open: (path: string, mode: "x") -> FileHandle,
	read write: (file: FileHandle, contents: string) -> (),
	read close: (file: FileHandle) -> (),
	read link: (from: string, to: string) -> (),
	read remove: (path: string) -> (),
}
export type Outcome = "created" | "exists" | "failed"
export type Files = {
	list: (root: string) -> { string },
	read: (path: string) -> string?,
	create: (path: string, bytes: string) -> (Outcome, string),
}

local CALLS: { string } = { "exists", "listDirectory", "readFileToString", "open", "write", "close", "link", "remove" }
local MAX_PENDING = 100
local PENDING = "%.%d+%.tmp$"

local function under(root: string, path: string): boolean
	local prefix = root .. "/"
	return string.sub(path, 1, #prefix) == prefix and string.find(path, "/", #prefix + 1, true) == nil
end

local function complete(fs: unknown): boolean
	if type(fs) ~= "table" then
		return false
	end
	local held: { [unknown]: unknown } = {}
	for name, call in fs do
		held[name] = call
	end
	for _, name in CALLS do
		if type(held[name]) ~= "function" then
			return false
		end
	end
	return true
end

local function place(fs: FileSystem, path: string, bytes: string): (boolean, string)
	local problem = ""
	for attempt = 1, MAX_PENDING do
		local pending = ("%s.%d.tmp"):format(path, attempt)
		local opened, file = pcall(fs.open, pending, "x")
		if not opened then
			problem = tostring(file)
			continue
		end
		local done, reason = pcall(fs.write, file, bytes)
		local closed, unclosed = pcall(fs.close, file)
		if done and not closed then
			done, reason = false, unclosed
		end
		if done then
			done, reason = pcall(fs.link, pending, path)
		end
		pcall(fs.remove, pending)
		return done, tostring(reason)
	end
	return false, problem
end

local function open(fs: FileSystem, owner: string): Files
	if not complete(fs) then
		error(
			("Generate %s requires fs, the file system module of the runtime, such as @std/fs in Lute; "):format(owner)
				.. "it replaces the functions list, read, write and create",
			3
		)
	end
	return {
		list = function(root: string): { string }
			if not fs.exists(root) then
				error(("the record directory %s does not exist; create it once, in durable storage"):format(root), 0)
			end
			local paths: { string } = {}
			for _, entry in fs.listDirectory(root) do
				if entry.type ~= "dir" and string.find(entry.name, PENDING) == nil then
					table.insert(paths, root .. "/" .. entry.name)
				end
			end
			table.sort(paths)
			return paths
		end,
		read = function(path: string): string?
			return if fs.exists(path) then fs.readFileToString(path) else nil
		end,
		create = function(path: string, bytes: string): (Outcome, string)
			local placed, problem = place(fs, path, bytes)
			if not placed then
				if fs.exists(path) then
					return "exists", "an immutable record already exists at " .. path
				end
				return "failed", ("the record %s could not be written: %s"):format(path, problem)
			end
			local readable, stored = pcall(fs.readFileToString, path)
			if not readable or stored ~= bytes then
				return "failed", "the record did not read back as written: " .. path
			end
			return "created", ""
		end,
	}
end

return table.freeze { open = open, under = under }
