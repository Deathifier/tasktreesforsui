#[test_only]
module tasktreesforsui::tasktreesforsui_tests;

use tasktreesforsui::tasktreesforsui;
use tasktreesforsui::sample_activity;
use tasktreesforsui::sample_eligibility;
use sui::coin;
use sui::clock;
use sui::test_scenario;
use std::unit_test;
use sui::linked_table;

public struct TestObjectItem has key, store {
    id: UID,
    marker: u64,
}

fun new_test_object_item(marker: u64, ctx: &mut TxContext): TestObjectItem {
    TestObjectItem {
        id: object::new(ctx),
        marker,
    }
}

fun test_object_item_id(item: &TestObjectItem): ID {
    object::id(item)
}

fun destroy_test_object_item(item: TestObjectItem) {
    let TestObjectItem { id, marker: _ } = item;
    id.delete();
}

public struct TestCollateralCoin has key, store {
    id: UID,
}

#[test, expected_failure(abort_code = sample_eligibility::EAssigneeNotAllowed)]
fun test_tasktrees_assign_with_eligibility_ticket_valid_assignee_mismatch() {
    let owner = @0xA;
    let assignee = @0xB;
    let other = @0xC; // allowed_assignee stored in the controller (not equal to assignee)
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task1_id = tasktreesforsui::create_shared_task(
        "MismatchTicketTask1",
        "Task for eligibility-ticket mismatch (sample controller)",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );
    test_scenario::next_tx(&mut scenario, owner);
    let mut task1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task1_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core1 = tasktreesforsui::create_eligibility_core_for_task(&mut task1, &cap);
    // Store `other` as the allowed assignee (so `assignee` should be rejected)
    let controller1 = sample_eligibility::new_sample_eligibility_with_core(core1, option::some(other), ctx);
    tasktreesforsui::set_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task1, &cap, controller1);
    tasktreesforsui::open_task(&mut task1, &cap, &test_clock, ctx);
    test_scenario::return_shared(task1);

    // Assignee: take the controller directly from the task and try to issue a ticket (should abort)
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task1_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let (controller2, _hot) = tasktreesforsui::anyone_take_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task1);
    // This should abort inside sample_eligibility::issue_ticket_for_assignee because allowed_assignee != assignee
    let _ticket = sample_eligibility::issue_ticket_for_assignee(&controller2, assignee);
    tasktreesforsui::anyone_return_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task1, controller2, _hot);
    tasktreesforsui::assign_with_eligibility_ticket(&mut task1, _ticket, &test_clock, ctx);
    test_scenario::return_shared(task1);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_owner_can_update_deadline() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DeadlineTask",
        "Task to test updating deadline",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Initially default deadline (now + DEFAULT_DEADLINE_OFFSET_MS)
    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    assert!(tasktreesforsui::deadline_ms(&task) == tasktreesforsui::created_ms(&task) + tasktreesforsui::default_deadline_offset_ms(), 400);
    test_scenario::return_shared(task);

    // Set a future deadline
    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::update_deadline(&mut task, &cap, option::some(2_000), &test_clock);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    assert!(tasktreesforsui::deadline_ms(&task) == 2_000, 401);
    test_scenario::return_shared(task);

    // Remove the deadline
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::update_deadline(&mut task, &cap, option::none(), &test_clock);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    assert!(tasktreesforsui::deadline_ms(&task) == clock::timestamp_ms(&test_clock) + tasktreesforsui::default_deadline_offset_ms(), 402);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_sample_activity_assignee_cap_matches_task() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);

    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "AssigneeMatchTask",
        "Task to test assignee cap matching",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    // Owner opens the task
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee assigns themselves
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // In a new tx the assignee takes their cap and we verify the helper
    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ok = sample_activity::assignee_details_match_by_cap(&task, &assignee_cap);
    assert!(ok, 1000);
    sample_activity::assert_assignee_details_match_by_cap(&task, &assignee_cap);
    test_scenario::return_shared(task);

    test_scenario::return_to_sender(&scenario, assignee_cap);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test]
