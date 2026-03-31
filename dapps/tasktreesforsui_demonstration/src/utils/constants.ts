import type { TaskState } from "../types/tasks";

export const TASK_STATE_LABELS: Record<TaskState, string> = {
  Pending: "Pending",
  Open: "Open",
  Assigned: "Assigned",
  Disputed: "Disputed",
  DisputeResolvedInFavourOfAssignee: "Dispute Resolved (Assignee)",
  AssigneeEndedAfterFavourableDispute: "Ended After Dispute",
  Abandoned: "Abandoned",
  Complete: "Complete",
  Cancelled: "Cancelled",
  Cleanup: "Cleanup",
};

export const TASK_STATE_COLORS: Record<TaskState, string> = {
  Pending: "#888",
  Open: "#4dabf7",
  Assigned: "#ffd43b",
  Disputed: "#ff6b6b",
  DisputeResolvedInFavourOfAssignee: "#da77f2",
  AssigneeEndedAfterFavourableDispute: "#da77f2",
  Abandoned: "#868e96",
  Complete: "#51cf66",
  Cancelled: "#ff8787",
  Cleanup: "#495057",
};

export const FINALISED_STATES: ReadonlySet<TaskState> = new Set([
  "Pending",
  "Complete",
  "Cancelled",
  "AssigneeEndedAfterFavourableDispute",
  "Cleanup",
]);

export const CLEANUP_FINALISED_DELAY_MS = 2_592_000_000; // 30 days
export const CLEANUP_DISPUTE_GRACE_PERIOD_MS = 5_184_000_000; // 60 days
export const DEFAULT_DEADLINE_OFFSET_MS = 31_536_000_000; // 365 days
