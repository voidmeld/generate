--!strict

export type Evaluate = (string, string, (string) -> unknown) -> unknown

local function loader(files: { [string]: string }, sourceRoot: string, evaluate: Evaluate): (string) -> unknown
	local cache: { [string]: unknown } = {}
	local loading: { [string]: boolean } = {}
	local function modulePath(path: string): string
		for _, candidate in { path .. ".luau", path .. "/init.luau" } do
			if files[candidate] ~= nil then
				return candidate
			end
		end
		error("snapshot source absent: " .. path .. ".luau or " .. path .. "/init.luau", 0)
	end
	local function load(sourcePath: string): unknown
		if cache[sourcePath] ~= nil then
			return cache[sourcePath]
		end
		local bytes = assert(files[sourcePath], "snapshot source absent: " .. sourcePath)
		assert(not loading[sourcePath], "cyclic snapshot import: " .. sourcePath)
		local function import(alias: string): unknown
			local rooted = alias:match "^@root/(.+)$"
			if rooted then
				return load(modulePath(sourceRoot .. rooted))
			end
			local self = alias:match "^@self/(.+)$"
			assert(self or alias:sub(1, 1) == ".", "snapshot import refused: " .. alias)
			local init = sourcePath:match "/init%.luau$" ~= nil
			local base = sourcePath:gsub("%.luau$", "")
			if init or not self then
				base = base:match "^(.*)/[^/]+$" or ""
			end
			if init and not self then
				base = base:match "^(.*)/[^/]+$" or ""
			end
			local parts = if base == "" then {} else base:split "/"
			for _, part in (self or alias):split "/" do
				if part == ".." then
					table.remove(parts)
				elseif part ~= "." then
					table.insert(parts, part)
				end
			end
			return load(modulePath(table.concat(parts, "/")))
		end
		loading[sourcePath] = true
		local ok, result = pcall(evaluate, bytes, sourcePath, import)
		loading[sourcePath] = nil
		if not ok then
			error(result, 0)
		end
		cache[sourcePath] = result
		return result
	end
	return load
end
return { loader = loader }
