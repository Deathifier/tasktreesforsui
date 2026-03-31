
// Design decision notes.

// Task immutability: Once a task is opened, the intent is that its configuration does not change.
// This is not strictly true for eligibility, as it trusts an external provider to enforce
// eligibility rules; however that is a trade-off between strict enforcement and ease of use by
// third parties of varying capabilities. Once the task is assigned it is effectively immutable.

// Eligibility: To keep things simple for third-party use, eligibility checks are not enforced
// on-chain or within the module. Instead, if an eligibility provider is set, that provider is
// trusted by the task creator to be honest in executing eligibility logic.
// The task creator can specify the policy to use (to avoid the need for the provider to maintain
// a mapping of task to policy); however, this module does not enforce use of that specific logic.
// This also makes simple eligibility restrictions easier: to limit to owner only, the task creator
// just sets themselves as the provider, and similarly a task can be opened to a group by
// designating that group's managing object/entity as the provider.

// Task Linking:
// IDs provided for parent and next are for visual use and assignee guidance only.
// They are not validated for correctness (e.g. whether the other task even exists),
// and are also not checked for circular references.

// Object Creation and Ownership:
// Create a TaskOwnerCap to manage your tasks and create tasks with that cap. You can
// have multiple caps to help organise your tasks, merge caps, transfer tasks between
// caps, and transfer the entire cap to someone else via public transfer methods.
// Tasks can be created for private use (unshared) or for sharing with others (shared).
// Unshared is the "I want to do something" approach.
// Shared tasks are accessible to anyone, which covers "We want to do something" and
// "We want someone else to do something".

// Eligibility flow summary:
// - Owner creates task (Pending) and may call `configure_eligibility` while Pending.
//   * If `eligibility_provider = None` anyone may assign via `assign` (if no collateral).
//   * If `eligibility_provider = Some(addr)` assignment is provider-gated and uses
//     the stamped-request flow instead of legacy tickets.
// - Requester calls `create_assignment_request()` to produce an owned `AssignmentRequest`.
//   The request binds (task_id, requester, terms_version) and can be transferred to the provider.
// - Provider calls `review_assignment_request(&mut request, approve)` which mutates the
//   `AssignmentRequest` in-place, stamping Approved/Rejected and recording reviewer + timestamp.
// - Requester consumes an Approved request via `assign_with_reviewed_request()` (no collateral)
//   or `assign_with_reviewed_request_and_collateral()` when collateral is required. The request
//   must match the task and terms_version, and the reviewer must equal the configured provider.
// - Collateral flow (optional): owner configures `collateral_coin_type` and `collateral_coin_amount`.
//   Assignee deposits exact-typed collateral via `provide_collateral<T>()`, receiving a
//   `CollateralDepositProof` (hot-potato proof) which must be consumed in the same transaction as
//   the matching `assign_with_*_and_collateral()` call. Collateral is escrowed in the task's
//   `held_collateral_from_assignee` and later returned via `assignee_reclaim_collateral<T>()`
//   or `owner_remove_collateral<T>()` (both return `coin::Coin<T>` to the caller).
// - Reconfiguring eligibility increments `terms_version`, invalidating stale requests from
//   earlier terms.

// Item handling for rewards, items to be provided, and collateral:
// - Storage: `reward`, `items_to_be_provided_to_assignee`, and
//   `held_collateral_from_assignee` are `object_bag::ObjectBag` fields
//   on `TreeTask` used to escrow rewards, provided items, and collateral.
// - Owner deposits: owner adds rewards/items while the task is `Pending`
//   via `add_reward_item` / `add_item_for_assignee` (owner-only, Pending-only).
// - Collateral config & deposit: owner sets `collateral_coin_type` and
//   `collateral_coin_amount` via `configure_collateral<T>()`; assignee
//   deposits an exact-typed `coin::Coin<T>` with `provide_collateral<T>()`
//   while the task is `Open` (enforced type+amount). The coin is escrowed
//   into `held_collateral_from_assignee` and `collateral_provider` is set.
// - Same-tx proof: `provide_collateral` returns a hot-potato
//   `CollateralDepositProof` (no abilities) that must be consumed in the
//   same transaction by `assign_with_collateral` or
//   `assign_with_reviewed_request_and_collateral()` to complete assignment.
// - Retrieval: on success assignee calls `assignee_reclaim_collateral<T>()`; on
//   cancel owner calls `owner_remove_collateral<T>()`. Both return
//   `coin::Coin<T>` to the caller (caller decides transfer/burn for composability).
// - DESIGN NOTE: Coin<T> is being used with exact values only as potential future changes may allow arbitrary
//   items as collateral, where the concept would then be "this Item is being held as collateral" and not "this Coin<T> is being held as collateral".
//   Thus by taking the object, instead of full Coin handling (e.g. splitting it and taking only part of the balance), the future intent is communicated and
//   front-end systems can design around that concept, potentially making it easier to migrate in the future to a more generalised "collateral item" system.

// Task completion and activity controllers:
// The key challenge is creating an environment in which third parties can build any logic
// in their own modules and have that logic control the progression and completion of a task,
// whilst still maintaining a secure and provable pathway for that module to signal completion
// to the task module, given that the assignee has direct access to the controller object and
// may have malicious intent to forge or manipulate completion signals.
// The approach taken assumes the following trust model:
// 1. TaskTreesForSui - trusted.
// 2. Activity Core - trusted.
// 3. Sample Activity (representative of third-party packages and modules) - NOT trusted.

/// Module: tasktreesforsui
/// Description: Task tree management, including task creation, assignment, completion, and capability management.
/// Intended to be flexible and extensible whilst remaining robust and secure, it seeks to address challenges faced when users think "I want to do something", "We want to do something", and "We want someone else to do something".
module tasktreesforsui::tasktreesforsui;

// === Imports ===
use std::string;
use std::type_name;
use sui::clock::{Self, Clock};
use sui::coin;
use sui::event;
use sui::linked_table;
use sui::object_bag;
use tasktreesforsui::activity_core;
use tasktreesforsui::eligibility_core;

// === Errors ===


// --- Task State Errors ---


#[error]
const ETaskNotPending: vector<u8> = b"The task is not pending.";


#[error]
const ETaskNotOpen: vector<u8> = b"The task is not open for assignment.";


#[error]
const ETaskNotAssigned: vector<u8> = b"The task is not assigned.";


#[error]
const ETaskNotComplete: vector<u8> = b"The task is not complete.";


#[error]
const ETaskNotInValidState: vector<u8> = b"The task is not in a valid state for the requested operation.";


#[error]
const ECannotMoveToPending: vector<u8> = b"The task cannot be moved to pending from its current state.";


#[error]
const ETaskNotCancellable: vector<u8> = b"The task cannot be cancelled in its current state";


#[error]
const ETaskNotDisputed: vector<u8> = b"The task is not in dispute.";


#[error]
const ETaskNotEligible: vector<u8> = b"The task is not currently eligible for acceptance.";


#[error]
const ETaskNotInDisputeResolvedInFavourOfAssigneeState: vector<u8> = b"The task is not in dispute resolved in favour of assignee state.";


#[error]
const ETaskNotInCollateralRemovalState: vector<u8> = b"Owner may only remove collateral while the task is Pending, Cancelled, or in Cleanup.";


#[error]
const ENotEnoughTimeForCleanup: vector<u8> = b"Not enough time has passed to move task to Cleanup.";


// --- Ownership & Authorization Errors ---


#[error]
const ETaskNotInOwnerCap: vector<u8> = b"The task is not tracked by the provided owner cap.";


#[error]
const ENotAssignee: vector<u8> = b"The user does not own the assignee capability.";


#[error]
const EAssigneeTaskMismatch: vector<u8> = b"The assignee capability does not match the provided task.";


#[error]
const ENotAdjudicator: vector<u8> = b"You are not the configured dispute adjudicator for this task.";


#[error]
const ESharedTaskRequired: vector<u8> = b"This operation requires a shared task.";


// --- Deadline Errors ---


#[error]
const EDeadlineNotFuture: vector<u8> = b"The deadline must be after the current time.";


#[error]
const EDeadlineTooFar: vector<u8> = b"The deadline extension exceeds the maximum allowed offset.";


// --- Eligibility Errors ---


#[error]
const EEligibilityConfigInvalid: vector<u8> = b"Eligibility configuration is invalid.";


#[error]
const EEligibilityProviderMissing: vector<u8> = b"Task does not have an eligibility provider configured.";


#[error]
const EEligibilityProviderOnly: vector<u8> = b"Only the configured eligibility provider can issue tickets.";


#[error]
const EEligibilityProviderTicketRequired: vector<u8> = b"Eligibility Provider ticket is required for this task.";


#[error]
const EEligibilityProviderTicketNotRequired: vector<u8> = b"Eligibility Provider ticket is not required for this task.";


#[error]
const EEligibilityTicketMismatch: vector<u8> = b"Eligibility ticket does not match this task.";


// --- Assignment Request Errors ---


#[error]
const EAssignmentRequestTaskMismatch: vector<u8> = b"Assignment request does not match the provided task.";


#[error]
const EAssignmentRequestVersionMismatch: vector<u8> = b"Assignment request does not match current task terms version.";


#[error]
const EAssignmentRequestRequesterOnly: vector<u8> = b"Only the requester can manage the assignment request.";


#[error]
const EAssignmentRequestAlreadyReviewed: vector<u8> = b"Assignment request has already been reviewed.";


#[error]
const EAssignmentRequestNotApproved: vector<u8> = b"Assignment request is not approved.";


#[error]
const EAssignmentRequestProviderMismatch: vector<u8> = b"Assignment request reviewer does not match the task provider.";


// --- Collateral Errors ---


#[error]
const ECollateralNotConfigured: vector<u8> = b"Collateral is not configured for this task.";


#[error]
const ECollateralRequired: vector<u8> = b"Collateral is required for this task.";


#[error]
const ECollateralAlreadyProvided: vector<u8> = b"Collateral has already been provided for this task.";


#[error]
const ECollateralMissing: vector<u8> = b"Collateral has not been provided for this task.";


#[error]
const ECollateralWrongType: vector<u8> = b"Provided collateral coin type does not match task requirement.";


#[error]
const ECollateralWrongAmount: vector<u8> = b"Provided collateral coin value does not match task requirement.";


#[error]
const ECollateralAmountZero: vector<u8> = b"Collateral amount must be greater than zero.";


#[error]
const ECollateralProofMismatch: vector<u8> = b"Collateral proof does not match task or sender.";


#[error]
const EOpenToAllMutuallyExclusiveWithCollateral: vector<u8> = b"Open-to-all activity controller is mutually exclusive with collateral.";


#[error]
const EOpenWhileCollateralEscrowed: vector<u8> = b"Cannot open task while collateral is escrowed.";


// --- Item Errors ---


#[error]
const EItemNotFound: vector<u8> = b"The item ID was not found in the specified escrow table.";


// --- Deletion Errors ---


#[error]
const EDeletingTaskWhenCollateralNotEmpty: vector<u8> = b"Cannot delete task: collateral container is not empty.";


#[error]
const EDeletingTaskWhenRewardNotEmpty: vector<u8> = b"Cannot delete task: reward container is not empty.";


