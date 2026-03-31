/// Simple pluggable eligibility core used by tasks to gate assignment via
/// controller-minted eligibility tickets. Mirrors the ActivityCore pattern.
module tasktreesforsui::eligibility_core;

// === Structs ===

/// Eligibility Core, created by a task for specific use in that task
public struct EligibilityCore has store, drop {
    owner_task: ID,
}

/// Eligibility ticket minted by controller code to permit assignment.
public struct EligibilityTicket {
    task_id: ID,
    controller_id: ID,
}

// === Public Functions ===

/// Mint an eligibility ticket for the provided task/controller pair.
/// SECURITY NOTE: Do not expose this unchecked in third-party controllers.
public fun mint_eligibility_ticket<T: key + store>(
    core: &EligibilityCore,
    controller: &T,
): EligibilityTicket {
    let controller_id = object::id(controller);
    let ticket = EligibilityTicket { task_id: core.owner_task, controller_id };
    ticket
}

// === Package Functions ===

/// Create a new EligibilityCore for a given owning task ID. Package-only.
public(package) fun new_eligibility_core_for_task(owner_task: ID): EligibilityCore {
    EligibilityCore { owner_task }
}

/// Package helper: consume an EligibilityCore and return its owner task ID.
public(package) fun deconstruct_core(core: EligibilityCore): ID {
    let EligibilityCore { owner_task } = core;
    owner_task
}

/// Package helper: consume an EligibilityTicket and return its constituent IDs.
public(package) fun deconstruct_ticket(ticket: EligibilityTicket): (ID, ID) {
    let EligibilityTicket { task_id, controller_id } = ticket;
    (task_id, controller_id)
}