#[test_only]
module tasktreesforsui::dispute_tests;

use tasktreesforsui::tasktreesforsui;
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

#[test]
fun test_tasktrees_dispute_resolved_for_assignee_then_continue_and_complete() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DisputeContinueThenComplete",
        "Assignee continues task after favourable dispute resolution",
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
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::initiate_dispute(&mut task, b"Owner asked for extra out-of-scope work", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, true, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assignee_chooses_to_continue_with_task(&mut task, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 9400);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_complete(&task), 9401);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_complete_allowed_while_disputed() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DisputedCompleteAllowed",
        "Assignee can complete directly from disputed state",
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
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::initiate_dispute(&mut task, b"Dispute raised before completion", ctx);
    assert!(tasktreesforsui::is_disputed(&task), 9405);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_complete(&task), 9406);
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

#[test]
fun test_tasktrees_complete_allowed_while_dispute_resolved_in_favour() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ResolvedFavourCompleteAllowed",
        "Assignee can complete from DisputeResolvedInFavourOfAssignee",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Assignee disputed before completion", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, true, ctx);
    assert!(tasktreesforsui::is_dispute_resolved_in_favour_of_assignee(&task), 9407);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_complete(&task), 9408);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_dispute_end_path_consumes_assignee_cap_and_returns_collateral() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DisputeEndAndClaimCollateral",
        "Assignee ends after favourable dispute and reclaims collateral",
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
    tasktreesforsui::configure_collateral<TestCollateralCoin>(&mut task, &cap, 55);
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let collateral = coin::mint_for_testing<TestCollateralCoin>(55, ctx);
    let proof = tasktreesforsui::provide_collateral<TestCollateralCoin>(&mut task, collateral, ctx);
    tasktreesforsui::assign_with_collateral(&mut task, proof, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::initiate_dispute(&mut task, b"Owner changed acceptance criteria after assignment", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, true, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assignee_chooses_to_end_task_after_dispute(&mut task, assignee_cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let collateral = tasktreesforsui::assignee_reclaim_collateral<TestCollateralCoin>(&mut task, ctx);
    let burned = coin::burn_for_testing<TestCollateralCoin>(collateral);
    assert!(burned == 55, 9402);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_cancel_disputed_task_after_deadline() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "DisputedCancelAfterDeadline",
        "Owner can cancel disputed task once deadline has passed",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Raised dispute before deadline", ctx);
    assert!(tasktreesforsui::is_disputed(&task), 9500);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    clock::set_for_testing(&mut test_clock, 2_001);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    assert!(tasktreesforsui::can_cancel(&task, &cap, &test_clock), 9501);
    tasktreesforsui::cancel(&mut task, &cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_cancelled(&task), 9502);
    test_scenario::return_shared(task);

    // Dispute token can still be cleaned up by adjudicator.
    test_scenario::next_tx(&mut scenario, adjudicator);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    tasktreesforsui::delete_dispute_token(token);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ENotEnoughTimeForCleanup)]
fun test_tasktrees_cleanup_from_dispute_resolved_in_favour_requires_grace_period() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CleanupGraceFail",
        "Cleanup from favourable dispute state must respect grace period",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Favourable dispute pending cleanup", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, true, ctx);
    test_scenario::return_shared(task);

    // Too early: now is still before deadline + cleanup_dispute_grace_period_ms.
    test_scenario::next_tx(&mut scenario, owner);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_cleanup(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_cleanup_from_dispute_resolved_in_favour_after_grace_period() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "CleanupGraceSuccess",
        "Owner can cleanup favourable dispute state after grace period",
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
    let reward_item = new_test_object_item(991, ctx);
    let reward_item_id = test_object_item_id(&reward_item);
    tasktreesforsui::add_reward_item(&mut task, &cap, reward_item);
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Dispute to test cleanup grace", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, true, ctx);
    assert!(tasktreesforsui::is_dispute_resolved_in_favour_of_assignee(&task), 9503);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, owner);
    let grace = tasktreesforsui::cleanup_dispute_grace_period_ms();
    clock::set_for_testing(&mut test_clock, 2_000 + grace + 1);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::move_task_to_cleanup(&mut task, &cap, &test_clock, ctx);

    // Proof task moved to cleanup: owner can remove reward item in cleanup state.
    let reward_item = tasktreesforsui::remove_reward_item<TestObjectItem>(&mut task, &cap, reward_item_id);
    destroy_test_object_item(reward_item);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let orphan_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    tasktreesforsui::delete_assignee_cap(orphan_cap);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_extend_deadline_during_dispute_success() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ExtendDeadlineSuccess",
        "Adjudicator can extend deadline while disputed",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Dispute before extension", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::extend_deadline_during_dispute(&mut task, &token, 3_000, &test_clock, ctx);
    tasktreesforsui::delete_dispute_token(token);
    assert!(tasktreesforsui::deadline_ms(&task) == 3_000, 9504);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::ENotAdjudicator)]