#[error]
const EDeletingTaskWhenAssigneeItemsNotEmpty: vector<u8> = b"Cannot delete task: assignee items container is not empty.";


#[error]
const EDeletingTaskWhenActivityControllerNotEmpty: vector<u8> = b"Cannot delete task: activity controller container is not empty.";


#[error]
const EDeletingTaskWhenEligibilityControllerNotEmpty: vector<u8> = b"Cannot delete task: eligibility controller container is not empty.";


// --- Activity Controller Errors ---


#[error]
const EActivityControllerMissing: vector<u8> = b"Activity controller not configured for this task.";


#[error]
const EActivityControllerAlreadySet: vector<u8> = b"An activity controller is already configured for this task.";


#[error]
const EActivityControllerMismatch: vector<u8> = b"Provided controller object does not match configured controller.";


#[error]
const EActivityControllerCheckedOut: vector<u8> = b"Activity controller is checked out; it must be returned before this operation.";


#[error]
const EActivityControllerNotCheckedOut: vector<u8> = b"Activity controller is not checked out by the caller.";


#[error]
const EActivityControllerHotPotatoMismatch: vector<u8> = b"Activity controller hot-potato token does not match this task or controller.";


#[error]
const EActivityControllerConfigured: vector<u8> = b"Activity controller configured; use controller-driven completion.";


#[error]
const EActivityControllerSlotNotEmpty: vector<u8> = b"Activity controller slot not empty when returning controller.";


#[error]
const EActivityControllerNotOpenToAll: vector<u8> = b"Activity controller is not open to public checkout for this task.";


#[error]
const ECompletionProofMismatch: vector<u8> = b"Completion ticket does not match this task.";


// --- Eligibility Controller Errors ---


#[error]
const EEligibilityControllerAlreadySet: vector<u8> = b"An eligibility controller is already configured for this task.";


#[error]
const EEligibilityControllerMissing: vector<u8> = b"Eligibility controller not configured for this task.";


#[error]
const EEligibilityControllerMismatch: vector<u8> = b"Provided eligibility controller object does not match configured controller.";


#[error]
const EEligibilityControllerCheckedOut: vector<u8> = b"Eligibility controller is checked out; it must be returned before this operation.";


#[error]
const EEligibilityControllerNotCheckedOut: vector<u8> = b"Eligibility controller is not checked out by the caller.";


#[error]
const EEligibilityControllerHotPotatoMismatch: vector<u8> = b"Eligibility controller hot-potato token does not match this task or controller.";


#[error]
const EEligibilityControllerSlotNotEmpty: vector<u8> = b"Eligibility controller slot not empty when returning controller.";


#[error]
const EEligibilityControllerMutuallyExclusiveWithProvider: vector<u8> = b"Eligibility controller is mutually exclusive with eligibility provider.";


#[error]
const EEligibilityControllerTicketRequired: vector<u8> = b"Eligibility Controller ticket is required for this task.";


#[error]
const EEligibilityControllerTicketNotRequired: vector<u8> = b"Eligibility Controller ticket is not required for this task.";


// --- Dispute Errors ---


#[error]
const EDisputeAdjudicatorNotConfigured: vector<u8> = b"No dispute adjudicator has been configured for this task.";


#[error]
const EDisputeTokenMismatch: vector<u8> = b"The dispute resolution token does not match this task.";


// === Constants ===
const COLLATERAL_SLOT_KEY: u8 = 0;
const ACTIVITY_CONTROLLER_SLOT_KEY: u8 = 1;
const ELIGIBILITY_CONTROLLER_SLOT_KEY: u8 = 2;


// Time constants (milliseconds)
const CLEANUP_FINALISED_DELAY_MS: u64 = 2_592_000_000; // 30 days
const CLEANUP_DISPUTE_GRACE_PERIOD_MS: u64 = 5_184_000_000; // 60 days
const DEFAULT_DEADLINE_OFFSET_MS: u64 = 31_536_000_000; // 365 days (1 year)


// === Enums + Structs ===

/// Enum defining valid task state.
/// A state noted as finalised allows cleanup, as do the Pending and Cleanup states.
public enum TaskState has copy, drop, store {
    Pending,                            // Created but not open for acceptance, tasks can be configured and destroyed.
    Open,                               // Open for acceptance but not yet accepted, tasks can move back to Pending.
    Assigned,                           // Accepted by an assignee but not yet complete.
    Disputed,                           // In dispute by assignee.
    DisputeResolvedInFavourOfAssignee,  // Dispute has been resolved in favour of the assignee.
    AssigneeEndedAfterFavourableDispute,// Assignee chose to end task after winning dispute, finalised state.
    Abandoned,                          // Assignee voluntarily abandoned the task; owner may reopen by moving back to Pending.
    Complete,                           // Task has been completed, finalised state.
    Cancelled,                          // Task has been cancelled, finalised state.
    Cleanup,                            // Task is in cleanup state, finalised and final state.
}

/// Outcome of a provider's review of an `AssignmentRequest`.
public enum AssignmentRequestOutcome has copy, drop, store {
    Pending,
    Approved,
    Rejected,
}

/// Task owner capability. Intended to be one per task creator, however multiples can be created and stored for selective use (e.g. to group tasks) and administration.
/// Stores its children in a dynamic collection to reduce storage overhead.
public struct TaskOwnerCap has key, store {
    id: UID,
    tasks: linked_table::LinkedTable<ID, ID>
}

/// Assignee capability, transferred to the assignee when a task is assigned.
/// Proves the holder is the current assignee of the referenced task.
public struct AssigneeCap has key {
    id: UID,
    task: ID,
}

/// Request object that an aspiring assignee creates and sends to the configured
/// eligibility provider for review. Binds the requester to a specific task and
/// terms version so stale requests are automatically invalidated.
public struct AssignmentRequest has key, store {
    id: UID,
    task: ID,
    requester: address,
    terms_version: u64,
    outcome: AssignmentRequestOutcome,
    reviewed_by: Option<address>,
    reviewed_ms: Option<u64>,
}

/// Dispute resolution token: created when an assignee raises a dispute and transferred to the configured adjudicator.
/// Contains the dispute reason and the address that raised it. The token does not store the adjudicator address;
/// adjudicator authority is represented by the token's owner and the task's `dispute_adjudicator` field.
public struct DisputeResolution has key {
    id: UID,
    task: ID,
    reason: vector<u8>,
    disputeraisedby: address,
}

/// Hot-potato proof (no abilities) returned by `provide_collateral`. Must be consumed
/// in the same transaction by the matching `assign_with_*_and_collateral` call.
public struct CollateralDepositProof {
    task: ID,
    assignee: address,
}

/// Hot-potato token given to assignee when they take custody of an activity controller.
/// Plain value (no abilities). Consumed by `assignee_return_activity_controller` to ensure
/// the returned activity controller matches the one taken.
public struct ForceReturnOfActivityController {
    task: ID,
    controller: ID,
}

/// Hot-potato token given to callers who take custody of an eligibility controller.
/// Plain value (no abilities). Consumed by `anyone_return_eligibility_controller` to ensure
/// the returned eligibility controller matches the one taken.
public struct ForceReturnOfEligibilityController {
    task: ID,
    controller: ID,
}

/// Core Tree Task
public struct TreeTask has key {
    id: UID,
    created_by: address,
    is_shared: bool,
    name: string::String,
    description: string::String,
    assignee: Option<address>,

    created_ms: u64,
    accepted_ms: Option<u64>,
    ended_ms: Option<u64>,

    parent_id: Option<ID>,
    next_id: Option<ID>,
    deadline_ms: u64,

    eligibility_provider: Option<address>,
    eligibility_policy_ref: Option<vector<u8>>,
    terms_version: u64,
    state: TaskState,

    collateral_coin_type: Option<type_name::TypeName>,
    collateral_coin_amount: Option<u64>,
    collateral_provider: Option<address>,
    held_collateral_from_assignee: object_bag::ObjectBag,

    dispute_adjudicator: Option<address>,

    reward: object_bag::ObjectBag,
    items_to_be_provided_to_assignee: object_bag::ObjectBag,
    activity_controller: object_bag::ObjectBag,
    activity_controller_id: Option<ID>,
    activity_controller_borrowed: bool,
    activity_controller_open_to_all: bool, // If true, anyone may take the configured controller.
    eligibility_controller: object_bag::ObjectBag,
    eligibility_controller_id: Option<ID>,
    eligibility_controller_borrowed: bool,
}

// === Events ===
public struct TaskCreatedEvent has copy, drop {
    task_id: ID,
    creator: address,
}

public struct TaskOpenedEvent has copy, drop {
    task_id: ID,
    opener: address,
}

public struct TaskMovedToPendingEvent has copy, drop {
    task_id: ID,
    mover: address,
}

public struct TaskAssignedEvent has copy, drop {
    task_id: ID,
    assignee: address,
}

public struct TaskCompletedEvent has copy, drop {
    task_id: ID,
    completer: address,
}

public struct TaskCancelledEvent has copy, drop {
    task_id: ID,
    canceller: address,
}

public struct TaskDeletedEvent has copy, drop {
    task_id: ID,
    deleter: address,
}

public struct TaskDisputedEvent has copy, drop {
    task_id: ID,
    assignee: address,
    adjudicator: address,
}

public struct TaskDisputeResolvedEvent has copy, drop {
    task_id: ID,
    resolved_for_assignee: bool,
    adjudicator: address,
}

public struct TaskAbandonedEvent has copy, drop {
    task_id: ID,
    assignee: address,
}

public struct TaskMovedToCleanupEvent has copy, drop {
    task_id: ID,
}

// === Method Aliases ===


// === Public Functions ===

// --- Owner Cap Management ---

/// Create a new TaskOwnerCap. Allows users to create multiple caps in case they want to sub-divide their collection of tasks.
public fun create_owner_cap(ctx: &mut TxContext): TaskOwnerCap {
    TaskOwnerCap {
        id: object::new(ctx),
        tasks: linked_table::new<ID, ID>(ctx),
    }
}

/// Delete an owner cap only when it contains no tasks.
/// Destroys the internal linked table only if empty, then destroys the cap ID.
public fun delete_owner_cap(
    cap: TaskOwnerCap,
) {
    let TaskOwnerCap { id, tasks } = cap;
    linked_table::destroy_empty<ID, ID>(tasks);
    id.delete();
}

/// Merge TaskOwnerCaps, will take all the tasks under duplicate and move them to canonical, then destroy duplicate.
public fun merge_owner_caps(
    canonical: &mut TaskOwnerCap,
    duplicate: TaskOwnerCap,
) {
    // Make a mutable local copy
    let mut dup = duplicate;
        
    // 1. Move tasks until duplicate is empty
    while (!linked_table::is_empty<ID, ID>(&dup.tasks)) {
        let (key, task_id) = linked_table::pop_front<ID, ID>(&mut dup.tasks);
        linked_table::push_back<ID, ID>(&mut canonical.tasks, key, task_id);
    };

    // 2. Destroy the duplicate cap using helper
    delete_owner_cap(dup);
}

