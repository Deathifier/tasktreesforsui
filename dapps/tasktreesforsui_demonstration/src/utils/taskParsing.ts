import type {
  TaskSummary,
  TaskState,
  TaskOwnerCapSummary,
  AssigneeCapSummary,
  AssignmentRequestSummary,
  AssignmentRequestOutcome,
  DisputeResolutionSummary,
} from "../types/tasks";

/* ── Sui Move JSON helpers ───────────────────────────────── */

/** Extract the variant name from a Sui Move enum JSON representation. */
export function extractVariantName(value: unknown): string | null {
  if (value === null || value === undefined) return null;
  if (typeof value === "string") return value;
  if (typeof value === "object") {
    const obj = value as Record<string, unknown>;
    // New Sui GraphQL format: { "@variant": "Pending" }
    if ("@variant" in obj && typeof obj["@variant"] === "string") {
      return obj["@variant"];
    }
    // Alternative new format: { "variant": "Pending", "fields": {} }
    if ("variant" in obj && typeof obj["variant"] === "string") {
      return obj["variant"];
    }
    // Old format: { "Pending": {} } — single key = variant name
    const keys = Object.keys(obj);
    if (keys.length === 1) return keys[0];
  }
  return null;
}

/** Extract a value from a Sui Move `Option<T>` JSON representation. */
export function extractOptionValue<T = string>(
  value: unknown,
): T | null {
  if (value === null || value === undefined) return null;
  if (Array.isArray(value)) return value.length > 0 ? (value[0] as T) : null;
  if (typeof value === "object" && value !== null) {
    const obj = value as Record<string, unknown>;
    // New Sui format: { "@variant": "Some"|"None", ... }
    if ("@variant" in obj) {
      const variant = obj["@variant"];
      if (variant === "None") return null;
      if (variant === "Some") {
        // Fields might be in @fields array, or in numbered keys, or named fields
        if (Array.isArray(obj["@fields"]) && (obj["@fields"] as unknown[]).length > 0) {
          return (obj["@fields"] as unknown[])[0] as T;
        }
        if ("0" in obj) return obj["0"] as T;
        // Look for remaining non-@ keys
        const contentKeys = Object.keys(obj).filter(k => !k.startsWith("@"));
        if (contentKeys.length === 1) return obj[contentKeys[0]] as T;
      }
      return null;
    }
    if ("Some" in obj) return obj["Some"] as T;
    if ("vec" in obj) {
      const vec = obj["vec"];
      if (Array.isArray(vec) && vec.length > 0) return vec[0] as T;
      return null;
    }
  }
  return value as T;
}

/** Extract an Option<ID> where ID may be `{ bytes: "0x..." }` or a plain string. */
function extractOptionId(value: unknown): string | null {
  const inner = extractOptionValue(value);
  if (inner === null) return null;
  if (typeof inner === "string") return inner;
  if (typeof inner === "object" && inner !== null && "bytes" in (inner as Record<string, unknown>)) {
    return (inner as Record<string, string>)["bytes"];
  }
  return String(inner);
}

function toNumber(value: unknown): number {
  if (typeof value === "number") return value;
  if (typeof value === "string") return Number(value);
  return 0;
}

function toNumberOrNull(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  const n = toNumber(value);
  return isNaN(n) ? null : n;
}

function objectBagSize(value: unknown): number {
  if (value === null || value === undefined) return 0;
  if (typeof value === "object" && value !== null && "size" in (value as Record<string, unknown>)) {
    return toNumber((value as Record<string, unknown>)["size"]);
  }
  return 0;
}

/* ── Parsers ─────────────────────────────────────────────── */

