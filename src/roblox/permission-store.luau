--!strict

export type Store = {
	list: (root: string) -> { string },
	read: (path: string) -> string?,
	create: (path: string, bytes: string) -> (boolean, string),
}

export type Host = {
	list: (root: string) -> { string },
	read: (path: string) -> string?,
	write: (path: string, bytes: string) -> (),
}

local function under(root: string, path: string): boolean
	local prefix = root .. "/"
	return string.sub(path, 1, #prefix) == prefix and string.find(path, "/", #prefix + 1, true) == nil
end

local function memory(seed: { [string]: string }?): Store
	local held: { [string]: string } = if seed then table.clone(seed) else {}
	return {
		list = function(root: string): { string }
			local paths: { string } = {}
			for path in held do
				if under(root, path) then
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
	if
		type(host) ~= "table"
		or type(host.list) ~= "function"
		or type(host.read) ~= "function"
		or type(host.write) ~= "function"
	then
		error("Generate permission store requires list, read and write", 2)
	end
	return {
		list = function(root: string): { string }
			local paths: { string } = {}
			local prefix = root .. "/"
			for _, name in host.list(root) do
				if string.sub(name, 1, #prefix) == prefix then
					if under(root, name) then
						table.insert(paths, name)
					end
				elseif string.find(name, "/", 1, true) == nil and name ~= "" then
					table.insert(paths, prefix .. name)
				else
					error(("Generate permission store cannot place %q under %s"):format(tostring(name), root), 2)
				end
			end
			table.sort(paths)
			return paths
		end,
		read = host.read,
		create = function(path: string, bytes: string): (boolean, string)
			local readable, existing = pcall(host.read, path)
			if not readable then
				return false, "the record path could not be read before the write: " .. path
			end
			if existing ~= nil then
				return false, "an immutable record already exists at " .. path
			end
			local written, problem = pcall(host.write, path, bytes)
			if not written then
				return false, "the record could not be written: " .. tostring(problem)
			end
			local reread, stored = pcall(host.read, path)
			if not reread or stored ~= bytes then
				return false, "the record did not read back as written: " .. path
			end
			return true, ""
		end,
	}
end

return table.freeze { memory = memory, files = files }
