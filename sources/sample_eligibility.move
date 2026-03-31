/// A simple example of an eligibility controller that uses the core Eligibility pattern.
/// Intended for tests and examples only.
module tasktreesforsui::sample_eligibility;

// === Imports ===
use tasktreesforsui::eligibility_core;

// === Errors ===
#[error]
const EAssigneeNotAllowed: vector<u8> = b"The provided assignee is not allowed by this eligibility controller.";

// === Structs ===

public struct SampleEligibility has key, store {
    id: UID,
    owner: address,
    inner: eligibility_core::EligibilityCore,
    allowed_assignee: Option<address>,
}

// === Public Functions ===

/// Create a new SampleEligibility from an existing EligibilityCore (handoff path).
/// Useful when the task module creates the core and returns it to the owner.
public fun new_sample_eligibility_with_core(core: eligibility_core::EligibilityCore, allowed_assignee: Option<address>, ctx: &mut TxContext): SampleEligibility {
    let sender = ctx.sender();
    SampleEligibility { id: object::new(ctx), owner: sender, inner: core, allowed_assignee }
}

/// Return the owner who is permitted to mint eligibility proofs.
public fun owner(controller: &SampleEligibility): address {
    controller.owner
}

/// Issue an eligibility ticket for `assignee` if the controller permits it.
/// Simple check: if `allowed_assignee` is set it must match, otherwise allow.
public fun issue_ticket_for_assignee(controller: &SampleEligibility, assignee: address): eligibility_core::EligibilityTicket {
    let ok = if (option::is_some(&controller.allowed_assignee)) {
        let allowed = *option::borrow(&controller.allowed_assignee);
        allowed == assignee
    } else {
        true
    };
    assert!(ok, EAssigneeNotAllowed);

    // Mint ticket using inner core and this controller reference
    mint_eligibility_ticket(controller)
}

/// Delete this eligibility controller and destroy its inner EligibilityCore.
/// The inner core has the `drop` ability and is consumed when the controller is destructured.
public fun delete_eligibility_and_core(
    controller: SampleEligibility,
) {
    let SampleEligibility { id, owner: _, inner: _, allowed_assignee: _ } = controller;

    // Core lifecycle is managed by the controller owner; consuming the controller
    // will drop the inner core (EligibilityCore has `drop`). Now destroy this controller.
    id.delete();
}


// === Private Functions ===

/// Mint an eligibility ticket for the provided controller using its inner core.
/// DO NOT EXPOSE THIS TO PUBLIC CALLERS.
fun mint_eligibility_ticket(controller: &SampleEligibility): eligibility_core::EligibilityTicket {
    eligibility_core::mint_eligibility_ticket(&controller.inner, controller)
}