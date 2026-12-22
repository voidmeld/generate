--!strict
local Checks = require "@verify/src/checks"
local Config = require "./checks-config"
local Finish = require "./lib/check-result"
local findings = table.clone(Checks.testManifest(Config.manifest))
if #findings > 0 then
	table.insert(
		findings,
		"Run `lute run tools/check-test-manifest.luau --write` to list the specifications that exist."
	)
end
Finish("check-test-manifest", findings)