#[expected_failure(abort_code = sample_activity::EAssigneeTaskMismatch)]
fun test_sample_activity_assignee_cap_mismatch_rejected() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);

    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);
    let task1 = tasktreesforsui::create_shared_task(
        "Task1",
        "First task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );
    let task2 = tasktreesforsui::create_shared_task(
        "Task2",
        "Second task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    // Open both tasks
    test_scenario::next_tx(&mut scenario, creator);
    let mut t1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task1);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut t1, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(t1);

    test_scenario::next_tx(&mut scenario, creator);
    let mut t2 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task2);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut t2, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(t2);

    // Assign task2 to assignee
    test_scenario::next_tx(&mut scenario, assignee);
    let mut t2 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task2);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut t2, &test_clock, ctx);
    test_scenario::return_shared(t2);

    // Now take assignee cap for task2 and assert against task1 -> should abort
    test_scenario::next_tx(&mut scenario, assignee);
    let t1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task1);
    let assignee_cap_for_t2 = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    sample_activity::assert_assignee_details_match_by_cap(&t1, &assignee_cap_for_t2);
    test_scenario::return_shared(t1);
    test_scenario::return_to_sender(&scenario, assignee_cap_for_t2);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_merge_duplicate_taskownercaps() {
    let sender = @0xA;
    let mut scenario = test_scenario::begin(sender);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);

    // Setup: Create canonical cap with tasks
    let mut canonical_cap = tasktreesforsui::create_owner_cap(ctx);
    let canonical_task_1 = tasktreesforsui::create_shared_task(
        "CanonicalTask1",
        "First canonical task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut canonical_cap,
        ctx
    );

    // Setup: Create duplicate cap with a task
    test_scenario::next_tx(&mut scenario, sender);
    let ctx = test_scenario::ctx(&mut scenario);

    let mut duplicate_cap = tasktreesforsui::create_owner_cap(ctx);
    let duplicate_task_1 = tasktreesforsui::create_shared_task(
        "DuplicateTask1",
        "First duplicate task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut duplicate_cap,
        ctx
    );

    // Add another task to each cap
    test_scenario::next_tx(&mut scenario, sender);
    let ctx = test_scenario::ctx(&mut scenario);

    let canonical_task_2 = tasktreesforsui::create_shared_task(
        "CanonicalTask2",
        "Second canonical task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut canonical_cap,
        ctx
    );

    let duplicate_task_2 = tasktreesforsui::create_shared_task(
        "DuplicateTask2",
        "Second duplicate task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut duplicate_cap,
        ctx
    );

    // Verify initial state
    assert!(linked_table::contains(tasktreesforsui::tasks(&canonical_cap), canonical_task_1), 10);
    assert!(linked_table::contains(tasktreesforsui::tasks(&canonical_cap), canonical_task_2), 11);

    assert!(linked_table::contains(tasktreesforsui::tasks(&duplicate_cap), duplicate_task_1), 12);
    assert!(linked_table::contains(tasktreesforsui::tasks(&duplicate_cap), duplicate_task_2), 13);

    // Merge: Move duplicate cap into canonical cap
    test_scenario::next_tx(&mut scenario, sender);

    tasktreesforsui::merge_owner_caps(&mut canonical_cap, duplicate_cap);

    // Verify merged state: canonical now has all 4 tasks
    assert!(linked_table::contains(tasktreesforsui::tasks(&canonical_cap), canonical_task_1), 20);
    assert!(linked_table::contains(tasktreesforsui::tasks(&canonical_cap), canonical_task_2), 21);
    assert!(linked_table::contains(tasktreesforsui::tasks(&canonical_cap), duplicate_task_1), 22);
    assert!(linked_table::contains(tasktreesforsui::tasks(&canonical_cap), duplicate_task_2), 23);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(canonical_cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_move_task_between_caps() {
    let sender = @0xA;
    let mut scenario = test_scenario::begin(sender);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);

    // Setup: Create source cap with first task
    let mut source_cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id_1 = tasktreesforsui::create_shared_task(
        "SourceTask1",
        "First task in source cap",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut source_cap,
        ctx
    );

    // Add second task to source cap
    test_scenario::next_tx(&mut scenario, sender);
    let ctx = test_scenario::ctx(&mut scenario);

    let task_id_2 = tasktreesforsui::create_shared_task(
        "SourceTask2",
        "Second task in source cap",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut source_cap,
        ctx
    );

    // Setup: Create destination cap
    test_scenario::next_tx(&mut scenario, sender);
    let ctx = test_scenario::ctx(&mut scenario);

    let mut dest_cap = tasktreesforsui::create_owner_cap(ctx);

    // Verify initial state
    assert!(linked_table::contains(tasktreesforsui::tasks(&source_cap), task_id_1), 30);
    assert!(linked_table::contains(tasktreesforsui::tasks(&source_cap), task_id_2), 31);
    assert!(linked_table::is_empty(tasktreesforsui::tasks(&dest_cap)), 32);

    // Move task from source to destination
    test_scenario::next_tx(&mut scenario, sender);

    tasktreesforsui::move_task_between_caps(&mut source_cap, &mut dest_cap, task_id_1);

    // Verify task was moved
    assert!(!linked_table::contains(tasktreesforsui::tasks(&source_cap), task_id_1), 40);
    assert!(linked_table::contains(tasktreesforsui::tasks(&source_cap), task_id_2), 41);
    assert!(linked_table::contains(tasktreesforsui::tasks(&dest_cap), task_id_1), 42);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(source_cap);
    unit_test::destroy(dest_cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_assign_and_complete_task_plus_timestamp_checks() {
    let creator = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);

    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "AssignableTask",
        "Task that will be assigned and completed",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, creator);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    assert!(tasktreesforsui::created_ms(&task) == 1_000, 50);
    assert!(tasktreesforsui::accepted_ms(&task) == option::none(), 51);
    assert!(tasktreesforsui::ended_ms(&task) == option::none(), 52);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 2_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 53);
    assert!(tasktreesforsui::accepted_ms(&task) == option::some(2_000), 54);
    assert!(tasktreesforsui::ended_ms(&task) == option::none(), 55);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 3_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_complete(&task), 56);
    assert!(tasktreesforsui::ended_ms(&task) == option::some(3_000), 57);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotEligible)]
