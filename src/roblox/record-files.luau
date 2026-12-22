--!strict

export type Host = {
	list: (root: string) -> { string },
	read: (path: string) -> string?,
	create: (path: string, bytes: string) -> boolean,
}
export type Outcome = "created" | "exists" | "failed"
export type Files = {
	list: (root: string) -> { string },
	read: (path: string) -> string?,
	create: (path: string, bytes: string) -> (Outcome, string),
}

local function under(root: string, path: string): boolean
	local prefix = root .. "/"
	return string.sub(path, 1, #prefix) == prefix and string.find(path, "/", #prefix + 1, true) == nil
end

local function open(host: Host, owner: string): Files
	if
		type(host) ~= "table"
		or type(host.list) ~= "function"
		or type(host.read) ~= "function"
		or type(host.create) ~= "function"
	then
		error(
			("Generate %s requires list, read and create; create makes a file only when none exists"):format(owner),
			3
		)
	end
	local exclusive = false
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
					error(("Generate %s cannot place %q under %s"):format(owner, tostring(name), root), 2)
				end
			end
			table.sort(paths)
			return paths
		end,
		read = host.read,
		create = function(path: string, bytes: string): (Outcome, string)
			local called, made = pcall(host.create, path, bytes)
			if not called then
				return "failed", "the record could not be written: " .. tostring(made)
			end
			if made == false then
				return "exists", "an immutable record already exists at " .. path
			end
			if made ~= true then
				return "failed", "the host create must return true or false; remove " .. path .. " after you correct it"
			end
			if not exclusive then
				local again, second = pcall(host.create, path, bytes)
				if not again or second ~= false then
					return "failed",
						("the host create made %s twice; it must return false when the file exists; "):format(path)
							.. "remove that file after you correct it"
				end
				exclusive = true
			end
			local readable, stored = pcall(host.read, path)
			if not readable or stored ~= bytes then
				return "failed", "the record did not read back as written: " .. path
			end
			return "created", ""
		end,
	}
end

return table.freeze { open = open, under = under }
