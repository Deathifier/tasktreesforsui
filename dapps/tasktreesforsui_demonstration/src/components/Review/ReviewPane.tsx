import { useState, useMemo } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { useView } from "../../contexts/ViewContext";
import { loadLocalKeypair } from "../../config/localSigner";
import {
  useAllOwnedTasks,
  useAssigneeCaps,
  useTaskDetails,
  useTaskOwnerCaps,
  useOwnerCapTaskIds,
  useTasksByIds,
  useSingleCapTaskIds,
  useAssignmentRequests,
  useExternalOwnerCaps,
} from "../../hooks/useQueries";
import { useWatchedCaps } from "../../hooks/useWatchedCaps";
import { useTransactionExecutor } from "../../hooks/useTransactionExecutor";
import { SplitPane } from "../Shared/SplitPane";
import { StateBadge } from "../Shared/StateBadge";
import { AddressDisplay } from "../Shared/AddressDisplay";
import { TransactionStatus } from "../Shared/TransactionStatus";
import { ValidatedAddressInput } from "../Shared/ValidatedAddressInput";
import {
  buildOpenTask,
  buildMoveToPending,
  buildCancel,
  buildCancelAssigned,
  buildComplete,
  buildAbandon,
  buildInitiateDispute,
  buildAssigneeEndTaskAfterDispute,
  buildAssigneeContinueWithTask,
  buildAssign,
  buildMoveToCleanup,
  buildDeleteTask,
  buildCreateAssignmentRequest,
  buildCancelAssignmentRequest,
  buildReviewAssignmentRequest,
  buildAssignWithReviewedRequest,
  buildConfigureEligibility,
  buildConfigureDisputeAdjudicator,
  buildConfigureActivityControllerOpenToAll,
  buildUpdateDeadline,
  buildDeleteAssigneeCap,
  buildRecordProgress,
  buildSignalCompletionAndComplete,
  buildTransferAssignmentRequest,
} from "../../utils/transactionBuilders";
import type { TaskSummary, TaskOwnerCapSummary, TaskState, AssignmentRequestSummary } from "../../types/tasks";

function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

/* ── Left pane: OwnerCap → Tasks list ────────────────────── */

type ListTab = "owned" | "capTasks" | "assigned" | "watched";

