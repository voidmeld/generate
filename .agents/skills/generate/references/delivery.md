# Delivery

For a reviewed file or a native object, follow [direct delivery](../../../../docs/api.md#roblox).
It provides write-ahead recovery, moderation readback and a stop on the first refusal.
The consumer supplies the creator, destination, transport and authorization.

- Keep the records of file uploads in a [delivery journal](../../../../docs/api.md#delivery-journal). Start each run with `Roblox.delivery.reconcile`. Report each `unresolved` row as `HOLD`, and do not upload that file.
- Pass the [provenance link](../../../../docs/api.md#provenance-links) of the manifest entry, so the record names its receipt. A standalone file has no manifest: keep your own map from its semantic ID to `Roblox.delivery.key`.
- A `hold` or `stop` result ends the action.
- An `ambiguous` result needs a fact from the service, and then [attach](../../../../docs/api.md#resolve-an-ambiguous-upload). Give the operation or asset ID that the service holds. State `absent` only when no other upload is running and the owner or a read of the service shows that it holds nothing.
- An `unrecorded` result names what the service created. Attach it before any other step.
- Status alone does not update the stored record.
- For a native attach, resume with save. It reads back the recorded ID without a create.
- For a native asset that was published outside save, use adopt. It reads the asset back before it writes a record.
- Approve a native asset only on a moderation state that the host read from the service.

To let a universe use delivered assets, run the [permission flow](../../../../docs/permissions.md). On `hold`, stop and follow [hold recovery](../../../../docs/api.md#recover-from-a-hold).

The consuming product promotes the delivered asset after its own runtime check.
