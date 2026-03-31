# Task State Machine

The lifecycle of a `TreeTask` is governed by a 10-state machine. Each state defines which operations are permitted and who may trigger them.

## States

| State | Description | Final? |
|-------|-------------|--------|
| **Pending** | Created, configurable. Items, rewards, controllers, and settings can be changed. | No |
| **Open** | Open for assignment. Configuration is locked (terms frozen). | No |
| **Assigned** | An assignee has been accepted. Work is in progress. | No |
| **Disputed** | The assignee has raised a dispute. Requires a configured adjudicator. | No |
| **DisputeResolvedInFavourOfAssignee** | Adjudicator ruled for the assignee. Assignee chooses next step. | No |
| **AssigneeEndedAfterFavourableDispute** | Assignee chose to end the task after winning a dispute. | Yes |
| **Abandoned** | Assignee voluntarily gave up the task. Owner may reopen. | No |
| **Complete** | Assignee completed the task. Rewards and collateral claimable. | Yes |
| **Cancelled** | Owner cancelled the task (deadline must have passed if assigned). | Yes |
| **Cleanup** | Final housekeeping state. Task can be deleted once containers are empty. | Yes |

"Final" (finalised) states, plus Pending and Cleanup, allow task deletion (once all internal containers are emptied).

## Time Constants

| Constant | Value | Purpose |
|----------|-------|---------|
| `DEFAULT_DEADLINE_OFFSET_MS` | 365 days | Default deadline applied at task creation |
| `CLEANUP_FINALISED_DELAY_MS` | 30 days | Time after finalisation before cleanup is allowed |
| `CLEANUP_DISPUTE_GRACE_PERIOD_MS` | 60 days | Extended grace period when a dispute was resolved |

## Text Diagram

```
                                    ┌─────────────────────────┐
                                    │         Pending         │
                                    │  (configurable by owner)│
                                    └────────────┬────────────┘
                                                 │ open_task (owner)
                                                 ▼
                          ┌──────────────────────────────────────────┐
           move_task_to_  │                  Open                    │
           pending (owner)│          (awaiting assignment)           │◄──────────┐
           ┌──────────────└──────────┬───────────────────────────────┘           │
           │                         │ assign / assign_with_collateral /        │
           ▼                         │ assign_with_eligibility_ticket /         │
        Pending                      │ assign_with_reviewed_request /           │
          ▲                          │ (+ collateral variants)                  │
          │                          ▼                                          │
          │              ┌───────────────────────┐  abandon (assignee)          │
          │              │       Assigned         │─────────────────►┌───────────┴──┐
          │              │   (work in progress)   │                  │  Abandoned   │
          │              └────┬──────┬──────┬─────┘                  │              │
          │                   │      │      │                        └──────────────┘
          │ move_task_to_     │      │      │ initiate_dispute
          │ pending (owner)───┘      │      │ (assignee)
          │ [from Abandoned]         │      │
          │                          │      ▼
          │              complete /  │  ┌───────────────────────┐
          │    complete_with_        │  │       Disputed        │
          │    activity_ticket       │  │  (awaiting resolution)│
          │          (assignee)      │  └──────┬────────┬───────┘
          │                          │         │        │
          │                          │         │        │ resolve_dispute
          │                          │         │        │ (adjudicator, in favour)
          │                          │         │        ▼
          │                          │         │  ┌─────────────────────────────────┐
          │                          │         │  │ DisputeResolvedInFavourOfAssignee│
          │                          │         │  └──────────┬──────────────────────┘
          │                          │         │             │
          │                          │         │    ┌────────┴────────┐
          │                          │         │    │                 │
          │                          │         │    ▼                 ▼
          │                          │         │  continue        end task
          │                          │         │  (assignee)      (assignee)
          │                          │         │    │                 │
          │                          │         │    ▼                 ▼
          │                          ▼         │  Assigned    ┌──────────────────┐
          │                   ┌────────────┐   │              │AssigneeEndedAfter│
          │                   │  Complete   │   │              │FavourableDispute │
          │                   │            │   │              └────────┬─────────┘
          │                   └──────┬─────┘   │                      │
          │                          │         │ resolve_dispute       │
          │                          │         │ (adjudicator,        │
          │                          │         │  against)            │
          │                          │         ▼                      │
          │                          │  ┌────────────┐                │
          │                          │  │ Cancelled  │                │
          │                          │  └──────┬─────┘                │
          │                          │         │                      │
          │                          ▼         ▼                      ▼
          │                   ┌────────────────────────────────────────────┐
          │                   │  move_task_to_cleanup (owner, after delay) │
          │                   │                Cleanup                     │
          │                   │     (delete_task when containers empty)    │
          │                   └───────────────────────────────────────────┘
          │
    cancel (owner)  ◄── Pending or Open: always allowed
                    ◄── Assigned: only after deadline has passed
                        (also via cancel_assigned which requires AssigneeCap)
```

**Notes on the text diagram:**

