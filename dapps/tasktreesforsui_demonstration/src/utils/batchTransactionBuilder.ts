import { Transaction } from "@mysten/sui/transactions";
import { CLOCK_ID, getModuleTarget } from "../config/networks";
import type { TemplateNode } from "../types/templates";

const OPTION_SOME_TARGET = "0x1::option::some";
const ID_TYPE = "0x2::object::ID";

/**
 * Build a single PTB that creates an entire tree of tasks from a template.
 *
 * Strategy: depth-first traversal. For each node that has children we wrap its
 * returned ID in `Option::some<ID>` so it can be passed as `parent_id` to
 * child-creation calls within the same transaction.
 *
 * `next_id` is always `None` in batch mode — sibling ordering can be
 * established post-creation if needed.
 */
export function buildBatchCreateTree(
  packageId: string,
  ownerCapId: string,
  root: TemplateNode,
  deadlineMs: number,
  isShared: boolean,
): Transaction {
  const tx = new Transaction();

  const target = isShared
    ? getModuleTarget(packageId, "create_shared_task")
    : getModuleTarget(packageId, "create_task");

  // Shared pure inputs — safe to reference multiple times in a PTB.
  const noneId = tx.pure.option("address", null);
  const deadlineOption = tx.pure.option("u64", deadlineMs);
  const clock = tx.object(CLOCK_ID);
  const cap = tx.object(ownerCapId);

  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  function deployNode(node: TemplateNode, parentOption: any) {
    const [taskId] = tx.moveCall({
      target,
      arguments: [
        tx.pure.string(node.name),
        tx.pure.string(node.description || ""),
        parentOption,
        noneId, // next_id — always None in batch
        deadlineOption,
        clock,
        cap,
      ],
    });

    if (node.children.length > 0) {
      // Wrap the returned ID in Option::some so children can reference it.
      // ID has `copy` so the result can be consumed by multiple children.
      const [childParentOption] = tx.moveCall({
        target: OPTION_SOME_TARGET,
        typeArguments: [ID_TYPE],
        arguments: [taskId],
      });

      for (const child of node.children) {
        deployNode(child, childParentOption);
      }
    }
  }

  deployNode(root, noneId);

  return tx;
}
