--!strict

export type AssetKind =
	"image"
	| "video"
	| "texture"
	| "material"
	| "rigid-mesh"
	| "modular-mesh"
	| "skinned-mesh"
	| "animation"
	| "audio"
	| "voice"
	| "music"
	| "sound-effect"
	| "text"
	| "dialogue"
	| "quest"
	| "localization"
	| "structured-content"
	| "font"
	| "dataset"
	| "other"

export type StringMap = { [string]: string }

export type Intent = { role: string, style: string?, description: string? }

export type RubricIdentity = { id: string, fingerprint: string, version: string? }

export type ReviewRequirement = "required" | "optional"

export type ReviewContract = {
	rubric: RubricIdentity,
	views: { string },
	blindness: ReviewRequirement,
	independence: ReviewRequirement,
}

export type RightsFactName = "source" | "license" | "owner" | "consent"

export type ProvenanceContract = { requireParentLineage: boolean, requiredRightsFacts: { RightsFactName } }

export type ProvenanceContractDraft = { requireParentLineage: boolean?, requiredRightsFacts: { RightsFactName }? }

export type Destination = { adapter: string, descriptor: { [string]: unknown } }

export type DeliveryContract = {
	semanticId: string,
	target: string,
	destination: Destination?,
	hostVerification: boolean?,
}

type BriefSubject = { id: string, kind: AssetKind, intent: Intent, delivery: DeliveryContract }

export type ReviewStyle = {
	rubric: string,
	rubricFingerprint: string,
	views: { string },
	blindness: ReviewRequirement?,
	independence: ReviewRequirement?,
}

export type BriefDraft = BriefSubject & {
	schemaVersion: number?,
	constraints: unknown?,
	review: ReviewStyle & { rubricVersion: string? },
	provenance: ProvenanceContractDraft?,
	metadata: Metadata?,
}

export type Brief = BriefSubject & {
	schemaVersion: number,
	constraints: { [string]: unknown },
	review: ReviewContract,
	provenance: ProvenanceContract,
	metadata: Metadata,
}

export type Operation = "generate" | "import" | "transform" | "verify" | "review" | "publish" | "custom"
export type RollbackContract = "none" | "required"

export type StageDraft = {
	id: string,
	operation: Operation,
	dependsOn: { string }?,
	requires: { string }?,
	mutation: boolean?,
	rollback: RollbackContract?,
	parameters: StringMap?,
	deterministic: boolean?,
	estimatedCostMicros: number?,
}

export type Stage = {
	id: string,
	operation: Operation,
	dependsOn: { string },
	requires: { string },
	mutation: boolean,
	rollback: RollbackContract,
	parameters: StringMap,
	deterministic: boolean,
	estimatedCostMicros: number,
}

export type Plan = {
	schemaVersion: number,
	id: string,
	briefId: string,
	briefFingerprint: string,
	fingerprint: string,
	stages: { Stage },
}

type Content = {
	digest: string,
	digestAlgorithm: "sha256",
	mediaType: string,
	byteCount: number?,
	locator: string?,
	metadata: StringMap,
}

export type Artifact = Content & { id: string, semanticId: string? }

export type Invocation = {
	tool: string,
	toolVersion: string,
	provider: string?,
	model: string?,
	seed: string?,
	parametersFingerprint: string,
	deterministic: boolean,
	costMicros: number?,
}

export type ProviderCallEconomics = {
	provider: string,
	kind: string,
	count: number,
	costMicros: number?,
	creditUnits: number?,
}

export type ReviewerEconomics = { actor: string, model: string?, inputTokens: number?, outputTokens: number? }

export type PublicationAttemptEconomics = { ordinal: number, disposition: string }

export type StageEconomics = {
	wallSeconds: number?,
	attemptCount: number?,
	providerCalls: { ProviderCallEconomics }?,
	reviewers: { ReviewerEconomics }?,
	publicationAttempts: { PublicationAttemptEconomics }?,
}

