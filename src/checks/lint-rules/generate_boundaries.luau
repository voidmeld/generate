--!strict

local ERROR: "error" = "error"
local NAME = "generate_boundaries"
local path = require "@std/path"
local syntax = require "@std/syntax"
local visitor = require "@std/syntax/visitor"

type Finding = {
	lintname: string,
	category: string,
	sourcepath: path.Path?,
	location: syntax.Span,
	message: string,
	severity: "error",
}

local CATALOGS = { "assetids$", "^modelby", "^meshby", "^textureby" }
local REFERENCES =
	{ "assetid$", "meshid$", "textureid$", "animationid$", "soundid$", "imageid$", "modelid$", "cageid$" }
local CHANNELS = { "model", "mesh", "texture", "image", "color", "metalness", "normal", "roughness" }

local function matches(name: string, patterns: { string }): boolean
	for _, pattern in patterns do
		if name:match(pattern) then return true end
	end
	return false
end

local function nameOf(expr: syntax.CstExpr): string?
	if expr.tag == "global" then
		return expr.name.text
	elseif expr.tag == "local" then
		return expr.token.text
	elseif expr.tag == "indexname" then
		return expr.index.text
	elseif expr.tag == "index" and expr.index.tag == "string" then
		return expr.index.value.text
	elseif expr.tag == "group" then
		return nameOf(expr.expression)
	end
	return nil
end

local function assetId(value: syntax.CstExpr): number?
	if value.tag == "number" and value.value > 0 and value.value % 1 == 0 then return value.value end
	if value.tag == "string" and value.value.text:match "^%d+$" then return tonumber(value.value.text) end
	return nil
end

local function lint(root: syntax.CstStatBlock, file: path.Path?): { Finding }
	local findings: { Finding } = {}
	local walk = visitor.create()
	walk.visitTypeTypeof = function() return false end
	local function literal(location: syntax.Span)
		table.insert(findings, {
			lintname = NAME,
			category = "asset",
			sourcepath = file,
			location = location,
			message = "Use asset:<semantic-id> and resolve Generate.needs.lookup(manifest, address) with Design.assets.library.",
			severity = ERROR,
		})
	end
	local function uri(text: string, location: syntax.Span)
		for _ in text:lower():gmatch "rbxassetid://%d+" do
			literal(location)
		end
	end
	local catalogs: { [syntax.CstExprTable]: boolean } = {}
	local function property(key: string?, value: syntax.CstExpr?)
		if not key or not value then return end
		local lower = key:lower():gsub("_", "")
		if value.tag == "table" then
			if matches(lower, CATALOGS) then catalogs[value] = true end
			return
		end
		local id = assetId(value)
		if not id then return end
		if matches(lower, REFERENCES) or (id >= 100000000 and table.find(CHANNELS, lower)) then
			literal(value.location)
		end
	end
	local function declaration(node: syntax.CstStatLocal | syntax.CstStatConst): boolean
		for i, binding in node.variables do
			property(binding.name.text, node.values[i])
		end
		return true
	end
	walk.visitStatLocalDeclaration = declaration
	walk.visitStatConstDeclaration = declaration
	walk.visitExprConstantString = function(node: syntax.CstExprConstantString): boolean
		uri(node.value.text, node.location)
		return true
	end
	walk.visitExprInterpString = function(node: syntax.CstExprInterpString): boolean
		for index, token in node.strings do
			uri(token.text, node.location)
			local value = node.expressions[index]
			if token.text:lower():match "rbxassetid://$" and value and assetId(value) then literal(node.location) end
		end
		return true
	end
	walk.visitExprBinary = function(node: syntax.CstExprBinary): boolean
		local lhs = node.lhsOperand
		if
			node.operator.text == ".."
			and lhs.tag == "string"
			and lhs.value.text:lower():match "rbxassetid://$"
			and assetId(node.rhsOperand)
		then
			literal(node.location)
		end
		return true
	end
	walk.visitExprTable = function(node: syntax.CstExprTable): boolean
		for _, entry in node.entries do
			if catalogs[node] and assetId(entry.value) then
				literal(entry.value.location)
			elseif entry.kind == "record" then
				property(entry.key.text, entry.value)
			elseif entry.kind == "general" and entry.key.tag == "string" then
				property(entry.key.value.text, entry.value)
			end
		end
		return true
	end
	walk.visitStatAssign = function(node: syntax.CstStatAssign): boolean
		for index, target in node.variables do
			property(nameOf(target), node.values[index])
		end
		return true
	end
	visitor.visitBlock(root, walk)
	return findings
end

return table.freeze { name = NAME, lint = lint }
