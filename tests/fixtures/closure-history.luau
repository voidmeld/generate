--!strict

export type Case = { path: string, source: string, before: string, now: string, change: string? }

local NOT_AN_ID = "a value that is no ID is reported in a field that names one"
local EXPRESSION = "an expression with a number is reported"
local LIST = "a list of whole numbers is read"
local PARTIAL = "a partial or listed address is reported"
local SPELLING = "more spellings of a field are read"
local SEMANTIC = "a semantic ID may hold a colon, and an assembled one is reported"
local ANYWHERE = "an ID is found anywhere in a web address"
local FORMAT = "more text formats are read"
local CALL = "more calls are read or reported"
local XML = "properties and scripts of an XML model are read"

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
	{ "0", "-" },
	{ '""', "-" },
	{ "nil", "-" },
	{ "other", "-", "- - - - ? -", NOT_AN_ID },
	{ '"sign"', "-", "? ? ? - ? -", NOT_AN_ID },
	{ '"{A}111"', "111" },
	{ '"{W}id=111"', "111" },
	{ '"{T}id=111&w=150&h=150"', "111" },
	{ '"{A}111,{A}222"', "111+222" },
	{ '"{W}id=111,{W}id=222"', "111+222" },
	{ '"{W}id=111;{A}222|{T}id=333&w=150"', "111+222+333" },
	{ '"rbxasset://textures/sign.png"', "-" },
	{ '"asset:town.sign"', "town.sign" },
	{ "99999999999999999999", "! ! ! - ! -" },
	{ '"111;222"', "111 111 111 - 111 -", "? ? ? - ? -", NOT_AN_ID },
	{ '"222 "', "222 222 222 - 222 -", "? ? ? - ? -", NOT_AN_ID },
	{ '"111_222"', "111222 111222 111222 - 111 -", "? ? ? - ? -", NOT_AN_ID },
	{ '"111abc"', "-", "? ? ? - ? -", NOT_AN_ID },
	{ "111.5", "-", "? ? ? - ? -", NOT_AN_ID },
	{ "1.40693E+14", "-", "? ? ? - ? -", NOT_AN_ID },
	{ "0x6F", "-", "? ? ? - ? -", NOT_AN_ID },
	{ "-111", "-", "? ? ? - ? -", NOT_AN_ID },
	{ "[111, 222]", "-", "- - - - 111+222 -", LIST },
	{ "{ 111, 222 }", "-", "111+222 111+222 111+222 - 111+222 -", LIST },
	{ "111 + 5", "111 111 111 - 111 -", "? ? ? - 111 -", EXPRESSION },
	{ '"111" .. suffix', "111 111 111 - 111 -", "? ? ? - 111 -", EXPRESSION },
	{ "given or 222", "-", "? ? ? - ? -", EXPRESSION },
	{ "if big then 111 else 222", "-", "? ? ? - ? -", EXPRESSION },
	{ 'tonumber("111")', "-", "? ? ? - ? -", EXPRESSION },
	{ "[[111]]", "-", "111 111 111 - 111 -", SPELLING },
	{ '"{A}111abc"', "111", "?", PARTIAL },
	{ '"{A}111,222"', "111", "111+?", PARTIAL },
	{ '"{A}111" .. suffix', "111", "? ? ? ? 111 111", PARTIAL },
	{ '"{A}" .. id', "?" },
	{ '"{W}version=2&id=111"', "-", "111", ANYWHERE },
	{ '"asset:town.sign:lit"', "-", "town.sign:lit", SEMANTIC },
	{ '"asset:town/sign"', "-", "?", SEMANTIC },
	{ '"asset:town." .. name', "town.", "? ? ? ? town. town.", SEMANTIC },
}
local FILES: { { string } } = {
	{ "a.csv", "name,Asset ID\nsign,111\nbell,1.40693E+14", "skipped", "111+?", FORMAT },
	{ "a.csv", "\nsep=;\n# export\nname;AssetId\nsign;111", "skipped", "111", FORMAT },
	{ "a.csv", "title\nname,AssetId\nsign,111", "skipped", "?", FORMAT },
	{ "a.tsv", "name	MeshId\nsign	111", "skipped", "111", FORMAT },
	{ "a.yaml", "'soundId': 111\nmeshId: 222\nicon: { map: asset:town.sign}", "skipped", "111+222+town.sign", FORMAT },
	{ "a.toml", 'mesh-id = 111\n"soundId" = "222"', "skipped", "111+222", FORMAT },
	{ "a.txt", "assetId: 111.", "skipped", "111", FORMAT },
	{ "a.md", "assetId: 111", "skipped" },
	{ "a.json", '{ "payload": "{\\"assetId\\":111}" }', "-", "111", SPELLING },
	{ "a.json", '{ "icon": "rbxassetid:\\/\\/111" }', "-", "111", ANYWHERE },
	{ "a.luau", "Service:LoadAsset(111)", "111" },
	{ "a.luau", 'Service:LoadAsset("111")', "-", "111", CALL },
	{ "a.luau", "Service:LoadAsset(111, 2)", "-", "?", CALL },
	{ "a.luau", "return `{Service:LoadAsset(111)}`", "-", "111", CALL },
	{ "a.luau", 'sign:SetAttribute("AssetId", 111)', "-", "111", SPELLING },
	{ "a.luau", "local MESH_ID, SOUND_ID = 111, 222", "111", "111+222", SPELLING },
	{ "a.luau", "local textureIds = { 111, 222 }", "-", "111+222", LIST },
	{ "a.luau", 'local note = "a\\z\n  -- b" sign.MeshId = 111', "-", "111", SPELLING },
	{ "a.rbxmx", '<int64 name="AssetId">111</int64>', "-", "111", XML },
	{ "a.rbxmx", '<string name="Icon">asset:town.sign</string>', "-", "town.sign", XML },
	{ "a.rbxmx", '<string name="Data">{&quot;assetId&quot;:111}</string>', "-", "111", XML },
	{
		"a.rbxmx",
		'<ProtectedString name="Source"><![CDATA[S:LoadAsset(111) -- MeshId = 222]]></ProtectedString>',
		"222",
		"111",
		XML,
	},
}

local function spell(text: string): string return (string.gsub(text, "{(%u)}", ADDRESSES)) end

local function cases(): { Case }
	local out: { Case } = {}
	for _, row in VALUES do
		local before, now = string.split(row[2], " "), string.split(row[3] or row[2], " ")
		for index, line in LINES do
			local source = string.gsub(line[2], "%%s", function(): string return spell(row[1]) end)
			local was, is = before[index] or before[1], now[index] or now[1]
			table.insert(out, { path = line[1], source = source, before = was, now = is, change = row[4] })
		end
	end
	for _, row in FILES do
		local was, is = row[3], row[4] or row[3]
		table.insert(out, { path = row[1], source = spell(row[2]), before = was, now = is, change = row[5] })
	end
	return out
end

return table.freeze { release = "0.16.0", cases = cases }