export type ArtifactRef = { id: string, digest: string, digestAlgorithm: "sha256" }

export type EvidenceRef = ArtifactRef & { view: string, role: string }

export type CandidateRevisionDraft = {
	candidateId: string,
	revision: number,
	producer: string,
	artifacts: { ArtifactRef },
}

export type CandidateRevision = CandidateRevisionDraft & { fingerprint: string }

type PlanBinding = { briefId: string, briefFingerprint: string, planFingerprint: string }

export type PacketBinding = PlanBinding & { stageId: string }

type PacketSubject = {
	id: string,
	evidence: { EvidenceRef },
	rubric: RubricIdentity,
	requestedViews: { string },
	captureEnvironment: StringMap,
}

export type ReviewPacketDraft = PacketSubject & { candidate: CandidateRevisionDraft }

export type ReviewPacket = PacketSubject & PacketBinding & {
	schemaVersion: number,
	candidate: CandidateRevision,
	evidenceFingerprint: string,
	fingerprint: string,
}

export type Certainty = "high" | "medium" | "low"
export type Verdict = "approved" | "rejected" | "abstained"
export type ReviewContextKind = "independent" | "shared"

export type ReviewDecisionDraft = {
	packetId: string,
	packetFingerprint: string,
	candidateFingerprint: string,
	evidenceFingerprint: string,
	rubric: RubricIdentity,
	actor: string,
	role: string,
	context: ReviewContextKind,
	blind: boolean,
	modelFamily: string?,
	providerFamily: string?,
	certainty: Certainty,
	verdict: Verdict,
	reasons: { string },
	score: number?,
	refusals: { string }?,
}

export type ReviewDecision = ReviewDecisionDraft & { schemaVersion: number, fingerprint: string }

export type ExclusionReason =
	"unknown-packet"
	| "packet-drift"
	| "candidate-drift"
	| "evidence-drift"
	| "rubric-drift"
	| "producer-self-review"
	| "duplicate-actor"
	| "blindness-required"
	| "independence-required"

export type ExcludedDecision = { packetId: string, actor: string, reason: ExclusionReason, detail: string }

export type ReviewDisposition = "approved" | "rejected" | "unresolved" | "incomplete" | "stale"

export type ReviewStaleness = { stale: boolean, reason: string? }

export type ResolvedReview = {
	schemaVersion: number,
	id: string,
	packetId: string,
	packetFingerprint: string,
	candidateId: string,
	candidateRevision: number,
	candidateFingerprint: string,
	candidateArtifacts: { ArtifactRef },
	producer: string,
	rubric: RubricIdentity,
	decisions: { ReviewDecision },
	excluded: { ExcludedDecision },
	stale: boolean,
	disposition: ReviewDisposition,
	resolution: string,
	reasons: { string },
	fingerprint: string,
}

export type RightsFact = { state: "known" | "unknown", value: string? }

export type RightsFacts = {
	state: "known" | "partial" | "unknown",
	source: RightsFact,
	license: RightsFact,
	owner: RightsFact,
	consent: RightsFact,
	notes: { string },
}

export type RightsFactsDraft = {
	source: RightsFact?,
	license: RightsFact?,
	owner: RightsFact?,
	consent: RightsFact?,
	notes: { string }?,
}

export type ParentRef = {
	artifactId: string?,
	artifactDigest: string?,
	receiptId: string?,
	receiptFingerprint: string?,
	jobId: string?,
	briefFingerprint: string?,
}

export type DerivationOrigin = "original" | "derived" | "imported"
export type CandidateDisposition = "active" | "rejected" | "parked" | "superseded" | "approved"

type DerivationSubject =
	{ artifactId: string, artifactDigest: string, origin: DerivationOrigin, invocation: Invocation? }

export type DerivationDraft = DerivationSubject & {
	parents: { ParentRef }?,
	inputDigests: { string }?,
	referenceDigests: { string }?,
	environment: StringMap?,
	attempt: number?,
	disposition: CandidateDisposition?,
	rights: RightsFactsDraft?,
}

