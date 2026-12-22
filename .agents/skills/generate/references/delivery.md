# Delivery

For a reviewed file or a native object, follow [direct delivery](../../../../docs/api.md#roblox).
It provides write-ahead recovery, moderation readback and a stop on the first refusal.
The consumer supplies the creator, destination, transport and authorization.

- Keep the records of file uploads in a [delivery journal](../../../../docs/api.md#delivery-journal). Start each run with `Roblox.delivery.reconcile`. Report each `unresolved` row as `HOLD`, and do not upload that file.
- Pass the [provenance link](../../../../docs/api.md#provenance-links) of the manifest entry, so the record names its receipt. A standalone file has no manifest: keep your own map from its semantic ID to `Roblox.delivery.key`.
- A `hold` or `stop` result ends the action.
- An `ambiguous` result needs a fact from the service, and then [attach](../../../../docs/api.md#resolve-an-ambiguous-upload). Give the operation or asset ID that the service holds. State `absent` only when no other upload is running and the owner or a search by the upload's own mark shows that the service holds nothing. A search by name shows neither.
- A `duplicate` result names two assets of one record. Ask the owner which one to keep, and attach that one.
- An `unrecorded` result names what the service created. Attach it before any other step.
- Status alone does not update the stored record.
- For a native record, pass the native host to attach, so it reads the asset back before it records it.
- For a native asset that was published outside save, use adopt. It reads the asset back before it writes a record.
- Approve a native asset only on a moderation state that the host read from the service.

To let a universe use delivered assets, run the [permission flow](../../../../docs/permissions.md). On `hold`, stop and follow [hold recovery](../../../../docs/api.md#recover-from-a-hold).

The consuming product promotes the delivered asset after its own runtime check.