- `complete` and `complete_with_activity_ticket` can also be called from the **Disputed** state (the assignee can complete while disputed).
- `cancel` from Assigned requires the deadline to have passed. `cancel_assigned` provides a shortcut when the owner is also the assignee.
- `resolve_dispute(against)` moves the task to **Cancelled**.
- `resolve_dispute(in favour)` moves to **DisputeResolvedInFavourOfAssignee**, where the assignee chooses to **continue** (back to Assigned) or **end** (to AssigneeEndedAfterFavourableDispute).
- The adjudicator can also `delete_dispute_token` without resolving, leaving the task in Disputed; the assignee can still complete from this state.
- `extend_deadline_during_dispute` allows the adjudicator to extend the deadline while the task is disputed.

## Mermaid Diagram

```mermaid
stateDiagram-v2
    [*] --> Pending : create_task / create_shared_task

    Pending --> Open : open_task (owner)
    Pending --> Cancelled : cancel (owner)

    Open --> Assigned : assign* (assignee)
    Open --> Pending : move_task_to_pending (owner)
    Open --> Cancelled : cancel (owner)

    Assigned --> Complete : complete / complete_with_activity_ticket (assignee)
    Assigned --> Disputed : initiate_dispute (assignee)
    Assigned --> Abandoned : abandon (assignee)
    Assigned --> Cancelled : cancel (owner, after deadline)

    Disputed --> Complete : complete / complete_with_activity_ticket (assignee)
    Disputed --> DisputeResolvedInFavour : resolve_dispute(true) (adjudicator)
    Disputed --> Cancelled : resolve_dispute(false) (adjudicator)

    DisputeResolvedInFavour --> Assigned : assignee_chooses_to_continue_with_task
    DisputeResolvedInFavour --> AssigneeEnded : assignee_chooses_to_end_task_after_dispute

    Abandoned --> Pending : move_task_to_pending (owner)

    Complete --> Cleanup : move_task_to_cleanup (owner, 30d delay)
    Cancelled --> Cleanup : move_task_to_cleanup (owner, 30d delay)
    AssigneeEnded --> Cleanup : move_task_to_cleanup (owner, 30d delay)

    Cleanup --> [*] : delete_task (owner, containers empty)

    state "DisputeResolvedInFavourOfAssignee" as DisputeResolvedInFavour
    state "AssigneeEndedAfterFavourableDispute" as AssigneeEnded
```

## Transition Reference

| From | To | Function | Triggered By | Preconditions |
|------|----|----------|-------------|---------------|
| — | Pending | `create_task` / `create_shared_task` | Anyone | Requires a `TaskOwnerCap` |
| Pending | Open | `open_task` | Owner | Deadline must be in the future |
| Pending | Cancelled | `cancel` | Owner | — |
| Open | Assigned | `assign` | Anyone (assignee) | No eligibility or collateral required |
| Open | Assigned | `assign_with_collateral` | Anyone | Correct collateral type and amount |
| Open | Assigned | `assign_with_eligibility_ticket` | Anyone | Valid `EligibilityTicket` |
| Open | Assigned | `assign_with_reviewed_request` | Anyone | Approved `AssignmentRequest` |
| Open | Assigned | (+ collateral variants of above) | Anyone | Both collateral and ticket/request |
| Open | Pending | `move_task_to_pending` | Owner | — |
| Open | Cancelled | `cancel` | Owner | — |
| Assigned | Complete | `complete` | Assignee | No activity controller set |
| Assigned | Complete | `complete_with_activity_ticket` | Assignee | Valid `ActivityCompletionTicket` |
| Assigned | Disputed | `initiate_dispute` | Assignee | Adjudicator must be configured |
| Assigned | Abandoned | `abandon` | Assignee | Controller must not be checked out |
| Assigned | Cancelled | `cancel` | Owner | Deadline must have passed |
| Assigned | Cancelled | `cancel_assigned` | Owner (who is also assignee) | Shortcut — owner is assignee |
| Disputed | Complete | `complete` / `complete_with_activity_ticket` | Assignee | Same as from Assigned |
| Disputed | DisputeResolvedInFavour | `resolve_dispute(true)` | Adjudicator | Matching `DisputeResolution` token |
| Disputed | Cancelled | `resolve_dispute(false)` | Adjudicator | Matching `DisputeResolution` token |
| DisputeResolvedInFavour | Assigned | `assignee_chooses_to_continue_with_task` | Assignee | — |
| DisputeResolvedInFavour | AssigneeEnded | `assignee_chooses_to_end_task_after_dispute` | Assignee | — |
| Abandoned | Pending | `move_task_to_pending` | Owner | — |
| Complete | Cleanup | `move_task_to_cleanup` | Owner | 30 days since completion |
| Cancelled | Cleanup | `move_task_to_cleanup` | Owner | 30 days since cancellation |
| AssigneeEnded | Cleanup | `move_task_to_cleanup` | Owner | 60 days (dispute grace period) |
| Cleanup | (deleted) | `delete_task` | Owner | All internal containers empty |