fun test_tasktrees_assign_fails_when_deadline_reached() {
    let creator = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(creator);
    let deadline_ms = 2_000;

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);

    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DeadlineAssignTask",
        "Task should fail assignment at deadline",
        option::none(),
        option::none(),
        option::some(deadline_ms),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, creator);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    assert!(tasktreesforsui::deadline_ms(&task) == deadline_ms, 100);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Move clock to exactly the deadline so has_deadline_passed() returns true (now >= deadline).
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, deadline_ms);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);

    // Cleanup for the non-abort path (the test attribute expects failure, but resources must still be consumable).
    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_assign_with_eligibility_ticket_and_collateral_success() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "TicketCollateralSuccess",
        "Assignee mints ticket and provides collateral to assign",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner configures collateral and eligibility controller, and opens the task
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &cap, 100);
    let core = tasktreesforsui::create_eligibility_core_for_task(&mut task, &cap);
    let controller = sample_eligibility::new_sample_eligibility_with_core(core, option::none(), ctx);
    tasktreesforsui::set_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, &cap, controller);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee takes controller, mints ticket, returns controller, deposits collateral and assigns
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let (controller_obj, hot) = tasktreesforsui::anyone_take_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task);
    let ticket = sample_eligibility::issue_ticket_for_assignee(&controller_obj, assignee);
    tasktreesforsui::anyone_return_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, controller_obj, hot);
    let collateral = coin::mint_for_testing<TestCollateralCoin>(100, ctx);
    let proof = tasktreesforsui::provide_collateral<TestCollateralCoin>(&mut task, collateral, ctx);
    tasktreesforsui::assign_with_eligibility_ticket_and_collateral(&mut task, ticket, proof, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 9360);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_configure_eligibility_locks_on_open() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "EligibilityTask",
        "Task with provider-gated eligibility",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"ipfs://eligibility-rules-v1"),
    );

    assert!(tasktreesforsui::eligibility_provider(&task) == option::some(provider), 120);
    assert!(tasktreesforsui::eligibility_policy_ref(&task) == option::some(b"ipfs://eligibility-rules-v1"), 121);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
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
    assert!(tasktreesforsui::is_assigned(&task), 122);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotPending)]
