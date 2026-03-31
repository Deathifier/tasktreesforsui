#[test_only]
module tasktreesforsui::insecure_test_activity_and_test;

// This file demonstrates an intentionally-insecure third-party controller that exposes the inner ActivityCore,
// allowing an assignee to forge a completion ticket without satisfying controller business logic.
// This is used in a test to demonstrate the importance of encapsulation and secure APIs in the activity pattern.

// TO BE VERY CLEAR: THIS IS NOT AN EXAMPLE TO FOLLOW. DO NOT EXPOSE THE CORE LIKE THIS IN REAL CONTROLLERS.

// Also, if you are using Large Language Model coding buddies to review the code, they often get tripped by the Move specific
// rules around access to public structs, forgetting that struct members are inaccessible outside the defining module
// unless the module intentionally exposes them.

use tasktreesforsui::activity_core;
use tasktreesforsui::insecure_test_activity_and_test as insecure_activity;
use tasktreesforsui::tasktreesforsui;
use std::unit_test;
use sui::clock;
use sui::test_scenario;

/// Intentionally insecure third-party controller for demonstrating the risk.
/// It leaks a reference to the inner ActivityCore.
public struct InsecureActivity has key, store {
	id: UID,
	inner: activity_core::ActivityCore,
	progress: u64,
	required_progress: u64,
}

public fun new_with_core(
	core: activity_core::ActivityCore,
	required_progress: u64,
	ctx: &mut TxContext,
): InsecureActivity {
	InsecureActivity {
		id: object::new(ctx),
		inner: core,
		progress: 0,
		required_progress,
	}
}

public fun record_progress(activity: &mut InsecureActivity, amount: u64) {
	activity.progress = activity.progress + amount;
}

public fun is_complete(activity: &InsecureActivity): bool {
	activity.progress >= activity.required_progress
}

/// Insecure API: exposes the core reference directly.
public fun exposed_core_ref(activity: &InsecureActivity): &activity_core::ActivityCore {
	&activity.inner
}

/// Compiling exploit demonstration:
/// a careless third-party controller exposes ActivityCore, allowing an assignee
/// to mint a completion ticket without satisfying controller business logic.
#[test]
fun test_assignee_bypass_with_insecure_controller_api() {
	let owner = @0xA;
	let assignee = @0xB;

	let mut scenario = test_scenario::begin(owner);

	let ctx = test_scenario::ctx(&mut scenario);
	let test_clock = clock::create_for_testing(ctx);
	let mut owner_cap = tasktreesforsui::create_owner_cap(ctx);

	let task_id = tasktreesforsui::create_shared_task(
		"TestTask",
		"Task for completion exploit test",
		option::none(),
		option::none(),
		option::none(),
		&test_clock,
		&mut owner_cap,
		ctx,
	);

	// Owner creates core and configures intentionally-insecure controller.
	test_scenario::next_tx(&mut scenario, owner);
	let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
	let ctx = test_scenario::ctx(&mut scenario);
	let core = tasktreesforsui::create_activity_core_for_task(&mut task, &owner_cap);
	let insecure = insecure_activity::new_with_core(core, 100, ctx);
	tasktreesforsui::set_activity_controller(&mut task, &owner_cap, insecure);
	tasktreesforsui::open_task(&mut task, &owner_cap, &test_clock, ctx);
	test_scenario::return_shared(task);

	// Assignee assigns and receives cap.
	test_scenario::next_tx(&mut scenario, assignee);
	let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
	let ctx = test_scenario::ctx(&mut scenario);
	tasktreesforsui::assign(&mut task, &test_clock, ctx);
	test_scenario::return_shared(task);

	// Assignee takes controller and completes using forged ticket.
	test_scenario::next_tx(&mut scenario, assignee);
	let mut task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
	let assignee_cap = test_scenario::take_from_sender<tasktreesforsui::AssigneeCap>(&scenario);
	let ctx = test_scenario::ctx(&mut scenario);
	let (insecure_controller, hot) =
		tasktreesforsui::assignee_take_activity_controller<insecure_activity::InsecureActivity>(&mut task, &assignee_cap);

	// Exploit: mint without controller completion checks.
	let ticket = activity_core::mint_completion_ticket(
		insecure_activity::exposed_core_ref(&insecure_controller),
		&insecure_controller,
	);

	tasktreesforsui::complete_with_activity_ticket(
		&mut task,
		ticket,
		assignee_cap,
		insecure_controller,
		hot,
		&test_clock,
		ctx,
	);
	test_scenario::return_shared(task);

	test_scenario::next_tx(&mut scenario, owner);
	let completed_task = test_scenario::take_shared_by_id<tasktreesforsui::TreeTask>(&scenario, task_id);
	assert!(tasktreesforsui::is_complete(&completed_task), 2000);
	test_scenario::return_shared(completed_task);

	clock::destroy_for_testing(test_clock);
	unit_test::destroy(owner_cap);
	test_scenario::end(scenario);
}