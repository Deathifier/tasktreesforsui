export type TaskState =
  | "Pending"
  | "Open"
  | "Assigned"
  | "Disputed"
  | "DisputeResolvedInFavourOfAssignee"
  | "AssigneeEndedAfterFavourableDispute"
  | "Abandoned"
  | "Complete"
  | "Cancelled"
  | "Cleanup";

export type AssignmentRequestOutcome = "Pending" | "Approved" | "Rejected";

export interface TaskSummary {
  id: string;
  createdBy: string;
  isShared: boolean;
  name: string;
  description: string;
  assignee: string | null;
  createdMs: number;
  acceptedMs: number | null;
  endedMs: number | null;
  parentId: string | null;
  nextId: string | null;
  deadlineMs: number;
  eligibilityProvider: string | null;
  eligibilityPolicyRef: string | null;
  termsVersion: number;
  state: TaskState;
  collateralCoinType: string | null;
  collateralCoinAmount: number | null;
  collateralProvider: string | null;
  disputeAdjudicator: string | null;
  activityControllerId: string | null;
  activityControllerBorrowed: boolean;
  activityControllerOpenToAll: boolean;
  eligibilityControllerId: string | null;
  eligibilityControllerBorrowed: boolean;
  rewardCount: number;
  assigneeItemCount: number;
  heldCollateralCount: number;
}

export interface TaskOwnerCapSummary {
  id: string;
  taskCount: number;
  linkedTableId: string;
}

export interface AssigneeCapSummary {
  id: string;
  taskId: string;
}

export interface AssignmentRequestSummary {
  id: string;
  taskId: string;
  requester: string;
  termsVersion: number;
  outcome: AssignmentRequestOutcome;
  reviewedBy: string | null;
  reviewedMs: number | null;
}

export interface DisputeResolutionSummary {
  id: string;
  taskId: string;
  reason: string;
  disputeRaisedBy: string;
}

export type ViewId =
  | "overview"
  | "visualiser"
  | "create"
  | "review"
  | "templates"
  | "controllers"
  | "requests"
  | "disputes"
  | "config"
  | "eve-frontier";