fun test_tasktrees_cannot_configure_eligibility_after_open() {
    let owner = @0xA;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "EligibilityTaskLocked",
        "Task should reject eligibility changes after open",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(provider),
        option::some(b"ipfs://eligibility-rules-v1"),
    );
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::none(),
        option::none(),
    );

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EEligibilityProviderTicketRequired)]
fun test_tasktrees_assign_requires_ticket_when_provider_configured() {
    let owner = @0xA;
    let assignee = @0xB;
    let provider = @0xC;
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "TicketRequiredTask",
        "Task requires a provider ticket",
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
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ECannotMoveToPending)]
fun test_tasktrees_move_to_pending_fails_when_assigned() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "MoveToPendingStateGuard",
        "Should not allow Open->Pending when already Assigned",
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
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::move_task_to_pending(&mut task, &cap, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_small_tree_parent_and_next_links_across_owners() {
    let owner_a = @0xA;
    let owner_b = @0xB;
    let mut scenario = test_scenario::begin(owner_a);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap_a = tasktreesforsui::create_owner_cap(ctx);
    let parent_id = tasktreesforsui::create_shared_task(
        "Parent",
        "Root parent node",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap_a,
        ctx
    );

    let child_2_id = tasktreesforsui::create_shared_task(
        "Child2",
        "Second child",
        option::some(parent_id),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap_a,
        ctx
    );

    let child_1_id = tasktreesforsui::create_shared_task(
        "Child1",
        "First child points to second",
        option::some(parent_id),
        option::some(child_2_id),
        option::none(),
        &test_clock,
        &mut cap_a,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner_b);
    let ctx = test_scenario::ctx(&mut scenario);
    let mut cap_b = tasktreesforsui::create_owner_cap(ctx);
    let child_3_id = tasktreesforsui::create_shared_task(
        "Child3",
        "Third child owned by another account",
        option::some(parent_id),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap_b,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner_a);
    let child_1 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_1_id);
    assert!(tasktreesforsui::parent_id(&child_1) == option::some(parent_id), 60);
    assert!(tasktreesforsui::next_id(&child_1) == option::some(child_2_id), 61);
    test_scenario::return_shared(child_1);

    let child_2 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_2_id);
    assert!(tasktreesforsui::parent_id(&child_2) == option::some(parent_id), 62);
    assert!(tasktreesforsui::next_id(&child_2) == option::none(), 63);
    test_scenario::return_shared(child_2);

    let child_3 = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_3_id);
    assert!(tasktreesforsui::parent_id(&child_3) == option::some(parent_id), 64);
    assert!(tasktreesforsui::next_id(&child_3) == option::none(), 65);
    test_scenario::return_shared(child_3);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap_a);
    unit_test::destroy(cap_b);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_owner_can_update_parent_task_reference() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);

    let parent_1_id = tasktreesforsui::create_shared_task(
        "ParentOne",
        "Initial parent",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    let parent_2_id = tasktreesforsui::create_shared_task(
        "ParentTwo",
        "Replacement parent",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    let child_id = tasktreesforsui::create_shared_task(
        "Child",
        "Child task",
        option::some(parent_1_id),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    assert!(tasktreesforsui::parent_id(&child) == option::some(parent_1_id), 66);
    test_scenario::return_shared(child);

    test_scenario::next_tx(&mut scenario, owner);
    let mut child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    tasktreesforsui::update_parent_task(&mut child, &cap, option::some(parent_2_id));
    test_scenario::return_shared(child);

    test_scenario::next_tx(&mut scenario, owner);
    let child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    assert!(tasktreesforsui::parent_id(&child) == option::some(parent_2_id), 67);
    test_scenario::return_shared(child);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_owner_can_update_next_task_reference() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);

    let child_id = tasktreesforsui::create_shared_task(
        "Child",
        "Child task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    let next_one_id = tasktreesforsui::create_shared_task(
        "NextOne",
        "First next",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    let next_two_id = tasktreesforsui::create_shared_task(
        "NextTwo",
        "Second next",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    // initially next_id should be none
    assert!(tasktreesforsui::next_id(&child) == option::none(), 300);
    test_scenario::return_shared(child);

    test_scenario::next_tx(&mut scenario, owner);
    let mut child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    tasktreesforsui::update_next_task(&mut child, &cap, option::some(next_one_id));
    test_scenario::return_shared(child);

    test_scenario::next_tx(&mut scenario, owner);
    let child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    assert!(tasktreesforsui::next_id(&child) == option::some(next_one_id), 301);
    test_scenario::return_shared(child);

    test_scenario::next_tx(&mut scenario, owner);
    let mut child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    tasktreesforsui::update_next_task(&mut child, &cap, option::some(next_two_id));
    test_scenario::return_shared(child);

    test_scenario::next_tx(&mut scenario, owner);
    let child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    assert!(tasktreesforsui::next_id(&child) == option::some(next_two_id), 302);
    test_scenario::return_shared(child);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotInOwnerCap)]
fun test_tasktrees_non_owner_cannot_update_parent_task_reference() {
    let owner = @0xA;
    let non_owner = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);

    let parent_1_id = tasktreesforsui::create_shared_task(
        "ParentOne",
        "Initial parent",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    let parent_2_id = tasktreesforsui::create_shared_task(
        "ParentTwo",
        "Replacement parent",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    let child_id = tasktreesforsui::create_shared_task(
        "Child",
        "Child task",
        option::some(parent_1_id),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, non_owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let attacker_cap = tasktreesforsui::create_owner_cap(ctx);
    let mut child = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, child_id);
    tasktreesforsui::update_parent_task(&mut child, &attacker_cap, option::some(parent_2_id));

    test_scenario::return_shared(child);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(attacker_cap);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

// === Cancel tests ===

#[test]
fun test_cancel_pending_task_plus_timestamp_checks() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 10_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "PendingTask",
        "Task cancelled while still pending",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    assert!(tasktreesforsui::created_ms(&task) == 10_000, 70);
    assert!(tasktreesforsui::accepted_ms(&task) == option::none(), 71);
    assert!(tasktreesforsui::ended_ms(&task) == option::none(), 72);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 11_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    assert!(tasktreesforsui::can_cancel(&task, &cap, &test_clock), 73);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_cancelled(&task), 74);
    assert!(tasktreesforsui::ended_ms(&task) == option::some(11_000), 75);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_cancel_open_task_plus_timestamp_checks() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "OpenTask",
        "Task cancelled after being opened",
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
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    assert!(tasktreesforsui::can_cancel(&task, &cap, &test_clock), 72);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_cancelled(&task), 73);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_cancel_assigned_task_owner_is_assignee() {
    // Owner assigns the task to themselves and cancels while holding both caps.
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 20_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "SelfAssignedTask",
        "Owner is also the assignee",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    assert!(tasktreesforsui::created_ms(&task) == 20_000, 76);
    assert!(tasktreesforsui::accepted_ms(&task) == option::none(), 77);
    assert!(tasktreesforsui::ended_ms(&task) == option::none(), 78);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 21_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 79);
    assert!(tasktreesforsui::accepted_ms(&task) == option::some(21_000), 80);
    assert!(tasktreesforsui::ended_ms(&task) == option::none(), 81);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 22_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    assert!(tasktreesforsui::can_cancel_assigned(&task, &cap, &assignee_cap, owner), 82);
    tasktreesforsui::cancel_assigned(&mut task, &cap, assignee_cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_cancelled(&task), 83);
    assert!(tasktreesforsui::ended_ms(&task) == option::some(22_000), 84);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_cancel_assigned_task_after_deadline() {
    // Owner cancels an assigned task after the deadline expires, without the AssigneeCap.
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);
    let deadline_ms = 5_000;

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DeadlineTask",
        "Assigned task cancelled by owner after deadline",
        option::none(),
        option::none(),
        option::some(deadline_ms),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 77);
    test_scenario::return_shared(task);

    // Advance clock past deadline then owner cancels without the AssigneeCap.
    clock::set_for_testing(&mut test_clock, deadline_ms + 1);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    assert!(tasktreesforsui::can_cancel(&task, &cap, &test_clock), 78);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_cancelled(&task), 79);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_discard_orphaned_assignee_cap_after_deadline_cancel() {
    // After the owner cancels an assigned task via the deadline path, the assignee must be
    // able to discard their now-orphaned AssigneeCap.
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);
    let deadline_ms = 5_000;

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DisposableTask",
        "Assignee will need to discard orphaned cap",
        option::none(),
        option::none(),
        option::some(deadline_ms),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    clock::set_for_testing(&mut test_clock, deadline_ms + 1);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_cancelled(&task), 80);
    test_scenario::return_shared(task);

    // Assignee discards their now-orphaned cap.
    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    tasktreesforsui::delete_assignee_cap(assignee_cap);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotCancellable)]
