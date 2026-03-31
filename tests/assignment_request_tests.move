#[test_only]
module tasktreesforsui::assignment_request_tests;

use tasktreesforsui::tasktreesforsui;
use sui::coin;
use sui::clock;
use sui::test_scenario;
use std::unit_test;

public struct TestCollateralCoin has key, store {
    id: UID,
}

#[test]
fun test_tasktrees_assign_with_reviewed_request_path() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "TicketAssignTask",
        "Task assignment uses provider ticket",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );
    
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"ipfs://eligibility-rules-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, provider);

    test_scenario::next_tx(&mut scenario, provider);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, assignee);

    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign_with_reviewed_request(&mut task, request, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 125);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EEligibilityProviderOnly)]
fun test_tasktrees_review_request_fails_for_non_provider() {
    let owner = @0xA;
    let provider = @0xC;
    let attacker = @0xD;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "TicketProviderGuardTask",
        "Only configured provider should issue tickets",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"ipfs://eligibility-rules-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, provider);

    test_scenario::next_tx(&mut scenario, provider);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, attacker);

    test_scenario::next_tx(&mut scenario, attacker);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, attacker);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EAssignmentRequestTaskMismatch)]
fun test_tasktrees_assign_with_reviewed_request_fails_for_wrong_task() {
    let owner = @0xA;
    let provider = @0xC;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id_1 = tasktreesforsui::create_shared_task(
        "TicketTaskOne",
        "First ticket-gated task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );
    let task_id_2 = tasktreesforsui::create_shared_task(
        "TicketTaskTwo",
        "Second ticket-gated task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task_1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id_1);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task_1,
        &cap,
        option::some(provider),
        option::some(b"ipfs://eligibility-rules-v1"),
    );
    tasktreesforsui::open_task(&mut task_1, &cap, &test_clock, ctx);
    test_scenario::return_shared(task_1);

    let mut task_2 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id_2);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task_2,
        &cap,
        option::some(provider),
        option::some(b"ipfs://eligibility-rules-v1"),
    );
    tasktreesforsui::open_task(&mut task_2, &cap, &test_clock, ctx);
    test_scenario::return_shared(task_2);

    test_scenario::next_tx(&mut scenario, assignee);
    let task_1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id_1);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task_1, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task_1);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, provider);

    test_scenario::next_tx(&mut scenario, provider);
    let task_1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id_1);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task_1, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, assignee);

    test_scenario::return_shared(task_1);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task_2 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id_2);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign_with_reviewed_request(&mut task_2, request, &test_clock, ctx);

    test_scenario::return_shared(task_2);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EAssignmentRequestVersionMismatch)]
fun test_tasktrees_stale_reviewed_request_fails_after_pending_reconfigure_cycle() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "VersionedTicketTask",
        "Ticket should fail after terms version changes",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(owner),
        option::some(b"policy-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, owner);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    tasktreesforsui::move_task_to_pending(&mut task, &cap, ctx);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(owner),
        option::some(b"policy-v2"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);

    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign_with_reviewed_request(&mut task, request, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EAssignmentRequestVersionMismatch)]
fun test_tasktrees_stale_request_fails_after_pending_reconfigure_cycle() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "VersionedRequestTask",
        "Request should fail after terms version changes",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(owner),
        option::some(b"policy-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_pending(&mut task, &cap, ctx);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(owner),
        option::some(b"policy-v2"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, owner);

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, owner);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_fresh_reviewed_request_succeeds_after_pending_reconfigure_cycle() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "VersionedTicketTaskSuccess",
        "Fresh ticket should succeed after terms change",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(owner),
        option::some(b"policy-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    tasktreesforsui::move_task_to_pending(&mut task, &cap, ctx);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(owner),
        option::some(b"policy-v2"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    assert!(tasktreesforsui::terms_version(&task) >= 3, 126);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, owner);

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, assignee);

    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign_with_reviewed_request(&mut task, request, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 127);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_requester_can_cancel_assignment_request() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CancelableRequestTask",
        "Requester can destroy an unsubmitted request",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"policy-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel_assignment_request(request, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EAssignmentRequestRequesterOnly)]
fun test_tasktrees_provider_cannot_cancel_assignment_request() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ProviderCannotCancelRequestTask",
        "Provider should not be able to destroy requester consent object",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"policy-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    transfer::public_transfer(request, provider);

    test_scenario::next_tx(&mut scenario, provider);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel_assignment_request(request, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_assign_with_reviewed_request_success() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ReviewedRequestSuccess",
        "Provider-reviewed request can be consumed by requester",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"policy-reviewed-request-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, provider);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, provider);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign_with_reviewed_request(&mut task, request, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 9200);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EAssignmentRequestNotApproved)]
fun test_tasktrees_rejected_reviewed_request_cannot_assign() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ReviewedRequestRejected",
        "Rejected reviewed request should not assign",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"policy-reviewed-request-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, provider);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, provider);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, false, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign_with_reviewed_request(&mut task, request, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EAssignmentRequestRequesterOnly)]
fun test_tasktrees_stolen_reviewed_request_cannot_assign() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let attacker = @0xD;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ReviewedRequestStolen",
        "Only requester can consume approved reviewed request",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"policy-reviewed-request-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, provider);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, provider);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, attacker);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, attacker);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign_with_reviewed_request(&mut task, request, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_reviewed_request_collateral_complete_and_reclaim() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CollateralReviewedComplete",
        "Approved request + collateral in same tx, collateral reclaimed on complete",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"policy-collateral-v1"),
    );
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &cap, 100);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, provider);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, provider);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, true, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let collateral = coin::mint_for_testing<TestCollateralCoin>(100, ctx);
    let proof = tasktreesforsui::provide_collateral<TestCollateralCoin>(&mut task, collateral, ctx);
    tasktreesforsui::assign_with_reviewed_request_and_collateral(&mut task, request, proof, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 9300);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let collateral = tasktreesforsui::assignee_reclaim_collateral<TestCollateralCoin>(&mut task, ctx);
    let burned = coin::burn_for_testing<TestCollateralCoin>(collateral);
    assert!(burned == 100, 9301);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_rejected_assignment_request_can_be_cancelled_by_requester() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "RejectedRequestCanBeCancelled",
        "Requester can explicitly cancel a rejected assignment request",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"policy-rejected-cancel-v1"),
    );
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let request = tasktreesforsui::create_assignment_request(&task, &test_clock, ctx);
    transfer::public_transfer(request, provider);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, provider);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let mut request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::review_assignment_request(&task, &mut request, false, &test_clock, ctx);
    transfer::public_transfer(request, assignee);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let request = test_scenario::take_from_sender<tasktreesforsui::AssignmentRequest>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel_assignment_request(request, ctx);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}
