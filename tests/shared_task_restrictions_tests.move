#[test_only]
module tasktreesforsui::shared_task_restrictions_tests;

// These test specifically target scenarios where actions should not be possible if the task is an unshared task.
// These restrictions are in place to avoid scenarios where an individual may inadvertantly lock themselves out of their
// own assets.

use tasktreesforsui::tasktreesforsui;
use tasktreesforsui::sample_eligibility;
use sui::coin;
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

fun destroy_test_object_item(item: TestObjectItem) {
    let TestObjectItem { id, marker: _ } = item;
    id.delete();
}

public struct TestCollateralCoin has key, store {
    id: UID,
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_configure_eligibility_requires_shared() {
    let creator = @0xA;
    let provider = @0xB;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "UnsharedEligibility",
        "Attempt to set provider on unshared task",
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

    tasktreesforsui::configure_eligibility(&mut task, &owner_cap, option::some(provider), option::none());

    // If this were a shared task the owner would typically open it next.
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_create_eligibility_core_requires_shared() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "UnsharedCore",
        "Attempt to create eligibility core on unshared task",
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

    let core = tasktreesforsui::create_eligibility_core_for_task(&mut task, &owner_cap);

    // Normal follow-up (shared-task flow): wrap core in a controller and set it
    let controller = sample_eligibility::new_sample_eligibility_with_core(core, option::none(), ctx);
    tasktreesforsui::set_eligibility_controller<sample_eligibility::SampleEligibility>(&mut task, &owner_cap, controller);
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_configure_collateral_requires_shared() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "UnsharedCollateral",
        "Attempt to configure collateral on unshared task",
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

    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &owner_cap, 100);

    // Typical continuation: owner would open the task and the assignee would later deposit collateral.
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_provide_collateral_requires_shared() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "UnsharedProvideCollateral",
        "Attempt to provide collateral on unshared task",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut owner_cap,
        ctx,
    );

    // Owner opens the unshared task to reach Open state
    test_scenario::next_tx(&mut scenario, creator);
    let mut task = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &owner_cap, 77);
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task);

    // In a real (shared) flow the assignee would deposit collateral; simulate the same sequence here.
    test_scenario::next_tx(&mut scenario, creator);
    let mut task_for_assignee = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let collateral = coin::mint_for_testing<TestCollateralCoin>(100, ctx);
    let proof = tasktreesforsui::provide_collateral<TestCollateralCoin>(&mut task_for_assignee, collateral, ctx);
    tasktreesforsui::assign_with_collateral(&mut task_for_assignee, proof, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task_for_assignee);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_add_item_for_assignee_requires_shared() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "UnsharedItem",
        "Attempt to add item for assignee on unshared task",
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

    let item = new_test_object_item(42, ctx);
    let item_id = object::id(&item);
    tasktreesforsui::add_item_for_assignee<TestObjectItem>(&mut task, &owner_cap, item);

    // Typical cleanup path: owner removes the item again when Pending or Cancelled
    let returned_item = tasktreesforsui::remove_item_for_assignee<TestObjectItem>(&mut task, &owner_cap, item_id);
    destroy_test_object_item(returned_item);
    test_scenario::return_to_sender(&scenario, task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_add_reward_item_requires_shared() {
    let creator = @0xA;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "UnsharedReward",
        "Attempt to add reward on unshared task",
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

    let reward = new_test_object_item(99, ctx);
    let reward_id = object::id(&reward);
    tasktreesforsui::add_reward_item<TestObjectItem>(&mut task, &owner_cap, reward);

    // Typical cleanup path: owner removes the reward item when Pending or Cancelled
    let returned_reward = tasktreesforsui::remove_reward_item<TestObjectItem>(&mut task, &owner_cap, reward_id);
    destroy_test_object_item(returned_reward);
    test_scenario::return_to_sender(&scenario, task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_configure_dispute_adjudicator_requires_shared() {
    let creator = @0xA;
    let adjudicator = @0xB;

    let mut scenario = test_scenario::begin(creator);
    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

    tasktreesforsui::create_task(
        "UnsharedAdjudicator",
        "Attempt to set dispute adjudicator on unshared task",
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

    tasktreesforsui::configure_dispute_adjudicator(&mut task, &owner_cap, option::some(adjudicator));

    // Typical continuation: owner might open the task once configuration is complete
    tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
    test_scenario::return_to_sender(&scenario, task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(owner_cap);
    test_scenario::end(scenario);
}

// --- Tests moved from tasktreesforsui_tests ---

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_tasktrees_unshared_task_cannot_configure_eligibility_provider() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    tasktreesforsui::create_task(
        "UnsharedEligibilityRestriction",
        "Unshared tasks cannot set provider-based eligibility",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    assert!(!tasktreesforsui::is_shared(&task), 9500);
    tasktreesforsui::configure_eligibility(
        &mut task,
        &cap,
        option::some(@0xB),
        option::some(b"policy-for-provider"),
    );

    test_scenario::return_to_sender(&scenario, task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ESharedTaskRequired)]
fun test_tasktrees_unshared_task_cannot_configure_dispute_adjudicator() {
    let owner = @0xA;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    tasktreesforsui::create_task(
        "UnsharedDisputeRestriction",
        "Unshared tasks cannot set third-party adjudicator",
        option::none(),
        option::none(),
        option::none(),
        &test_clock,
        &mut cap,
        ctx
    );

    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_from_sender<tasktreesforsui::TreeTask>(&scenario);
    assert!(!tasktreesforsui::is_shared(&task), 9501);
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(@0xC));

    test_scenario::return_to_sender(&scenario, task);
    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}
