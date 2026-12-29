--!strict

local Test = require "./harness"
local Briefs = require "./fixtures/briefs"
local iconBrief = require "./fixtures/icon-brief"

local describe, it, expect = Test.describe, Test.it, Test.expect
local refuses, expectShape, rubric = Briefs.refuses, Briefs.expectShape, Briefs.rubric
local brief, packetDraft, decide = Briefs.wall, Briefs.wallPacketDraft, Briefs.decision

local Canonical = require "../src/core/canonical"
local Types = require "../src/core/types"
local Generate = require "../src/core"
local Destination = require "../src/core/destination"
local Revision = require "../src/core/revision"

local CANDIDATE_DIGEST = string.rep("a", 64)
local EVIDENCE_DIGEST = string.rep("b", 64)
local SECOND_DIGEST = string.rep("c", 64)
local FRESH: Types.ReviewStaleness = { stale = false }
local FRONT = { "front" }
local REVIEW_STAGES: { Generate.StageDraft } = {
	{ id = "candidate", operation = "generate" },
	{ id = "capture", operation = "verify", dependsOn = { "candidate" } },
	{ id = "review", operation = "review", dependsOn = { "capture" } },
}

local function bind(value: Generate.Brief, draft: Generate.ReviewPacketDraft): Generate.ReviewPacket
	return Briefs.packet(value, Generate.plan(value, REVIEW_STAGES), "review", draft)
end

local function reviewed(requirement: Types.ReviewRequirement?): (Generate.Brief, Generate.ReviewPacket)
	local value = brief(requirement)
	return value, bind(value, packetDraft(1))
end

local function resolve(value: Generate.Brief, packet: Generate.ReviewPacket, ...: Generate.ReviewDecision)
	return Generate.resolveReview(packet, value.review, { ... }, FRESH)
end

