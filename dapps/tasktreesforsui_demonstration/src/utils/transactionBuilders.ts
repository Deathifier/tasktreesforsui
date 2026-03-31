import { Transaction } from "@mysten/sui/transactions";
import { CLOCK_ID, getModuleTarget, getSampleActivityTarget, getSampleEligibilityTarget } from "../config/networks";

/* ── Owner Cap ───────────────────────────────────────────── */

export function buildNewOwnerCap(packageId: string, senderAddress: string): Transaction {
  const tx = new Transaction();
  const [cap] = tx.moveCall({ target: getModuleTarget(packageId, "create_owner_cap") });
  tx.transferObjects([cap], tx.pure.address(senderAddress));
  return tx;
}

export function buildDeleteOwnerCap(packageId: string, capId: string): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "delete_owner_cap"),
    arguments: [tx.object(capId)],
  });
  return tx;
}

export function buildMergeOwnerCaps(
  packageId: string,
  canonicalCapId: string,
  duplicateCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "merge_owner_caps"),
    arguments: [tx.object(canonicalCapId), tx.object(duplicateCapId)],
  });
  return tx;
}

/* ── Task Creation ───────────────────────────────────────── */

export function buildCreateAndShareTask(
  packageId: string,
  ownerCapId: string,
  name: string,
  description: string,
  parentId: string | null,
  nextId: string | null,
  deadlineMs: number | null,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "create_shared_task"),
    arguments: [
      tx.pure.string(name),
      tx.pure.string(description),
      tx.pure.option("address", parentId),
      tx.pure.option("address", nextId),
      tx.pure.option("u64", deadlineMs),
      tx.object(CLOCK_ID),
      tx.object(ownerCapId),
    ],
  });
  return tx;
}

export function buildCreateUnsharedTask(
  packageId: string,
  ownerCapId: string,
  name: string,
  description: string,
  parentId: string | null,
  nextId: string | null,
  deadlineMs: number | null,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "create_task"),
    arguments: [
      tx.pure.string(name),
      tx.pure.string(description),
      tx.pure.option("address", parentId),
      tx.pure.option("address", nextId),
      tx.pure.option("u64", deadlineMs),
      tx.object(CLOCK_ID),
      tx.object(ownerCapId),
    ],
  });
  return tx;
}

/* ── Task Lifecycle ──────────────────────────────────────── */

export function buildOpenTask(
  packageId: string,
  taskId: string,
  ownerCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "open_task"),
    arguments: [tx.object(taskId), tx.object(ownerCapId), tx.object(CLOCK_ID)],
  });
  return tx;
}

export function buildMoveToPending(
  packageId: string,
  taskId: string,
  ownerCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "move_task_to_pending"),
    arguments: [tx.object(taskId), tx.object(ownerCapId)],
  });
  return tx;
}

export function buildCancel(
  packageId: string,
  taskId: string,
  ownerCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "cancel"),
    arguments: [tx.object(taskId), tx.object(ownerCapId), tx.object(CLOCK_ID)],
  });
  return tx;
}

export function buildCancelAssigned(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  assigneeCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "cancel_assigned"),
    arguments: [
      tx.object(taskId),
      tx.object(ownerCapId),
      tx.object(assigneeCapId),
      tx.object(CLOCK_ID),
    ],
  });
  return tx;
}

export function buildDeleteTask(
  packageId: string,
  taskId: string,
  ownerCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "delete_task"),
    arguments: [tx.object(taskId), tx.object(ownerCapId)],
  });
  return tx;
}

export function buildMoveToCleanup(
  packageId: string,
  taskId: string,
  ownerCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "move_task_to_cleanup"),
    arguments: [tx.object(taskId), tx.object(ownerCapId), tx.object(CLOCK_ID)],
  });
  return tx;
}

/* ── Assignment ──────────────────────────────────────────── */

export function buildAssign(packageId: string, taskId: string): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "assign"),
    arguments: [tx.object(taskId), tx.object(CLOCK_ID)],
  });
  return tx;
}

