--!strict

return function(disk: { [string]: string }, directory: string, step: ((call: string, path: string) -> ())?)
	local opened: { [number]: string } = {}
	local handles = 0
	local enter = step or function() end
	return {
		exists = function(path: string): boolean
			enter("exists", path)
			return path == directory or disk[path] ~= nil
		end,
		listDirectory = function(path: string): { { name: string, type: string } }
			enter("list", path)
			local entries: { { name: string, type: string } } = {}
			local listed: { [string]: boolean } = {}
			for file in disk do
				if string.sub(file, 1, #path + 1) ~= path .. "/" then continue end
				local name, inner = string.match(string.sub(file, #path + 2), "^([^/]+)(.*)$")
				if name ~= nil and not listed[name] then
					listed[name] = true
					table.insert(entries, { name = name, type = if inner == "" then "file" else "dir" })
				end
			end
			return entries
		end,
		readFileToString = function(path: string): string
			enter("read", path)
			return assert(disk[path], "no such file: " .. path)
		end,
		open = function(path: string, _mode: "x"): { fd: number, err: number }
			enter("open", path)
			assert(disk[path] == nil, "file exists: " .. path)
			disk[path] = ""
			handles += 1
			opened[handles] = path
			return { fd = handles, err = 0 }
		end,
		write = function(file: { fd: number, err: number }, contents: string): ()
			local path = assert(opened[file.fd], "the file is closed")
			enter("write", path)
			disk[path] ..= contents
		end,
		close = function(file: { fd: number, err: number }): ()
			assert(opened[file.fd], "the file is closed")
			opened[file.fd] = nil
		end,
		link = function(from: string, to: string): ()
			enter("link", to)
			assert(disk[to] == nil, "file exists: " .. to)
			disk[to] = assert(disk[from], "no such file: " .. from)
		end,
		remove = function(path: string): ()
			enter("remove", path)
			assert(disk[path], "no such file: " .. path)
			disk[path] = nil
		end,
	}
end
