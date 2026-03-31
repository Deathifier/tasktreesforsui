# Third-Party Developer Guide

This guide covers how to extend the Task Trees For Sui system by building custom controllers and integrating with the task lifecycle.

## Architecture Overview

The task system is split into a core module (`tasktreesforsui`) and two pluggable extension points:

```
┌──────────────────────────────────────────────────┐
│                  tasktreesforsui                  │
│          (state machine, escrow, API)            │
│                                                  │
│   ┌──────────────┐      ┌────────────────────┐   │
│   │ activity_core │      │ eligibility_core    │   │
│   │  (ticket +    │      │  (ticket +          │   │
│   │   hot-potato) │      │   hot-potato)       │   │
│   └──────┬───────┘      └────────┬───────────┘   │
└──────────┼───────────────────────┼───────────────┘
           │                       │
    ┌──────▼───────┐      ┌───────▼──────────────┐
    │ Your Activity │      │ Your Eligibility      │
    │  Controller   │      │  Controller           │
    │ (3rd-party    │      │ (3rd-party package)   │
    │  package)     │      │                       │
    └──────────────┘      └──────────────────────┘
```

Third-party controllers are separate Move packages that wrap one of the core types. The task module never calls into your package — it only stores/retrieves your controller object and validates tickets produced by the cores you hold.

## Activity Controllers

An activity controller defines what the assignee must do to complete a task.

### Creating a Controller

1. **Task owner creates the core:** `create_activity_core_for_task` returns an `activity_core::ActivityCore` object. This is a `public(package)` function — only the `tasktreesforsui` package can create cores.

2. **Wrap it in your controller struct:**
```move
public struct MyActivity has key, store {
    id: UID,
    inner: activity_core::ActivityCore,
    // ... your custom fields
}
```

The `key + store` abilities are required — the task stores your controller in a dynamic object field.

3. **Task owner attaches it:** `set_activity_controller<MyActivity>` stores your controller inside the task.

### The Completion Flow

1. Assignee calls `assignee_take_activity_controller<MyActivity>` — receives `(MyActivity, ForceReturnOfActivityController)`.
2. Assignee interacts with your controller (progress, actions, etc.).
3. When ready, your controller mints a ticket:
```move
activity_core::mint_completion_ticket<MyActivity>(&self.inner, self)
```
This returns an `ActivityCompletionTicket` — a hot-potato (no abilities) that must be consumed in the same transaction.

4. Assignee calls `complete_with_activity_ticket<MyActivity>` — the task module deconstructs the ticket, verifies the `task_id` and `controller_id` match, consumes the controller and hot-potato, and marks the task Complete.

### Reference Implementation

See `sources/sample_activity.move`:
- `new_sample_activity_with_core` — wraps a core with a progress counter and required threshold.
- `record_progress` — increments progress.
- `signal_completion` — checks `progress >= required_progress` then mints a ticket.
- `details` / `set_details` — optional metadata read/write by the assignee-holder.

### Public Access (Open-to-All)

If the task owner calls `configure_activity_controller_open_to_all`, then anyone (not just the assignee) can take the controller via `anyone_take_activity_controller`. This is useful for controllers that need public inspection or interaction. The same hot-potato return pattern applies via `anyone_return_activity_controller`.

## Eligibility Controllers

An eligibility controller gates who can be assigned to a task.

### Creating a Controller

Same pattern as activity controllers:

1. **Core creation:** `create_eligibility_core_for_task` returns an `eligibility_core::EligibilityCore`.
2. **Wrap it:**
```move
public struct MyEligibility has key, store {
    id: UID,
    inner: eligibility_core::EligibilityCore,
    // ... your custom fields
}
```
3. **Attach:** `set_eligibility_controller<MyEligibility>`.

### The Assignment Flow

1. Anyone calls `anyone_take_eligibility_controller<MyEligibility>` — receives `(MyEligibility, ForceReturnOfEligibilityController)`.
2. Caller interacts with your controller to check eligibility.
3. Your controller mints a ticket:
```move
eligibility_core::mint_eligibility_ticket<MyEligibility>(&self.inner, self)
```
Returns an `EligibilityTicket` (hot-potato).

4. Caller returns the controller: `anyone_return_eligibility_controller`.
5. Caller uses the ticket with `assign_with_eligibility_ticket` (or the collateral variant).

### Reference Implementation

See `sources/sample_eligibility.move`:
- `new_sample_eligibility_with_core` — wraps a core with an optional allowed-assignee address.
- `issue_ticket_for_assignee` — checks allowed-assignee match, then mints ticket.
- `delete_eligibility_and_core` — cleanup function.

## Security Considerations

### NEVER Expose the Inner Core

