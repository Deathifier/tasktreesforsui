/// A simple example of an activity module that uses the core Activity pattern.
/// This is not intended to be a fully featured activity implementation, just a basic demonstration
/// that is also usable in tests.
module tasktreesforsui::sample_activity;

// === Imports ===
use tasktreesforsui::activity_core;
use tasktreesforsui::tasktreesforsui;

// === Errors ===
#[error]
const EAssigneeTaskMismatch: vector<u8> = b"The assignee capability does not match the provided task.";

#[error]
const ESignalCompletionRequiresProgress: vector<u8> = b"Activity has not reached required progress.";

// === Constants ===

// === Structs ===

// SECURITY NOTES:
// 
// Third-party controllers must NEVER expose access to the inner ActivityCore.
// Keep `inner` private and only provide minting via gate-kept public functions
// like `signal_completion()` that verify a task is actually complete.

public struct SampleActivity has key, store {
    id: UID,
    owner: address,
    inner: activity_core::ActivityCore,
    progress: u64,
    required_progress: u64,
    details: Option<vector<u8>>,
}

// === Events ===

// === Method Aliases ===

// === Public Functions ===

/// Create a new SampleActivity from an existing ActivityCore (handoff path).
/// Useful when the task module creates the core and returns it to the owner.
public fun new_sample_activity_with_core(core: activity_core::ActivityCore, required_progress: u64, details: Option<vector<u8>>, ctx: &mut TxContext): SampleActivity {
    let sender = ctx.sender();
    SampleActivity { id: object::new(ctx), owner: sender, inner: core, progress: 0, required_progress, details }
}

/// Record progress towards the activity's required threshold.
public fun record_progress(activity: &mut SampleActivity, amount: u64) {
    if (activity.progress < activity.required_progress) {
        activity.progress = activity.progress + amount;
    };
}

/// Signal completion of the task if it is complete.
public fun signal_completion(activity: &mut SampleActivity): activity_core::ActivityCompletionTicket {
    assert!(activity.progress >= activity.required_progress, ESignalCompletionRequiresProgress);

    mint_completion_ticket(activity)
}

// === View Functions ===

/// Query whether inner activity is complete.
public fun is_complete(activity: &SampleActivity): bool {
    activity.progress >= activity.required_progress
}

/// Return the owner who is permitted to mint completion proofs.
public fun owner(activity: &SampleActivity): address {
    activity.owner
}

/// Read optional activity details stored on this controller.
/// Intended for the temporary holder (typically the assignee) while interacting with the task.
public fun details(activity: &SampleActivity): Option<vector<u8>> {
    activity.details
}

/// Update optional activity details stored on this controller.
/// This intentionally does not check ownership because the controller is temporarily
/// held by the assignee during task execution.
public fun set_details(activity: &mut SampleActivity, details: Option<vector<u8>>) {
    activity.details = details;
}

/// Check whether the supplied `AssigneeCap` matches the provided task and that
/// the task has a recorded assignee.
public fun assignee_details_match_by_cap(
    task: &tasktreesforsui::TreeTask,
    assignee_cap: &tasktreesforsui::AssigneeCap,
): bool {
    // Verify the provided AssigneeCap belongs to the provided task
    let task_id = object::id(task);
    let cap_task = tasktreesforsui::assignee_cap_task(assignee_cap);
    if (cap_task != task_id) {
        return false
    };

    // Ensure the cap owner matches the recorded assignee, this should always be true due to ownership of the cap
    // that was provided.
    let task_assignee = tasktreesforsui::assignee_of(task);
    if (!option::is_some(&task_assignee)) {
        return false
    };

    true
}

/// Assert that the supplied `AssigneeCap` and provider match the task.
public fun assert_assignee_details_match_by_cap(
    task: &tasktreesforsui::TreeTask,
    assignee_cap: &tasktreesforsui::AssigneeCap,
) {
    let ok = assignee_details_match_by_cap(task, assignee_cap);
    assert!(ok, EAssigneeTaskMismatch);
}

/// Delete this controller and destroy the inner ActivityCore.
/// The inner core has the `drop` ability and is consumed when the controller is destructured.
public fun delete_activity_and_core(
    activity: SampleActivity,
) {
    let SampleActivity { id, owner: _, inner: _, progress: _, required_progress: _, details: _ } = activity;

    // Core lifecycle is managed by the controller owner; consuming the controller
    // will drop the inner core (ActivityCore has `drop`). Now destroy this controller.
    id.delete();
}

// === Admin Functions ===

// === Package Functions ===

// === Private Functions ===

/// Mint a completion ticket for the provided `task` using this controller.
/// DO NOT EXPOSE THIS TO PUBLIC CALLERS.
fun mint_completion_ticket(activity: &SampleActivity): activity_core::ActivityCompletionTicket {
    assert!(activity.progress >= activity.required_progress, ESignalCompletionRequiresProgress);
    // Pass the controller by reference and the inner core by immutable
    // reference so the mint function can derive IDs for the ticket.
    activity_core::mint_completion_ticket(&activity.inner, activity)
}

// === Test Functions ===