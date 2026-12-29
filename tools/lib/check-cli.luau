--!strict

local process = require "@std/process"

local function finish(name: string, findings: { string })
	for _, finding in findings do
		print(finding)
	end
	if #findings > 0 then process.exit(1) end
	print(name .. ": ok")
end

local function writeRequested(first: number): boolean
	for index = first, #process.args do
		assert(process.args[index] == "--write", "expected no arguments or --write")
	end
	return #process.args >= first
end

return { finish = finish, writeRequested = writeRequested }
