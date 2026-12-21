# Delivery

For a reviewed file or a native object, follow [direct delivery](../../../../docs/api.md#roblox).
It provides write-ahead recovery, moderation readback and a stop on the first refusal.
The consumer supplies the creator, destination, transport and authorization.

- Pass the [provenance link](../../../../docs/api.md#provenance-links) of the manifest entry, so the record names its receipt.
- A `hold` or `stop` result ends the action.
- An `ambiguous` result needs a reconciled operation or asset identity, and then attach.
- Status alone does not update the stored record.
- For a native attach, resume with save. It reads back the recorded ID without a create.
- For a native asset that was published outside save, use adopt. It reads the asset back before it writes a record.
- Approve a native asset only on a moderation state that the host read from the service.

To let a universe use delivered assets, run the [permission flow](../../../../docs/permissions.md). On `hold`, stop and follow [hold recovery](../../../../docs/api.md#recover-from-a-hold).

The consuming product promotes the delivered asset after its own runtime check.