function TaskListPanel({
  selectedTaskId,
  selectedCapId,
  onSelectTask,
  onSelectCap,
  ownerCaps,
}: {
  selectedTaskId: string | null;
  selectedCapId: string | null;
  onSelectTask: (id: string) => void;
  onSelectCap: (id: string) => void;
  ownerCaps: TaskOwnerCapSummary[];
}) {
  const address = useWalletAddress();
  const ownedTasks = useAllOwnedTasks(address);
  const assigneeCaps = useAssigneeCaps(address);
  const capTaskIds = useOwnerCapTaskIds(ownerCaps);
  const capTasks = useTasksByIds(capTaskIds.data?.allTaskIds);
  const [tab, setTab] = useState<ListTab>("owned");

  // Watched (external) caps
  const { watchedCaps } = useWatchedCaps();
  const extCaps = useExternalOwnerCaps(watchedCaps);
  const extCapTaskIds = useOwnerCapTaskIds(extCaps.data);
  const watchedTasks = useTasksByIds(extCapTaskIds.data?.allTaskIds);

  // Per-cap task filtering: get the selected cap's task IDs
  const selectedCap = selectedCapId ? ownerCaps.find((c) => c.id === selectedCapId) ?? null : null;
  const singleCapIds = useSingleCapTaskIds(selectedCap);

  // Merge directly-owned + OwnerCap-referenced tasks, dedup
  const allMerged = useMemo(() => {
    const byId = new Map<string, TaskSummary>();
    for (const t of ownedTasks.data ?? []) byId.set(t.id, t);
    for (const t of capTasks.data ?? []) byId.set(t.id, t);
    return Array.from(byId.values());
  }, [ownedTasks.data, capTasks.data]);

  const displayTasks = useMemo(() => {
    if (tab === "capTasks") {
      if (!selectedCapId) return capTasks.data ?? [];
      // Filter all known tasks by the selected cap's task IDs
      if (singleCapIds.data && singleCapIds.data.length > 0) {
        const idSet = new Set(singleCapIds.data);
        return allMerged.filter((t) => idSet.has(t.id));
      }
      return []; // cap selected but IDs still loading
    }
    if (tab === "assigned") {
      const ids = new Set((assigneeCaps.data ?? []).map((c) => c.taskId));
      return allMerged.filter((t) => ids.has(t.id));
    }
    if (tab === "watched") {
      return watchedTasks.data ?? [];
    }
    return allMerged;
  }, [allMerged, assigneeCaps.data, capTasks.data, singleCapIds.data, selectedCapId, watchedTasks.data, tab]);

  const isTabLoading =
    ownedTasks.isLoading || capTasks.isLoading ||
    (tab === "capTasks" && selectedCapId && singleCapIds.isLoading) ||
    (tab === "watched" && (extCaps.isLoading || extCapTaskIds.isLoading || watchedTasks.isLoading));

  return (
    <div>
      <div className="sub-tabs">
        <button className={`sub-tab-btn ${tab === "owned" ? "sub-tab-btn-active" : ""}`} onClick={() => setTab("owned")}>
          My Tasks
        </button>
        <button className={`sub-tab-btn ${tab === "capTasks" ? "sub-tab-btn-active" : ""}`} onClick={() => setTab("capTasks")}>
          By OwnerCap
        </button>
        <button className={`sub-tab-btn ${tab === "assigned" ? "sub-tab-btn-active" : ""}`} onClick={() => setTab("assigned")}>
          Assigned
        </button>
        <button className={`sub-tab-btn ${tab === "watched" ? "sub-tab-btn-active" : ""}`} onClick={() => setTab("watched")}>
          Watched
        </button>
      </div>

      {tab === "capTasks" && (
        <div style={{ marginBottom: 8 }}>
          <label style={{ fontSize: 12 }} className="muted">Select OwnerCap:</label>
          {ownerCaps.map((cap) => (
            <div
              key={cap.id}
              className={`task-list-item ${selectedCapId === cap.id ? "selected" : ""}`}
              onClick={() => onSelectCap(cap.id)}
            >
              <AddressDisplay address={cap.id} />
              <span className="muted"> — {cap.taskCount} task(s)</span>
            </div>
          ))}
          {ownerCaps.length === 0 && <p className="muted">No OwnerCaps</p>}
          {selectedCapId && (
            <div className="divider" style={{ margin: "8px 0" }} />
          )}
        </div>
      )}

      {isTabLoading ? (
        <p>Loading...</p>
      ) : (
        <div className="task-list">
          {displayTasks.map((t) => (
            <div
              key={t.id}
              className={`task-list-item ${selectedTaskId === t.id ? "selected" : ""}`}
              onClick={() => onSelectTask(t.id)}
            >
              <span className="task-list-name">{t.name || "(unnamed)"}</span>
              <StateBadge state={t.state} />
            </div>
          ))}
          {displayTasks.length === 0 && <p className="muted">No tasks</p>}
        </div>
      )}
    </div>
  );
}

/* ── Right pane: task detail + actions ───────────────────── */

/** All possible actions for a given task state (regardless of role). */
function getAllActionsForState(state: TaskState): string[] {
  switch (state) {
    case "Pending":
      return ["open", "cancel", "delete", "configEligibility", "configAdjudicator", "configOpenToAll", "updateDeadline"];
    case "Open":
      return ["cancel", "moveToPending", "assign", "requestAssignment", "reviewRequests"];
    case "Assigned":
      return ["cancelAssigned", "complete", "abandon", "dispute"];
    case "Disputed":
      return ["complete"];
    case "DisputeResolvedInFavourOfAssignee":
      return ["complete", "endAfterDispute", "continueWithTask"];
    case "Abandoned":
      return ["moveToPending", "moveToCleanup"];
    case "Complete":
      return ["moveToCleanup", "deleteAssigneeCap"];
    case "Cancelled":
      return ["moveToCleanup", "deleteAssigneeCap"];
    case "AssigneeEndedAfterFavourableDispute":
      return ["moveToCleanup", "deleteAssigneeCap"];
    case "Cleanup":
      return ["delete", "deleteAssigneeCap"];
    default:
      return [];
  }
}