export function buildCreateAssignmentRequest(
  packageId: string,
  taskId: string,
  senderAddress: string,
): Transaction {
  const tx = new Transaction();
  const [request] = tx.moveCall({
    target: getModuleTarget(packageId, "create_assignment_request"),
    arguments: [tx.object(taskId), tx.object(CLOCK_ID)],
  });
  tx.transferObjects([request], tx.pure.address(senderAddress));
  return tx;
}

export function buildCancelAssignmentRequest(
  packageId: string,
  requestId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "cancel_assignment_request"),
    arguments: [tx.object(requestId)],
  });
  return tx;
}

export function buildTransferAssignmentRequest(
  requestId: string,
  recipientAddress: string,
): Transaction {
  const tx = new Transaction();
  tx.transferObjects([tx.object(requestId)], tx.pure.address(recipientAddress));
  return tx;
}

export function buildReviewAssignmentRequest(
  packageId: string,
  taskId: string,
  requestId: string,
  approve: boolean,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "review_assignment_request"),
    arguments: [
      tx.object(taskId),
      tx.object(requestId),
      tx.pure.bool(approve),
      tx.object(CLOCK_ID),
    ],
  });
  return tx;
}

export function buildAssignWithReviewedRequest(
  packageId: string,
  taskId: string,
  requestId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "assign_with_reviewed_request"),
    arguments: [tx.object(taskId), tx.object(requestId), tx.object(CLOCK_ID)],
  });
  return tx;
}

/* ── Completion ──────────────────────────────────────────── */

export function buildComplete(
  packageId: string,
  taskId: string,
  assigneeCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "complete"),
    arguments: [tx.object(taskId), tx.object(assigneeCapId), tx.object(CLOCK_ID)],
  });
  return tx;
}

/* ── Abandonment ─────────────────────────────────────────── */

export function buildAbandon(
  packageId: string,
  taskId: string,
  assigneeCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "abandon"),
    arguments: [tx.object(taskId), tx.object(assigneeCapId)],
  });
  return tx;
}

/* ── Disputes ────────────────────────────────────────────── */

export function buildInitiateDispute(
  packageId: string,
  taskId: string,
  reason: string,
): Transaction {
  const tx = new Transaction();
  const reasonBytes = Array.from(new TextEncoder().encode(reason));
  tx.moveCall({
    target: getModuleTarget(packageId, "initiate_dispute"),
    arguments: [tx.object(taskId), tx.pure.vector("u8", reasonBytes)],
  });
  return tx;
}

export function buildResolveDispute(
  packageId: string,
  taskId: string,
  tokenId: string,
  inFavourOfAssignee: boolean,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "resolve_dispute"),
    arguments: [tx.object(taskId), tx.object(tokenId), tx.pure.bool(inFavourOfAssignee)],
  });
  return tx;
}

export function buildExtendDeadlineDuringDispute(
  packageId: string,
  taskId: string,
  tokenId: string,
  newDeadlineMs: number,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "extend_deadline_during_dispute"),
    arguments: [
      tx.object(taskId),
      tx.object(tokenId),
      tx.pure.u64(newDeadlineMs),
      tx.object(CLOCK_ID),
    ],
  });
  return tx;
}

export function buildAssigneeEndTaskAfterDispute(
  packageId: string,
  taskId: string,
  assigneeCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "assignee_chooses_to_end_task_after_dispute"),
    arguments: [tx.object(taskId), tx.object(assigneeCapId), tx.object(CLOCK_ID)],
  });
  return tx;
}

export function buildAssigneeContinueWithTask(
  packageId: string,
  taskId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "assignee_chooses_to_continue_with_task"),
    arguments: [tx.object(taskId)],
  });
  return tx;
}

/* ── Configuration (Pending state) ───────────────────────── */

export function buildConfigureEligibility(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  provider: string | null,
  policyRef: string | null,
): Transaction {
  const tx = new Transaction();
  const policyBytes = policyRef ? Array.from(new TextEncoder().encode(policyRef)) : null;
  tx.moveCall({
    target: getModuleTarget(packageId, "configure_eligibility"),
    arguments: [
      tx.object(taskId),
      tx.object(ownerCapId),
      tx.pure.option("address", provider),
      tx.pure.option("vector<u8>", policyBytes),
    ],
  });
  return tx;
}