/// Move a task from one cap to another. Only the owner of both caps can move tasks.
public fun move_task_between_caps(
    source_cap: &mut TaskOwnerCap,
    dest_cap: &mut TaskOwnerCap,
    task_id: ID,
) {
    // Remove task from source cap
    let stored_task_id = linked_table::remove<ID, ID>(&mut source_cap.tasks, task_id);

    // Add task to destination cap
    linked_table::push_back<ID, ID>(&mut dest_cap.tasks, task_id, stored_task_id);
}

// --- Task Creation & Deletion ---


/// Create a new unshared task object, intended for use by individuals.
/// It is cheaper, quicker, and easier to interact with directly owned objects and not shared objects, making this the preferred approach if the task is to be completed by its creator.
/// The task will automatically be transferred to the creator and will not be shareable or transferable afterwards.
public fun create_task(
    name: string::String,
    description: string::String,
    parent_id: Option<ID>,
    next_id: Option<ID>,
    deadline_ms: Option<u64>,
    clock: &Clock,
    owner_cap: &mut TaskOwnerCap,
    ctx: &mut TxContext,
): ID {
    let sender = ctx.sender();

    let newTask = TreeTask {
        id: object::new(ctx),
        created_by: sender,
        is_shared: false,
        name,
        assignee: option::none(),
        created_ms: clock::timestamp_ms(clock),
        accepted_ms: option::none(),
        ended_ms: option::none(),
        parent_id,
        next_id,
        deadline_ms: compute_deadline_ms(deadline_ms, clock),
        eligibility_provider: option::none(),
        eligibility_policy_ref: option::none(),
        terms_version: 1,
        description,
        state: TaskState::Pending,
        collateral_coin_type: option::none(),
        collateral_coin_amount: option::none(),
        collateral_provider: option::none(),
        held_collateral_from_assignee: object_bag::new(ctx),
        dispute_adjudicator: option::none(),
        reward: object_bag::new(ctx),
        items_to_be_provided_to_assignee: object_bag::new(ctx),
        activity_controller: object_bag::new(ctx),
        activity_controller_id: option::none(),
        activity_controller_borrowed: false,
        activity_controller_open_to_all: false,
        eligibility_controller: object_bag::new(ctx),
        eligibility_controller_id: option::none(),
        eligibility_controller_borrowed: false,        
    };

    let task_id = object::id(&newTask);

    linked_table::push_back<ID, ID>(&mut owner_cap.tasks, task_id, task_id);

    transfer::transfer(newTask, sender);

    event::emit(TaskCreatedEvent {
        task_id,
        creator: sender,
    });

    task_id
}

/// Create a shared task that others can interact with after creation.
/// This is intended for any scenario where another party will be undertaking the task.
public fun create_shared_task(
    name: string::String,
    description: string::String,
    parent_id: Option<ID>,
    next_id: Option<ID>,
    deadline_ms: Option<u64>,
    clock: &Clock,
    owner_cap: &mut TaskOwnerCap,
    ctx: &mut TxContext,
): ID {
    // DESIGN DECISION: It would be preferred based on Move best practices to have two individual functions for create (unshared) and share,
    // however doing that causes the linter to complain about "Potential abort from a (potentially) owned object created by a different transaction."
    // and, in practice, it appears difficult to enforce that the functions are called in the right order without error.
    // So instead of a potentially crazy, complicated, and brittle logic construct to enforce correct usage,
    // the choice was to just have two specific use cases - unshared if it is for private use, and shared otherwise.
    // Annoyingly this also prevents using a private helper function to reduce code duplication.

    let sender = ctx.sender();

    let newTask = TreeTask {
        id: object::new(ctx),
        created_by: sender,
        is_shared: true,
        name,
        assignee: option::none(),
        created_ms: clock::timestamp_ms(clock),
        accepted_ms: option::none(),
        ended_ms: option::none(),
        parent_id,
        next_id,
        deadline_ms: compute_deadline_ms(deadline_ms, clock),
        eligibility_provider: option::none(),
        eligibility_policy_ref: option::none(),
        terms_version: 1,
        description,
        state: TaskState::Pending,
        collateral_coin_type: option::none(),
        collateral_coin_amount: option::none(),
        collateral_provider: option::none(),
        held_collateral_from_assignee: object_bag::new(ctx),
        dispute_adjudicator: option::none(),
        reward: object_bag::new(ctx),
        items_to_be_provided_to_assignee: object_bag::new(ctx),
        activity_controller: object_bag::new(ctx),
        activity_controller_id: option::none(),
        activity_controller_borrowed: false,
        activity_controller_open_to_all: false,
        eligibility_controller: object_bag::new(ctx),
        eligibility_controller_id: option::none(),
        eligibility_controller_borrowed: false,
    };

    let task_id = object::id(&newTask);

    linked_table::push_back<ID, ID>(&mut owner_cap.tasks, task_id, task_id);
    
    transfer::share_object(newTask);

    event::emit(TaskCreatedEvent {
        task_id,
        creator: sender,
    });

    task_id
}

/// Delete a task if it is in the right state (task state and internal container state).
public fun delete_task(task: TreeTask, owner_cap: &mut TaskOwnerCap, ctx: &mut TxContext) {
    // Validate ownership and that the task is in a deletable (pending or finalised) state.
    assert_task_finalised(&task, owner_cap);

    let sender = ctx.sender();

    let task_id = object::id(&task);

    let TreeTask {
        id,
        created_by: _,
        is_shared: _,
        name: _,
        description: _,
        assignee: _,
        created_ms: _,
        accepted_ms: _,
        ended_ms: _,
        parent_id: _,
        next_id: _,
        deadline_ms: _,
        eligibility_provider: _,
        eligibility_policy_ref: _,
        terms_version: _,
        state: _,
        collateral_coin_type: _,
        collateral_coin_amount: _,
        collateral_provider: _,
        held_collateral_from_assignee,
        dispute_adjudicator: _,
        reward,
        items_to_be_provided_to_assignee,
        activity_controller,
        activity_controller_id,
        activity_controller_borrowed,
        activity_controller_open_to_all: _,
        eligibility_controller,
        eligibility_controller_id,
        eligibility_controller_borrowed,
    } = task;

    assert!(object_bag::is_empty(&held_collateral_from_assignee), EDeletingTaskWhenCollateralNotEmpty);
    assert!(object_bag::is_empty(&reward), EDeletingTaskWhenRewardNotEmpty);
    assert!(object_bag::is_empty(&items_to_be_provided_to_assignee), EDeletingTaskWhenAssigneeItemsNotEmpty);
    assert!(object_bag::is_empty(&activity_controller), EDeletingTaskWhenActivityControllerNotEmpty);
    assert!(object_bag::is_empty(&eligibility_controller), EDeletingTaskWhenEligibilityControllerNotEmpty);

    // Ensure no controller is currently checked out
    assert!(!activity_controller_borrowed, EDeletingTaskWhenActivityControllerNotEmpty);
    assert!(!eligibility_controller_borrowed, EDeletingTaskWhenEligibilityControllerNotEmpty);

    // Ensure no configured controller ID remains (prevents stale ID while bag is empty)
    assert!(option::is_none(&activity_controller_id), EDeletingTaskWhenActivityControllerNotEmpty);
    assert!(option::is_none(&eligibility_controller_id), EDeletingTaskWhenEligibilityControllerNotEmpty);

    // Note: cores are now managed by controller implementers; task no longer tracks core existence.

    object_bag::destroy_empty(held_collateral_from_assignee);
    object_bag::destroy_empty(reward);
    object_bag::destroy_empty(items_to_be_provided_to_assignee);
    object_bag::destroy_empty(activity_controller);
    object_bag::destroy_empty(eligibility_controller);
    
    linked_table::remove<ID, ID>(&mut owner_cap.tasks, task_id);
    id.delete();

    event::emit(TaskDeletedEvent { task_id, deleter: sender });
}

// --- Task Configuration (Pending) ---


/// Update the `deadline_ms` for a task while it is still pending.
/// The deadline must be in the future.
public fun update_deadline(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    new_deadline: Option<u64>,
    clock: &Clock,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);

    task.deadline_ms = compute_deadline_ms(new_deadline, clock);
    task.terms_version = task.terms_version + 1;
}

/// Update a task's parent reference. Only the owner tracking the task can update it.
/// This is allowed at any time as the parent reference is intended primarily for organizational and visualization purposes.
/// Passing `option::none()` removes the parent reference.
public fun update_parent_task(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    new_parent_id: Option<ID>,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);

    task.parent_id = new_parent_id;
}

/// Change the `next_id` of a task. Can be called by the owner recorded on the provided
/// `TaskOwnerCap` regardless of the current task `state`.
/// This is allowed at any time as the next reference is intended primarily for organizational and visualization purposes.
/// Passing `option::none()` removes the next reference.
public fun update_next_task(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    new_next: Option<ID>,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);

    task.next_id = new_next;
}

/// Configure task eligibility while the task is still pending.
/// `provider = None` means default behavior: anyone can assign.
public fun configure_eligibility(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    provider: Option<address>,
    policy_ref: Option<vector<u8>>,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);

    if (option::is_none(&provider)) {
        assert!(option::is_none(&policy_ref), EEligibilityConfigInvalid);
    };

    if (option::is_some(&provider)) {
        assert!(task.is_shared, ESharedTaskRequired);
        // Mutually exclusive with eligibility-controller based flows
        assert!(option::is_none(&task.eligibility_controller_id), EEligibilityControllerMutuallyExclusiveWithProvider);
    };

    task.eligibility_provider = provider;
    task.eligibility_policy_ref = policy_ref;
    task.terms_version = task.terms_version + 1;
}

/// Configure required collateral type and exact amount while task is Pending.
public fun configure_collateral<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    amount: u64,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);
    // Collateral may only be configured for shared tasks
    assert!(task.is_shared, ESharedTaskRequired);
    assert!(amount > 0, ECollateralAmountZero);
    // Prevent configuring collateral if the owner has chosen to open the controller to anyone
    assert!(!task.activity_controller_open_to_all, EOpenToAllMutuallyExclusiveWithCollateral);

    task.collateral_coin_type = option::some(type_name::with_defining_ids<T>());
    task.collateral_coin_amount = option::some(amount);
    task.terms_version = task.terms_version + 1;
}

/// Remove collateral requirement while Pending.
public fun clear_collateral_requirement(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
) {
    let task_id = object::id(task);
    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);

    task.collateral_coin_type = option::none();
    task.collateral_coin_amount = option::none();
    task.terms_version = task.terms_version + 1;
}

/// Configure a dispute adjudicator while the task is still Pending.
/// The adjudicator will be able to resolve disputes raised by the assignee.
/// Passing `option::none()` removes the adjudicator.
public fun configure_dispute_adjudicator(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    adjudicator: Option<address>,
) {
    let task_id = object::id(task);
    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);

    if (option::is_some(&adjudicator)) {
        assert!(task.is_shared, ESharedTaskRequired);
    };

    task.dispute_adjudicator = adjudicator;
    task.terms_version = task.terms_version + 1;
}