interface ActionEntry {
  action: string;
  enabled: boolean;
  disabledReason?: string;
}

/** Owner actions require an owner cap */
const OWNER_ACTIONS = new Set([
  "open", "cancel", "cancelAssigned", "delete", "moveToPending",
  "moveToCleanup", "configEligibility", "configAdjudicator", "configOpenToAll", "updateDeadline", "reviewRequests",
]);

/** Assignee actions require an assignee cap */
const ASSIGNEE_ACTIONS = new Set([
  "complete", "abandon", "dispute", "endAfterDispute", "continueWithTask", "deleteAssigneeCap",
]);

function getActionEntries(
  task: TaskSummary,
  isOwner: boolean,
  hasOwnerCap: boolean,
  isAssignee: boolean,
  hasAssigneeCap: boolean,
  hasEligibilityProvider: boolean,
): ActionEntry[] {
  const all = getAllActionsForState(task.state);
  return all.map((action) => {
    // Owner actions
    if (OWNER_ACTIONS.has(action)) {
      if (!isOwner) return { action, enabled: false, disabledReason: "You are not the owner" };
      if (!hasOwnerCap) return { action, enabled: false, disabledReason: "OwnerCap not found for this task" };
      // Special: reviewRequests needs eligibility provider + pending requests exist
      if (action === "reviewRequests" && !hasEligibilityProvider) {
        return { action, enabled: false, disabledReason: "No eligibility provider configured" };
      }
      return { action, enabled: true };
    }
    // Assignee actions
    if (ASSIGNEE_ACTIONS.has(action)) {
      if (!isAssignee) return { action, enabled: false, disabledReason: "You are not the assignee" };
      if (!hasAssigneeCap) return { action, enabled: false, disabledReason: "AssigneeCap not found" };
      return { action, enabled: true };
    }
    // Anyone actions
    if (action === "assign") {
      if (isAssignee) return { action, enabled: false, disabledReason: "Already assigned" };
      if (hasEligibilityProvider) return { action, enabled: false, disabledReason: "Requires eligibility — use Request Assignment" };
      return { action, enabled: true };
    }
    if (action === "requestAssignment") {
      if (!hasEligibilityProvider) return { action, enabled: false, disabledReason: "No eligibility provider — use Assign directly" };
      if (isAssignee) return { action, enabled: false, disabledReason: "Already assigned" };
      return { action, enabled: true };
    }
    return { action, enabled: true };
  });
}

const ACTION_LABELS: Record<string, string> = {
  open: "Open Task",
  cancel: "Cancel",
  cancelAssigned: "Cancel (Assigned)",
  delete: "Delete",
  moveToPending: "→ Pending",
  moveToCleanup: "→ Cleanup",
  complete: "Complete",
  abandon: "Abandon",
  dispute: "Initiate Dispute",
  endAfterDispute: "End After Dispute",
  continueWithTask: "Continue Working",
  assign: "Assign to Me",
  requestAssignment: "Request Assignment",
  reviewRequests: "Review Requests",
  configEligibility: "Set Eligibility Provider",
  configAdjudicator: "Set Dispute Adjudicator",
  configOpenToAll: "Toggle Open to All",
  updateDeadline: "Update Deadline",
  deleteAssigneeCap: "Delete Assignee Cap",
};

