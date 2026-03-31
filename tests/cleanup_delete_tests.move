#[test_only]
module tasktreesforsui::cleanup_delete_tests;

use tasktreesforsui::tasktreesforsui;
use tasktreesforsui::sample_activity;
use tasktreesforsui::sample_eligibility;
use sui::clock;
use sui::test_scenario;
use std::unit_test;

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

#[test]
fun test_delete_task_from_cleanup_state() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);

    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "CleanupTask",
        "Task to test deletion from Cleanup state",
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

    // Assignee takes and completes the task
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 2_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 3_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Advance time beyond 30 days and move to Cleanup, then delete
    test_scenario::next_tx(&mut scenario, creator);
    clock::set_for_testing(&mut test_clock, 3_000 + 2_592_000_000 + 1);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_cleanup(&mut task, &owner_cap, &test_clock, ctx);

    // Consume the task object to delete it
    tasktreesforsui::delete_task(task, &mut owner_cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

// --- Sample Activity core deletion tests ---

#[test]
fun test_delete_activity_core_valid_state() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "ActivityCoreDeleteValid",
        "Destroy activity core while task is in a valid state",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    // Owner creates the core and a controller wrapping it while still Pending
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &owner_cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 0, option::none(), ctx);

    // Owner sets the controller into the task, then clears it back and deletes the core.
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &owner_cap, controller);
    let controller = tasktreesforsui::clear_activity_controller<sample_activity::SampleActivity>(&mut task, &owner_cap);
    sample_activity::delete_activity_and_core(controller);

    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

// --- Sample Eligibility core deletion tests ---

#[test]
fun test_delete_eligibility_core_valid_state() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "EligCoreDeleteValid",
        "Destroy eligibility core while task is in a valid state",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    // Owner creates the eligibility core and controller while Pending
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_eligibility_core_for_task(&mut task, &owner_cap);
    let controller = sample_eligibility::new_sample_eligibility_with_core(core, option::none(), ctx);

    // Owner sets the controller into the task, then clears it back and deletes the core.
    tasktreesforsui::set_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, &owner_cap, controller);
    let controller = tasktreesforsui::clear_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, &owner_cap);
    sample_eligibility::delete_eligibility_and_core(controller);

    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ENotEnoughTimeForCleanup)]
fun test_move_to_cleanup_before_30_days_fails() {
    let creator = @0xA;
    let assignee = @0xB;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);

    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "FinalisedShortWait",
        "Attempt to move to cleanup before 30 days",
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

    // Assignee assigns and completes
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 2_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 3_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Advance time but not enough (well before 30 days)
    test_scenario::next_tx(&mut scenario, creator);
    clock::set_for_testing(&mut test_clock, 3_000 + 10_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    // Should abort: not enough time has passed since ended_ms
    tasktreesforsui::move_task_to_cleanup(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ENotEnoughTimeForCleanup)]
fun test_move_to_cleanup_dispute_resolved_before_60_days_fails() {
    let creator = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);

    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    // Create with an explicit deadline so the dispute-resolved path can use it
    let task_id = tasktreesforsui::create_shared_task(
        "DisputeShortWait",
        "Dispute-resolved move should fail before 60 days",
        option::none(),
        option::none(),
        option::some(2_000),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    // Owner opens the task
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    // Configure an adjudicator while task is still Pending, then open the task
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &owner_cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee assigns
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 1_500);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee initiates dispute
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 2_500);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::initiate_dispute(&mut task, b"Please adjudicate", ctx);
    test_scenario::return_shared(task);

    // Adjudicator resolves in favour of assignee
    test_scenario::next_tx(&mut scenario, adjudicator);
    clock::set_for_testing(&mut test_clock, 2_600);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, true, ctx);
    test_scenario::return_shared(task);

    // Owner attempts to move to cleanup too soon (well before deadline+60d)
    test_scenario::next_tx(&mut scenario, creator);
    clock::set_for_testing(&mut test_clock, 3_000);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_cleanup(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test]
