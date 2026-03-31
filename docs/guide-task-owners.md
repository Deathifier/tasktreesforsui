# Guide for Task Owners

This guide covers creating, configuring, and managing tasks using the Task Trees For Sui system.

It was intended to be for end-users, accessing the system via a front-end application.
However the LLM has generated one that acts as if you are going to be sending instructions straight to the blockchain.
It is still useful though, for explaining how you move to and through different states as a task creator and owner.


## Getting a TaskOwnerCap

Before creating any tasks you need a `TaskOwnerCap`. Call `create_owner_cap` to get one. You can create multiple caps to organise tasks into groups. Caps can be merged (`merge_owner_caps`) and tasks can be moved between caps you own (`move_task_between_caps`). Empty caps can be deleted with `delete_owner_cap`.

## Creating Tasks

Two creation functions are available:

- **`create_task`** — creates an unshared (private) task. Only the creator can interact with it. Useful for personal task tracking and sub-task organisation.
- **`create_shared_task`** — creates a shared (public) task visible on-chain. Other users can see it, request assignment, and interact with it according to your configuration.

Both require a name, description, optional parent reference, optional next reference, an optional deadline, the current clock, and your `TaskOwnerCap`.

If no deadline is provided the default is 1 year from creation.

## Task Configuration (Pending State Only)

While a task is in the **Pending** state you can configure:

### Eligibility
`configure_eligibility` sets who can review assignment requests:
- **Provider address** — an on-chain address that will review `AssignmentRequest` objects.
- **Policy reference** — an optional bytes field (e.g. an IPFS link) indicating what criteria the provider should apply. This is informational only and not enforced by the contract.

Alternatively, set an **eligibility controller** for fully on-chain gating (see Developer Guide).

Note: eligibility provider and eligibility controller are mutually exclusive.

### Collateral
`configure_collateral<T>` specifies a coin type `T` and an exact amount the assignee must deposit to take the task. The collateral is held by the task object and returned to the assignee on completion (or to the owner on cancellation after deadline). Use `clear_collateral_requirement` to remove a previously set requirement.

### Dispute Adjudicator
`configure_dispute_adjudicator` sets the address of a trusted third party who can resolve disputes raised by the assignee. Without an adjudicator, the assignee cannot initiate disputes.

### Activity Controller
To require structured completion criteria, create an `ActivityCore` via `create_activity_core_for_task`, wrap it in your chosen controller (e.g. `SampleActivity`), and attach it with `set_activity_controller`. If set, the assignee must obtain an `ActivityCompletionTicket` from the controller to complete.

Use `configure_activity_controller_open_to_all` to allow anyone (not just the assignee) to read the activity controller. This is useful for controllers that need public inspection.

Use `clear_activity_controller` to remove a controller (returns the controller object to you).

### Eligibility Controller
Similarly, `create_eligibility_core_for_task` + `set_eligibility_controller` attaches an on-chain eligibility gate. Use `clear_eligibility_controller` to remove it.

### Items and Rewards
- `add_item_for_assignee` — escrow an object that the assignee can claim once assigned. Intended for tools, equipment, or materials needed for the task.
- `add_reward_item` — escrow an object the assignee can claim after completing the task.
- `remove_item_for_assignee` / `remove_reward_item` — remove items while still in Pending state.

### Deadline
`update_deadline` changes when the task expires. The deadline must be in the future at the time of opening.

### Tree References
- `update_parent_task` — change the parent reference at any time.
- `update_next_task` — change the next reference. Locks once the task is opened.

## Opening a Task

`open_task` transitions from Pending to Open. The deadline must be in the future. All configuration is frozen from this point — the terms version is locked and any changes would require moving back to Pending first.

## While Open

You wait for an assignee. Depending on your eligibility configuration:

- **No eligibility** — anyone can call `assign` directly.
- **Provider configured** — potential assignees create an `AssignmentRequest`, send it to the provider, who stamps it approved or rejected via `review_assignment_request`, and the assignee uses it with `assign_with_reviewed_request`.
- **Eligibility controller** — potential assignees interact with the controller to obtain an `EligibilityTicket` and use `assign_with_eligibility_ticket`.
- **Collateral** variants of all the above are available when collateral is configured.

You can move an Open task back to Pending with `move_task_to_pending` to reconfigure it, as long as nobody has been assigned.

## Cancellation

- **From Pending or Open**: `cancel` — always allowed.
- **From Assigned**: `cancel` — only after the deadline has passed. This protects the assignee from premature cancellation.
- **Owner-is-assignee shortcut**: `cancel_assigned` — when you assigned the task to yourself, no deadline check is needed.

After cancellation, you can:
- Retrieve escrowed collateral with `owner_remove_collateral`.
- Remove any remaining items with `remove_item_for_assignee` and `remove_reward_item`.

## Reclaiming Items

- **Cancelled state**: the owner can remove all items (assignee items, rewards, collateral).
- **Pending state**: the owner can remove items freely before opening.
- **After completion**: reward items belong to the assignee. Remaining unclaimed assignee items can be removed by the owner.

## Cleanup and Deletion

Finalised tasks (Complete, Cancelled, AssigneeEndedAfterFavourableDispute) can be moved to the Cleanup state after a waiting period:

- **30 days** for most finalised states (`CLEANUP_FINALISED_DELAY_MS`).
- **60 days** when a dispute was resolved (`CLEANUP_DISPUTE_GRACE_PERIOD_MS`).

Call `move_task_to_cleanup`, then once all internal containers are empty (no items, no controllers, no collateral), call `delete_task` to destroy the task object and remove it from your `TaskOwnerCap`.

## Trust Considerations

As a task owner you should be aware:

- **Terms are locked once assigned.** The instant someone is assigned, the task configuration is frozen. This is by design — it protects the assignee.
- **Collateral access.** You can only access the assignee's collateral after cancellation (which requires the deadline to have passed). You cannot drain collateral while the task is in progress.
- **Controller trust.** If you use a third-party activity or eligibility controller, inspect its code. A malicious controller could prevent completion or bypass intended gates. See the Developer Guide for security considerations.
- **Dispute adjudicator.** The adjudicator you configure is trusted to make fair decisions. The contract cannot enforce fair arbitration — choose carefully.
