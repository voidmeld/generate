--!strict

export type Creator = { kind: "group" | "user", id: string }
export type Review = { by: string, verdict: string, shows: string, sha256: string? }
export type Authority = { [string]: unknown }
export type Provenance = {
	artifactId: string,
	semanticId: string?,
	sha256: string?,
	receiptId: string?,
	receiptFingerprint: string?,
	manifestId: string?,
	manifestFingerprint: string?,
	reviewId: string?,
	reviewFingerprint: string?,
	derivationFingerprint: string?,
}
export type Duplicate = { operation: string?, assetId: string?, settled: boolean? }
export type Verdict = "approved" | "hold" | "stop"
export type Record = {
	creator: Creator?,
	review: Review?,
	startedAt: number?,
	attempt: string,
	source: string?,
	sha256: string?,
	byteCount: number?,
	assetType: string?,
	displayName: string?,
	description: string?,
	privacy: string?,
	authority: Authority?,
	kind: string?,
	identity: { [string]: string }?,
	provenance: Provenance?,
	operation: string?,
	assetId: string?,
	version: string?,
	moderation: string?,
	verdict: Verdict?,
	reason: string?,
	retries: number?,
	revision: number?,
	duplicates: { Duplicate }?,
}
export type Reference = { operation: string?, assetId: string?, absent: string? }
export type Store = {
	read: (key: string) -> Record?,
	create: (key: string, record: Record) -> boolean,
	write: (key: string, record: Record) -> (),
	read list: (() -> { string })?,
}
export type Request = { method: "GET" | "POST", url: string, headers: { [string]: string }, body: string? }
export type Reply =
	{ status: number, body: string, failure: nil, detail: nil }
	| { failure: "unsent" | "unknown", detail: string, status: nil, body: nil }
export type Json = { encode: (value: unknown) -> string, decode: (text: string) -> unknown }
export type Config = {
	creator: Creator,
	privacy: string?,
	store: Store,
	send: ((request: Request) -> Reply)?,
	headers: ((purpose: "create" | "read") -> { [string]: string })?,
	authorize: ((key: string) -> (Authority?, string?))?,
	json: Json?,
	sha256: ((bytes: string) -> string)?,
	now: (() -> number)?,
	wait: ((seconds: number) -> ())?,
	baseUrl: string?,
	polls: number?,
	interval: number?,
}
export type Result = Extra & {
	verdict: Verdict,
	reason: string,
	detail: string?,
	retry: "safe" | "poll" | "never",
}
export type Quarantine = {
	path: string,
	sidecar: string?,
	markers: { string }?,
	digests: { [string]: string }?,
	directories: { string }?,
	readModel: ((string) -> { ok: boolean, assetIds: { number } })?,
}
export type UploadRequest = {
	label: string,
	quarantine: Quarantine?,
	bytes: string,
	name: string,
	description: string?,
	format: string,
	assetType: string?,
	review: Review,
	provenance: Provenance?,
}
export type Item = { name: string, prepare: () -> (UploadRequest?, string?, string?) }
export type Row = { name: string, operation: string, assetId: string, verdict: Verdict, state: string }
export type QueueOptions = { spacing: number?, log: ((row: Row) -> ())? }
export type QueueResult = { verdict: Verdict, reason: string, name: string?, detail: string?, rows: { Row } }
export type Info = { assetId: string?, creator: Creator?, assetType: string?, version: string?, moderation: string? }
export type NativeHost = {
	inspect: ((object: unknown) -> (boolean, string?))?,
	create: (
		object: unknown,
		kind: string,
		parameters: { creator: Creator, name: string }
	) -> { result: string, assetId: unknown, warnings: { string }? },
	readback: (assetId: string) -> Info,
}
export type NativeRequest = {
	key: string,
	object: unknown,
	kind: string,
	name: string,
	review: Review,
	identity: { [string]: string }?,
	provenance: Provenance?,
}
export type NativeEntry = { key: string, record: Record }
export type NativeExport = { records: { NativeEntry }, missing: { string } }
export type AttributeInstance = {
	GetAttribute: (self: AttributeInstance, name: string) -> unknown,
	SetAttribute: (self: AttributeInstance, name: string, value: string) -> (),
}
export type AttributeJson = {
	JSONEncode: (self: AttributeJson, value: Record) -> string,
	JSONDecode: (self: AttributeJson, text: string) -> Record,
}
export type Read = (record: Record) -> (Result, boolean)
export type Extra = { assetId: string?, version: string?, moderation: string?, operation: string?, record: Record? }
export type Format = { assetType: string, allowed: { [string]: boolean }, contentType: string }

return {}