/// Configure whether the configured activity controller may be taken by anyone (hot-potato).
/// Can only be set by the owner while the task is Pending. Enabling this option is mutually
/// exclusive with collateral-based assignment, so it cannot be enabled if collateral is configured.
public fun configure_activity_controller_open_to_all(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    open: bool,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);

    if (open) {
        assert!(option::is_none(&task.collateral_coin_type) && option::is_none(&task.collateral_coin_amount), EOpenToAllMutuallyExclusiveWithCollateral);
    };

    task.activity_controller_open_to_all = open;
    task.terms_version = task.terms_version + 1;
}

// --- Activity Controller Setup ---


/// Create an ActivityCore for this task.
/// The specific core created must be used later on to complete the task.
/// It is intended to be immediately stored in a third party activity controller as the only other
/// consumption pathway is to immediately destroy it.
public fun create_activity_core_for_task(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
): activity_core::ActivityCore {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);

    let core = activity_core::new_activity_core_for_task(object::id(task));

    // Core is created and returned to the caller; controller implementers manage lifecycle.

    core
}

/// Owner sets the controller object for the task while Pending.
/// The controller is moved into the task and can be taken by the assignee via
/// `assignee_take_activity_controller` to interact with it during task progression.
public fun set_activity_controller<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    controller: T,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);

    assert!(task.state == TaskState::Pending, ETaskNotPending);

    // Ensure no controller already configured for this task
    assert!(option::is_none(&task.activity_controller_id), EActivityControllerAlreadySet);

    let ctrl_id = object::id(&controller);
    // Move the controller object into the task's dynamic container
    object_bag::add(&mut task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY, controller);

    task.activity_controller_id = option::some(ctrl_id);

    task.terms_version = task.terms_version + 1;
}

/// Owner clears and receives back the controller object if the task is in a valid state.
/// Valid states are Pending, and all finalised states:
/// Complete, Cancelled, AssigneeEndedAfterFavourableDispute, and Cleanup.
public fun clear_activity_controller<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
): T {
    assert_task_finalised(task, owner_cap);
    assert!(option::is_some(&task.activity_controller_id), EActivityControllerMissing);
    assert!(object_bag::contains(&task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY), EActivityControllerMissing);
    

    let controller: T = object_bag::remove<u8, T>(&mut task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY);
    task.activity_controller_id = option::none();

    task.terms_version = task.terms_version + 1;
    controller
}

// --- Eligibility Controller Setup ---


/// Create an EligibilityCore for this task.
public fun create_eligibility_core_for_task(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
): eligibility_core::EligibilityCore {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);
    // Eligibility cores only make sense for shared tasks.
    assert!(task.is_shared, ESharedTaskRequired);

    let core = eligibility_core::new_eligibility_core_for_task(object::id(task));

    // Core is created and returned to the caller; controller implementers manage lifecycle.

    core
}

/// Owner sets the eligibility controller object for the task while Pending.
/// The controller is moved into the task and will be used by third-party controllers
/// to mint eligibility tickets for assignment flows.
public fun set_eligibility_controller<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    controller: T,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);

    assert!(task.state == TaskState::Pending, ETaskNotPending);


    // Ensure no controller already configured for this task
    assert!(option::is_none(&task.eligibility_controller_id), EEligibilityControllerAlreadySet);

    // Mutually exclusive with provider-based eligibility
    assert!(option::is_none(&task.eligibility_provider), EEligibilityControllerMutuallyExclusiveWithProvider);

    let ctrl_id = object::id(&controller);
    object_bag::add(&mut task.eligibility_controller, ELIGIBILITY_CONTROLLER_SLOT_KEY, controller);

    task.eligibility_controller_id = option::some(ctrl_id);
    task.terms_version = task.terms_version + 1;
}

/// Owner clears and receives back the eligibility controller object if the task is in a valid state.
public fun clear_eligibility_controller<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
): T {
    assert_task_finalised(task, owner_cap);
    assert!(option::is_some(&task.eligibility_controller_id), EEligibilityControllerMissing);
    assert!(object_bag::contains(&task.eligibility_controller, ELIGIBILITY_CONTROLLER_SLOT_KEY), EEligibilityControllerMissing);

    let controller: T = object_bag::remove<u8, T>(&mut task.eligibility_controller, ELIGIBILITY_CONTROLLER_SLOT_KEY);
    task.eligibility_controller_id = option::none();
    task.terms_version = task.terms_version + 1;
    controller
}

// --- Task State Transitions (Owner) ---


/// Opens a pending task so it becomes `Open`.
/// For shared tasks this allows others to assign it; unshared tasks may also be moved to `Open`
/// but only when they have no eligibility provider, no eligibility policy, and no dispute adjudicator configured.
/// This can only be performed by the owner via a `TaskOwnerCap` that tracks the task.
public fun open_task(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);
    assert!(!has_deadline_passed(task, clock), EDeadlineNotFuture);

    // Prevent opening a task if collateral is currently escrowed by an assignee, the task owner can retrieve it whilst the task is still Pending.
    assert!(object_bag::is_empty(&task.held_collateral_from_assignee), EOpenWhileCollateralEscrowed);


    if (!task.is_shared) {
        assert!(option::is_none(&task.eligibility_provider), ESharedTaskRequired);
        assert!(option::is_none(&task.eligibility_policy_ref), ESharedTaskRequired);
        assert!(option::is_none(&task.dispute_adjudicator), ESharedTaskRequired);
    };

    task.state = TaskState::Open;
    event::emit(TaskOpenedEvent {
        task_id,
        opener: sender,
    });
}

/// Returns a task to Pending so the owner can adjust pending-only fields.
/// Accepts transitions from Open or Abandoned.
/// Also prevents moving to Pending if a controller is checked out.
public fun move_task_to_pending(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(
        task.state == TaskState::Open || task.state == TaskState::Abandoned,
        ECannotMoveToPending
    );
    
    // Prevent moving to Pending if a controller is checked out.
    assert!(!task.activity_controller_borrowed, EActivityControllerCheckedOut);
    assert!(!task.eligibility_controller_borrowed, EEligibilityControllerCheckedOut);

    task.state = TaskState::Pending;
    event::emit(TaskMovedToPendingEvent {
        task_id,
        mover: sender,
    });
}

/// Cancels a Pending or Open task, or an Assigned task whose deadline has expired.
/// Use can_cancel() to check eligibility before calling.
public fun cancel(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    assert!(can_cancel(task, owner_cap, clock), ETaskNotCancellable);

    let task_id = object::id(task);
    task.state = TaskState::Cancelled;
    task.ended_ms = option::some(clock::timestamp_ms(clock));
    event::emit(TaskCancelledEvent {
        task_id,
        canceller: sender,
    });
}

/// Cancels an Assigned task when the owner is also the assignee.
/// Consumes the AssigneeCap, proving the sender holds both caps.
/// Use can_cancel_assigned() to check eligibility before calling.
public fun cancel_assigned(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    assignee_cap: AssigneeCap,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    assert!(can_cancel_assigned(task, owner_cap, &assignee_cap, sender), ETaskNotCancellable);
    delete_assignee_cap(assignee_cap);

    let task_id = object::id(task);
    task.state = TaskState::Cancelled;
    task.ended_ms = option::some(clock::timestamp_ms(clock));
    event::emit(TaskCancelledEvent {
        task_id,
        canceller: sender,
    });
}

/// Move a task into the `Cleanup` state so the owner may withdraw collateral,
/// assignee items and rewards prior to deleting the task.
///
/// Preconditions:
/// - Caller must be the owner (validated by ownership checks below).
/// - If the task is finalised (Complete / Cancelled / AssigneeEndedAfterFavourableDispute)
///   the owner may move to `Cleanup` once enough time has passed since `ended_ms`.
/// - Additionally, when the task is in `DisputeResolvedInFavourOfAssignee`, the owner may
///   move to `Cleanup` once enough time has passed since the original `deadline_ms` (encourages
///   assignee decision, and adjudicator can change the deadline).
/// - Shortcut for owner to move to cleanup if they are the owner and assignee (i.e. their own task).
public fun move_task_to_cleanup(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let task_id = object::id(task);

    // Basic ownership checks (do not rely on `assert_task_finalised` here because
    // we allow a special-case transition from DisputeResolvedInFavourOfAssignee).
    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);

    // Must not be Pending as this is for tasks in states the owner can't otherwise put back in Pending and cleanup.
    assert!(task.state != TaskState::Pending, ETaskNotInValidState);

    let now = clock::timestamp_ms(clock);
    let sender = ctx.sender();

    // Special-case: allow moving from DisputeResolvedInFavourOfAssignee if
    // enough time has passed since the original deadline.
    if (task.state == TaskState::DisputeResolvedInFavourOfAssignee) {
        // Use the recorded deadline to calculate the grace period
        let deadline_time = task.deadline_ms;
        assert!(now >= deadline_time + CLEANUP_DISPUTE_GRACE_PERIOD_MS, ENotEnoughTimeForCleanup);
        task.state = TaskState::Cleanup;
        event::emit(TaskMovedToCleanupEvent { task_id });
        return
    };

    // Default path for finalised tasks: require `ended_ms` and a delay.
    assert!(option::is_some(&task.ended_ms), ETaskNotInValidState);
    let ended_time = *option::borrow(&task.ended_ms);

    // Special case - owner is the assignee: allow immediate move to Cleanup if sender matches assignee.
    if (option::contains<address>(&task.assignee, &sender)) {
        task.state = TaskState::Cleanup;
        event::emit(TaskMovedToCleanupEvent { task_id });
        return
    };

    assert!(now >= ended_time + CLEANUP_FINALISED_DELAY_MS, ENotEnoughTimeForCleanup);

    task.state = TaskState::Cleanup;
    event::emit(TaskMovedToCleanupEvent { task_id });
}

// --- Item & Reward Management ---


/// Owner-only, Pending-only: deposit any object into `reward`.
public fun add_reward_item<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    item: T,
) {
    assert_pending_owner(task, owner_cap);
    
    // Only shared tasks may have rewards configured
    assert!(task.is_shared, ESharedTaskRequired);
    let item_id = object::id(&item);
    object_bag::add(&mut task.reward, item_id, item);
    task.terms_version = task.terms_version + 1;
}

/// Owner-only, Pending, Cancelled, or Cleanup state only: remove an item from `reward` by ID and return it to the caller.
public fun remove_reward_item<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    item_id: ID,
): T {
    let task_id = object::id(task);
    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    // Owner may remove reward items when the task is Pending, Cancelled or in Cleanup
    assert!(
        task.state == TaskState::Pending
        || task.state == TaskState::Cancelled
        || task.state == TaskState::Cleanup,
        ETaskNotInValidState
    );
    assert!(object_bag::contains(&task.reward, item_id), EItemNotFound);
    let item = object_bag::remove<ID, T>(&mut task.reward, item_id);
    task.terms_version = task.terms_version + 1;
    item
}

/// Owner-only, Pending-only: deposit any object into `items_to_be_provided_to_assignee`.
public fun add_item_for_assignee<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    item: T,
) {
    assert_pending_owner(task, owner_cap);
    // Only shared tasks may have items provided to assignees
    assert!(task.is_shared, ESharedTaskRequired);
    let item_id = object::id(&item);
    object_bag::add(&mut task.items_to_be_provided_to_assignee, item_id, item);
    task.terms_version = task.terms_version + 1;
}