fun test_tasktrees_extend_deadline_during_dispute_fails_for_non_adjudicator() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let attacker = @0xD;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ExtendDeadlineNonAdjudicatorFail",
        "Only adjudicator may extend deadline during dispute",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Dispute before unauthorized extension", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, attacker);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    let fake_token = tasktreesforsui::new_dispute_token_for_testing(task_id, ctx);
    tasktreesforsui::extend_deadline_during_dispute(&mut task, &fake_token, 3_000, &test_clock, ctx);
    tasktreesforsui::delete_dispute_token(fake_token);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EDeadlineNotFuture)]
fun test_tasktrees_extend_deadline_during_dispute_fails_when_not_future() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ExtendDeadlineNotFutureFail",
        "New deadline must be in the future",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Dispute before invalid extension", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::extend_deadline_during_dispute(&mut task, &token, 1_000, &test_clock, ctx);
    tasktreesforsui::delete_dispute_token(token);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test, expected_failure(abort_code = tasktreesforsui::EDeadlineTooFar)]
fun test_tasktrees_extend_deadline_during_dispute_fails_when_too_far() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let mut test_clock = clock::create_for_testing(ctx);
    clock::set_for_testing(&mut test_clock, 1_000);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ExtendDeadlineTooFarFail",
        "New deadline must not exceed max offset",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Dispute before too-far extension", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    let now = clock::timestamp_ms(&test_clock);
    let too_far = now + tasktreesforsui::default_deadline_offset_ms() + 1;
    tasktreesforsui::extend_deadline_during_dispute(&mut task, &token, too_far, &test_clock, ctx);
    tasktreesforsui::delete_dispute_token(token);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_dispute_resolve_against_assignee_then_complete() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "ResolveAgainstThenComplete",
        "Dispute resolved against assignee should return to assigned and still allow completion",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"Initial dispute", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, false, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 9505);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::complete(&mut task, assignee_cap, &test_clock, ctx);
    assert!(tasktreesforsui::is_complete(&task), 9506);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}

#[test]
fun test_tasktrees_multiple_disputes_in_single_lifecycle() {
    let owner = @0xA;
    let assignee = @0xB;
    let adjudicator = @0xC;
    let mut scenario = test_scenario::begin(owner);

    let ctx = test_scenario::ctx(&mut scenario);
    let test_clock = clock::create_for_testing(ctx);
    let mut cap = tasktreesforsui::create_owner_cap(ctx);
    let task_id = tasktreesforsui::create_shared_task(
        "MultipleDisputes",
        "Assignee can raise a second dispute after first is resolved against them",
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
    tasktreesforsui::configure_dispute_adjudicator(&mut task, &cap, option::some(adjudicator));
    tasktreesforsui::open_task(&mut task, &cap, &test_clock, ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::assign(&mut task, &test_clock, ctx);
    tasktreesforsui::initiate_dispute(&mut task, b"First dispute", ctx);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::resolve_dispute(&mut task, token, false, ctx);
    assert!(tasktreesforsui::is_assigned(&task), 9507);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, assignee);
    let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let ctx = test_scenario::ctx(&mut scenario);
    tasktreesforsui::initiate_dispute(&mut task, b"Second dispute", ctx);
    assert!(tasktreesforsui::is_disputed(&task), 9508);
    test_scenario::return_shared(task);

    test_scenario::next_tx(&mut scenario, adjudicator);
    let task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
    let token = test_scenario::take_from_sender<tasktreesforsui::DisputeResolution>(&scenario);
    tasktreesforsui::delete_dispute_token(token);
    test_scenario::return_shared(task);

    clock::destroy_for_testing(test_clock);
    unit_test::destroy(cap);
    test_scenario::end(scenario);
}
