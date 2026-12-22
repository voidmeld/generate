# Credentials

Generate never reads, stores or prints a credential. The consumer creates an Open Cloud API key, keeps it in its own secret store and injects it through a transport. This page lists what each Roblox module needs from that key.

## Key scopes

Create the key for the creator that owns the assets: the group for group-owned assets, or the user. Roblox's [scopes reference](https://create.roblox.com/docs/cloud/reference/scopes) is the authority. Each scope below is the one that reference lists for the request; check it again when a call returns HTTP 401 or 403.

| Module | Requests | Scope on the key |
| --- | --- | --- |
| `Roblox.delivery.upload`, `queue` | `POST assets/v1/assets` | `asset:write` |
| `Roblox.delivery.upload`, `queue`, `status`, `attach`, `resume`, `reconcile` | `GET assets/v1/operations/<id>` | `asset:write`. The reference lists the operation read under the write scope, not under `asset:read`. |
| `Roblox.delivery.upload`, `queue`, `status`, `attach`, `resume`, `reconcile` | `GET assets/v1/assets/<id>` | `asset:read` |
| `Roblox.assetReadback.readback`, `census` | `GET assets/v1/assets/<id>` | `asset:read` |
| The same operation read | `GET assets/v1/operations/<id>` | The reference also lists it under `universe-places:write` and `universe:publish`. Untested with Generate. |
| `Roblox.permissionGrant.attempt` | `PATCH asset-permissions-api/v1/assets/permissions` | `asset-permissions:write` |
| `Roblox.permissionGrant.subjectAuthority` | `GET cloud/v2/groups/<id>/roles` | `group:read` |
| `Roblox.permissionGrant.subjectAuthority` | `GET cloud/v2/universes/<id>`, `GET cloud/v2/groups/<id>/memberships` | The reference lists neither read under any scope. It does name a `group.membership:read` scope, but for another membership search route; whether it covers this read is untested. Generate does not guess: prove both reads with your key before you rely on them. |

A key without `asset-permissions:write` can receive a success reply that changed nothing. `Roblox.permissionGrant.attempt` therefore accepts only a reply that confirms exactly the requested asset IDs.

Give one key the fewest scopes its job needs. A read-only audit through `Roblox.assetReadback` needs `asset:read` alone. A key that polls upload operations needs `asset:write`, so keep it apart from the audit key. Native saves run inside Studio under the signed-in account and use no key.

## Map `headers(purpose)`

`Roblox.delivery` asks the consumer for headers each time it sends. It passes the purpose of the request, so one configuration can hold a write key and a read key:

| Purpose | Sent with | Key it needs |
| --- | --- | --- |
| `create` | The one `POST` that creates an asset | `asset:write` |
| `read` | Every `GET`: operation polls and asset readback | `asset:write` for operation polls and `asset:read` for asset readback, as the reference lists them |

```luau
local config = {
	creator = { kind = "group", id = groupId },
	headers = function(purpose)
		return { ["x-api-key"] = if purpose == "create" then secrets.read "upload-key" else secrets.read "poll-key" }
	end,
	send = sendHttp, store = store, json = json, sha256 = sha256,
}
```

The `poll-key` holds both `asset:write` and `asset:read`, because one purpose covers both reads. Return a fresh table from `headers`. Generate adds `Content-Type`, sends the request and redacts every header value from transport error text. A record never stores a header.

The permission and readback modules take a `send` function that already authorizes: they pass `Accept` and `Content-Type`, and the consumer's `send` adds `x-api-key`. A prepared permission request lists header names only.

## Credential records

`Roblox.permissionGrant.subjectAuthority` takes a credential record, not a key. The consumer writes it after it has checked the key's scopes itself:

```luau
local credential = {
	decision = Roblox.permissionGrant.CREDENTIAL_DECISION,
	authorizedUserId = keyOwnerUserId,
	permissionOperations = { "write" },
}
```

A destination names a credential by `credentialName` only. Generate refuses a secret-shaped key such as `apiKey`, `token` or `password` at any depth of these records: brief constraints and metadata, plan stage parameters, a destination descriptor, rights facts, a derivation environment, a review capture environment and provider request parameters.