The most critical security rule: **do not expose a public reference to your inner `ActivityCore` or `EligibilityCore`**.

If you do, anyone can call `activity_core::mint_completion_ticket` or `eligibility_core::mint_eligibility_ticket` directly, bypassing all your validation logic.

**Anti-example:** The file `tests/insecure_test_activity_and_test.move` in the repo deliberately demonstrates this vulnerability:

```move
/// Insecure API: exposes the core reference directly.
public fun exposed_core_ref(activity: &InsecureActivity): &activity_core::ActivityCore {
    &activity.inner
}
```

An assignee can then call `activity_core::mint_completion_ticket(exposed_core_ref(&controller), &controller)` without satisfying any business logic. The test `test_assignee_bypass_with_insecure_controller_api` proves this exploit compiles and works.

**Best practice:** Keep the `inner` field private and only mint tickets through gate-kept public functions like `signal_completion()` that verify your requirements are met before minting.

### Hot-Potato Enforcement

The `ForceReturnOfActivityController` and `ForceReturnOfEligibilityController` tokens have no abilities — they must be consumed in the same transaction they were created. This prevents a controller from being taken and not returned.

### Ticket Verification

When `complete_with_activity_ticket` is called, the task module deconstructs the ticket and checks:
- The `task_id` matches the task being completed.
- The `controller_id` matches the controller that was stored in the task.

This prevents cross-task ticket reuse.

### CollateralDepositProof

The `CollateralDepositProof` (no abilities) ensures collateral deposit and assignment happen atomically. An assignee cannot deposit collateral and then back out — nor can they be assigned without the deposit being verified.

### Terms Versioning

`AssignmentRequest` objects bind to a specific `terms_version`. If the owner reconfigures the task (incrementing the version), stale requests are automatically rejected. This prevents using an approval that was granted under different terms.

## Cleanup Responsibilities

When a task is being deleted, all internal containers must be empty:

- **Controllers** must be removed: `clear_activity_controller` / `clear_eligibility_controller` return the controller object to the owner.
- **Your controller** should have a public `delete_*` function that destroys it and its inner core. Both `ActivityCore` and `EligibilityCore` have the `drop` ability, so they are consumed when your struct is destructured.
- **Example:** `sample_activity::delete_activity_and_core`, `sample_eligibility::delete_eligibility_and_core`.

A poorly written controller that doesn't provide a destruction path will prevent itself from being deleted. However, the controller can always be removed from the task (by the owner) and the task itself can still be deleted.

## Assignment Request Flow (For Providers)

If you are building a provider system (off-chain or hybrid):

1. The task owner configures your address as the eligibility provider via `configure_eligibility`.
2. A potential assignee calls `create_assignment_request` — creates an `AssignmentRequest` object tied to the task and terms version, transfers it to the assignee.
3. The assignee transfers the request to your provider address.
4. You call `review_assignment_request` — stamps the request Approved or Rejected.
5. You transfer the reviewed request back to the assignee.
6. The assignee uses it with `assign_with_reviewed_request`.

You can build an off-chain service that monitors for incoming `AssignmentRequest` objects, evaluates eligibility through any mechanism, and responds with reviews.

## Dispute Adjudicator Flow

If you are building a dispute resolution system:

1. The task owner configures your address as adjudicator via `configure_dispute_adjudicator`.
2. When a dispute is raised (`initiate_dispute`), a `DisputeResolution` token is created and transferred to your address.
3. You can:
   - `resolve_dispute(true)` — rule in favour of the assignee.
   - `resolve_dispute(false)` — rule against (task is cancelled).
   - `extend_deadline_during_dispute` — grant more time (must be future, within 365 days).
   - `delete_dispute_token` — decline to adjudicate (equivalent to ignoring).

## Integrating with the dApp

The demonstration dApp under `dapps/tasktreesforsui_demonstration/` provides a reference for frontend integration:

- **Stack:** React 19, Vite, Radix UI, `@mysten/dapp-kit-react`, `@tanstack/react-query`, `react-d3-tree`.
- **GraphQL queries** fetch task data from the Sui indexer.
- **Transaction execution** via dapp-kit's signing and sponsored transactions (EVE Frontier specific).
- The dApp's `readme.md` covers setup: `pnpm install && pnpm dev`.

Key integration points:
- Tasks are shared objects queried by type.
- `TaskOwnerCap` objects are owned objects queried by owner address.
- All state transitions are executed as Move calls within Programmable Transaction Blocks (PTBs).
- Hot-potato patterns require multiple Move calls within a single PTB (e.g. take controller → interact → return controller).

## On-Chain Data Visibility

All task data is publicly visible on-chain. If your controller requires encrypted or private information, implement encryption within your controller module. The task system itself does not provide confidentiality.
