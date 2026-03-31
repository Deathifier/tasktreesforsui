/// Simple pluggable activity core used by tasks to track
/// progress and determine completion. Third parties can wrap their own
/// logic around this core for almost infinite flexibility.
/// A task will only accept completion signals from an ActivityCore created for its task,
/// a task can only create cores for itself.
module tasktreesforsui::activity_core;

// The theory around the security of this process is the privacy of parts of this module.

// The package is inherently trusted, because it was authored alongside this core.

// The expected flow is that a task owner task will create an activity core and provide it to their desired controller.
// This core has to be stored by the caller, in their own module (e.g. see sample_activity),
// and then it can be used to signal completion.

// The completion ticket can only be created and consumed in this package.
// This forces usage in places that will consume them, which must be other modules in this package.
// The task trusts the core and can use it to verify ticket validity by deconstructing it and checking the IDs inside.

// The core itself is disposable, and an infinite number can be created by the owner of the task.
// However, the third party controller code is entirely outside the trust boundary of this package,
// and nothing prevents a badly written or malicious controller package from doing silly things with activity cores.

// The task can only enforce same-transaction behaviours, which makes some shenanigans harder, however if a controller
// was written in a way to allow assignees to do things with it that the task owner does not want, it is on the task owner
// to validate the controller package before using it, and to then use that package correctly.

// Third-party modules must be careful not to expose access to the activity core or
// malicious uses can directly request a completion ticket without any protective logic.

// Other approaches for this design were considered, including one-off core creation, tracking by object ID, and other
// efforts to enforce single-core existence. However, nothing prevents a malicious package from allowing the core to be taken out
// of the registered controller and used elsewhere, the same as nothing prevents a malicious package changing any of the other
// properties or requirements of the task to be completed.
// Thus, instead of trying to tightly control the lifecycle of the core, and couple it and the task existance together, the decision was
// made to decouple the lifecycles entirely and leave it to the task owner to decide, via controller package choice
// and how many cores they create and what they want to do with them.

// === Imports ===

// === Errors ===

// === Constants ===

// === Structs ===

/// Activity Core, created by a task for specific use in that task
/// SECURITY NOTES:
/// 
/// Third-party controllers must NEVER expose access to their ActivityCore.
/// Only provide access to task completion methods via gate-kept public functions
/// like `signal_completion()` that verify a task is actually complete.
public struct ActivityCore has store, drop {
    owner_task: ID,
}

/// Completion ticket minted by controller code after activity is complete.
/// This resource is created by this package and contains the `task_id` and
/// `controller_id` that prove the issuer and the task being completed.
/// Trusted callers in this package can deconstruct the ticket for provenance checks.
public struct ActivityCompletionTicket {
    task_id: ID,
    controller_id: ID,
}

// === Events ===

// === Method Aliases ===

// === Public Functions ===

/// Mint a completion ticket for the provided task. This variant accepts
/// an immutable reference to the core and a reference to the controller
/// object so the function can record the task and controller IDs without
/// requiring a mutable borrow of the core.
/// SECURITY NOTE: When replicating this function in your own controller, DO NOT MAKE IT PUBLIC unless you also use it for your
/// completion evaluation logic. If you directly copy this, assignees can just call it to complete the task no questions asked.
public fun mint_completion_ticket<T: key + store>(
    core: &ActivityCore,
    controller: &T,
): ActivityCompletionTicket {
    let controller_id = object::id(controller);
    let ticket = ActivityCompletionTicket { task_id: core.owner_task, controller_id: controller_id };
    ticket
}

// === View Functions ===

// === Admin Functions ===

// === Package Functions ===

/// Create an ActivityCore for a given owning task ID. Package-only
/// so external modules still cannot mint cores arbitrarily.
public(package) fun new_activity_core_for_task(owner_task: ID): ActivityCore {
    let core = ActivityCore { owner_task };
    core
}

/// Package helper: consume an ActivityCore and return its
/// constituent IDs for trusted callers. Returns `(owner_task)`.
public(package) fun deconstruct_core(core: ActivityCore): ID {
    let ActivityCore { owner_task } = core;
    owner_task
}

/// Package helper: consume an ActivityCompletionTicket and return its
/// constituent IDs for trusted callers. Returns `(task_id, controller_id)`.
public(package) fun deconstruct_ticket(ticket: ActivityCompletionTicket): (ID, ID) {
    let ActivityCompletionTicket { task_id, controller_id} = ticket;
    (task_id, controller_id)
}

// === Private Functions ===

// === Test Functions ===