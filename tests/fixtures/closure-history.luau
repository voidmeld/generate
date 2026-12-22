--!strict

export type Case = { path: string, source: string, before: string, now: string, change: string? }

local ADDRESSES: { [string]: string } = {
	A = "rbxassetid:" .. "//",
	W = "https://www.example.com/asset/?",
	T = "rbxthumb:" .. "//type=Asset&",
}
local LINES: { { string } } = {
	{ "a.luau", "local MESH_ID = %s" },
	{ "a.luau", 'props["soundId"] = %s' },
	{ "a.luau", "local textureId: string? = %s" },
	{ "a.luau", "print(%s)" },
	{ "a.json", '{ "assetId": %s }' },
	{ "a.json", '{ "note": %s }' },
}
local VALUES: { { string } } = {
	{ "111", "111 111 111 - 111 -" },
	{ '"111"', "111 111 111 - 111 -" },
	{ "0", "- - - - - -" },
	{ '""', "- - - - - -" },
	{ "nil", "- - - - - -" },
	{ "other", "- - - - - -", "- - - - ? -", "a value that is no ID is reported in a field that names one" },
	{ '"sign"', "- - - - - -", "? ? ? - ? -", "a value that is no ID is reported in a field that names one" },
	{ '"{A}111"', "111 111 111 111 111 111" },
	{ '"{W}id=111"', "111 111 111 111 111 111" },
	{ '"{T}id=111&w=150&h=150"', "111 111 111 111 111 111" },
	{ '"{A}111,{A}222"', "111+222 111+222 111+222 111+222 111+222 111+222" },
	{ '"{W}id=111,{W}id=222"', "111+222 111+222 111+222 111+222 111+222 111+222" },
	{ '"{W}id=111;{A}222|{T}id=333&w=150"', "111+222+333 111+222+333 111+222+333 111+222+333 111+222+333 111+222+333" },
	{ '"rbxasset://textures/sign.png"', "- - - - - -" },
	{ '"asset:town.sign"', "town.sign town.sign town.sign town.sign town.sign town.sign" },
	{ "99999999999999999999", "! ! ! - ! -" },
	{
		'"111;222"',
		"111 111 111 - 111 -",
		"? ? ? - ? -",
		"a value that is no ID is reported in a field that names one",
	},
	{ '"222 "', "222 222 222 - 222 -", "? ? ? - ? -", "a value that is no ID is reported in a field that names one" },
	{
		'"111_222"',
		"111222 111222 111222 - 111 -",
		"? ? ? - ? -",
		"a value that is no ID is reported in a field that names one",
	},
	{ '"111abc"', "- - - - - -", "? ? ? - ? -", "a value that is no ID is reported in a field that names one" },
	{ "111.5", "- - - - - -", "? ? ? - ? -", "a value that is no ID is reported in a field that names one" },
	{ "1.40693E+14", "- - - - - -", "? ? ? - ? -", "a value that is no ID is reported in a field that names one" },
	{ "0x6F", "- - - - - -", "? ? ? - ? -", "a value that is no ID is reported in a field that names one" },
	{ "-111", "- - - - - -", "? ? ? - ? -", "a value that is no ID is reported in a field that names one" },
	{ "[111, 222]", "- - - - - -", "- - - - 111+222 -", "a list of whole numbers is read" },
	{ "{ 111, 222 }", "- - - - - -", "111+222 111+222 111+222 - 111+222 -", "a list of whole numbers is read" },
	{ "111 + 5", "111 111 111 - 111 -", "? ? ? - 111 -", "an expression with a number is reported" },
	{ '"111" .. suffix', "111 111 111 - 111 -", "? ? ? - 111 -", "an expression with a number is reported" },
	{ "given or 222", "- - - - - -", "? ? ? - ? -", "an expression with a number is reported" },
	{ "if big then 111 else 222", "- - - - - -", "? ? ? - ? -", "an expression with a number is reported" },
	{ 'tonumber("111")', "- - - - - -", "? ? ? - ? -", "an expression with a number is reported" },
	{ "[[111]]", "- - - - - -", "111 111 111 - 111 -", "more spellings of a field are read" },
	{ '"{A}111abc"', "111 111 111 111 111 111", "? ? ? ? ? ?", "a partial or listed address is reported" },
	{
		'"{A}111,222"',
		"111 111 111 111 111 111",
		"111+? 111+? 111+? 111+? 111+? 111+?",
		"a partial or listed address is reported",
	},
	{ '"{A}111" .. suffix', "111 111 111 111 111 111", "? ? ? ? 111 111", "a partial or listed address is reported" },
	{ '"{A}" .. id', "? ? ? ? ? ?" },
	{ '"{W}version=2&id=111"', "- - - - - -", "111 111 111 111 111 111", "an ID is found anywhere in a web address" },
	{
		'"asset:town.sign:lit"',
		"- - - - - -",
		"town.sign:lit town.sign:lit town.sign:lit town.sign:lit town.sign:lit town.sign:lit",
		"a semantic ID may hold a colon, and an assembled one is reported",
	},
	{
		'"asset:town/sign"',
		"- - - - - -",
		"? ? ? ? ? ?",
		"a semantic ID may hold a colon, and an assembled one is reported",
	},
	{
		'"asset:town." .. name',
		"town. town. town. town. town. town.",
		"? ? ? ? town. town.",
		"a semantic ID may hold a colon, and an assembled one is reported",
	},
}
local FILES: { { string } } = {
	{ "a.csv", "name,Asset ID\nsign,111\nbell,1.40693E+14", "skipped", "111+?", "more text formats are read" },
	{ "a.csv", "\nsep=;\n# export\nname;AssetId\nsign;111", "skipped", "111", "more text formats are read" },
	{ "a.csv", "title\nname,AssetId\nsign,111", "skipped", "?", "more text formats are read" },
	{ "a.tsv", "name	MeshId\nsign	111", "skipped", "111", "more text formats are read" },
	{
		"a.yaml",
		"'soundId': 111\nmeshId: 222\nicon: { map: asset:town.sign}",
		"skipped",
		"111+222+town.sign",
		"more text formats are read",
	},
	{ "a.toml", 'mesh-id = 111\n"soundId" = "222"', "skipped", "111+222", "more text formats are read" },
	{ "a.txt", "assetId: 111.", "skipped", "111", "more text formats are read" },
	{ "a.md", "assetId: 111", "skipped" },
	{ "a.json", '{ "payload": "{\\"assetId\\":111}" }', "-", "111", "more spellings of a field are read" },
	{ "a.json", '{ "icon": "rbxassetid:\\/\\/111" }', "-", "111", "an ID is found anywhere in a web address" },
	{ "a.luau", "Service:LoadAsset(111)", "111" },
	{ "a.luau", 'Service:LoadAsset("111")', "-", "111", "more calls are read or reported" },
	{ "a.luau", "Service:LoadAsset(111, 2)", "-", "?", "more calls are read or reported" },
	{ "a.luau", "return `{Service:LoadAsset(111)}`", "-", "111", "more calls are read or reported" },
	{ "a.luau", 'sign:SetAttribute("AssetId", 111)', "-", "111", "more spellings of a field are read" },
	{ "a.luau", "local MESH_ID, SOUND_ID = 111, 222", "111", "111+222", "more spellings of a field are read" },
	{ "a.luau", "local textureIds = { 111, 222 }", "-", "111+222", "a list of whole numbers is read" },
	{ "a.luau", 'local note = "a\\z\n  -- b" sign.MeshId = 111', "-", "111", "more spellings of a field are read" },
	{ "a.rbxmx", '<int64 name="AssetId">111</int64>', "-", "111", "properties and scripts of an XML model are read" },
	{
		"a.rbxmx",
		'<string name="Icon">asset:town.sign</string>',
		"-",
		"town.sign",
		"properties and scripts of an XML model are read",
	},
	{
		"a.rbxmx",
		'<string name="Data">{&quot;assetId&quot;:111}</string>',
		"-",
		"111",
		"properties and scripts of an XML model are read",
	},
	{
		"a.rbxmx",
		'<ProtectedString name="Source"><![CDATA[S:LoadAsset(111) -- MeshId = 222]]></ProtectedString>',
		"222",
		"111",
		"properties and scripts of an XML model are read",
	},
}

local function spell(text: string): string
	return (string.gsub(text, "{(%u)}", ADDRESSES))
end

local function cases(): { Case }
	local out: { Case } = {}
	for _, row in VALUES do
		local before, now = string.split(row[2], " "), string.split(row[3] or row[2], " ")
		for index, line in LINES do
			local source = string.gsub(line[2], "%%s", function(): string
				return spell(row[1])
			end)
			table.insert(out, {
				path = line[1],
				source = source,
				before = before[index],
				now = now[index],
				change = row[4],
			})
		end
	end
	for _, row in FILES do
		table.insert(out, {
			path = row[1],
			source = spell(row[2]),
			before = row[3],
			now = row[4] or row[3],
			change = row[5],
		})
	end
	return out
end

return table.freeze { release = "0.16.0", cases = cases }
