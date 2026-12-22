--!strict
local RecordFiles = require "./record-files"

export type Store = {
	list: (root: string) -> { string },
	read: (path: string) -> string?,
	create: (path: string, bytes: string) -> (boolean, string),
}

export type Host = { fs: RecordFiles.FileSystem }

local function memory(seed: { [string]: string }?): Store
	local held: { [string]: string } = if seed then table.clone(seed) else {}
	return {
		list = function(root: string): { string }
			local paths: { string } = {}
			for path in held do
				if RecordFiles.under(root, path) then
					table.insert(paths, path)
				end
			end
			table.sort(paths)
			return paths
		end,
		read = function(path: string): string?
			return held[path]
		end,
		create = function(path: string, bytes: string): (boolean, string)
			if held[path] ~= nil then
				return false, "an immutable record already exists at " .. path
			end
			held[path] = bytes
			return true, ""
		end,
	}
end

local function files(host: Host): Store
	local records = RecordFiles.open(host.fs, "permission store")
	return {
		list = records.list,
		read = records.read,
		create = function(path: string, bytes: string): (boolean, string)
			local outcome, reason = records.create(path, bytes)
			return outcome == "created", reason
		end,
	}
end

return table.freeze { memory = memory, files = files }