/// Owner-only, Pending, Cancelled, or Cleanup state only: remove an item from `items_to_be_provided_to_assignee` by ID
/// and return it to the caller.
public fun remove_item_for_assignee<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
    item_id: ID,
): T {
    let task_id = object::id(task);
    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    // Owner may remove assignee items when the task is Pending, Cancelled or in Cleanup
    assert!(
        task.state == TaskState::Pending
        || task.state == TaskState::Cancelled
        || task.state == TaskState::Cleanup,
        ETaskNotInValidState
    );
    assert!(object_bag::contains(&task.items_to_be_provided_to_assignee, item_id), EItemNotFound);
    let item = object_bag::remove<ID, T>(&mut task.items_to_be_provided_to_assignee, item_id);
    task.terms_version = task.terms_version + 1;
    item
}

/// Owner retrieves escrowed collateral. Allowed when the task is in Pending
/// (which the task can return to if abandoned), Cancelled, or Cleanup state.
public fun owner_remove_collateral<T: key + store>(
    task: &mut TreeTask,
    owner_cap: &TaskOwnerCap,
): coin::Coin<T> {
    let task_id = object::id(task);
    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Cancelled || task.state == TaskState::Pending || task.state == TaskState::Cleanup, ETaskNotInCollateralRemovalState);
    assert!(option::contains<type_name::TypeName>(&task.collateral_coin_type, &type_name::with_defining_ids<T>()), ECollateralWrongType);
    assert!(object_bag::contains(&task.held_collateral_from_assignee, COLLATERAL_SLOT_KEY), ECollateralMissing);

    let collateral: coin::Coin<T> = object_bag::remove<u8, coin::Coin<T>>(&mut task.held_collateral_from_assignee, COLLATERAL_SLOT_KEY);
    task.collateral_provider = option::none();
    collateral
}

// --- Assignment Request Flow ---


/// Create an assignment request owned by the requester.
/// The request binds the requester to the task and current terms version.
public fun create_assignment_request(
    task: &TreeTask,
    clock: &Clock,
    ctx: &mut TxContext,
): AssignmentRequest {
    let sender = ctx.sender();

    assert_task_open_and_eligible(task, clock);
    assert!(option::is_some(&task.eligibility_provider), EEligibilityProviderTicketNotRequired);

    let request = AssignmentRequest {
        id: object::new(ctx),
        task: object::id(task),
        requester: sender,
        terms_version: task.terms_version,
        outcome: AssignmentRequestOutcome::Pending,
        reviewed_by: option::none(),
        reviewed_ms: option::none(),
    };

    return request
}

/// Cancel an assignment request while it is still owned by the requester.
public fun cancel_assignment_request(
    request: AssignmentRequest,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();

    let AssignmentRequest {
        id,
        task: _,
        requester,
        terms_version: _,
        outcome: _,
        reviewed_by: _,
        reviewed_ms: _,
    } = request;

    assert!(requester == sender, EAssignmentRequestRequesterOnly);

    id.delete();
}

/// Provider reviews a requester-owned assignment request and stamps it Approved or Rejected.
/// The request is updated in place and can then be sent back to the requester.
public fun review_assignment_request(
    task: &TreeTask,
    request: &mut AssignmentRequest,
    approve: bool,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(task.state == TaskState::Open, ETaskNotOpen);
    assert!(option::is_some(&task.eligibility_provider), EEligibilityProviderMissing);

    let provider = *option::borrow(&task.eligibility_provider);
    assert!(sender == provider, EEligibilityProviderOnly);

    assert!(request.task == task_id, EAssignmentRequestTaskMismatch);
    assert!(request.terms_version == task.terms_version, EAssignmentRequestVersionMismatch);
    assert!(request.outcome == AssignmentRequestOutcome::Pending, EAssignmentRequestAlreadyReviewed);

    let reviewed_outcome = if (approve) {
        AssignmentRequestOutcome::Approved
    } else {
        AssignmentRequestOutcome::Rejected
    };

    request.outcome = reviewed_outcome;
    request.reviewed_by = option::some(sender);
    request.reviewed_ms = option::some(clock::timestamp_ms(clock));
}

// --- Collateral & Assignment ---


/// Deposit exact collateral and receive a hot-potato proof for same-tx assignment.
public fun provide_collateral<T: key + store>(
    task: &mut TreeTask,
    collateral: coin::Coin<T>,
    ctx: &mut TxContext,
): CollateralDepositProof {
    let sender = ctx.sender();
    assert!(task.state == TaskState::Open, ETaskNotOpen);
    // Only shared tasks may accept collateral deposits
    assert!(task.is_shared, ESharedTaskRequired);
    assert!(option::is_some(&task.collateral_coin_type), ECollateralNotConfigured);
    assert!(option::is_some(&task.collateral_coin_amount), ECollateralNotConfigured);
    assert!(option::contains<type_name::TypeName>(&task.collateral_coin_type, &type_name::with_defining_ids<T>()), ECollateralWrongType);
    assert!(option::is_none(&task.collateral_provider), ECollateralAlreadyProvided);

    let required = *option::borrow(&task.collateral_coin_amount);
    assert!(coin::value(&collateral) == required, ECollateralWrongAmount);

    object_bag::add(&mut task.held_collateral_from_assignee, COLLATERAL_SLOT_KEY, collateral);
    task.collateral_provider = option::some(sender);

    CollateralDepositProof {
        task: object::id(task),
        assignee: sender,
    }
}

/// Assigns a task to the caller when the task is available, there is no collateral required,
/// and there are no eligibility restrictions.
public fun assign(
    task: &mut TreeTask,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    assert_task_open_and_eligible(task, clock);
    assert!(option::is_none(&task.collateral_coin_amount), ECollateralRequired);
    assert!(option::is_none(&task.eligibility_provider), EEligibilityProviderTicketRequired);
    assert!(option::is_none(&task.eligibility_controller_id), EEligibilityControllerTicketRequired);

    assign_to_assignee(task, sender, clock, ctx);
}

/// Assign an open task without eligibility requirements when collateral is configured.
/// Must be called in the same transaction as provide_collateral with the `CollateralDepositProof`.
public fun assign_with_collateral(
    task: &mut TreeTask,
    proof: CollateralDepositProof,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    assert_task_open_and_eligible(task, clock);
    assert_valid_collateral_proof(task, proof, sender);
    assert!(option::is_none(&task.eligibility_provider), EEligibilityProviderTicketRequired);
    assert!(option::is_none(&task.eligibility_controller_id), EEligibilityControllerTicketRequired);

    assign_to_assignee(task, sender, clock, ctx);
}

/// Assign using a provider-reviewed and approved `AssignmentRequest`.
/// Preconditions: the task must be `Open`, not past its deadline, and a configured
/// eligibility provider must exist for the task. No collateral must be configured for
/// this path and no eligibility controller must be present. The request must be
/// `Approved` and reviewed by the configured provider. This function consumes the
/// request and assigns the task to the original requester.
public fun assign_with_reviewed_request(
    task: &mut TreeTask,
    request: AssignmentRequest,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert_task_open_and_eligible(task, clock);
    assert!(option::is_none(&task.collateral_coin_amount), ECollateralRequired);
    assert!(option::is_some(&task.eligibility_provider), EEligibilityProviderTicketNotRequired);
    assert!(option::is_none(&task.eligibility_controller_id), EEligibilityControllerTicketRequired);

    let AssignmentRequest {
        id,
        task: request_task,
        requester,
        terms_version,
        outcome,
        reviewed_by,
        reviewed_ms: _,
    } = request;

    assert!(requester == sender, EAssignmentRequestRequesterOnly);
    assert!(request_task == task_id, EAssignmentRequestTaskMismatch);
    assert!(terms_version == task.terms_version, EAssignmentRequestVersionMismatch);
    assert!(outcome == AssignmentRequestOutcome::Approved, EAssignmentRequestNotApproved);

    let provider = *option::borrow(&task.eligibility_provider);
    assert!(option::contains<address>(&reviewed_by, &provider), EAssignmentRequestProviderMismatch);

    id.delete();
    assign_to_assignee(task, sender, clock, ctx);
}

/// Assign a provider-reviewed request when collateral is configured.
/// Must be called in the same transaction as provide_collateral with the `CollateralDepositProof`.
public fun assign_with_reviewed_request_and_collateral(
    task: &mut TreeTask,
    request: AssignmentRequest,
    proof: CollateralDepositProof,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);
    assert_valid_collateral_proof(task, proof, sender);
    assert_task_open_and_eligible(task, clock);
    assert!(option::is_some(&task.eligibility_provider), EEligibilityProviderTicketNotRequired);
    assert!(option::is_none(&task.eligibility_controller_id), EEligibilityControllerTicketRequired);

    let AssignmentRequest {
        id,
        task: request_task,
        requester,
        terms_version,
        outcome,
        reviewed_by,
        reviewed_ms: _,
    } = request;

    assert!(requester == sender, EAssignmentRequestRequesterOnly);
    assert!(request_task == task_id, EAssignmentRequestTaskMismatch);
    assert!(terms_version == task.terms_version, EAssignmentRequestVersionMismatch);
    assert!(outcome == AssignmentRequestOutcome::Approved, EAssignmentRequestNotApproved);

    let provider = *option::borrow(&task.eligibility_provider);
    assert!(option::contains<address>(&reviewed_by, &provider), EAssignmentRequestProviderMismatch);

    id.delete();
    assign_to_assignee(task, sender, clock, ctx);
}

/// Assign using an eligibility ticket minted by the configured eligibility controller.
public fun assign_with_eligibility_ticket(
    task: &mut TreeTask,
    ticket: eligibility_core::EligibilityTicket,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();

    assert_task_open_and_eligible(task, clock);
    assert!(option::is_none(&task.collateral_coin_amount), ECollateralRequired);
    assert!(option::is_none(&task.eligibility_provider), EEligibilityProviderTicketRequired);
    assert!(option::is_some(&task.eligibility_controller_id), EEligibilityControllerTicketNotRequired);

    let ticket_controller_id = assert_ticket_matches_task_and_controller(task, ticket);

    let expected_id_ref = option::borrow(&task.eligibility_controller_id);
    let expected_id = *expected_id_ref;
    assert!(ticket_controller_id == expected_id, EEligibilityControllerMismatch);

    // Assign to caller
    assign_to_assignee(task, sender, clock, ctx);
}

/// Assign using an eligibility controller ticket when collateral is provided.
/// Must be called in the same transaction as provide_collateral with the `CollateralDepositProof`.
public fun assign_with_eligibility_ticket_and_collateral(
    task: &mut TreeTask,
    ticket: eligibility_core::EligibilityTicket,
    proof: CollateralDepositProof,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    assert_valid_collateral_proof(task, proof, sender);
    assert_task_open_and_eligible(task, clock);
    assert!(option::is_none(&task.eligibility_provider), EEligibilityProviderTicketRequired);
    assert!(option::is_some(&task.eligibility_controller_id), EEligibilityControllerTicketNotRequired);

    let ticket_controller_id = assert_ticket_matches_task_and_controller(task, ticket);

    let expected_id_ref = option::borrow(&task.eligibility_controller_id);
    let expected_id = *expected_id_ref;
    assert!(ticket_controller_id == expected_id, EEligibilityControllerMismatch);

    // Assign to caller
    assign_to_assignee(task, sender, clock, ctx);
}