export function parseTaskFromJson(json: Record<string, unknown>): TaskSummary {
  const id =
    typeof json["id"] === "object" && json["id"] !== null
      ? ((json["id"] as Record<string, unknown>)["id"] as string) ??
        (json["id"] as Record<string, string>)["bytes"] ??
        String(json["id"])
      : String(json["id"] ?? "");

  const policyRef = extractOptionValue<unknown>(json["eligibility_policy_ref"]);
  let policyRefStr: string | null = null;
  if (policyRef !== null) {
    if (Array.isArray(policyRef)) {
      try {
        policyRefStr = new TextDecoder().decode(new Uint8Array(policyRef as number[]));
      } catch {
        policyRefStr = String(policyRef);
      }
    } else {
      policyRefStr = String(policyRef);
    }
  }

  const coinType = extractOptionValue<unknown>(json["collateral_coin_type"]);
  let coinTypeStr: string | null = null;
  if (coinType !== null) {
    if (typeof coinType === "object" && coinType !== null && "name" in (coinType as Record<string, unknown>)) {
      coinTypeStr = (coinType as Record<string, string>)["name"];
    } else {
      coinTypeStr = String(coinType);
    }
  }

  return {
    id,
    createdBy: String(json["created_by"] ?? ""),
    isShared: Boolean(json["is_shared"]),
    name: String(json["name"] ?? ""),
    description: String(json["description"] ?? ""),
    assignee: extractOptionValue<string>(json["assignee"]),
    createdMs: toNumber(json["created_ms"]),
    acceptedMs: toNumberOrNull(extractOptionValue(json["accepted_ms"])),
    endedMs: toNumberOrNull(extractOptionValue(json["ended_ms"])),
    parentId: extractOptionId(json["parent_id"]),
    nextId: extractOptionId(json["next_id"]),
    deadlineMs: toNumber(json["deadline_ms"]),
    eligibilityProvider: extractOptionValue<string>(json["eligibility_provider"]),
    eligibilityPolicyRef: policyRefStr,
    termsVersion: toNumber(json["terms_version"]),
    state: (extractVariantName(json["state"]) ?? "Pending") as TaskState,
    collateralCoinType: coinTypeStr,
    collateralCoinAmount: extractOptionValue<number>(json["collateral_coin_amount"]) as number | null,
    collateralProvider: extractOptionValue<string>(json["collateral_provider"]),
    disputeAdjudicator: extractOptionValue<string>(json["dispute_adjudicator"]),
    activityControllerId: extractOptionId(json["activity_controller_id"]),
    activityControllerBorrowed: Boolean(json["activity_controller_borrowed"]),
    activityControllerOpenToAll: Boolean(json["activity_controller_open_to_all"]),
    eligibilityControllerId: extractOptionId(json["eligibility_controller_id"]),
    eligibilityControllerBorrowed: Boolean(json["eligibility_controller_borrowed"]),
    rewardCount: objectBagSize(json["reward"]),
    assigneeItemCount: objectBagSize(json["items_to_be_provided_to_assignee"]),
    heldCollateralCount: objectBagSize(json["held_collateral_from_assignee"]),
  };
}

export function parseOwnerCapFromJson(
  id: string,
  json: Record<string, unknown>,
): TaskOwnerCapSummary {
  const tasks = json["tasks"] as Record<string, unknown> | undefined;
  const taskCount = tasks ? toNumber(tasks["size"] ?? tasks["length"] ?? 0) : 0;

  let linkedTableId = "";
  if (tasks && typeof tasks === "object") {
    const tableIdObj = tasks["id"] as Record<string, unknown> | string | undefined;
    if (typeof tableIdObj === "object" && tableIdObj !== null) {
      linkedTableId = String(tableIdObj["id"] ?? tableIdObj["bytes"] ?? "");
    } else if (typeof tableIdObj === "string") {
      linkedTableId = tableIdObj;
    }
  }

  return { id, taskCount, linkedTableId };
}

export function parseAssigneeCapFromJson(
  id: string,
  json: Record<string, unknown>,
): AssigneeCapSummary {
  const taskId =
    typeof json["task"] === "string"
      ? json["task"]
      : typeof json["task"] === "object" && json["task"] !== null
        ? ((json["task"] as Record<string, string>)["bytes"] ?? String(json["task"]))
        : String(json["task"] ?? "");
  return { id, taskId };
}

export function parseAssignmentRequestFromJson(
  id: string,
  json: Record<string, unknown>,
): AssignmentRequestSummary {
  const taskId =
    typeof json["task"] === "string"
      ? json["task"]
      : typeof json["task"] === "object" && json["task"] !== null
        ? ((json["task"] as Record<string, string>)["bytes"] ?? String(json["task"]))
        : String(json["task"] ?? "");

  return {
    id,
    taskId,
    requester: String(json["requester"] ?? ""),
    termsVersion: toNumber(json["terms_version"]),
    outcome: (extractVariantName(json["outcome"]) ?? "Pending") as AssignmentRequestOutcome,
    reviewedBy: extractOptionValue<string>(json["reviewed_by"]),
    reviewedMs: toNumberOrNull(extractOptionValue(json["reviewed_ms"])),
  };
}

export function parseDisputeResolutionFromJson(
  id: string,
  json: Record<string, unknown>,
): DisputeResolutionSummary {
  const taskId =
    typeof json["task"] === "string"
      ? json["task"]
      : typeof json["task"] === "object" && json["task"] !== null
        ? ((json["task"] as Record<string, string>)["bytes"] ?? String(json["task"]))
        : String(json["task"] ?? "");

  let reason = "";
  const rawReason = json["reason"];
  if (Array.isArray(rawReason)) {
    try {
      reason = new TextDecoder().decode(new Uint8Array(rawReason as number[]));
    } catch {
      reason = String(rawReason);
    }
  } else if (typeof rawReason === "string") {
    // Sui GraphQL returns vector<u8> as base64-encoded strings
    try {
      reason = atob(rawReason);
    } catch {
      reason = rawReason;
    }
  }

  return {
    id,
    taskId,
    reason,
    disputeRaisedBy: String(json["disputeraisedby"] ?? json["dispute_raised_by"] ?? ""),
  };
}

/* ── Address helpers ─────────────────────────────────────── */

export function abbreviateAddress(address: string): string {
  if (!address || address.length < 12) return address;
  return `${address.slice(0, 6)}...${address.slice(-4)}`;
}