fun test_cancel_assigned_task_fails_before_deadline() {
    // Owner cannot cancel an assigned task without the AssigneeCap while the deadline hasn't passed.
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);
    let deadline_ms = 5_000;

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "LockedTask",
        "Cannot be owner-cancelled before deadline passes",
        option::none(),
        option::none(),
        option::some(deadline_ms),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Clock is still before the deadline â€” cancel without AssigneeCap should abort.
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotCancellable)]
fun test_cancel_complete_task_fails() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CompletedTask",
        "Completed tasks cannot be cancelled",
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
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_complete(&task), 81);
    test_scenario::return_shared(task);

    // Owner tries to cancel the completed task â€” should abort.
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotCancellable)]
fun test_cancel_already_cancelled_task_fails() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "TwiceCancelledTask",
        "Second cancel attempt must fail",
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
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_cancelled(&task), 82);
    test_scenario::return_shared(task);

    // Second cancel â€” should abort.
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_items_rewards_success_path() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "EscrowFlowTask",
        "Owner adds/removes items, assignee claims and completes",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner adds two assignee items and two reward items, then removes one from each bag.
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);

    let kept_assignee_item = new_test_object_item(11, ctx);
    let removed_assignee_item = new_test_object_item(12, ctx);
    let assignee_item_id = test_object_item_id(&kept_assignee_item);
    let removed_assignee_item_id = test_object_item_id(&removed_assignee_item);

    tasktreesforsui::add_item_for_assignee(&mut task, &cap, kept_assignee_item);
    tasktreesforsui::add_item_for_assignee(&mut task, &cap, removed_assignee_item);

    let removed_back_to_owner = tasktreesforsui::remove_item_for_assignee<TestObjectItem>(
        &mut task,
        &cap,
        removed_assignee_item_id,
    );
    destroy_test_object_item(removed_back_to_owner);

    let kept_reward_item = new_test_object_item(21, ctx);
    let removed_reward_item = new_test_object_item(22, ctx);
    let reward_item_id = test_object_item_id(&kept_reward_item);
    let removed_reward_item_id = test_object_item_id(&removed_reward_item);

    tasktreesforsui::add_reward_item(&mut task, &cap, kept_reward_item);
    tasktreesforsui::add_reward_item(&mut task, &cap, removed_reward_item);

    let removed_reward_back_to_owner = tasktreesforsui::remove_reward_item<TestObjectItem>(
        &mut task,
        &cap,
        removed_reward_item_id,
    );
    destroy_test_object_item(removed_reward_back_to_owner);

    assert!(tasktreesforsui::assignee_item_count(&task) == 1, 9100);
    assert!(tasktreesforsui::reward_item_count(&task) == 1, 9101);
    assert!(tasktreesforsui::has_assignee_item(&task, assignee_item_id), 9102);
    assert!(tasktreesforsui::has_reward_item(&task, reward_item_id), 9103);
    assert!(tasktreesforsui::assignee_item_value_id(&task, assignee_item_id) == option::some(assignee_item_id), 9104);
    assert!(tasktreesforsui::reward_item_value_id(&task, reward_item_id) == option::some(reward_item_id), 9105);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::claim_item_for_assignee<TestObjectItem>(&mut task, assignee_item_id, ctx);
    assert!(tasktreesforsui::assignee_item_count(&task) == 0, 9106);
    assert!(!tasktreesforsui::has_assignee_item(&task, assignee_item_id), 9107);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let claimed_assignee_item = test_scenario::take_from_sender<TestObjectItem>(&scenario);
    destroy_test_object_item(claimed_assignee_item);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    tasktreesforsui::claim_reward_item<TestObjectItem>(&mut task, reward_item_id, ctx);
    assert!(tasktreesforsui::reward_item_count(&task) == 0, 9108);
    assert!(!tasktreesforsui::has_reward_item(&task, reward_item_id), 9109);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let claimed_reward_item = test_scenario::take_from_sender<TestObjectItem>(&scenario);
    destroy_test_object_item(claimed_reward_item);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotInValidState)]
fun test_tasktrees_remove_item_for_assignee_fails_after_open() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "RemoveAfterOpenFail",
        "Removing pending-only assignee item should fail after open",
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
    let item = new_test_object_item(31, ctx);
    let item_id = test_object_item_id(&item);
    tasktreesforsui::add_item_for_assignee(&mut task, &cap, item);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    let removed = tasktreesforsui::remove_item_for_assignee<TestObjectItem>(&mut task, &cap, item_id);
    destroy_test_object_item(removed);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ENotAssignee)]
fun test_tasktrees_non_assignee_cannot_claim_assignee_item() {
    let owner = @0xA;
    let assignee = @0xB;
    let attacker = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "NonAssigneeClaimFail",
        "Only assignee may claim assignment items",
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
    let item = new_test_object_item(41, ctx);
    let item_id = test_object_item_id(&item);
    tasktreesforsui::add_item_for_assignee(&mut task, &cap, item);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, attacker);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::claim_item_for_assignee<TestObjectItem>(&mut task, item_id, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotComplete)]
fun test_tasktrees_claim_reward_fails_before_complete() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "EarlyRewardClaimFail",
        "Reward claim should fail before completion",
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
    let reward = new_test_object_item(51, ctx);
    let reward_item_id = test_object_item_id(&reward);
    tasktreesforsui::add_reward_item(&mut task, &cap, reward);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::claim_reward_item<TestObjectItem>(&mut task, reward_item_id, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EItemNotFound)]
fun test_tasktrees_remove_reward_fails_for_missing_item() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "MissingRewardRemoveFail",
        "Removing unknown reward item should fail",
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
    let missing_item = new_test_object_item(61, ctx);
    let missing_item_id = test_object_item_id(&missing_item);
    destroy_test_object_item(missing_item);
    let removed = tasktreesforsui::remove_reward_item<TestObjectItem>(&mut task, &cap, missing_item_id);
    destroy_test_object_item(removed);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ENotAssignee)]
