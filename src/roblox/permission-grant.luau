--!strict

local AssetReadback = require "./asset-readback"
local PermissionRequest = require "./permission-request"
local Wire = require "./wire"
local field = Wire.field

export type SendAuthorized = Wire.SendAuthorized
export type Decode = Wire.Decode
export type Encode = Wire.Encode
export type Owner = AssetReadback.Owner
export type Record = AssetReadback.Record

export type AuthorityOptions = {
	send: SendAuthorized,
	decode: Decode,
	baseUrl: string?,
	maxMembershipPages: number?,
	maxRolePages: number?,
	allowedVisibilities: { string }?,
}

export type Credential = {
	decision: string,
	operation: string?,
	nonce: string?,
	freezeCommit: string?,
	authorizedUserId: number,
	permissionOperations: { string },
}

export type AssignedRole = { path: string, id: string, name: string, rank: number }

type Membership = { path: string, roles: { string } }

export type AuthorityReceipt = {
	contract: string,
	authorizedUserId: number,
	universeId: string,
	universeCreatorType: string,
	universeCreatorId: string,
	groupId: string,
	membershipPath: string?,
	membership: string,
	assignedRoles: { AssignedRole },
	credentialDecision: string,
	credentialOperation: string?,
	credentialNonce: string?,
	credentialFreezeCommit: string?,
	credentialPermissionOperations: { string }?,
	decision: string,
	boundary: string,
}

export type Patch = {
	attempted: boolean,
	status: number?,
	successAssetIds: { string },
	complete: boolean,
	diagnostic: string,
	responseBody: string,
}

export type ReceiptPatch = {
	attempted: boolean,
	status: number?,
	successAssetIds: { string },
	complete: boolean?,
	diagnostic: string?,
	responseBody: string,
}

export type ChunkOutcome = {
	terminalPath: string?,
	terminalSha256: string?,
	index: number,
	attempt: number,
	assetIds: { string },
	status: string,
	patch: Patch,
	writeAheadPath: string,
	writeAheadSha256: string,
}
local AUTHORITY_CONTRACT = "generate.roblox.permission-grant.subject-authority.v1"
local CREDENTIAL_DECISION = "CREDENTIAL_SCOPE_BOUND"
local REQUIRED_PERMISSION_OPERATION = "write"
local MEMBERSHIP_ABSENT = "required group membership is absent"
local SCOPES_UNCOVERED = "credential scopes do not cover the asset permission operation"
local BOUND = "SUBJECT_AUTHORITY_BOUND"
local REFUSED = "SUBJECT_AUTHORITY_REFUSED"
local DEFAULT_BASE_URL = "https://apis.roblox.com/cloud/v2"
local AUTHORITY_BOUNDARY = "Cloud v2 membership roles and group roles are recorded as facts; "
	.. "the consumer-held, scope-verified key remains the authority"

local function readAnswer(options: AuthorityOptions, url: string, label: string): ({ [string]: unknown }?, string)
	local response = Wire.authorizedGet(options.send, (options.baseUrl or DEFAULT_BASE_URL) .. url)
	if not response.ok or response.status ~= 200 then
		return nil, label .. " read failed with HTTP " .. tostring(response.status)
	end
	local value = Wire.decodeJsonObject(options.decode, response.body)
	return value, if value == nil then label .. " read returned malformed JSON" else ""
end

local function readPages(
	options: AuthorityOptions,
	limit: number,
	collection: string,
	label: string,
	url: string,
	visit: (unknown) -> string?
): string?
	local token: string? = nil
	local spent: { [string]: boolean } = {}
	for page = 1, limit do
		local suffix = if token then "&pageToken=" .. Wire.percentEncode(token) else ""
		local value, reason = readAnswer(options, url .. suffix, label)
		if value == nil then return reason end
		local rows = value[collection]
		if type(rows) ~= "table" then return label .. " read returned malformed JSON" end
		for _, row in rows do
			local fault = visit(row)
			if fault then return fault end
		end
		local nextPage = value.nextPageToken
		if nextPage == nil or nextPage == "" then return nil end
		if type(nextPage) ~= "string" or #nextPage > 1024 then return "pagination token is malformed" end
		if spent[nextPage] or page == limit then break end
		spent[nextPage] = true
		token = nextPage
	end
	return if collection == "groupRoles"
		then "group role pagination is ambiguous"
		else "group membership pagination is ambiguous"
end

local function distinct(value: unknown, pattern: string): { string }?
	if type(value) ~= "table" then return nil end
	local items: { string }, seen: { [string]: boolean } = {}, {}
	for index, item in value do
		if index ~= #items + 1 or type(item) ~= "string" or not string.match(item, pattern) or seen[item] then
			return nil
		end
		seen[item] = true
		table.insert(items, item)
	end
	return items
end