export function buildConfigureCollateral(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  coinType: string,
  amount: number,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "configure_collateral"),
    arguments: [tx.object(taskId), tx.object(ownerCapId), tx.pure.u64(amount)],
    typeArguments: [coinType],
  });
  return tx;
}

export function buildClearCollateralRequirement(
  packageId: string,
  taskId: string,
  ownerCapId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "clear_collateral_requirement"),
    arguments: [tx.object(taskId), tx.object(ownerCapId)],
  });
  return tx;
}

export function buildConfigureActivityControllerOpenToAll(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  open: boolean,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "configure_activity_controller_open_to_all"),
    arguments: [
      tx.object(taskId),
      tx.object(ownerCapId),
      tx.pure.bool(open),
    ],
  });
  return tx;
}

export function buildConfigureDisputeAdjudicator(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  adjudicator: string | null,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "configure_dispute_adjudicator"),
    arguments: [
      tx.object(taskId),
      tx.object(ownerCapId),
      tx.pure.option("address", adjudicator),
    ],
  });
  return tx;
}

export function buildUpdateDeadline(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  newDeadlineMs: number | null,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "update_deadline"),
    arguments: [
      tx.object(taskId),
      tx.object(ownerCapId),
      tx.pure.option("u64", newDeadlineMs),
      tx.object(CLOCK_ID),
    ],
  });
  return tx;
}

export function buildUpdateParentTask(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  newParentId: string | null,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "update_parent_task"),
    arguments: [
      tx.object(taskId),
      tx.object(ownerCapId),
      tx.pure.option("address", newParentId),
    ],
  });
  return tx;
}

export function buildUpdateNextTask(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  newNextId: string | null,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "update_next_task"),
    arguments: [
      tx.object(taskId),
      tx.object(ownerCapId),
      tx.pure.option("address", newNextId),
    ],
  });
  return tx;
}

/* ── Activity Controller (sample) ────────────────────────── */

/**
 * Record progress on the sample activity controller.
 * Hot-potato pattern: take → interact → return, all in one PTB.
 */
export function buildRecordProgress(
  packageId: string,
  taskId: string,
  assigneeCapId: string,
  sampleActivityType: string,
  amount: number,
): Transaction {
  const tx = new Transaction();
  const [controller, hotPotato] = tx.moveCall({
    target: getModuleTarget(packageId, "assignee_take_activity_controller"),
    arguments: [tx.object(taskId), tx.object(assigneeCapId)],
    typeArguments: [sampleActivityType],
  });
  tx.moveCall({
    target: getSampleActivityTarget(packageId, "record_progress"),
    arguments: [controller, tx.pure.u64(amount)],
  });
  tx.moveCall({
    target: getModuleTarget(packageId, "assignee_return_activity_controller"),
    arguments: [tx.object(taskId), tx.object(assigneeCapId), controller, hotPotato],
    typeArguments: [sampleActivityType],
  });
  return tx;
}

/**
 * Signal completion via the sample activity controller, then complete the task.
 * Hot-potato pattern: take → signal → complete_with_activity_ticket + return.
 */
export function buildSignalCompletionAndComplete(
  packageId: string,
  taskId: string,
  assigneeCapId: string,
  sampleActivityType: string,
): Transaction {
  const tx = new Transaction();
  const [controller, hotPotato] = tx.moveCall({
    target: getModuleTarget(packageId, "assignee_take_activity_controller"),
    arguments: [tx.object(taskId), tx.object(assigneeCapId)],
    typeArguments: [sampleActivityType],
  });
  const ticket = tx.moveCall({
    target: getSampleActivityTarget(packageId, "signal_completion"),
    arguments: [controller],
  });
  tx.moveCall({
    target: getModuleTarget(packageId, "complete_with_activity_ticket"),
    arguments: [
      tx.object(taskId),
      ticket,
      tx.object(assigneeCapId),
      controller,
      hotPotato,
      tx.object(CLOCK_ID),
    ],
    typeArguments: [sampleActivityType],
  });
  return tx;
}

/* ── Collateral ──────────────────────────────────────────── */

