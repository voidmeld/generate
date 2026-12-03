--!strict

return {
	package = {
		name = "voidmeld/generate",
		version = "0.1.1",
		files = {
			"src/**",
			"docs/**",
			"/.agents/skills/generate/**",
			"/README.md",
			"/CHANGELOG.md",
			"/LICENSE",
			"/PROVENANCE.md",
		},
		metadata = {
			description = "Deterministic asset records, image preparation and Roblox delivery for Luau.",
			license = "MIT",
			repository = "https://github.com/voidmeld/generate",
			exports = {
				Generate = "src/core",
				Image = "src/image",
				Roblox = "src/roblox",
			},
		},
		dependencies = {},
		dev_dependencies = {
			verify = {
				sourceKind = "github",
				source = "https://github.com/voidmeld/verify",
				rev = "0c1393c225860bd8537bfcc152de8a6b2017c61a",
			},
		},
	},
}