// --- Activity Controller Interaction ---


/// Assignee takes custody of the configured activity controller object so they
/// can work on it. Requires a reference to the `AssigneeCap` (it is not consumed).
/// Returns the controller object and a hot-potato `ForceReturnOfActivityController` token.
public fun assignee_take_activity_controller<T: key + store>(
    task: &mut TreeTask,
    assignee_cap: &AssigneeCap,
): (T, ForceReturnOfActivityController) {
    let task_id = object::id(task);

    assert!(assignee_cap.task == task_id, EAssigneeTaskMismatch);

    assert!(
        task.state == TaskState::Assigned
        || task.state == TaskState::Disputed
        || task.state == TaskState::DisputeResolvedInFavourOfAssignee,
        ETaskNotInValidState
    );

    assert!(option::is_some(&task.activity_controller_id), EActivityControllerMissing);
    assert!(object_bag::contains(&task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY), EActivityControllerMissing);

    // Remove the controller object from the task's bag and return it to caller
    let controller: T = object_bag::remove<u8, T>(&mut task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY);

    // Create a plain hot-potato token and record its value on the task
    let controller_id = object::id(&controller);
    let hot = ForceReturnOfActivityController { task: task_id, controller: controller_id };
    task.activity_controller_borrowed = true;

    // return both the controller object and the hot-potato token to the caller
    (controller, hot)
}

/// Assignee returns a previously-taken activity controller to the task.
/// Verifies the returned object's ID and hot-potato token match the configured controller,
/// clears the borrowed flag, and reinserts the controller into the task's activity bag
/// so the owner can later retrieve it via `clear_activity_controller()`.
public fun assignee_return_activity_controller<T: key + store>(
    task: &mut TreeTask,
    assignee_cap: &AssigneeCap,
    controller: T,
    hot: ForceReturnOfActivityController,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(assignee_cap.task == task_id, EAssigneeTaskMismatch);
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);
    assert!(option::is_some(&task.activity_controller_id), EActivityControllerMissing);

    let returned_id = object::id(&controller);
    let expected_id = option::borrow(&task.activity_controller_id);
    assert!(returned_id == *expected_id, EActivityControllerMismatch);

    // Verify a hot-potato exists and matches the stored token for this task
    assert!(task.activity_controller_borrowed, EActivityControllerNotCheckedOut);

    let ForceReturnOfActivityController
    {
        task: hot_task_id,
        controller: hot_expected_id,
    } =  hot;

    assert!(hot_task_id == task_id, EActivityControllerHotPotatoMismatch);
    assert!(hot_expected_id == expected_id, EActivityControllerHotPotatoMismatch);

    // clear stored hot potato
    task.activity_controller_borrowed = false;

    // Ensure the activity controller slot is empty before reinserting
    assert!(!object_bag::contains(&task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY), EActivityControllerSlotNotEmpty);

    // put the controller back into the task's activity_controller bag
    object_bag::add(&mut task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY, controller);
}

/// Public takeover of the configured activity controller when the owner has enabled
/// `activity_controller_open_to_all`. This uses the same hot-potato semantics as the
/// assignee take: caller receives the controller object and a plain `ForceReturnOfActivityController`
/// token which must be consumed in the same transaction via `anyone_return_activity_controller`.
/// Any logic around how arbitrary parties interact with the controller must be implemented in the custom controller logic.
public fun anyone_take_activity_controller<T: key + store>(
    task: &mut TreeTask,
): (T, ForceReturnOfActivityController) {
    let task_id = object::id(task);

    assert!(task.activity_controller_open_to_all, EActivityControllerNotOpenToAll);
    
    assert!(
        task.state == TaskState::Open
        || task.state == TaskState::Assigned
        || task.state == TaskState::Disputed
        || task.state == TaskState::DisputeResolvedInFavourOfAssignee,
        ETaskNotInValidState
    );

    assert!(option::is_some(&task.activity_controller_id), EActivityControllerMissing);
    assert!(object_bag::contains(&task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY), EActivityControllerMissing);

    let controller: T = object_bag::remove<u8, T>(&mut task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY);

    let controller_id = object::id(&controller);
    let hot = ForceReturnOfActivityController { task: task_id, controller: controller_id };
    task.activity_controller_borrowed = true;

    (controller, hot)
}

/// Public return path for controllers taken via `anyone_take_activity_controller`.
/// Verifies the returned controller id and hot-potato token and reinserts the controller
/// into the task's activity bag, clearing the borrowed flag.
public fun anyone_return_activity_controller<T: key + store>(
    task: &mut TreeTask,
    controller: T,
    hot: ForceReturnOfActivityController,
) {
    let task_id = object::id(task);

    assert!(task.activity_controller_open_to_all, EActivityControllerNotOpenToAll);
    assert!(option::is_some(&task.activity_controller_id), EActivityControllerMissing);

    let returned_id = object::id(&controller);
    let expected_id_ref = option::borrow(&task.activity_controller_id);
    let expected_id = *expected_id_ref;
    assert!(returned_id == expected_id, EActivityControllerMismatch);

    // Verify a hot-potato exists and matches the stored token for this task
    assert!(task.activity_controller_borrowed, EActivityControllerNotCheckedOut);

    let ForceReturnOfActivityController { task: hot_task_id, controller: hot_expected_id } = hot;

    assert!(hot_task_id == task_id, EActivityControllerHotPotatoMismatch);
    assert!(hot_expected_id == expected_id, EActivityControllerHotPotatoMismatch);

    task.activity_controller_borrowed = false;

    assert!(!object_bag::contains(&task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY), EActivityControllerSlotNotEmpty);

    object_bag::add(&mut task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY, controller);
}

// --- Eligibility Controller Interaction ---


/// Public retrieval of the configured eligibility controller.
/// Returns the controller and a `ForceReturnOfEligibilityController` hot-potato token
/// that must be consumed in the same transaction via `anyone_return_eligibility_controller`.
public fun anyone_take_eligibility_controller<T: key + store>(
    task: &mut TreeTask,
): (T, ForceReturnOfEligibilityController) {
    let task_id = object::id(task);

    // Eligibility controllers are publicly takeable at all times the task is in a state that allows progression of it.
    assert!(
        task.state == TaskState::Open
        || task.state == TaskState::Assigned
        || task.state == TaskState::Disputed
        || task.state == TaskState::DisputeResolvedInFavourOfAssignee,
        ETaskNotInValidState
    );

    assert!(option::is_some(&task.eligibility_controller_id), EEligibilityControllerMissing);
    assert!(object_bag::contains(&task.eligibility_controller, ELIGIBILITY_CONTROLLER_SLOT_KEY), EEligibilityControllerMissing);

    let controller: T = object_bag::remove<u8, T>(&mut task.eligibility_controller, ELIGIBILITY_CONTROLLER_SLOT_KEY);

    let controller_id = object::id(&controller);
    let hot = ForceReturnOfEligibilityController { task: task_id, controller: controller_id };
    task.eligibility_controller_borrowed = true;

    (controller, hot)
}

/// Public return path for eligibility controllers taken via `anyone_take_eligibility_controller`.
public fun anyone_return_eligibility_controller<T: key + store>(
    task: &mut TreeTask,
    controller: T,
    hot: ForceReturnOfEligibilityController,
) {
    let task_id = object::id(task);

    assert!(option::is_some(&task.eligibility_controller_id), EEligibilityControllerMissing);

    let returned_id = object::id(&controller);
    let expected_id_ref = option::borrow(&task.eligibility_controller_id);
    let expected_id = *expected_id_ref;
    assert!(returned_id == expected_id, EEligibilityControllerMismatch);

    // Verify a hot-potato exists and matches the stored token for this task
    assert!(task.eligibility_controller_borrowed, EEligibilityControllerNotCheckedOut);

    let ForceReturnOfEligibilityController { task: hot_task_id, controller: hot_expected_id } = hot;

    assert!(hot_task_id == task_id, EEligibilityControllerHotPotatoMismatch);
    assert!(hot_expected_id == expected_id, EEligibilityControllerHotPotatoMismatch);

    task.eligibility_controller_borrowed = false;

    assert!(!object_bag::contains(&task.eligibility_controller, ELIGIBILITY_CONTROLLER_SLOT_KEY), EEligibilityControllerSlotNotEmpty);

    object_bag::add(&mut task.eligibility_controller, ELIGIBILITY_CONTROLLER_SLOT_KEY, controller);
}

// --- Assignee Actions ---


/// Claimable by the assignee while the task is Assigned. Removes one item from
/// `items_to_be_provided_to_assignee` and transfers it to the caller.
/// Batch with `assign()` in a single PTB to atomically receive items at assignment time.
public fun claim_item_for_assignee<T: key + store>(
    task: &mut TreeTask,
    item_id: ID,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    assert!(task.state == TaskState::Assigned, ETaskNotAssigned);
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);
    assert!(object_bag::contains(&task.items_to_be_provided_to_assignee, item_id), EItemNotFound);

    let item: T = object_bag::remove<ID, T>(&mut task.items_to_be_provided_to_assignee, item_id);
    transfer::public_transfer(item, sender);
}

/// Claimable by the completing assignee after the task is Complete. Removes one item from
/// `reward` and transfers it to the caller.
/// Batch with `complete()` in a single PTB to atomically claim rewards at completion time.
public fun claim_reward_item<T: key + store>(
    task: &mut TreeTask,
    item_id: ID,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    assert!(task.state == TaskState::Complete, ETaskNotComplete);
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);
    assert!(object_bag::contains(&task.reward, item_id), EItemNotFound);

    let item: T = object_bag::remove<ID, T>(&mut task.reward, item_id);
    transfer::public_transfer(item, sender);
}

/// Assignee retrieves previously provided collateral after successful completion
/// or after the assignee has ended the task following a favourable dispute.
public fun assignee_reclaim_collateral<T: key + store>(
    task: &mut TreeTask,
    ctx: &mut TxContext,
): coin::Coin<T> {
    let sender = ctx.sender();

    assert!(task.state == TaskState::Complete || task.state == TaskState::AssigneeEndedAfterFavourableDispute, ETaskNotInValidState);
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);
    assert!(option::contains<type_name::TypeName>(&task.collateral_coin_type, &type_name::with_defining_ids<T>()), ECollateralWrongType);
    assert!(object_bag::contains(&task.held_collateral_from_assignee, COLLATERAL_SLOT_KEY), ECollateralMissing);

    let collateral: coin::Coin<T> = object_bag::remove<u8, coin::Coin<T>>(&mut task.held_collateral_from_assignee, COLLATERAL_SLOT_KEY);
    task.collateral_provider = option::none();
    collateral
}