function TaskDetailPanel({
  taskId,
  resolvedOwnerCapId,
}: {
  taskId: string | null;
  resolvedOwnerCapId: string | null;
}) {
  const task = useTaskDetails(taskId);
  const address = useWalletAddress();
  const assigneeCaps = useAssigneeCaps(address);
  const assignmentRequests = useAssignmentRequests(address);
  const { packageId } = useNetwork();
  const { execute, isExecuting, lastError, lastDigest } = useTransactionExecutor();
  const [disputeReason, setDisputeReason] = useState("");
  const [eligibilityAddr, setEligibilityAddr] = useState("");
  const [adjudicatorAddr, setAdjudicatorAddr] = useState("");
  const [deadlineDate, setDeadlineDate] = useState("");
  const [showConfigSection, setShowConfigSection] = useState<string | null>(null);
  const [progressAmount, setProgressAmount] = useState("1");

  if (!taskId) return <p className="muted">Select a task on the left.</p>;
  if (task.isLoading) return <p>Loading task...</p>;
  if (!task.data) return <p>Task not found.</p>;

  const t = task.data;
  const isOwner = address === t.createdBy;
  const assigneeCap = (assigneeCaps.data ?? []).find((c) => c.taskId === t.id);
  const isAssignee = !!assigneeCap;
  const hasEligibilityProvider = !!t.eligibilityProvider;

  const ownerCapId = resolvedOwnerCapId ?? "";

  // Assignment requests for this task
  const taskRequests = (assignmentRequests.data ?? []).filter((r) => r.taskId === t.id);

  const actionEntries = getActionEntries(
    t, isOwner, !!ownerCapId, isAssignee, !!assigneeCap,
    hasEligibilityProvider,
  );

  const handleAction = async (action: string) => {
    if (!packageId || !address) return;
    let tx;
    switch (action) {
      case "open":
        tx = buildOpenTask(packageId, t.id, ownerCapId);
        break;
      case "cancel":
        tx = buildCancel(packageId, t.id, ownerCapId);
        break;
      case "cancelAssigned": {
        const aCap = assigneeCap?.id;
        if (!aCap) { alert("Assignee cap not found. The assignee must also be present."); return; }
        tx = buildCancelAssigned(packageId, t.id, ownerCapId, aCap);
        break;
      }
      case "delete":
        tx = buildDeleteTask(packageId, t.id, ownerCapId);
        break;
      case "moveToPending":
        tx = buildMoveToPending(packageId, t.id, ownerCapId);
        break;
      case "moveToCleanup":
        tx = buildMoveToCleanup(packageId, t.id, ownerCapId);
        break;
      case "complete":
        if (!assigneeCap) return;
        tx = buildComplete(packageId, t.id, assigneeCap.id);
        break;
      case "abandon":
        if (!assigneeCap) return;
        tx = buildAbandon(packageId, t.id, assigneeCap.id);
        break;
      case "dispute": {
        if (!disputeReason.trim()) { alert("Enter a dispute reason"); return; }
        tx = buildInitiateDispute(packageId, t.id, disputeReason.trim());
        break;
      }
      case "endAfterDispute":
        if (!assigneeCap) return;
        tx = buildAssigneeEndTaskAfterDispute(packageId, t.id, assigneeCap.id);
        break;
      case "continueWithTask":
        tx = buildAssigneeContinueWithTask(packageId, t.id);
        break;
      case "assign":
        tx = buildAssign(packageId, t.id);
        break;
      case "requestAssignment":
        tx = buildCreateAssignmentRequest(packageId, t.id, address);
        break;
      case "configEligibility":
        setShowConfigSection("eligibility");
        return;
      case "configAdjudicator":
        setShowConfigSection("adjudicator");
        return;
      case "configOpenToAll":
        setShowConfigSection("openToAll");
        return;
      case "updateDeadline":
        setShowConfigSection("deadline");
        return;
      case "reviewRequests":
        setShowConfigSection("requests");
        return;
      case "deleteAssigneeCap":
        if (!assigneeCap) return;
        tx = buildDeleteAssigneeCap(packageId, assigneeCap.id);
        break;
      default:
        return;
    }
    await execute(tx);
  };

  const handleConfigEligibility = async () => {
    if (!packageId || !ownerCapId) { alert("OwnerCap ID required"); return; }
    const provider = eligibilityAddr.trim() || null;
    const tx = buildConfigureEligibility(packageId, t.id, ownerCapId, provider, null);
    await execute(tx);
    setShowConfigSection(null);
  };

  const handleConfigAdjudicator = async () => {
    if (!packageId || !ownerCapId) { alert("OwnerCap ID required"); return; }
    const addr = adjudicatorAddr.trim() || null;
    const tx = buildConfigureDisputeAdjudicator(packageId, t.id, ownerCapId, addr);
    await execute(tx);
    setShowConfigSection(null);
  };

  const handleToggleOpenToAll = async (open: boolean) => {
    if (!packageId || !ownerCapId) { alert("OwnerCap ID required"); return; }
    const tx = buildConfigureActivityControllerOpenToAll(packageId, t.id, ownerCapId, open);
    await execute(tx);
    setShowConfigSection(null);
  };

  const handleUpdateDeadline = async () => {
    if (!packageId || !ownerCapId || !deadlineDate) { alert("Deadline required"); return; }
    const ms = new Date(deadlineDate).getTime();
    if (ms <= Date.now()) { alert("Deadline must be in the future"); return; }
    const tx = buildUpdateDeadline(packageId, t.id, ownerCapId, ms);
    await execute(tx);
    setShowConfigSection(null);
  };

  const handleReviewRequest = async (req: AssignmentRequestSummary, approve: boolean) => {
    if (!packageId) return;
    const tx = buildReviewAssignmentRequest(packageId, t.id, req.id, approve);
    await execute(tx);
  };

  const handleAssignWithRequest = async (req: AssignmentRequestSummary) => {
    if (!packageId) return;
    const tx = buildAssignWithReviewedRequest(packageId, t.id, req.id);
    await execute(tx);
  };

  const handleCancelRequest = async (req: AssignmentRequestSummary) => {
    if (!packageId) return;
    const tx = buildCancelAssignmentRequest(packageId, req.id);
    await execute(tx);
  };

  const handleSendRequestBackToRequester = async (req: AssignmentRequestSummary) => {
    const tx = buildTransferAssignmentRequest(req.id, req.requester);
    await execute(tx);
  };

  const handleSendRequestToProvider = async (req: AssignmentRequestSummary) => {
    if (!t.eligibilityProvider) { alert("No eligibility provider configured on this task"); return; }
    const tx = buildTransferAssignmentRequest(req.id, t.eligibilityProvider);
    await execute(tx);
  };

  const sampleActivityType = packageId ? `${packageId}::sample_activity::SampleActivity` : "";

  const handleRecordProgress = async () => {
    if (!packageId || !assigneeCap) return;
    const amount = parseInt(progressAmount, 10);
    if (isNaN(amount) || amount <= 0) { alert("Enter a positive progress amount"); return; }
    const tx = buildRecordProgress(packageId, t.id, assigneeCap.id, sampleActivityType, amount);
    await execute(tx);
  };

  const handleSignalCompletionAndComplete = async () => {
    if (!packageId || !assigneeCap) return;
    const tx = buildSignalCompletionAndComplete(packageId, t.id, assigneeCap.id, sampleActivityType);
    await execute(tx);
  };

  return (
    <div className="task-detail" style={{ display: "flex", flexDirection: "column", height: "100%" }}>
      {/* ── Task info (top, scrollable) ── */}
      <div style={{ flex: 1, overflowY: "auto", paddingBottom: 8 }}>
        <h4>{t.name || "(unnamed)"}</h4>
        <p><strong>State:</strong> <StateBadge state={t.state} /></p>
        <p><strong>ID:</strong> <AddressDisplay address={t.id} /></p>
        <p><strong>Creator:</strong> <AddressDisplay address={t.createdBy} /></p>
        {t.assignee && <p><strong>Assignee:</strong> <AddressDisplay address={t.assignee} /></p>}
        <p><strong>Deadline:</strong> {new Date(t.deadlineMs).toLocaleString()}</p>
        <p><strong>Created:</strong> {new Date(t.createdMs).toLocaleString()}</p>
        {t.acceptedMs && <p><strong>Accepted:</strong> {new Date(t.acceptedMs).toLocaleString()}</p>}
        {t.endedMs && <p><strong>Ended:</strong> {new Date(t.endedMs).toLocaleString()}</p>}
        <p><strong>Description:</strong> {t.description || "—"}</p>

        <div className="divider" />
        <h5>Configuration</h5>
        <p><strong>Shared:</strong> {t.isShared ? "Yes" : "No"}</p>
        <p><strong>Eligibility Provider:</strong> {t.eligibilityProvider ? <AddressDisplay address={t.eligibilityProvider} /> : "None"}</p>
        <p><strong>Collateral:</strong> {t.collateralCoinAmount ? `${t.collateralCoinAmount} (${t.collateralCoinType})` : "None"}</p>
        <p><strong>Dispute Adjudicator:</strong> {t.disputeAdjudicator ? <AddressDisplay address={t.disputeAdjudicator} /> : "None"}</p>

        {/* Activity Controller */}
        <div className="divider" />
        <h5>Activity Controller</h5>
        {t.activityControllerId ? (
          <>
            <p><strong>Controller:</strong> <AddressDisplay address={t.activityControllerId} /></p>
            <p><strong>Status:</strong> {t.activityControllerBorrowed ? "Checked out" : "Available"}</p>
            <p><strong>Open to all:</strong> {t.activityControllerOpenToAll ? "Yes" : "No"}</p>
            <p className="muted">Known sample type: SampleActivity (record progress → signal completion)</p>
            {isAssignee && assigneeCap && !t.activityControllerBorrowed && (t.state === "Assigned" || t.state === "Disputed" || t.state === "DisputeResolvedInFavourOfAssignee") && (
              <div style={{ marginTop: 8, padding: "8px", background: "rgba(250,250,229,0.04)", borderRadius: 4 }}>
                <div style={{ display: "flex", gap: 6, alignItems: "center", marginBottom: 6 }}>
                  <label className="muted" style={{ fontSize: 12 }}>Progress:</label>
                  <input
                    type="number"
                    min="1"
                    value={progressAmount}
                    onChange={(e) => setProgressAmount(e.target.value)}
                    style={{ width: 60, fontFamily: "monospace", fontSize: 13, padding: "4px 6px", background: "rgba(250,250,229,0.06)", color: "#FAFAE5", border: "1px solid rgba(250,250,229,0.3)", borderRadius: 4 }}
                  />
                  <button className="action-btn" disabled={isExecuting} onClick={handleRecordProgress}>
                    Record Progress
                  </button>
                </div>
                <button className="action-btn" disabled={isExecuting} onClick={handleSignalCompletionAndComplete}>
                  Signal Completion & Complete
                </button>
              </div>
            )}
          </>
        ) : (
          <p className="muted">No activity controller configured. Task uses direct completion.</p>
        )}

        {/* Eligibility Controller */}
        <div className="divider" />
        <h5>Eligibility Controller</h5>
        {t.eligibilityControllerId ? (
          <>
            <p><strong>Controller:</strong> <AddressDisplay address={t.eligibilityControllerId} /></p>
            <p><strong>Status:</strong> {t.eligibilityControllerBorrowed ? "Checked out" : "Available"}</p>
            <p className="muted">Known sample type: SampleEligibility (issue tickets for assignees)</p>
          </>
        ) : (
          <p className="muted">No eligibility controller configured.</p>
        )}

        {/* Assignment requests section */}
        {taskRequests.length > 0 && (
          <>
            <div className="divider" />
            <h5>Assignment Requests</h5>
            {taskRequests.map((req) => (
              <div key={req.id} style={{ marginBottom: 8, padding: "6px 8px", background: "rgba(250,250,229,0.04)", borderRadius: 4 }}>
                <p><strong>Requester:</strong> <AddressDisplay address={req.requester} /></p>
                <p><strong>Status:</strong>{" "}
                  <span style={{ color: req.outcome === "Approved" ? "#66bb6a" : req.outcome === "Rejected" ? "#ef5350" : "#a0a0a0" }}>
                    {req.outcome}
                  </span>
                </p>
                <p><strong>Terms v:</strong> {req.termsVersion}</p>

                {/* Owner reviewing pending requests */}
                {req.outcome === "Pending" && isOwner && hasEligibilityProvider && (
                  <div className="action-buttons" style={{ marginTop: 4 }}>
                    <button className="action-btn" disabled={isExecuting} onClick={() => handleReviewRequest(req, true)}>Approve</button>
                    <button className="action-btn" disabled={isExecuting} onClick={() => handleReviewRequest(req, false)}>Reject</button>
                  </div>
                )}

                {/* Owner can send reviewed requests back to requester */}
                {!!(req.outcome === "Approved" || req.outcome === "Rejected") && isOwner && (
                  <div className="action-buttons" style={{ marginTop: 4 }}>
                    <button className="action-btn" disabled={isExecuting} onClick={() => handleSendRequestBackToRequester(req)}>
                      Send Back to Requester
                    </button>
                  </div>
                )}

                {/* Requester: pending — send to provider or cancel */}
                {req.outcome === "Pending" && req.requester === address && (
                  <div className="action-buttons" style={{ marginTop: 4 }}>
                    {hasEligibilityProvider && (
                      <button className="action-btn" disabled={isExecuting} onClick={() => handleSendRequestToProvider(req)}>
                        Send to Provider
                      </button>
                    )}
                    <button className="action-btn" disabled={isExecuting} onClick={() => handleCancelRequest(req)}>Cancel Request</button>
                  </div>
                )}

                {/* Requester: approved — assign with request */}
                {req.outcome === "Approved" && req.requester === address && (
                  <div className="action-buttons" style={{ marginTop: 4 }}>
                    <button className="action-btn" disabled={isExecuting} onClick={() => handleAssignWithRequest(req)}>Assign With This Request</button>
                  </div>
                )}
              </div>
            ))}
          </>
        )}

        {/* Role info */}
        <div className="divider" />
        <h5>Your Role</h5>
        <p>{isOwner ? "✓ Owner" : "✗ Not owner"}{isAssignee ? " · ✓ Assignee" : ""}{!isOwner && !isAssignee ? " · Viewer" : ""}</p>
        {isOwner && ownerCapId && <p className="muted">OwnerCap: <AddressDisplay address={ownerCapId} /></p>}
        {isOwner && !ownerCapId && <p className="muted" style={{ color: "#ff8a65" }}>⚠ OwnerCap not resolved — linked table query may still be loading.</p>}

        {/* Inline config forms */}
        {showConfigSection === "eligibility" && (
          <div style={{ marginTop: 8 }}>
            <label className="muted" style={{ fontSize: 12 }}>Eligibility provider address (empty to clear):</label>
            <ValidatedAddressInput
              value={eligibilityAddr}
              onChange={setEligibilityAddr}
              placeholder="0x... or leave empty"
              skipValidation={!eligibilityAddr.trim()}
            />
            <div className="action-buttons">
              <button className="action-btn" disabled={isExecuting} onClick={handleConfigEligibility}>Save</button>
              <button className="action-btn" onClick={() => setShowConfigSection(null)}>Cancel</button>
            </div>
          </div>
        )}
        {showConfigSection === "adjudicator" && (
          <div style={{ marginTop: 8 }}>
            <label className="muted" style={{ fontSize: 12 }}>Dispute adjudicator address:</label>
            <ValidatedAddressInput
              value={adjudicatorAddr}
              onChange={setAdjudicatorAddr}
              placeholder="0x..."
            />
            <div className="action-buttons">
              <button className="action-btn" disabled={isExecuting} onClick={handleConfigAdjudicator}>Save</button>
              <button className="action-btn" onClick={() => setShowConfigSection(null)}>Cancel</button>
            </div>
          </div>
        )}
        {showConfigSection === "deadline" && (
          <div style={{ marginTop: 8 }}>
            <label className="muted" style={{ fontSize: 12 }}>Current deadline:</label>
            <input
              type="text"
              value={t.deadlineMs ? new Date(t.deadlineMs).toLocaleString() : "None"}
              readOnly
              style={{ width: "100%", marginBottom: 4, fontFamily: "monospace", fontSize: 13, padding: "6px 8px", background: "rgba(250,250,229,0.03)", color: "rgba(250,250,229,0.6)", border: "1px solid rgba(250,250,229,0.15)", borderRadius: 4 }}
            />
            <label className="muted" style={{ fontSize: 12 }}>New deadline:</label>
            <input
              type="datetime-local"
              value={deadlineDate}
              onChange={(e) => setDeadlineDate(e.target.value)}
              style={{ width: "100%", marginBottom: 4, fontFamily: "monospace", fontSize: 13, padding: "6px 8px", background: "rgba(250,250,229,0.06)", color: "#FAFAE5", border: "1px solid rgba(250,250,229,0.3)", borderRadius: 4 }}
            />
            <div className="action-buttons">
              <button className="action-btn" disabled={isExecuting} onClick={handleUpdateDeadline}>Save</button>
              <button className="action-btn" onClick={() => setShowConfigSection(null)}>Cancel</button>
            </div>
          </div>
        )}
        {showConfigSection === "openToAll" && (
          <div style={{ marginTop: 8 }}>
            <label className="muted" style={{ fontSize: 12 }}>Activity controller "open to all" allows anyone (not just assignee) to take the controller.</label>
            <p style={{ fontSize: 13, marginTop: 4, marginBottom: 6 }}>
              <strong>Current:</strong> {t.activityControllerOpenToAll ? "Yes (open to all)" : "No (assignee only)"}
            </p>
            <div className="action-buttons">
              <button className="action-btn" disabled={isExecuting} onClick={() => handleToggleOpenToAll(!t.activityControllerOpenToAll)}>
                {t.activityControllerOpenToAll ? "Disable Open to All" : "Enable Open to All"}
              </button>
              <button className="action-btn" onClick={() => setShowConfigSection(null)}>Cancel</button>
            </div>
          </div>
        )}
      </div>

      {/* ── Actions (bottom, fixed) ── */}
      <div style={{ borderTop: "1px solid rgba(250,250,229,0.2)", paddingTop: 8, flexShrink: 0 }}>
        <h5 style={{ margin: "0 0 6px" }}>Actions</h5>

        {actionEntries.some((e) => e.action === "dispute") && (
          <div className="dispute-input">
            <input
              value={disputeReason}
              onChange={(e) => setDisputeReason(e.target.value)}
              placeholder="Dispute reason"
            />
          </div>
        )}

        <div className="action-buttons">
          {actionEntries.map(({ action, enabled, disabledReason }) => (
            <button
              key={action}
              onClick={() => enabled && handleAction(action)}
              disabled={!enabled || isExecuting}
              className={`action-btn${!enabled ? " action-btn-disabled" : ""}`}
              title={
                isExecuting ? "Transaction in progress..."
                : !enabled ? (disabledReason ?? "Not available")
                : ACTION_LABELS[action] ?? action
              }
            >
              {ACTION_LABELS[action] ?? action}
            </button>
          ))}
        </div>

        <TransactionStatus isExecuting={isExecuting} lastDigest={lastDigest} lastError={lastError} />
      </div>
    </div>
  );
}

