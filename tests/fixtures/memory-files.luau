--!strict

local Roblox = require "../../src/roblox"

return function(
	disk: { [string]: string },
	directory: string,
	step: ((call: string, path: string) -> ())?
): Roblox.RecordFileSystem
	local opened: { [number]: string } = {}
	local handles = 0
	local function enter(call: string, path: string)
		if step then
			step(call, path)
		end
	end
	return {
		exists = function(path)
			enter("exists", path)
			return path == directory or disk[path] ~= nil
		end,
		listDirectory = function(path)
			enter("list", path)
			local entries: { { name: string, type: string } } = {}
			local nested: { [string]: boolean } = {}
			for file in disk do
				if string.sub(file, 1, #path + 1) ~= path .. "/" then
					continue
				end
				local name = string.sub(file, #path + 2)
				local inner = string.match(name, "^([^/]+)/")
				if inner == nil then
					table.insert(entries, { name = name, type = "file" })
				elseif not nested[inner] then
					nested[inner] = true
					table.insert(entries, { name = inner, type = "dir" })
				end
			end
			return entries
		end,
		readFileToString = function(path)
			enter("read", path)
			return assert(disk[path], "no such file: " .. path)
		end,
		open = function(path)
			enter("open", path)
			assert(disk[path] == nil, "file exists: " .. path)
			disk[path] = ""
			handles += 1
			opened[handles] = path
			return { fd = handles, err = 0 }
		end,
		write = function(file, contents)
			local path = assert(opened[file.fd], "the file is closed")
			enter("write", path)
			disk[path] ..= contents
		end,
		close = function(file)
			assert(opened[file.fd], "the file is closed")
			opened[file.fd] = nil
		end,
		link = function(from, to)
			enter("link", to)
			assert(disk[to] == nil, "file exists: " .. to)
			disk[to] = assert(disk[from], "no such file: " .. from)
		end,
		remove = function(path)
			enter("remove", path)
			assert(disk[path], "no such file: " .. path)
			disk[path] = nil
		end,
	}
end