/// Complete the task if there is no configured activity controller, as then there is no external logic required.
/// Completion is allowed while Assigned, Disputed, or DisputeResolvedInFavourOfAssignee.
public fun complete(
    task: &mut TreeTask,
    assignee_cap: AssigneeCap,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(
        task.state == TaskState::Assigned
        || task.state == TaskState::Disputed
        || task.state == TaskState::DisputeResolvedInFavourOfAssignee,
        ETaskNotInValidState
    );
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);

    // If an activity controller is configured, require controller-driven completion flows
    assert!(option::is_none(&task.activity_controller_id), EActivityControllerConfigured);

    task.state = TaskState::Complete;
    // Keep task.assignee set after completion so claim_reward_item can verify the caller.
    task.ended_ms = option::some(clock::timestamp_ms(clock));
    event::emit(TaskCompletedEvent { task_id, completer: sender });

    let returned_cap_task_id = delete_assignee_cap(assignee_cap);
    assert!(returned_cap_task_id == task_id, EAssigneeTaskMismatch);
}

/// Assignee completes a task by submitting a controller-minted completion
/// ticket together with their AssigneeCap. Consumes the ticket and the cap
/// and transitions the task to Complete. The ticket proves the configured
/// controller approved completion.
/// Completion is allowed while Assigned, Disputed, or DisputeResolvedInFavourOfAssignee.
/// On success, the controller is stored in the task automatically, for the task
/// owner to later retrieve and destroy.
public fun complete_with_activity_ticket<T: key + store>(
    task: &mut TreeTask,
    ticket: activity_core::ActivityCompletionTicket,
    assignee_cap: AssigneeCap,
    controller: T,
    hot: ForceReturnOfActivityController,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    let (ticket_task_id, ticket_controller_id) = activity_core::deconstruct_ticket(ticket);

    assert!(ticket_task_id == task_id, ECompletionProofMismatch);
    assert!(
        task.state == TaskState::Assigned
        || task.state == TaskState::Disputed
        || task.state == TaskState::DisputeResolvedInFavourOfAssignee,
        ETaskNotInValidState
    );

    // Consume and delete the assignee cap; assert it belongs to this task
    let returned_cap_task_id = delete_assignee_cap(assignee_cap);
    assert!(returned_cap_task_id == task_id, EAssigneeTaskMismatch);

    // Ensure the controller was checked out to the assignee (hot-potato flow)
    assert!(task.activity_controller_borrowed, EActivityControllerNotCheckedOut);
    
    // Ensure an expected controller id is recorded before borrowing it; otherwise
    // `option::borrow` would abort unexpectedly. Use a clear error code instead.
    assert!(option::is_some(&task.activity_controller_id), EActivityControllerMissing);

    // Verify the controller id's match the configured controller
    let expected_controller_id = *option::borrow(&task.activity_controller_id);
    assert!(ticket_controller_id == expected_controller_id, EActivityControllerMismatch);
    let controller_id = object::id(&controller);
    assert!(controller_id == expected_controller_id, EActivityControllerMismatch);

    // Verify the hot-potato token matches this task and controller
    let ForceReturnOfActivityController { task: hot_task_id, controller: hot_controller_id } = hot;
    assert!(hot_task_id == task_id, EActivityControllerHotPotatoMismatch);
    assert!(hot_controller_id == expected_controller_id, EActivityControllerHotPotatoMismatch);

    // Ensure the activity controller slot is empty, then put controller back into task storage
    task.activity_controller_borrowed = false;
    assert!(!object_bag::contains(&task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY), EActivityControllerSlotNotEmpty);
    object_bag::add(&mut task.activity_controller, ACTIVITY_CONTROLLER_SLOT_KEY, controller);

    task.state = TaskState::Complete;
    task.ended_ms = option::some(clock::timestamp_ms(clock));

    event::emit(TaskCompletedEvent { task_id, completer: sender });

    // It would be nice to destroy the controller and its internal core here, however only the generic type
    // is available in this function and the core is not accessible, so the task owner must retrieve and destroy it manually.
}

/// Assignee voluntarily abandons an Assigned task, consuming their AssigneeCap and transitioning to the Abandoned state.
/// Any provided collateral is also abandoned. The task owner can retrieve the collateral by calling `owner_remove_collateral<T>()`
/// after moving the task to Pending.
///
/// The assignee must have returned any checked-out controller before abandoning.
public fun abandon(
    task: &mut TreeTask,
    assignee_cap: AssigneeCap,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    // Prevent abandoning with a checked-out controller (would violate state machine)
    assert!(!task.activity_controller_borrowed, EActivityControllerCheckedOut);

    let returned_cap_task_id = delete_assignee_cap(assignee_cap);
    assert!(returned_cap_task_id == task_id, EAssigneeTaskMismatch);

    task.state = TaskState::Abandoned;
    task.assignee = option::none();
    task.accepted_ms = option::none();

    event::emit(TaskAbandonedEvent {
        task_id,
        assignee: sender,
    });
}

// --- Dispute Flow ---


/// Assignee initiates a dispute for an Assigned task, providing a reason for the complaint.
/// Creates a DisputeResolution object and transfers it to the configured adjudicator.
/// Task transitions to Disputed state. Emits TaskDisputedEvent.
public fun initiate_dispute(
    task: &mut TreeTask,
    reason: vector<u8>,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(task.state == TaskState::Assigned, ETaskNotAssigned);
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);
    assert!(option::is_some(&task.dispute_adjudicator), EDisputeAdjudicatorNotConfigured);

    let adjudicator = *option::borrow(&task.dispute_adjudicator);
    task.state = TaskState::Disputed;

    event::emit(TaskDisputedEvent {
        task_id,
        assignee: sender,
        adjudicator,
    });

    let token = DisputeResolution {
        id: object::new(ctx),
        task: task_id,
        reason: reason,
        disputeraisedby: sender,
    };

    transfer::transfer(token, adjudicator);
}

/// Adjudicator extends the task deadline to give assignee more time.
/// Can only be called while task is in Disputed state.
/// Caller must be the configured dispute adjudicator for the task and the `token` must match the dispute's task.
public fun extend_deadline_during_dispute(
    task: &mut TreeTask,
    token: &DisputeResolution,
    new_deadline_ms: u64,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(task.state == TaskState::Disputed, ETaskNotDisputed);
    assert!(token.task == task_id, EDisputeTokenMismatch);
    assert!(option::contains<address>(&task.dispute_adjudicator, &sender), ENotAdjudicator);
    let now = clock::timestamp_ms(clock);
    assert!(now < new_deadline_ms, EDeadlineNotFuture);
    // New deadline must not be more than DEFAULT_DEADLINE_OFFSET_MS into the future.
    assert!(new_deadline_ms - now <= DEFAULT_DEADLINE_OFFSET_MS, EDeadlineTooFar);
    task.deadline_ms = new_deadline_ms;
}

/// Adjudicator resolves a dispute by determining if it was in the assignee's favour.
/// If in_favour_of_assignee=true: task is set to DisputeResolvedInFavourOfAssignee and assignee chooses next action
/// If in_favour_of_assignee=false: task returns to Assigned state
/// Consumes the DisputeResolution and emits TaskDisputeResolvedEvent. Caller must be the configured dispute adjudicator
/// for the task and the `token` must match the dispute's task.
public fun resolve_dispute(
    task: &mut TreeTask,
    token: DisputeResolution,
    in_favour_of_assignee: bool,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    let DisputeResolution {
        id: token_id,
        task: token_task_id,
        reason: _,
        disputeraisedby: _,
    } = token;

    assert!(task.state == TaskState::Disputed, ETaskNotDisputed);
    assert!(token_task_id == task_id, EDisputeTokenMismatch);
    assert!(option::contains<address>(&task.dispute_adjudicator, &sender), ENotAdjudicator);

    if (!in_favour_of_assignee) {
        task.state = TaskState::Assigned;
    }
    else
    {
        task.state = TaskState::DisputeResolvedInFavourOfAssignee;
    };

    let adjudicator = *option::borrow(&task.dispute_adjudicator);

    event::emit(TaskDisputeResolvedEvent {
        task_id,
        resolved_for_assignee: in_favour_of_assignee,
        adjudicator,
    });

    object::delete(token_id);
}

/// Unconditionally delete a dispute token.
/// Consumes the token and destroys it. No other state checks are required.
/// The token is initially given to the adjudicator, who is supposed to use it to make a decision.
/// Destroying it without using it is the same as not making a decision.
public fun delete_dispute_token(
    token: DisputeResolution,
) {
    let DisputeResolution {
        id: token_id,
        task: _,
        reason: _,
        disputeraisedby: _,
    } = token;

    object::delete(token_id);
}

/// Assignee chooses to end the task after winning the dispute.
/// Task must be in DisputeResolvedInFavourOfAssignee state after adjudicator resolved in assignee's favour.
/// Consumes and destroys the matching AssigneeCap.
/// Transitions to AssigneeEndedAfterFavourableDispute, at which point assignee can claim collateral.
public fun assignee_chooses_to_end_task_after_dispute(
    task: &mut TreeTask,
    assignee_cap: AssigneeCap,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();
    let task_id = object::id(task);

    assert!(task.state == TaskState::DisputeResolvedInFavourOfAssignee, ETaskNotInDisputeResolvedInFavourOfAssigneeState);
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);

    task.state = TaskState::AssigneeEndedAfterFavourableDispute;
    task.ended_ms = option::some(clock::timestamp_ms(clock));

    let returned_cap_task_id = delete_assignee_cap(assignee_cap);
    assert!(returned_cap_task_id == task_id, EAssigneeTaskMismatch);
}

/// Assignee chooses to continue with the task after winning the dispute.
/// Task must be in DisputeResolvedInFavourOfAssignee state (after adjudicator resolved in assignee's favour).
/// Returns task to Assigned state so assignee can attempt completion.
public fun assignee_chooses_to_continue_with_task(
    task: &mut TreeTask,
    ctx: &mut TxContext,
) {
    let sender = ctx.sender();

    assert!(task.state == TaskState::DisputeResolvedInFavourOfAssignee, ETaskNotInDisputeResolvedInFavourOfAssigneeState);
    assert!(option::contains<address>(&task.assignee, &sender), ENotAssignee);

    task.state = TaskState::Assigned;
}

// --- Utility ---


/// Deletes an AssigneeCap object unconditionally.
/// This call destroys the provided `AssigneeCap` without performing any checks.
public fun delete_assignee_cap(
    cap: AssigneeCap,
): ID {
    let AssigneeCap { id, task: task_id } = cap;
    id.delete();
    task_id
}

/// Returns whether the deadline for a task has passed based on the current time.
/// The module records an effective deadline in `deadline_ms` (set at creation or via `update_deadline`);
/// this returns `true` when the current timestamp is greater than or equal to `deadline_ms`.
public fun has_deadline_passed(task: &TreeTask, clock: &Clock): bool {
    clock::timestamp_ms(clock) >= task.deadline_ms
}

/// Returns whether a Pending or Open task can be cancelled, or an Assigned / Disputed task can be
/// cancelled via the expired-deadline path (owner acts alone, no AssigneeCap).
/// Does NOT cover the owner-is-assignee case — use can_cancel_assigned() for that.
public fun can_cancel(
    task: &TreeTask,
    owner_cap: &TaskOwnerCap,
    clock: &Clock,
): bool {
    if (!linked_table::contains(&owner_cap.tasks, object::id(task))) {
        return false
    };

    if (task.state == TaskState::Pending || task.state == TaskState::Open) {
        return true
    };

    if (task.state == TaskState::Assigned || task.state == TaskState::Disputed) {
        // Only allowed if the deadline has passed
        return has_deadline_passed(task, clock)
    };

    false
}