export type Derivation = DerivationSubject & {
	schemaVersion: number,
	parents: { ParentRef },
	inputDigests: { string },
	referenceDigests: { string },
	environment: StringMap,
	attempt: number,
	disposition: CandidateDisposition,
	rights: RightsFacts,
	fingerprint: string,
}

export type Metadata = { [string]: unknown }

export type StageOutput = {
	artifacts: { Artifact }?,
	invocations: { Invocation }?,
	reviewPacket: ReviewPacketDraft?,
	decisions: { ReviewDecisionDraft }?,
	derivations: { DerivationDraft }?,
	rollbackToken: string?,
	metadata: Metadata?,
	costMicros: number?,
	economics: StageEconomics?,
}

export type StageOutcome =
	{ status: "returned", output: StageOutput }
	| { status: "faulted", detail: string, rollbackToken: string? }
	| { status: "rejected", detail: string, rollbackToken: string? }

export type RollbackOutcome = { status: "returned" } | { status: "faulted", detail: string }

export type Authority = {
	capabilities: { string },
	destinations: { string },
	mutationBudget: number,
	costBudgetMicros: number?,
}

export type RunContext = { idempotencyKey: string }

export type Host = {
	name: string,
	environment: StringMap,
	capabilities: { string },
	now: () -> number,
	runStage: (
		stage: Stage,
		brief: Brief,
		artifacts: { Artifact },
		authority: Authority,
		context: RunContext
	) -> StageOutcome,
	compensate: ((stage: Stage, token: string, authority: Authority) -> RollbackOutcome)?,
}

type Produced = {
	artifacts: { Artifact },
	decisions: { ReviewDecision },
	derivations: { Derivation },
	costMicros: number,
}

export type StageRecord = Produced & {
	id: string,
	operation: Operation,
	status: "returned" | "faulted" | "rejected" | "unsupported" | "cancelled" | "not_run",
	startedMicros: number,
	durationMicros: number,
	detail: string?,
	inputArtifacts: { Artifact },
	invocations: { Invocation },
	reviewPacket: ReviewPacket?,
	rollbackToken: string?,
	idempotencyKey: string,
	metadata: Metadata,
	economics: StageEconomics?,
}

export type CompensationRecord = { stageId: string, status: "returned" | "faulted", detail: string? }

export type ReceiptStatus = "accepted" | "produced" | "rejected" | "failed" | "unsupported" | "cancelled"

export type Checkpoint = Produced & {
	schemaVersion: number,
	briefFingerprint: string,
	planFingerprint: string,
	nextStage: number,
	records: { StageRecord },
	reviewPackets: { ReviewPacket },
}

type Run = {
	id: string,
	host: string,
	environment: StringMap,
	startedMicros: number,
	durationMicros: number,
	stages: { StageRecord },
}

export type Receipt = Run & Produced & PlanBinding & {
	schemaVersion: number,
	fingerprint: string,
	reviewContract: ReviewContract,
	provenanceContract: ProvenanceContract,
	status: ReceiptStatus,
	compensations: { CompensationRecord },
	reviewPackets: { ReviewPacket },
	reviews: { ResolvedReview },
	limitations: { string },
	checkpoint: Checkpoint?,
}

export type ReceiptDraft = Run & {
	brief: Brief,
	plan: Plan,
	compensations: { CompensationRecord }?,
	limitations: { string }?,
}

export type DeliveryEntry = Content & {
	semanticId: string,
	artifactId: string,
	reviewId: string,
	reviewFingerprint: string,
	candidateFingerprint: string,
	derivationFingerprint: string?,
}

export type DeliveryManifest = {
	schemaVersion: number,
	id: string,
	receiptId: string,
	receiptFingerprint: string,
	entries: { DeliveryEntry },
	fingerprint: string,
}

return nil