local function expectReview(review: Generate.ResolvedReview, disposition: string, counted: number, excluded: { string })
	local reasons: { string } = {}
	for index, entry in review.excluded do
		reasons[index] = entry.reason
	end
	expect({ review.disposition, #review.decisions, reasons }):toEqual { disposition, counted, excluded }
end

local PINNED: { [string]: unknown } = { rubric = "fixture", rubricFingerprint = "rubric-fixture-v1", views = FRONT }

local function refusesBrief(says: string, review: { [string]: unknown }, constraints: unknown?)
	refuses(says, Generate.brief, {
		id = "fixture",
		kind = "image",
		intent = { role = "fixture" },
		constraints = constraints,
		review = review,
		delivery = { semanticId = "fixture", target = "local" },
	})
end

describe("Generate briefs and plans", function()
	local function refusesStage(says: string, stage: Generate.StageDraft)
		refuses(says, Generate.plan, brief(), { stage })
	end

	it("preserves structured brief metadata and binds it to the fingerprint", function()
		local identity = rubric("module", "rubric-module-v1")
		local draft = Briefs.draft("fixture.metadata", "image", "metadata contract", identity, FRONT, "fixture")
		draft.metadata = { retained = { path = "source.png", dimensions = { 32, 64 }, inspected = false } }
		local value = Generate.brief(draft)
		expect(value.metadata):toEqual(draft.metadata)
		local changed = table.clone(value)
		changed.metadata = { retained = { path = "source.png", dimensions = { 64, 64 }, inspected = false } }
		expect(Generate.briefFingerprint(value)).never:toEqual(Generate.briefFingerprint(changed))
		draft.metadata = { retained = { measure = math.huge } }
		refuses("non-finite", Generate.brief, draft)
		draft.metadata = { retained = { read = function() end } }
		refuses("executable", Generate.brief, draft)
	end)

	it(
		"normalizes a versioned review and provenance contract",
		function()
			expectShape(brief(), {
				schemaVersion = 1,
				review = { independence = "required", rubric = { fingerprint = "rubric-module-v1" } },
				provenance = { requireParentLineage = true },
				delivery = { semanticId = "fixture.wall" },
			})
		end
	)

	it("refuses unpinned rubrics and invalid independence", function()
		local unpinned = { rubric = "image", rubricFingerprint = "", views = FRONT }
		refusesBrief("review.rubricFingerprint must be a non-empty string", unpinned)
		local invalid = { rubric = "module", rubricFingerprint = "v1", views = FRONT, independence = "unknown" }
		refusesBrief("independence", invalid)
	end)

	it("produces the same plan fingerprint from the same declared data", function()
		local value = brief()
		local stages: { Generate.StageDraft } = {
			{ id = "make", operation = "generate", requires = { "generate" } },
			{ id = "review", operation = "review", dependsOn = { "make" }, requires = {} },
		}
		expect(Generate.plan(value, stages).fingerprint):toEqual(Generate.plan(value, stages).fingerprint)
	end)

	it("sorts copied requirements and keeps stage drafts independent", function()
		local requirements = { "transform", "generate" }
		local parameters = { shape = "wall" }
		local plan = Generate.plan(brief(), {
			{ id = "make", operation = "generate", requires = requirements, parameters = parameters },
		})
		expect(plan.stages[1].requires):toEqual { "generate", "transform" }
		expect(requirements):toEqual { "transform", "generate" }
		plan.stages[1].requires[1] = "verify"
		plan.stages[1].parameters.shape = "tower"
		expect(requirements):toEqual { "transform", "generate" }
		expect(parameters.shape):toEqual "wall"
	end)

	it("refuses unknown dependencies and unsafe mutation plans", function()
		refusesStage("unknown or later stage", { id = "late", operation = "custom", dependsOn = { "missing" } })
		refusesStage("must declare rollback", { id = "publish", operation = "publish", mutation = true })
	end)

	it("rejects incomplete reviews rather than inventing acceptance", function()
		local viewless = { rubric = "image", rubricFingerprint = "rubric-image-v1", views = {} }
		refusesBrief("at least one canonical view", viewless)
	end)

	it("rejects secret-shaped data before it reaches a plan or receipt", function()
		refusesBrief("secret-shaped", PINNED, { provider = { apiKey = "must-not-enter" } })
		local parameters = { access_token = "must-not-enter" }
		refusesStage("secret-shaped", { id = "make", operation = "generate", parameters = parameters })
	end)

	it("copies typed plain records without sharing nested mutable state", function()
		local original = { nested = { value = 1 }, labels = { "first", "second" } }
		local copied = Canonical.copy(original)
		copied.nested.value = 2
		copied.labels[1] = "changed"
		expect({ original.nested.value, copied.nested.value }):toEqual { 1, 2 }
		expect(original.labels[1]):toBe "first"
		local executable = setmetatable({}, {
			__index = function() error "executable metadata" end,
		})
		refuses("plain tables", Canonical.copy, executable)
	end)

	it("refuses non-string publication descriptor and constraint keys", function()
		local unnamed = { adapter = "fixture", descriptor = { "unnamed" } }
		refuses("descriptor requires string keys", Destination.normalize, unnamed, false)
		refusesBrief("constraints require string keys", PINNED, { "unnamed" })
	end)

	it("rejects cyclic and non-finite canonical state", function()
		local cyclic: { [string]: unknown } = {}
		cyclic.self = cyclic
		refuses("cycles", Canonical.copy, cyclic)
		refuses("cycles", Generate.fingerprint, cyclic)
		refusesBrief("non-finite", PINNED, { scale = math.nan })
	end)
end)

describe("Generate review packets and review resolution", function()
	it("binds every decision to one exact candidate, evidence, rubric, view, and capture set", function()
		local _, packet = reviewed()
		expect(packet.candidate.fingerprint).never:toEqual(packet.fingerprint)
		expect(packet.requestedViews):toEqual { "front", "corner" }
		expect(packet.captureEnvironment.renderer):toEqual "fixture"
		local decision = decide(packet, "reviewer-a", nil, function(draft) draft.modelFamily = "fixture-family" end)
		expectShape(decision, { blind = true, modelFamily = "fixture-family", certainty = "high" })
	end)

	it("refuses a packet without candidate digests, evidence, or a capture environment", function()
		local empty, uncaptured = packetDraft(1), packetDraft(1)
		empty.evidence = {}
		uncaptured.captureEnvironment = {}
		refuses("at least one evidence artifact", bind, brief(), empty)
		refuses("must record the capture environment", bind, brief(), uncaptured)
	end)

	it("counts distinct eligible actors and excludes duplicates and self-review as data", function()
		local value, packet = reviewed()
		local again = decide(packet, "reviewer-a", nil, function(draft) draft.role = "safety" end)
		local review = resolve(value, packet, decide(packet, "reviewer-a"), again, decide(packet, "producer"))
		expectReview(review, "unresolved", 1, { "duplicate-actor", "producer-self-review" })
	end)

	it("permits truthful producer inspection only when the brief explicitly makes independence optional", function()
		local value, packet = reviewed "optional"
		local inspected = decide(packet, "producer", nil, function(draft)
			draft.context = "shared"
			draft.blind = false
		end)
		local review = Generate.resolveReview(packet, value.review, { inspected })
		expectReview(review, "approved", 1, {})
		expect(review.decisions[1].actor):toEqual "producer"
		local required = table.clone(value.review)
		required.independence = "required"
		local refused = Generate.resolveReview(packet, required, { inspected })
		expectReview(refused, "incomplete", 0, { "producer-self-review" })
		inspected.evidenceFingerprint = "changed"
		expect(Generate.resolveReview(packet, value.review, { inspected }).disposition):toEqual "incomplete"
		expect(Generate.briefFingerprint(value)).never:toEqual(Generate.briefFingerprint(brief()))
	end)

	it("excludes stale-candidate, evidence-drift, and rubric-drift decisions", function()
		local value, packet = reviewed()
		local review = resolve(
			value,
			packet,
			decide(packet, "reviewer-a", nil, function(draft) draft.candidateFingerprint = "gen-fp2-stale" end),
			decide(packet, "reviewer-b", nil, function(draft) draft.evidenceFingerprint = "gen-fp2-other" end),
			decide(packet, "reviewer-c", nil, function(draft) draft.rubric = rubric("module", "rubric-module-v2") end)
		)
		expectReview(review, "incomplete", 0, { "candidate-drift", "evidence-drift", "rubric-drift" })
	end)

	it("excludes a reviewer that is neither blind nor independent when the contract requires both", function()
		local value, packet = reviewed "required"
		local sighted = decide(packet, "reviewer-a", nil, function(draft) draft.blind = false end)
		local shared = decide(packet, "reviewer-a", nil, function(draft) draft.context = "shared" end)
		expectReview(resolve(value, packet, sighted), "incomplete", 0, { "blindness-required" })
		expectReview(resolve(value, packet, shared), "incomplete", 0, { "independence-required" })
	end)

	it("blocks multiple eligible reviewers instead of resolving consensus", function()
		local value, packet = reviewed()
		local first, second = decide(packet, "reviewer-a"), decide(packet, "reviewer-b")
		local rejection = decide(packet, "reviewer-b", "rejected")
		local unresolved = resolve(value, packet, first, rejection, decide(packet, "reviewer-c", "abstained"))
		expect(unresolved.disposition):toEqual "unresolved"
		expect(unresolved.resolution):toContain "eligible=3"
		local carried = resolve(value, packet, first, second, decide(packet, "reviewer-c", "rejected"))
		expect(carried.disposition):toEqual "unresolved"
	end)

	it("requires declared independence at direct resolution and blocks abstention", function()
		local value, packet = reviewed()
		local undeclared = {
			rubric = value.review.rubric,
			views = value.review.views,
			blindness = value.review.blindness,
			independence = "unknown",
		}
		refuses("declared independence", Generate.resolveReview, packet, undeclared, {})
		local abstained = Generate.resolveReview(packet, value.review, { decide(packet, "reviewer-a", "abstained") })
		expect(abstained.disposition):toEqual "unresolved"
	end)

	it("resolves a stale review without pretending it approved", function()
		local value, packet = reviewed()
		local staleness: Types.ReviewStaleness = { stale = true, reason = "superseded by a later transform" }
		local review = Generate.resolveReview(packet, value.review, { decide(packet, "reviewer-a") }, staleness)
		expect(review.disposition):toEqual "stale"
		expect(review.reasons[1]):toContain "superseded"
	end)
end)

describe("review contract fields", function()
	it("refuses an unknown acceptance field", function()
		local retired = table.clone(PINNED)
		retired.secondaryAcceptance = { minScore = 0, reviewers = 1 }
		refusesBrief("review carries unknown field secondaryAcceptance", retired)
	end)
end)

type Rights = Types.RightsFactsDraft

describe("Generate structured provenance", function()
	local CANDIDATE: Types.ParentRef = { artifactId = "candidate", artifactDigest = CANDIDATE_DIGEST }

	local function known(value: string): Types.RightsFact return { state = "known", value = value } end

	local function derive(
		id: string,
		origin: Types.DerivationOrigin,
		parents: { Types.ParentRef }?,
		rights: Rights?
	)
		return Generate.derivation {
			artifactId = id,
			artifactDigest = SECOND_DIGEST,
			origin = origin,
			parents = parents,
			rights = rights,
		}
	end

	it("records parents, invocation facts, attempt ordinal, and disposition", function()
		local derivation = Generate.derivation {
			artifactId = "derived",
			artifactDigest = SECOND_DIGEST,
			origin = "derived",
			parents = {
				CANDIDATE,
				{ receiptId = "earlier/receipt", jobId = "earlier/job", briefFingerprint = "gen-fp2-earlier" },
			},
			inputDigests = { CANDIDATE_DIGEST },
			referenceDigests = { EVIDENCE_DIGEST },
			invocation = {
				tool = "fixture",
				toolVersion = "1",
				parametersFingerprint = Generate.fingerprint {},
				deterministic = true,
			},
			environment = { runtime = "fixture" },
			attempt = 2,
			disposition = "active",
			rights = {
				source = known "fixture:first-party",
				license = known "fixture:reserved",
				owner = known "fixture:studio",
				consent = known "fixture:not-applicable",
			},
		}
		expect({ derivation.attempt, #derivation.parents }):toEqual { 2, 2 }
		expect(derivation.rights.state):toEqual "known"
		expect(Generate.rights({}).state):toEqual "unknown"
		expect(Generate.rights({ source = known "fixture" }).state):toEqual "partial"
	end)

	it("refuses missing parent lineage and rights knowledge without a recorded fact", function()
		refuses("must name its parent lineage", derive, "derived", "derived", {})
		refuses("recorded fact", derive, "original", "original", nil, { license = { state = "known" } })
		local invented = { license = { state = "unknown", value = "invented" } }
		refuses("may not carry a value", derive, "original", "original", nil, invented)
	end)

	it("blocks unknown required history and rights a parent does not carry", function()
		local unknownParent = derive("candidate", "imported", { { receiptId = "legacy/import-ledger" } })
		local child = derive("derived", "derived", { CANDIDATE }, { license = known "fixture:invented" })
		local byId = { candidate = unknownParent, derived = child }
		local contract: Generate.ProvenanceContract =
			{ requireParentLineage = true, requiredRightsFacts = { "license" } }
		expect(Generate.provenanceFaults(unknownParent, contract, byId, "candidate")[1]):toContain "unknown-history"
		expect(Generate.provenanceFaults(child, contract, byId, "derived")[1]):toContain "does not carry"
		expect(#Generate.provenanceFaults(nil, contract, byId, "absent")):toEqual(1)
	end)
end)

describe("delivery destinations", function()
	local FIXTURE_DESTINATION: Generate.Destination =
		{ adapter = "fixture-host", descriptor = { owner = { kind = "team", id = "42" }, kindName = "Image" } }

	local function destinationBrief(destination: unknown, hostVerification: unknown): Generate.Brief
		local normalized, verification = Destination.normalize(destination, hostVerification)
		return iconBrief("fixture-host", normalized, verification)
	end

	it("declares a destination as opaque adapter data and host verification as a flag", function()
		local plain = destinationBrief(nil, nil)
		expect(plain.delivery):toEqual { semanticId = "fixture.icon", target = "fixture-host" }
		local declared = destinationBrief(FIXTURE_DESTINATION, nil)
		expect(declared.delivery.destination):toEqual(FIXTURE_DESTINATION)
		expect(declared.delivery.hostVerification):toEqual(false)
		expect(Generate.briefFingerprint(declared)).never:toEqual(Generate.briefFingerprint(plain))
		local verified = destinationBrief(FIXTURE_DESTINATION, true)
		expect(verified.delivery.hostVerification):toEqual(true)
		expect(Generate.briefFingerprint(verified)).never:toEqual(Generate.briefFingerprint(declared))
		refuses("requires delivery.destination", destinationBrief, nil, true)
		refuses("must be a boolean", destinationBrief, FIXTURE_DESTINATION, "yes")
		refuses("must be a table", destinationBrief, "fixture-host")
		refuses("adapter", destinationBrief, { adapter = "Fixture Host", descriptor = {} })
		refuses("descriptor", destinationBrief, { adapter = "fixture-host" })
		refuses("unknown field", destinationBrief, { adapter = "fixture-host", descriptor = {}, extra = true })
		local smuggled = { adapter = "fixture-host", descriptor = { apiKey = "smuggled" } }
		refuses("secret-shaped", destinationBrief, smuggled)
	end)
end)

describe("Generate candidate revision bookkeeping", function()
	local LEDGER = "fixture.wall.candidate"

	local function entries(outcomes: { Generate.RevisionOutcome }): { Generate.RevisionEntryDraft }
		local drafts: { Generate.RevisionEntryDraft } = {}
		for index, outcome in outcomes do
			drafts[index] = { revision = index, producer = "fixture-author", outcome = outcome }
		end
		return drafts
	end

	local function ledgerOf(...: Generate.RevisionOutcome): Generate.RevisionLedger
		return Generate.revisionLedger(LEDGER, entries { ... })
	end

	local function roll(ledger: Generate.RevisionLedger, digests: { string }, supersede: boolean?)
		local artifacts: { Generate.ArtifactRef } = {}
		for index, digest in digests do
			artifacts[index] = Briefs.artifact("candidate", digest)
		end
		return Generate.rollCandidate(
			ledger,
			{ producer = "fixture-author", artifacts = artifacts, supersede = supersede }
		)
	end

	it("reads the next revision from a resolved review instead of a pinned constant", function()
		local value = brief()
		local packet = bind(value, packetDraft(6))
		local rejected = resolve(value, packet, decide(packet, "reviewer-a", "rejected"))
		expect(rejected.disposition):toEqual "rejected"
		local head = Revision.entryFor(rejected)
		expectShape(head, { revision = 6, outcome = "rejected", packetId = packet.id })

		local history = entries { "rejected", "rejected", "rejected", "rejected", "rejected" }
		table.insert(history, head)
		local current = Generate.revisionLedger(LEDGER, history)
		expectShape(current, { head = { revision = 6 }, settled = false, nextRevision = 7 })

		local rolled = roll(current, { SECOND_DIGEST })
		expectShape(rolled, { candidateId = LEDGER, revision = 7, artifacts = { { digest = SECOND_DIGEST } } })

		local nextDraft = packetDraft(7)
		nextDraft.candidate = rolled
		local nextPacket = bind(value, nextDraft)
		expect(nextPacket.candidate.revision):toEqual(7)
		expect(nextPacket.candidate.fingerprint).never:toEqual(packet.candidate.fingerprint)
	end)

	it("maps every review disposition and refuses a ledger or roll that loses the ordering", function()
		expect(ledgerOf("rejected", "unresolved", "stale").nextRevision):toEqual(4)
		expectShape(ledgerOf("rejected", "approved"), { settled = true, nextRevision = 3 })
		expect(ledgerOf("open").nextRevision):toEqual(nil)

		local skipped = { revision = 2, producer = "fixture-author", outcome = "rejected" }
		local withdrawn = { revision = 1, producer = "fixture-author", outcome = "withdrawn" }
		refuses("at least the first revision", ledgerOf)
		refuses("revisions start at 1", Generate.revisionLedger, LEDGER, { skipped })
		refuses("only the head may be open", ledgerOf, "open", "rejected")
		refuses("outcome must be open", Generate.revisionLedger, LEDGER, { withdrawn })

		local rejected = ledgerOf "rejected"
		refuses("must declare supersede", roll, ledgerOf "approved", { SECOND_DIGEST })
		expect(roll(ledgerOf "approved", { SECOND_DIGEST }, true).revision):toEqual(2)
		refuses("rolls only after its review resolves", roll, ledgerOf "open", { SECOND_DIGEST })
		refuses("at least one candidate artifact digest", roll, rejected, {})
		refuses("repeat", roll, rejected, { SECOND_DIGEST, CANDIDATE_DIGEST })
		refuses("lowercase SHA-256 digest", roll, rejected, { "short" })
		refuses("review disposition", Revision.outcomeFor, { disposition = "invented" })
	end)
end)

return nil
