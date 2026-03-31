# Guide for Task Assignees

This guide covers finding, accepting, working on, and completing tasks in the Task Trees For Sui system.

It was intended to be for end-users, accessing the system via a front-end application.
However the LLM has generated one that acts as if you are going to be sending instructions straight to the blockchain.
It is still useful though, for explaining how you move to and through different states as an end-user.

## Finding Tasks

Shared tasks are stored as shared objects on the Sui blockchain. You can discover them by:

- Browsing via the demonstration dApp, which queries task data using GraphQL and displays task trees visually.
- Querying the Sui GraphQL endpoint directly for `TreeTask` objects.
- Receiving a direct reference (task object ID) from a task owner.

Unshared (private) tasks are only accessible to their creator.

## Before Accepting a Task

Inspect the task to understand what is expected:

- **Name and description** — what the task is about.
- **Deadline** — when the task expires. If the deadline passes while you are assigned, the owner may cancel and claim your collateral.
- **Eligibility requirements** — whether you need a provider's approval or an eligibility ticket.
- **Collateral requirement** — the coin type and exact amount you must deposit.
- **Activity controller** — whether structured completion criteria are defined. If none is set, the task can be completed immediately after assignment.
- **Items for assignee** — objects the owner has escrowed for you to claim once assigned.
- **Reward items** — objects you can claim after completing the task.
- **Terms version** — increments on configuration changes. If you hold a stale `AssignmentRequest`, it will be rejected.
- **Dispute adjudicator** — whether an arbitrator is configured and who it is.

## Assignment Paths

Depending on how the task is configured, you use one of these functions:

### Direct Assignment
- **`assign`** — no eligibility or collateral required. Call it and you are assigned.

### With Collateral
- **`provide_collateral<T>`** — deposit the required coin. Returns a `CollateralDepositProof` (a hot-potato — must be used in the same transaction).
- **`assign_with_collateral`** — pass the proof to complete assignment atomically.

### With Eligibility Ticket (On-Chain Controller)
- Take the eligibility controller from the task: `anyone_take_eligibility_controller`.
- Interact with it to obtain an `EligibilityTicket` (e.g. `sample_eligibility::issue_ticket_for_assignee`).
- Return the controller: `anyone_return_eligibility_controller`.
- **`assign_with_eligibility_ticket`** — pass the ticket.
- A collateral variant is also available: `assign_with_eligibility_ticket_and_collateral`.

### With Reviewed Request (Off-Chain or Hybrid Provider)
1. **`create_assignment_request`** — creates an `AssignmentRequest` bound to the current terms version.
2. Transfer the request to the configured eligibility provider.
3. The provider calls **`review_assignment_request`** to stamp it Approved or Rejected.
4. The provider transfers the reviewed request back to you.
5. **`assign_with_reviewed_request`** — use the approved request to get assigned.
6. A collateral variant: `assign_with_reviewed_request_and_collateral`.

You can cancel your own request at any time with `cancel_assignment_request`. Stale requests (terms version mismatch) are automatically rejected.

## AssigneeCap

When you are assigned, you receive an `AssigneeCap` object. This is:

- **Non-transferable** — it has `key` but not `store`, so it cannot be wrapped or transferred.
- **Proof of assignment** — required for completion and controller interaction.
- **Automatically consumed** on completion.
- **Deletable** — if the task is cancelled or otherwise finalised while you hold it, use `delete_assignee_cap` to clean it up.

## Working on a Task

### Claiming Assignee Items
While assigned, call `claim_item_for_assignee<T>` to take ownership of items the task owner escrowed for you. These are transferred to your address.

### Interacting with the Activity Controller
If an activity controller is attached:

1. **`assignee_take_activity_controller<T>`** — removes the controller from the task and gives you a `ForceReturnOfActivityController` hot-potato. You must return the controller in the same transaction.
2. Interact with the controller (e.g. `sample_activity::record_progress`, read/write details).
3. **`assignee_return_activity_controller<T>`** — return the controller and consume the hot-potato.

The hot-potato pattern ensures the controller cannot be permanently removed from the task.

## Completing a Task

### Without Activity Controller
If no activity controller is set:
- **`complete`** — pass your `AssigneeCap` and the task moves to Complete.

### With Activity Controller
If an activity controller is set:
1. Take the controller.
2. Complete the activity requirements (e.g. reach required progress).
3. Mint a completion ticket (e.g. `sample_activity::signal_completion`).
4. **`complete_with_activity_ticket<T>`** — pass the ticket, your `AssigneeCap`, the controller, and the hot-potato. All are consumed atomically.

**Note:** completion is also allowed from the **Disputed** state — you can complete the task even while a dispute is active.

## After Completion

- **Claim rewards:** `claim_reward_item<T>` — transfers reward items to your address.
- **Reclaim collateral:** `assignee_reclaim_collateral<T>` — returns your deposited collateral.

## Disputes

If a dispute adjudicator is configured, you can raise a dispute while **Assigned**:

1. **`initiate_dispute`** — provide a reason (bytes). The task moves to Disputed and a `DisputeResolution` token is created for the adjudicator.
2. The adjudicator reviews and either:
   - **`resolve_dispute(true)`** — rules in your favour → DisputeResolvedInFavourOfAssignee.
   - **`resolve_dispute(false)`** — rules against you → Cancelled. The owner can claim your collateral.
   - **`delete_dispute_token`** — ignores the dispute. You remain in Disputed but can still complete.
3. If resolved in your favour, you choose:
   - **`assignee_chooses_to_continue_with_task`** — back to Assigned, continue working.
   - **`assignee_chooses_to_end_task_after_dispute`** — finalise. You can reclaim collateral.

The adjudicator can also **`extend_deadline_during_dispute`** to give more time (must be in the future, within 365 days of current time).

## Abandoning a Task

**`abandon`** — voluntarily give up the task. The task moves to Abandoned and:
- Your `AssigneeCap` is consumed.
- **You forfeit any deposited collateral** (it stays with the task for the owner).
- The owner can move the task back to Pending and reconfigure/reassign it.

You cannot abandon if you have the activity controller checked out (return it first).

## Trust Considerations

Before accepting a task, consider:

- **Who is the current task owner?** The owner address and `TaskOwnerCap` are visible on-chain. Ownership can be transferred, so check the current owner, not just the creator.
- **Is the activity controller trustworthy?** Review its source package. A malicious controller could make completion impossible or trivially easy. The `insecure_test_activity_and_test.move` file in the repo demonstrates how a poorly written controller can be exploited.
- **Is the dispute adjudicator trustworthy?** The adjudicator has the power to cancel the task (ruling against you) or extend the deadline. There is no on-chain enforcement of fairness.
- **Collateral risk.** If the deadline passes while you are assigned and the owner cancels, your collateral goes to the owner. Manage your time and communicate if you need more time.
- **Terms versioning.** If the owner moves the task back to Pending and reconfigures it, the terms version increments. Any `AssignmentRequest` you hold becomes stale and will be rejected. Re-check the task before re-requesting.