fun test_tasktrees_non_assignee_cannot_claim_reward_after_complete() {
    let owner = @0xA;
    let assignee = @0xB;
    let attacker = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "NonAssigneeRewardClaimFail",
        "Only completing assignee can claim reward",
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
    let reward = new_test_object_item(71, ctx);
    let reward_item_id = test_object_item_id(&reward);
    tasktreesforsui::add_reward_item(&mut task, &cap, reward);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, attacker);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::claim_reward_item<TestObjectItem>(&mut task, reward_item_id, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotInOwnerCap)]
fun test_tasktrees_non_owner_cannot_remove_reward_item() {
    let owner = @0xA;
    let attacker = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "NonOwnerRewardRemoveFail",
        "Only owner can remove reward while pending",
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
    let reward = new_test_object_item(81, ctx);
    let reward_item_id = test_object_item_id(&reward);
    tasktreesforsui::add_reward_item(&mut task, &cap, reward);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, attacker);
    let ctx = test_scenario::ctx(&mut scenario);
    let attacker_cap = tasktreesforsui::create_owner_cap(ctx);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let removed = tasktreesforsui::remove_reward_item<TestObjectItem>(&mut task, &attacker_cap, reward_item_id);
    destroy_test_object_item(removed);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(attacker_cap);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ETaskNotInOwnerCap)]
fun test_tasktrees_non_owner_cannot_remove_item_for_assignee() {
    let owner = @0xA;
    let attacker = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "NonOwnerAssigneeItemRemoveFail",
        "Only owner can remove assignee escrow item while pending",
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
    let assignee_item = new_test_object_item(91, ctx);
    let assignee_item_id = test_object_item_id(&assignee_item);
    tasktreesforsui::add_item_for_assignee(&mut task, &cap, assignee_item);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, attacker);
    let ctx = test_scenario::ctx(&mut scenario);
    let attacker_cap = tasktreesforsui::create_owner_cap(ctx);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let removed = tasktreesforsui::remove_item_for_assignee<TestObjectItem>(&mut task, &attacker_cap, assignee_item_id);
    destroy_test_object_item(removed);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(attacker_cap);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_owner_reclaims_collateral_after_cancel() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CollateralCancelReclaim",
        "Owner reclaims collateral after cancelling assigned task post-deadline",
        option::none(),
        option::none(),
        option::some(2_000),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &cap, 77);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let collateral = coin::mint_for_testing<TestCollateralCoin>(77, ctx);
    let proof = tasktreesforsui::provide_collateral<TestCollateralCoin>(&mut task, collateral, ctx);
    tasktreesforsui::assign_with_collateral(&mut task, proof, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 2_001);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let collateral = tasktreesforsui::owner_remove_collateral<TestCollateralCoin>(&mut task, &cap);
    let burned = coin::burn_for_testing<TestCollateralCoin>(collateral);
    assert!(burned == 77, 9302);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let orphan_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::delete_assignee_cap(orphan_cap);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_owner_reclaims_all_items_after_cancelled_assigned_task() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CancelledOwnerItemRecovery",
        "Owner recovers all escrowed items after cancellation",
        option::none(),
        option::none(),
        option::some(2_000),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let assignee_item = new_test_object_item(101, ctx);
    let reward_item = new_test_object_item(102, ctx);
    let assignee_item_id = test_object_item_id(&assignee_item);
    let reward_item_id = test_object_item_id(&reward_item);
    tasktreesforsui::add_item_for_assignee(&mut task, &cap, assignee_item);
    tasktreesforsui::add_reward_item(&mut task, &cap, reward_item);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 2_001);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    let recovered_assignee_item = tasktreesforsui::remove_item_for_assignee<TestObjectItem>(&mut task, &cap, assignee_item_id);
    let recovered_reward_item = tasktreesforsui::remove_reward_item<TestObjectItem>(&mut task, &cap, reward_item_id);
    destroy_test_object_item(recovered_assignee_item);
    destroy_test_object_item(recovered_reward_item);
    assert!(tasktreesforsui::assignee_item_count(&task) == 0, 9403);
    assert!(tasktreesforsui::reward_item_count(&task) == 0, 9404);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let orphan_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::delete_assignee_cap(orphan_cap);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ECollateralWrongAmount)]
