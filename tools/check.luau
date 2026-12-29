--!strict

local fs = require "@std/fs"
local process = require "@std/process"
local Checks = require "@verify/src/checks"
local TypePolicy = require "@verify/src/lute/type-policy"
local Cli = require "./lib/check-cli"
local Policy = require "./checks-policy"

local function comments(): { string }
	return Checks.comments {
		roots = { "bench", "examples", "src", "tests", "tools" },
		files = { "pkg.luau", "pkg.lock.luau", ".config.luau", "lint.config.luau" },
		configFiles = { ".styluaignore", "rokit.toml", "stylua.toml" },
		allowed = { "^%-%-![A-Za-z]+", "^%-%-# selene" },
		lineDirectives = true,
		write = Cli.writeRequested(3),
	}
end

local function provenance(): { string }
	return Checks.provenance {
		forbiddenPaths = {
			"vendor",
			"third_party",
			"third-party",
			"node_modules",
			"Packages",
			"DevPackages",
			"bench/frameworks",
		},
		license = "LICENSE",
		licensePrefix = "MIT License\n",
		licenseFragments = {
			"Copyright (c) 2026 voidmeld",
			"Permission is hereby granted, free of charge, to any person obtaining a copy",
		},
		lock = "pkg.lock.luau",
		dependencyCommand = { "lute", "pkg", "install", "--locked" },
		root = ".",
		skip = { ".git/", "build/", "bench/results/", ".lute/", ".lpm/" },
		suffixes = { ".luau", ".lua", ".md", ".toml", ".json", ".yml", ".yaml", ".sh", ".py" },
		descriptors = {
			"manifest.json",
			"package.json",
			"package-lock.json",
			"wally.toml",
			"wally.lock",
			"rotriever.toml",
		},
		noticeNames = { "LICENSE", "LICENCE", "LICENSE.md", "LICENCE.md", "COPYING", "NOTICE", "NOTICE.md" },
		expectedNotices = { LICENSE = "Generate's MIT license grant" },
		scriptExceptions = {},
		forbiddenSuffixes = { ".py" },
		justifiedSuffixes = { ".sh" },
	}
end

local LOCK = "pkg.lock.luau"
local function typePolicy(): { string }
	local findings = table.clone(Checks.noAny { untracked = true, exclude = { [LOCK] = true } })
	for _, line in TypePolicy.casts(fs.readFileToString(LOCK)) do
		table.insert(findings, ("%s:%d: type casts are forbidden"):format(LOCK, line))
	end
	for index, finding in findings do
		findings[index] = string.gsub(finding, "type casts are forbidden$", "%0; fix the contract or narrow the value")
	end
	return findings
end

local load: (string) -> unknown = require
local packages: { { prefix: string, entry: string, load: () -> unknown } } = {}
for _, prefix in { "Generate", "Roblox", "Image", "Audio", "Mesh", "Blender", "Studio" } do
	local folder = "src/" .. if prefix == "Generate" then "core" else string.lower(prefix)
	table.insert(packages, {
		prefix = prefix,
		entry = folder .. "/init.luau",
		load = function() return load("../" .. folder) end,
	})
end

local API = { "docs/api.md", "docs/roblox-api.md" }
local function publicSurface(): { string }
	local findings = table.clone(Checks.publicSurface {
		docs = API,
		packages = packages,
		recursive = true,
		codeReferences = true,
		includeTypes = true,
	})
	local docs = fs.readFileToString(API[1]) .. "\n" .. fs.readFileToString(API[2])
	for _, package in packages do
		for name in string.gmatch(fs.readFileToString(package.entry), "export%s+type%s+([%w_]+)") do
			local qualified = package.prefix .. "." .. name
			if string.find(docs, "`" .. qualified .. "`", 1, true) == nil then
				table.insert(findings, qualified .. " is an exported type but undocumented")
			end
		end
	end
	table.sort(findings)
	return findings
end

local checks: { [string]: () -> { string } } = {
	["clean-clone"] = function()
		return Checks.cleanClone {
			prefix = "generate-clean-clone",
			command = { "lute", "run", "tools/gate.luau", "--tier", "fast" },
			requiredPaths = { "pkg.lock.luau" },
		}
	end,
	["code-comments"] = comments,
	leakage = function()
		return Checks.leakage {
			untracked = true,
			suffixes = { ".luau", ".lua", ".md", ".json", ".toml", ".txt", ".yml", ".yaml" },
			exclude = { [Policy.selfPath] = true, LICENSE = true },
			rules = Policy.leakage,
		}
	end,
	["no-any"] = typePolicy,
	provenance = provenance,
	["public-surface"] = publicSurface,
	["spec-style"] = function() return Checks.specStyle { untracked = true } end,
}

local name = process.args[2] or ""
local check = checks[name] or error(("tools/check.luau has no check named %q"):format(name), 0)
Cli.finish("check-" .. name, check())