fun test_move_to_cleanup_dispute_resolved_after_60_days_succeeds() {
    let creator = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);

    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    let task_id = tasktreesforsui::create_shared_task(
        "DisputeLongWait",
        "Dispute-resolved move should succeed after 60 days",
        option::none(),
        option::none(),
        option::some(2_000),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    // Owner opens the task (configure adjudicator while still Pending first)
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &owner_cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee assigns
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 1_500);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    // Assignee initiates dispute
    test_scenario::next_tx(&mut scenario, assignee);
    clock::set_for_testing(&mut test_clock, 2_500);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::initiate_dispute(&mut task, b"Please adjudicate", ctx);
    test_scenario::return_shared(task);

    // Adjudicator resolves in favour of assignee
    test_scenario::next_tx(&mut scenario, adjudicator);
    clock::set_for_testing(&mut test_clock, 2_600);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, true, ctx);
    test_scenario::return_shared(task);

    // Advance time to after deadline + 60 days and move to Cleanup
    test_scenario::next_tx(&mut scenario, creator);
    let deadline_plus_60 = 2_000 + 5_184_000_000 + 1;
    clock::set_for_testing(&mut test_clock, deadline_plus_60);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_cleanup(&mut task, &owner_cap, &test_clock, ctx);

    // Now delete the task to validate final path
    tasktreesforsui::delete_task(task, &mut owner_cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

// --- Tests moved from tasktreesforsui_tests ---

#[test]
fun test_delete_task_succeeds_after_sharing_when_containers_empty() {
    let creator = @0xA;
    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);

    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DraftTask",
        "Unpublished task to be aborted",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx
    );

    // Simulate a separate transaction where the shared Pending task is deleted.
    test_scenario::next_tx(&mut scenario, creator);
    let shared_task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);

    let ctx = test_scenario::ctx(&mut scenario);

    tasktreesforsui::delete_task(shared_task, &mut owner_cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

/// Invariant test: deleting a finalised unshared task must fail when a controller is present in the task.
#[test]
#[expected_failure(abort_code = tasktreesforsui::EDeletingTaskWhenActivityControllerNotEmpty)]
fun test_delete_task_rejects_when_controller_present() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "DeleteWithController",
        "Unpublished finalised task with controller",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);

    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &owner_cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 0, option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &owner_cap, controller);

    // Attempt to delete while controller bag not empty should abort
    tasktreesforsui::delete_task(task, &mut owner_cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

// Collateral-not-empty abort test is intentionally omitted for now.
// We do not currently expose a user-facing way to seed unpublished collateral,
// this condition should remain unreachable in normal end-user flows, and there is currently
// no way for the end user to get out of this state if they somehow get into it.

#[test, expected_failure(abort_code = tasktreesforsui::EDeletingTaskWhenRewardNotEmpty)]
fun test_delete_task_fails_when_reward_container_not_empty() {
    let creator = @0xA;
    let mut scenario = test_scenario::begin(creator);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);
    let test_clock = clock::create_for_testing(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DraftTask",
        "Unpublished pending task with reward",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let reward = new_test_object_item(10_002, ctx);
    tasktreesforsui::add_reward_item<TestObjectItem>(&mut task, &owner_cap, reward);
    tasktreesforsui::delete_task(task, &mut owner_cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EDeletingTaskWhenAssigneeItemsNotEmpty)]
fun test_delete_task_fails_when_assignee_items_container_not_empty() {
    let creator = @0xA;
    let mut scenario = test_scenario::begin(creator);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);
    let test_clock = clock::create_for_testing(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DraftTask",
        "Unpublished pending task with assignee item",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let assignee_item = new_test_object_item(10_003, ctx);
    tasktreesforsui::add_item_for_assignee<TestObjectItem>(&mut task, &owner_cap, assignee_item);
    tasktreesforsui::delete_task(task, &mut owner_cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_delete_task_from_cleanup_state() {
    let owner = @0xA;
    let assignee = @0xB;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DeleteFromCleanup",
        "Task can be deleted from cleanup after delay",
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
    clock::set_for_testing(&mut test_clock, 2_000);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    clock::set_for_testing(&mut test_clock, 3_000);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 3_000 + tasktreesforsui::cleanup_finalised_delay_ms() + 1);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_cleanup(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::delete_task(task, &mut cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EDeletingTaskWhenActivityControllerNotEmpty)]
fun test_tasktrees_delete_task_fails_when_activity_controller_id_present_but_bag_empty() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DeleteFailsOnControllerIdOnly",
        "Delete must fail if controller id is present even when bag is empty",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    // Prepare a pending task with controller configured then cleared to empty the bag.
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let core = tasktreesforsui::create_activity_core_for_task(&mut task, &cap);
    let controller = sample_activity::new_sample_activity_with_core(core, 0, option::none(), ctx);
    tasktreesforsui::set_activity_controller<sample_activity::SampleActivity>(&mut task, &cap, controller);
    let cleared = tasktreesforsui::clear_activity_controller<sample_activity::SampleActivity>(&mut task, &cap);
    let cleared_id = object::id(&cleared);
    sample_activity::delete_activity_and_core(cleared);

    // Corrupt state for invariant testing only: id present while bag empty.
    tasktreesforsui::set_activity_controller_id_for_testing(&mut task, option::some(cleared_id));

    // This must fail because delete_task checks controller ID independently of bag emptiness.
    tasktreesforsui::delete_task(task, &mut cap, ctx);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}
