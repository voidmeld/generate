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

local function lint(root: syntax.CstStatBlock, file: path.Path?): { Finding }
	local findings: { Finding } = {}
	local function report(location: syntax.Span, category: string, message: string)
		table.insert(findings, {
			lintname = NAME,
			category = category,
			sourcepath = file,
			location = location,
			message = message,
			severity = ERROR,
		})
	end
	local walk = visitor.create()
	walk.visitTypeTypeof = function()
		return false
	end
	local function literal(location: syntax.Span)
		report(
			location,
			"asset",
			"Use asset:<semantic-id> and resolve Generate.needs.lookup(manifest, address) with Design.assets.library."
		)
	end
	local function uri(text: string, location: syntax.Span)
		for _ in text:lower():gmatch "rbxassetid://%d+" do
			literal(location)
		end
	end
	local function digits(value: syntax.CstExpr): boolean
		return (value.tag == "number" and value.value > 0 and value.value % 1 == 0)
			or (value.tag == "string" and value.value.text:match "^%d+$" ~= nil)
	end
	local catalogs: { [syntax.CstExprTable]: boolean } = {}
	local channels: { [string]: boolean } = {
		model = true,
		mesh = true,
		texture = true,
		image = true,
		color = true,
		metalness = true,
		normal = true,
		roughness = true,
	}
	local function property(key: string?, value: syntax.CstExpr?)
		if not key or not value then
			return
		end
		local lower = key:lower():gsub("_", "")
		if value.tag == "table" then
			if
				lower:match "assetids$"
				or lower:match "^modelby"
				or lower:match "^meshby"
				or lower:match "^textureby"
			then
				catalogs[value] = true
			end
			return
		end
		if not digits(value) then
			return
		end
		if
			lower:match "assetid$"
			or lower:match "meshid$"
			or lower:match "textureid$"
			or lower:match "animationid$"
			or lower:match "soundid$"
			or lower:match "imageid$"
			or lower:match "modelid$"
			or lower:match "cageid$"
		then
			literal(value.location)
		elseif channels[lower] then
			local id = if value.tag == "number"
				then value.value
				elseif value.tag == "string" then tonumber(value.value.text)
				else nil
			if id and id >= 100000000 then
				literal(value.location)
			end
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
			if token.text:lower():match "rbxassetid://$" and value and digits(value) then
				literal(node.location)
			end
		end
		return true
	end
	walk.visitExprBinary = function(node: syntax.CstExprBinary): boolean
		local lhs = node.lhsOperand
		if
			node.operator.text == ".."
			and lhs.tag == "string"
			and lhs.value.text:lower():match "rbxassetid://$"
			and digits(node.rhsOperand)
		then
			literal(node.location)
		end
		return true
	end
	walk.visitExprTable = function(node: syntax.CstExprTable): boolean
		for _, entry in node.entries do
			if catalogs[node] and digits(entry.value) then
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