fun test_tasktrees_provide_collateral_fails_wrong_amount() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CollateralWrongAmount",
        "Collateral deposit should fail when amount mismatches",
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
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &cap, 100);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let wrong = coin::mint_for_testing<TestCollateralCoin>(99, ctx);
    let proof = tasktreesforsui::provide_collateral<TestCollateralCoin>(&mut task, wrong, ctx);
    tasktreesforsui::assign_with_collateral(&mut task, proof, &test_clock, ctx);

    test_scenario::return_shared(task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_assignee_abandon_then_owner_returns_to_pending() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    // --- Create shared task ---
    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "AbandonableTask",
        "Task that will be abandoned by its assignee",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // --- Open task ---
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // --- Assignee assigns to themselves ---
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 2_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 9601);
    assert!(tasktreesforsui::accepted_ms(&task) == option::some(2_000), 9602);
    test_scenario::return_shared(task);

    // --- Assignee abandons the task ---
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 3_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::abandon(&mut task, assignee_cap, ctx);
    assert!(tasktreesforsui::is_abandoned(&task), 9603);
    assert!(tasktreesforsui::accepted_ms(&task) == option::none(), 9604);
    test_scenario::return_shared(task);

    // --- Owner moves abandoned task back to Pending ---
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_pending(&mut task, &cap, ctx);
    assert!(tasktreesforsui::is_pending(&task), 9605);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_activity_controller_checkout_and_return() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);

    // Setup: create owner cap and shared task
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ControllerTask",
        "Task to test controller checkout/return",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: set the activity controller while Pending
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    // Create the ActivityCore via the task (handoff) and wrap it in the controller.
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core,0,option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    test_scenario::return_shared(task);

    // Owner: open the task so it can be assigned
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: assign the task
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: take the controller (receive controller + hot) and and return the controller to the task
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let (controller, hot) = tasktreesforsui::assignee_take_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap);

    // Verify the task recorded the controller as borrowed and the bag is empty
    assert!(tasktreesforsui::activity_controller_borrowed(&task), 900);
    assert!(tasktreesforsui::activity_controller_bag_is_empty(&task), 901);

    tasktreesforsui::assignee_return_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap, controller, hot, ctx);

    test_scenario::return_shared(task);
    test_scenario::return_to_sender(&scenario, assignee_cap);

    // Cleanup
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_activity_controller_holder_can_read_and_write_details() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);

    // Setup: create owner cap and shared task
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DetailsTask",
        "Task to test assignee-holder detail read/write",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: set activity controller with initial details while Pending
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 1, option::some(b"initial"), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    test_scenario::return_shared(task);

    // Owner: open task
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: assign task
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: take controller, read details, write details, verify, then return controller
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let (mut controller, hot) = tasktreesforsui::assignee_take_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap);

    assert!(sample_activity::details(&controller) == option::some(b"initial"), 9700);

    sample_activity::set_details(&mut controller, option::some(b"updated-by-assignee"));
    assert!(sample_activity::details(&controller) == option::some(b"updated-by-assignee"), 9701);

    sample_activity::set_details(&mut controller, option::none());
    assert!(sample_activity::details(&controller) == option::none(), 9702);

    tasktreesforsui::assignee_return_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap, controller, hot, ctx);

    test_scenario::return_shared(task);
    test_scenario::return_to_sender(&scenario, assignee_cap);

    // Cleanup
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_complete_with_activity_ticket() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);

    // Setup: create owner cap and shared task
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "TicketTask",
        "Task to test controller-issued ticket completion",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: set controller and open
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    // Create the ActivityCore via the task (handoff) and wrap it in the controller.
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 0, option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: first assign in its own tx so the AssigneeCap is created
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Now in a new tx the assignee can take their AssigneeCap, take the controller,
    // mint a ticket and complete the task atomically.
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);

    // take controller
    let (mut controller, hot) = tasktreesforsui::assignee_take_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap);

    // mark activity as complete on the controller, then mint ticket from controller
    sample_activity::record_progress(&mut controller, 1);
    let ticket = sample_activity::signal_completion(&mut controller);

    // complete using ticket + assignee cap + controller + hot
    tasktreesforsui::complete_with_activity_ticket<sample_activity::SampleActivity>(&mut task, ticket, assignee_cap, controller, hot, &test_clock, ctx);

    assert!(tasktreesforsui::is_complete(&task), 1000);

    test_scenario::return_shared(task);

    // Cleanup
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_complete_with_activity_ticket_allowed_while_disputed() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;

    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DisputedTicketCompleteAllowed",
        "Assignee can complete with ticket from disputed state",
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
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 0, option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let (mut controller, hot) = tasktreesforsui::assignee_take_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap);
    sample_activity::record_progress(&mut controller, 1);
    let ticket = sample_activity::signal_completion(&mut controller);

    tasktreesforsui::initiate_dispute(&mut task, b"Marked disputed before finalizing with ticket", ctx);

    tasktreesforsui::complete_with_activity_ticket<sample_activity::SampleActivity>(
        &mut task,
        ticket,
        assignee_cap,
        controller,
        hot,
        &test_clock,
        ctx
    );
    assert!(tasktreesforsui::is_complete(&task), 9409);
    test_scenario::return_shared(task);

    // Cleanup orphaned dispute token (created before completion).
    test_scenario::next_tx(&mut scenario, adjudicator);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    tasktreesforsui::delete_dispute_token(token);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

/// Verifies `signal_completion` aborts when controller progress is below required.
#[test, expected_failure(abort_code = sample_activity::ESignalCompletionRequiresProgress)]
fun test_signal_completion_requires_progress() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "SignalReq",
        "Task to test signal_completion guard",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx,
    );

    // Owner: create core and set a SampleActivity with required_progress = 1
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 1, option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: assign
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: take controller and attempt to signal completion without progress
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let (mut controller, _hot) = tasktreesforsui::assignee_take_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap);

    // No progress recorded; this must abort inside signal_completion
    let _ticket = sample_activity::signal_completion(&mut controller);

    tasktreesforsui::assignee_return_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap, controller, _hot, ctx);

    // The signal_completion should have aborted, but we still need to dispose of the variables that would normally
    // be used in the completion path to avoid leaks in this test.
    unit_test::destroy(_ticket);

    // If we get here the test failed to abort
    test_scenario::return_to_sender(&scenario, assignee_cap);
    test_scenario::return_shared(task);

    // Cleanup
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