local function readMembership(options: AuthorityOptions, userId: number, groupId: string): (Membership?, string)
	local member, group = ("users/%.0f"):format(userId), "^groups/" .. groupId
	local filter = Wire.percentEncode(("user == '%s'"):format(member))
	local url = ("/groups/%s/memberships?maxPageSize=100&filter="):format(groupId) .. filter
	local membershipPath: string?, roles: unknown = nil, nil
	local fault = readPages(
		options,
		options.maxMembershipPages or 4,
		"groupMemberships",
		"group membership",
		url,
		function(row)
			if type(row) ~= "table" then return "group membership row is malformed" end
			local user, path = field(row, "user"), field(row, "path")
			if type(user) ~= "string" then return "group membership user is malformed" end
			if user ~= member then return "group membership filter returned another user" end
			if
				type(path) ~= "string"
				or not string.match(path, group .. "/memberships/[%w._%-]+$")
				or membershipPath ~= nil
			then
				return "group membership identity is ambiguous"
			end
			membershipPath, roles = path, field(row, "roles")
			return nil
		end
	)
	if fault then return nil, fault end
	if membershipPath == nil then return nil, MEMBERSHIP_ABSENT end
	if type(roles) ~= "table" or #roles == 0 then
		return nil, "group membership returned no complete roles collection"
	end
	local paths = distinct(roles, group .. "/roles/[%w._%-]+$")
	if paths == nil then return nil, "group membership roles are malformed" end
	table.sort(paths)
	return { path = membershipPath, roles = paths }, ""
end

local function readRoles(options: AuthorityOptions, groupId: string): ({ [string]: AssignedRole }?, string)
	local roles: { [string]: AssignedRole } = {}
	local url = ("/groups/%s/roles?maxPageSize=20"):format(groupId)
	local fault = readPages(options, options.maxRolePages or 10, "groupRoles", "group roles", url, function(row)
		local path, id, name, rank = field(row, "path"), field(row, "id"), field(row, "displayName"), field(row, "rank")
		if
			type(path) ~= "string"
			or type(id) ~= "string"
			or string.match(id, "^[%w._%-]+$") == nil
			or path ~= "groups/" .. groupId .. "/roles/" .. id
			or type(name) ~= "string"
			or name == ""
			or type(rank) ~= "number"
			or rank < 0
			or rank > 255
			or rank % 1 ~= 0
			or roles[path] ~= nil
		then
			return "group role evidence is malformed or duplicated"
		end
		roles[path] = { path = path, id = id, name = name, rank = rank }
		return nil
	end)
	if fault then return nil, fault end
	return roles, ""
end

local function subjectAuthority(
	options: AuthorityOptions,
	credential: unknown,
	universeId: string,
	groupId: string
): (AuthorityReceipt?, string)
	local authorizedUserId, credentialDecision =
		Wire.positiveInt(field(credential, "authorizedUserId")), field(credential, "decision")
	local operation, nonce, freezeCommit =
		field(credential, "operation"), field(credential, "nonce"), field(credential, "freezeCommit")
	if
		type(options) ~= "table"
		or type(options.send) ~= "function"
		or type(options.decode) ~= "function"
		or authorizedUserId == nil
		or string.match(universeId, "^[1-9][0-9]*$") == nil
		or string.match(groupId, "^[1-9][0-9]*$") == nil
		or type(credentialDecision) ~= "string"
		or (operation ~= nil and type(operation) ~= "string")
		or (nonce ~= nil and type(nonce) ~= "string")
		or (freezeCommit ~= nil and type(freezeCommit) ~= "string")
	then
		return nil, "subject authority input is malformed"
	end
	local receipt: AuthorityReceipt = {
		contract = AUTHORITY_CONTRACT,
		authorizedUserId = authorizedUserId,
		universeId = universeId,
		universeCreatorType = "Group",
		universeCreatorId = groupId,
		groupId = groupId,
		membership = "ABSENT",
		assignedRoles = {},
		credentialDecision = credentialDecision,
		credentialOperation = operation,
		credentialNonce = nonce,
		credentialFreezeCommit = freezeCommit,
		decision = REFUSED,
		boundary = AUTHORITY_BOUNDARY,
	}

	local operations = distinct(field(credential, "permissionOperations"), "")
	if
		credentialDecision ~= CREDENTIAL_DECISION
		or operations == nil
		or not table.find(operations, REQUIRED_PERMISSION_OPERATION)
	then
		return receipt, SCOPES_UNCOVERED
	end
	receipt.credentialPermissionOperations = operations

	local universe, universeReason = readAnswer(options, "/universes/" .. universeId, "universe ownership")
	if universe == nil then return nil, universeReason end
	if
		universe.path ~= "universes/" .. universeId
		or universe.group ~= "groups/" .. groupId
		or universe.user ~= nil
		or type(universe.visibility) ~= "string"
		or not table.find(options.allowedVisibilities or { "PRIVATE" }, universe.visibility)
	then
		return nil, "universe ownership is not the required group"
	end

	local membership, membershipReason = readMembership(options, authorizedUserId, groupId)
	if membership == nil then
		return if membershipReason == MEMBERSHIP_ABSENT then receipt else nil, membershipReason
	end
	local roles, rolesReason = readRoles(options, groupId)
	if roles == nil then return nil, rolesReason end
	for _, path in membership.roles do
		local role = roles[path]
		if role == nil then return nil, "assigned group role is absent from the authoritative role collection" end
		table.insert(receipt.assignedRoles, role)
	end
	receipt.membershipPath, receipt.membership, receipt.decision = membership.path, "CURRENT", BOUND
	return receipt, "bound"
end

return {
	CREDENTIAL_DECISION = CREDENTIAL_DECISION,
	DECISIONS = { bound = BOUND, refused = REFUSED },
	REASONS = { membershipAbsent = MEMBERSHIP_ABSENT, scopesUncovered = SCOPES_UNCOVERED },
	ENDPOINT = PermissionRequest.ENDPOINT,
	MAX_ASSETS_PER_REQUEST = PermissionRequest.MAX_ASSETS_PER_REQUEST,
	subjectAuthority = subjectAuthority,
	chunks = PermissionRequest.chunks,
	prepare = PermissionRequest.prepare,
	attempt = PermissionRequest.attempt,
}