export function buildProvideCollateralAndAssign(
  packageId: string,
  taskId: string,
  coinType: string,
  coinObjectId: string,
): Transaction {
  const tx = new Transaction();
  const proof = tx.moveCall({
    target: getModuleTarget(packageId, "provide_collateral"),
    arguments: [tx.object(taskId), tx.object(coinObjectId)],
    typeArguments: [coinType],
  });
  tx.moveCall({
    target: getModuleTarget(packageId, "assign_with_collateral"),
    arguments: [tx.object(taskId), proof, tx.object(CLOCK_ID)],
  });
  return tx;
}

export function buildReclaimCollateral(
  packageId: string,
  taskId: string,
  coinType: string,
  senderAddress: string,
): Transaction {
  const tx = new Transaction();
  const [coin] = tx.moveCall({
    target: getModuleTarget(packageId, "assignee_reclaim_collateral"),
    arguments: [tx.object(taskId)],
    typeArguments: [coinType],
  });
  tx.transferObjects([coin], tx.pure.address(senderAddress));
  return tx;
}

export function buildRemoveCollateral(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  coinType: string,
  senderAddress: string,
): Transaction {
  const tx = new Transaction();
  const [coin] = tx.moveCall({
    target: getModuleTarget(packageId, "owner_remove_collateral"),
    arguments: [tx.object(taskId), tx.object(ownerCapId)],
    typeArguments: [coinType],
  });
  tx.transferObjects([coin], tx.pure.address(senderAddress));
  return tx;
}

/* ── Rewards & Items ─────────────────────────────────────── */

export function buildClaimRewardItem(
  packageId: string,
  taskId: string,
  itemId: string,
  itemType: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "claim_reward_item"),
    arguments: [tx.object(taskId), tx.pure.address(itemId)],
    typeArguments: [itemType],
  });
  return tx;
}

export function buildDeleteAssigneeCap(
  packageId: string,
  capId: string,
): Transaction {
  const tx = new Transaction();
  tx.moveCall({
    target: getModuleTarget(packageId, "delete_assignee_cap"),
    arguments: [tx.object(capId)],
  });
  return tx;
}

/* ── Controller creation (samples) ───────────────────────── */

/**
 * Create a SampleActivity controller and attach it to a Pending task.
 * All three steps (create core → wrap in sample → store) in one PTB.
 */
export function buildCreateAndSetSampleActivity(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  requiredProgress: number,
  metadata: string | null,
): Transaction {
  const tx = new Transaction();
  const metadataBytes = metadata ? Array.from(new TextEncoder().encode(metadata)) : null;
  const [core] = tx.moveCall({
    target: getModuleTarget(packageId, "create_activity_core_for_task"),
    arguments: [tx.object(taskId), tx.object(ownerCapId)],
  });
  const [sample] = tx.moveCall({
    target: getSampleActivityTarget(packageId, "new_sample_activity_with_core"),
    arguments: [core, tx.pure.u64(requiredProgress), tx.pure.option("vector<u8>", metadataBytes)],
  });
  tx.moveCall({
    target: getModuleTarget(packageId, "set_activity_controller"),
    arguments: [tx.object(taskId), tx.object(ownerCapId), sample],
    typeArguments: [`${packageId}::sample_activity::SampleActivity`],
  });
  return tx;
}

/**
 * Create a SampleEligibility controller and attach it to a Pending shared task.
 * All three steps (create core → wrap in sample → store) in one PTB.
 */
export function buildCreateAndSetSampleEligibility(
  packageId: string,
  taskId: string,
  ownerCapId: string,
  allowedAssignee: string | null,
): Transaction {
  const tx = new Transaction();
  const [core] = tx.moveCall({
    target: getModuleTarget(packageId, "create_eligibility_core_for_task"),
    arguments: [tx.object(taskId), tx.object(ownerCapId)],
  });
  const [sample] = tx.moveCall({
    target: getSampleEligibilityTarget(packageId, "new_sample_eligibility_with_core"),
    arguments: [core, tx.pure.option("address", allowedAssignee)],
  });
  tx.moveCall({
    target: getModuleTarget(packageId, "set_eligibility_controller"),
    arguments: [tx.object(taskId), tx.object(ownerCapId), sample],
    typeArguments: [`${packageId}::sample_eligibility::SampleEligibility`],
  });
  return tx;
}