/// Verifies `abandon` rejects when controller is checked out.
#[test, expected_failure(abort_code = tasktreesforsui::EActivityControllerCheckedOut)]
fun test_abandon_with_checked_out_controller_violates_state() {
    let owner = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "AbandonTest",
        "Task to test abandon with checked-out controller",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &owner_cap);
    let sample = sample_activity::new_sample_activity_with_core(core, 100, option::none(), ctx);
    tasktreesforsui::set_activity_controller(&mut task, &owner_cap, sample);
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let (_sample, _hot) =
        tasktreesforsui::assignee_take_activity_controller<sample_activity::SampleActivity>(&mut task, &assignee_cap);

    // Must abort due to checked-out controller.
    tasktreesforsui::abandon(&mut task, assignee_cap, ctx);
    
    test_scenario::return_shared(task);

    // The normal code path to return the controller won't work because abandon mutates the state and the transaction won't proceed because the controller is still borrowed.
    unit_test::destroy(_hot);
    unit_test::destroy(_sample);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

// --- New tests for activity_controller_open_to_all and public checkout ---

#[test, expected_failure(abort_code = tasktreesforsui::EOpenToAllMutuallyExclusiveWithCollateral)]
fun test_owner_enable_open_to_all_then_configure_collateral_fails() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "OpenToAllBlocksCollateral",
        "Owner enables open-to-all then tries to add collateral",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: set controller and enable open-to-all while Pending
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 0, option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    tasktreesforsui::configure_activity_controller_open_to_all(&mut task, &cap, true);
    test_scenario::return_shared(task);

    // Next tx: attempt to configure collateral which should abort
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &cap, 100);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EOpenToAllMutuallyExclusiveWithCollateral)]
fun test_owner_cannot_enable_open_to_all_when_collateral_present() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "CollateralThenOpenToAll",
        "Owner configures collateral then tries to enable open-to-all",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: configure collateral while Pending
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &cap, 42);
    test_scenario::return_shared(task);

    // Next tx: enabling open-to-all should abort
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    tasktreesforsui::configure_activity_controller_open_to_all(&mut task, &cap, true);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_anyone_take_and_return_activity_controller_with_open_to_all() {
    let creator = @0xA;
    let assignee = @0xB;
    let attacker = @0xC;

    let mut scenario = test_scenario::begin(creator);

    // Setup: create owner cap and shared task with controller
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "PublicControllerTask",
        "Task to test public checkout/return",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: set controller and enable open-to-all while Pending
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 0, option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    tasktreesforsui::configure_activity_controller_open_to_all(&mut task, &cap, true);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: assign the task so it becomes Assigned
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Attacker: take the controller using public checkout and then return it
    test_scenario::next_tx(&mut scenario, attacker);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let (controller, hot) = tasktreesforsui::anyone_take_activity_controller<sample_activity::SampleActivity>(&mut task);

    // Verify borrowed flag and bag state after take
    assert!(tasktreesforsui::activity_controller_borrowed(&task), 2000);
    assert!(tasktreesforsui::activity_controller_bag_is_empty(&task), 2001);

    // Return controller
    tasktreesforsui::anyone_return_activity_controller<sample_activity::SampleActivity>(&mut task, controller, hot);

    // Verify borrowed flag cleared and bag contains controller again
    assert!(!tasktreesforsui::activity_controller_borrowed(&task), 2002);
    assert!(!tasktreesforsui::activity_controller_bag_is_empty(&task), 2003);
    test_scenario::return_shared(task);

    // Cleanup
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_public_eligibility_controller_checkout_assignment_and_return() {
    let owner = @0xA;
    let assignee = @0xB;
    let attacker = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "PublicEligibilityControllerTask",
        "Task to test public eligibility checkout/return",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: set eligibility controller and open the task
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_eligibility_core_for_task(&mut task, &cap);
    let controller = sample_eligibility::new_sample_eligibility_with_core(core, option::none(), ctx);
    tasktreesforsui::set_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, &cap, controller);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: mint a ticket via public takeover and use it to assign
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let (controller, hot) = tasktreesforsui::anyone_take_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task);
    let ticket = sample_eligibility::issue_ticket_for_assignee(&controller, assignee);
    // Return controller then use ticket to assign
    tasktreesforsui::anyone_return_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, controller, hot);
    tasktreesforsui::assign_with_eligibility_ticket(&mut task, ticket, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Attacker: take the controller using public takeover and then return it
    test_scenario::next_tx(&mut scenario, attacker);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let (controller, hot) = tasktreesforsui::anyone_take_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task);

    // Return controller
    tasktreesforsui::anyone_return_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, controller, hot);
    test_scenario::return_shared(task);

    // Cleanup
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_assign_with_eligibility_ticket_success() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "TicketAllocTask",
        "Task assigned via eligibility ticket",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Owner: create core, controller (restrict to assignee) and open
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_eligibility_core_for_task(&mut task, &cap);
    let controller = sample_eligibility::new_sample_eligibility_with_core(core, option::some(assignee), ctx);
    tasktreesforsui::set_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, &cap, controller);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee: take controller, mint ticket (allowed), and assign with ticket
    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let (controller, hot) = tasktreesforsui::anyone_take_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task);
    let ticket = sample_eligibility::issue_ticket_for_assignee(&controller, assignee);

    // Return the controller via the normal return path, then use the ticket to assign
    tasktreesforsui::anyone_return_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, controller, hot);
    tasktreesforsui::assign_with_eligibility_ticket(&mut task, ticket, &test_clock, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 1);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_unshared_task_full_lifecycle_create_open_assign_complete_delete() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_task(
        "UnsharedLifecycle",
        "Unshared task should support open -> assign -> complete -> delete",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    assert!(object::id(&task) == task_id, 9509);
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task);

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task);

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::delete_task(task, &mut cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}
