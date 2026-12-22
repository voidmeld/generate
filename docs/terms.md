# Terms

Use the [README](../README.md) to select a task.

Each document uses these terms with one meaning.

| Term | Meaning |
| --- | --- |
| brief | The declaration of one asset: intent, constraints, review, provenance and delivery. |
| plan | The ordered stages that a brief needs. A plan runs nothing. |
| stage | One step of a plan. It has an operation, its dependencies and an optional mutation with a rollback. |
| candidate | An artifact that a stage produced. It is not accepted until review binds a decision to its exact bytes. |
| receipt | The record of one execution: stages, artifacts, review, recovery and status. |
| host | The code that performs the effects of a stage. The consumer supplies it. |
| adapter | The package or module that binds Generate to one tool, platform or service. |
| consumer | The code and the owner that use Generate. The consumer owns art direction, tools, rights, credentials, destinations and acceptance. |
| destination | The place that receives delivered content. An adapter describes it and validates its descriptor. |
| packet | The exact candidate, evidence and rubric that one reviewer sees. A packet binds their digests. |
| decision | The verdict of one reviewer about one packet: `approved`, `rejected` or `abstained`, with reasons. |
| revision | One numbered version of a candidate. A ledger keeps the revisions in order. |
| rights fact | One of `source`, `license`, `owner` and `consent`. A brief can require facts before delivery. |
| grant | The authority that allows one bounded Roblox action: one publication attempt, or the use of assets by a universe. |
| readback | A read of the destination after a change. It checks the creator, the type, the version and the moderation state. |
| census | A readback of a root asset and the dependencies that the caller names. It reports owners, moderation, inactive assets and unresolved IDs. |
| closure | Every asset that a project's sources reference. A closure check reports each reason it is not proven to ship. |
| observation | A read of what a universe may use, from a source the consumer names. Generate checks it and never grants on it. |
| semantic ID | The stable name of a piece of content, such as `inventory.icon`. Generate treats it as opaque text, so an ID may contain a colon. |
| journal | The files that record each remote change before and after it happens, so a later run knows what was done. |
| disposition | The name of an outcome of a publication or transaction, for example `published` or `refused`. |
| rollback token | The opaque handle that undoes one mutation. |
| threshold | A pass line or a measurement parameter that the consumer declares. Generate supplies no default. |
| review | The resolution of one packet by its one eligible decision. It is `approved`, `rejected`, `unresolved`, `incomplete` or `stale`. |

The production skill reports a stage end with `REFUSE` or `HOLD`.
`REFUSE` means the stage must not continue, because authority, scope or a prerequisite is missing or forbidden.
`HOLD` means the stage waits for a missing input or a pending outcome, and the consumer can resume it.