/// Returns whether an Assigned task can be cancelled because the owner is also the assignee
/// (i.e. the sender holds both the TaskOwnerCap and the matching AssigneeCap).
public fun can_cancel_assigned(
    task: &TreeTask,
    owner_cap: &TaskOwnerCap,
    assignee_cap: &AssigneeCap,
    sender: address,
): bool {
    if (task.state != TaskState::Assigned) {
        return false
    };
    let task_id = object::id(task);
    if (!linked_table::contains(&owner_cap.tasks, task_id)) {
        return false
    };
    assignee_cap.task == task_id && option::contains<address>(&task.assignee, &sender)
}


// === View Functions ===

// Expose timing constants for third-party use
public fun cleanup_finalised_delay_ms(): u64 {
    CLEANUP_FINALISED_DELAY_MS
}

public fun cleanup_dispute_grace_period_ms(): u64 {
    CLEANUP_DISPUTE_GRACE_PERIOD_MS
}

public fun default_deadline_offset_ms(): u64 {
    DEFAULT_DEADLINE_OFFSET_MS
}

public fun reward_item_count(task: &TreeTask): u64 {
    object_bag::length(&task.reward)
}

public fun assignee_item_count(task: &TreeTask): u64 {
    object_bag::length(&task.items_to_be_provided_to_assignee)
}

public fun has_reward_item(task: &TreeTask, item_id: ID): bool {
    object_bag::contains(&task.reward, item_id)
}

public fun has_assignee_item(task: &TreeTask, item_id: ID): bool {
    object_bag::contains(&task.items_to_be_provided_to_assignee, item_id)
}

public fun reward_item_value_id(task: &TreeTask, item_id: ID): Option<ID> {
    object_bag::value_id(&task.reward, item_id)
}

public fun assignee_item_value_id(task: &TreeTask, item_id: ID): Option<ID> {
    object_bag::value_id(&task.items_to_be_provided_to_assignee, item_id)
}

public fun activity_controller_open_to_all(task: &TreeTask): bool {
    task.activity_controller_open_to_all
}

public fun is_eligibility_configured(task: &TreeTask): bool {
    option::is_some(&task.eligibility_provider) || option::is_some(&task.eligibility_controller_id)
}

public fun is_collateral_configured(task: &TreeTask): bool {
    option::is_some(&task.collateral_coin_type) && option::is_some(&task.collateral_coin_amount)
}

public fun is_dispute_adjudicator_configured(task: &TreeTask): bool {
    option::is_some(&task.dispute_adjudicator)
}

// View helpers for `AssigneeCap` internals.
public fun assignee_cap_task(cap: &AssigneeCap): ID {
    cap.task
}

/// Returns the `assignee` and `eligibility_provider` for the given task.
public fun assignee_and_eligibility_provider(task: &TreeTask): (Option<address>, Option<address>) {
    (task.assignee, task.eligibility_provider)
}

/// Convenience: return the assignee (if any).
public fun assignee_of(task: &TreeTask): Option<address> {
    task.assignee
}

/// Convenience: return the eligibility provider (if any).
public fun eligibility_provider_of(task: &TreeTask): Option<address> {
    task.eligibility_provider
}


// === Admin Functions ===

// === Package Functions ===

// === Private Functions ===

/// Compute an effective deadline for a task. If a deadline is provided it is
/// validated to be in the future; otherwise a default offset is used.
fun compute_deadline_ms(maybe_deadline: Option<u64>, clock: &Clock): u64 {
    let now = clock::timestamp_ms(clock);
    if (option::is_some(&maybe_deadline)) {
        let d = *option::borrow(&maybe_deadline);
        assert!(now < d, EDeadlineNotFuture);
        // Provided deadline must not be more than DEFAULT_DEADLINE_OFFSET_MS into the future.
        assert!(d - now <= DEFAULT_DEADLINE_OFFSET_MS, EDeadlineTooFar);
        d
    } else {
        now + DEFAULT_DEADLINE_OFFSET_MS
    }
}

fun assert_pending_owner(
    task: &TreeTask,
    owner_cap: &TaskOwnerCap,
) {
    let task_id = object::id(task);
    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(task.state == TaskState::Pending, ETaskNotPending);
}

/// Internal helper: assert a task is in a state that permits finalised operations
/// (Pending or finalised states) and that the provided owner cap tracks the task.
fun assert_task_finalised(
    task: &TreeTask,
    owner_cap: &TaskOwnerCap,
) {
    let task_id = object::id(task);

    assert!(linked_table::contains(&owner_cap.tasks, task_id), ETaskNotInOwnerCap);
    assert!(
        task.state == TaskState::Pending
        || task.state == TaskState::Complete
        || task.state == TaskState::Cancelled
        || task.state == TaskState::AssigneeEndedAfterFavourableDispute
        || task.state == TaskState::Cleanup,
        ETaskNotInValidState
    );
}

/// Internal helper: assert the task is Open and not past its deadline.
fun assert_task_open_and_eligible(task: &TreeTask, clock: &Clock) {
    assert!(task.state == TaskState::Open, ETaskNotOpen);
    assert!(!has_deadline_passed(task, clock), ETaskNotEligible);
}

/// Internal helper: validate collateral proof matches task and sender.
fun assert_valid_collateral_proof(task: &TreeTask, proof: CollateralDepositProof, sender: address) {
    let task_id = object::id(task);
    let CollateralDepositProof { task: proof_task, assignee: proof_assignee } = proof;
    assert!(proof_task == task_id, ECollateralProofMismatch);
    assert!(proof_assignee == sender, ECollateralProofMismatch);
    assert!(option::is_some(&task.collateral_coin_amount), ECollateralNotConfigured);
    assert!(option::contains<address>(&task.collateral_provider, &sender), ECollateralProofMismatch);
    assert!(object_bag::contains(&task.held_collateral_from_assignee, COLLATERAL_SLOT_KEY), ECollateralMissing);
}

/// Internal helper: deconstruct ticket and assert it belongs to this task, returning controller id.
fun assert_ticket_matches_task_and_controller(task: &TreeTask, ticket: eligibility_core::EligibilityTicket): ID {
    let task_id = object::id(task);
    let (ticket_task_id, ticket_controller_id) = eligibility_core::deconstruct_ticket(ticket);
    assert!(ticket_task_id == task_id, EEligibilityTicketMismatch);
    ticket_controller_id
}

/// Internal helper to assign a task to a specific assignee, does not perform any checks itself.
/// Transfers the AssigneeCap to the assignee and emits TaskAssignedEvent.
fun assign_to_assignee(
    task: &mut TreeTask,
    assignee: address,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    task.state = TaskState::Assigned;
    task.assignee = option::some(assignee);
    task.accepted_ms = option::some(clock::timestamp_ms(clock));
    let task_id = object::id(task);

    let assignee_cap = AssigneeCap {
        id: object::new(ctx),
        task: task_id,
    };

    event::emit(TaskAssignedEvent { task_id, assignee });

    transfer::transfer(assignee_cap, assignee);
}


// === Test Functions ===
#[test_only]
public fun tasks(cap: &TaskOwnerCap): &linked_table::LinkedTable<ID, ID> {
    &cap.tasks
}

#[test_only]
public fun is_assigned(task: &TreeTask): bool {
    task.state == TaskState::Assigned
}

#[test_only]
public fun is_complete(task: &TreeTask): bool {
    task.state == TaskState::Complete
}

#[test_only]
public fun is_cancelled(task: &TreeTask): bool {
    task.state == TaskState::Cancelled
}

#[test_only]
public fun is_pending(task: &TreeTask): bool {
    task.state == TaskState::Pending
}

#[test_only]
public fun is_abandoned(task: &TreeTask): bool {
    task.state == TaskState::Abandoned
}

#[test_only]
public fun is_disputed(task: &TreeTask): bool {
    task.state == TaskState::Disputed
}

#[test_only]
public fun is_dispute_resolved_in_favour_of_assignee(task: &TreeTask): bool {
    task.state == TaskState::DisputeResolvedInFavourOfAssignee
}

#[test_only]
public fun deadline_ms(task: &TreeTask): u64 {
    task.deadline_ms
}

#[test_only]
public fun created_ms(task: &TreeTask): u64 {
    task.created_ms
}

#[test_only]
public fun accepted_ms(task: &TreeTask): Option<u64> {
    task.accepted_ms
}

#[test_only]
public fun ended_ms(task: &TreeTask): Option<u64> {
    task.ended_ms
}

#[test_only]
public fun parent_id(task: &TreeTask): Option<ID> {
    task.parent_id
}

#[test_only]
public fun next_id(task: &TreeTask): Option<ID> {
    task.next_id
}

#[test_only]
public fun eligibility_provider(task: &TreeTask): Option<address> {
    task.eligibility_provider
}

#[test_only]
public fun eligibility_policy_ref(task: &TreeTask): Option<vector<u8>> {
    task.eligibility_policy_ref
}

#[test_only]
public fun terms_version(task: &TreeTask): u64 {
    task.terms_version
}

#[test_only]
public fun is_shared(task: &TreeTask): bool {
    task.is_shared
}

#[test_only]
public fun has_activity_controller(task: &TreeTask): bool {
    option::is_some(&task.activity_controller_id)
}

#[test_only]
public fun activity_controller_borrowed(task: &TreeTask): bool {
    task.activity_controller_borrowed
}

#[test_only]
public fun activity_controller_bag_is_empty(task: &TreeTask): bool {
    object_bag::is_empty(&task.activity_controller)
}

#[test_only]
public fun set_activity_controller_id_for_testing(task: &mut TreeTask, maybe_id: Option<ID>) {
    task.activity_controller_id = maybe_id;
}

#[test_only]
public fun has_eligibility_controller(task: &TreeTask): bool {
    option::is_some(&task.eligibility_controller_id)
}

#[test_only]
public fun eligibility_controller_borrowed(task: &TreeTask): bool {
    task.eligibility_controller_borrowed
}

#[test_only]
public fun eligibility_controller_bag_is_empty(task: &TreeTask): bool {
    object_bag::is_empty(&task.eligibility_controller)
}

#[test_only]
public fun dispute_token_id(token: &DisputeResolution): ID {
    object::id(token)
}

#[test_only]
public fun dispute_token_reason(token: &DisputeResolution): vector<u8> {
    token.reason
}

#[test_only]
public fun dispute_token_task(token: &DisputeResolution): ID {
    token.task
}
#[test_only]
public fun dispute_token_disputeraisedby(token: &DisputeResolution): address {
    token.disputeraisedby
}

#[test_only]
public fun new_dispute_token_for_testing(task_id: ID, ctx: &mut TxContext): DisputeResolution {
    DisputeResolution {
        id: object::new(ctx),
        task: task_id,
        reason: b"test-only-dispute-token",
        disputeraisedby: ctx.sender(),
    }
}