/* ── Main pane ───────────────────────────────────────────── */

export function ReviewPane() {
  const { selectedId } = useView();
  const address = useWalletAddress();
  const ownerCaps = useTaskOwnerCaps(address);
  const capTaskIds = useOwnerCapTaskIds(ownerCaps.data);
  const [selectedTaskId, setSelectedTaskId] = useState<string | null>(selectedId);
  const [selectedCapId, setSelectedCapId] = useState<string | null>(null);

  // Auto-resolve ownerCapId:
  // 1. If user explicitly selected a cap, use it.
  // 2. If only 1 cap exists, use it.
  // 3. If task→cap mapping is available, look up which cap owns the selected task.
  const resolvedOwnerCapId = useMemo(() => {
    if (selectedCapId) return selectedCapId;
    const caps = ownerCaps.data ?? [];
    if (caps.length === 1) return caps[0].id;
    // Use linked table mapping to find which cap owns the selected task
    if (selectedTaskId && capTaskIds.data?.taskToCapId) {
      const mapped = capTaskIds.data.taskToCapId.get(selectedTaskId);
      if (mapped) return mapped;
    }
    return null;
  }, [selectedCapId, ownerCaps.data, selectedTaskId, capTaskIds.data]);

  return (
    <SplitPane
      left={
        <TaskListPanel
          selectedTaskId={selectedTaskId}
          selectedCapId={selectedCapId}
          onSelectTask={setSelectedTaskId}
          onSelectCap={setSelectedCapId}
          ownerCaps={ownerCaps.data ?? []}
        />
      }
      right={<TaskDetailPanel taskId={selectedTaskId} resolvedOwnerCapId={resolvedOwnerCapId} />}
    />
  );
}
