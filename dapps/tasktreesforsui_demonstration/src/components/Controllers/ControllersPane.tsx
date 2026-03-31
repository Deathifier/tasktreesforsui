import { useState } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { loadLocalKeypair } from "../../config/localSigner";
import {
  useAllOwnedTasks,
  useTaskOwnerCaps,
  useOwnerCapTaskIds,
  useTasksByIds,
} from "../../hooks/useQueries";
import { useTransactionExecutor } from "../../hooks/useTransactionExecutor";
import { SplitPane } from "../Shared/SplitPane";
import { AddressDisplay } from "../Shared/AddressDisplay";
import { StateBadge } from "../Shared/StateBadge";
import { TransactionStatus } from "../Shared/TransactionStatus";
import {
  buildCreateAndSetSampleActivity,
  buildCreateAndSetSampleEligibility,
} from "../../utils/transactionBuilders";
import type { TaskSummary } from "../../types/tasks";

function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

type ControllerKind = "activity" | "eligibility";

interface ControllerType {
  kind: ControllerKind;
  name: string;
  moduleName: string;
  description: string;
}

const KNOWN_CONTROLLERS: ControllerType[] = [
  {
    kind: "activity",
    name: "SampleActivity",
    moduleName: "sample_activity",
    description:
      "Tracks numeric progress toward a required threshold. The assignee records progress incrementally, and when it meets or exceeds the required amount, signal_completion produces an ActivityTicket that proves the task is done. The owner sets the required_progress value when creating the controller.",
  },
  {
    kind: "eligibility",
    name: "SampleEligibility",
    moduleName: "sample_eligibility",
    description:
      "Manages per-assignee eligibility tickets. The eligibility provider (owner or delegate) issues a ticket for a specific assignee address. Optionally restricts to a single allowed_assignee. The ticket is then used in the assignment flow to prove the assignee is eligible.",
  },
];

/* ── Left pane: controller type list ─────────────────────── */

function ControllerList({
  selected,
  onSelect,
}: {
  selected: ControllerKind | null;
  onSelect: (k: ControllerKind) => void;
}) {
  return (
    <div>
      <h4 style={{ marginBottom: 8 }}>Known Controller Types</h4>
      <p className="muted" style={{ fontSize: 12, marginBottom: 12 }}>
        Controllers extend task behaviour. Select a type to see details and attach to a Pending task.
      </p>

      <div className="sub-tabs" style={{ marginBottom: 12 }}>
        <button
          className={`sub-tab-btn ${selected === "activity" ? "sub-tab-btn-active" : ""}`}
          onClick={() => onSelect("activity")}
        >
          Activity
        </button>
        <button
          className={`sub-tab-btn ${selected === "eligibility" ? "sub-tab-btn-active" : ""}`}
          onClick={() => onSelect("eligibility")}
        >
          Eligibility
        </button>
      </div>

      <div className="task-list">
        {KNOWN_CONTROLLERS.filter((c) => !selected || c.kind === selected).map((c) => (
          <div
            key={c.name}
            className={`task-list-item ${selected === c.kind ? "selected" : ""}`}
            onClick={() => onSelect(c.kind)}
          >
            <span className="task-list-name">{c.name}</span>
            <span className="muted" style={{ fontSize: 11 }}>{c.kind}</span>
          </div>
        ))}
      </div>

      <div className="divider" style={{ margin: "16px 0" }} />
      <h5>Tasks With Controllers</h5>
      <p className="muted" style={{ fontSize: 12 }}>
        Tasks that already have a controller attached will show it in the Review tab detail panel.
      </p>
    </div>
  );
}

/* ── Right pane: controller details + attach form ────────── */

function ControllerDetail({
  kind,
}: {
  kind: ControllerKind | null;
}) {
  const address = useWalletAddress();
  const ownerCaps = useTaskOwnerCaps(address);
  const capTaskIds = useOwnerCapTaskIds(ownerCaps.data);
  const ownedTasks = useAllOwnedTasks(address);
  const capTasks = useTasksByIds(capTaskIds.data?.allTaskIds);
  const { packageId } = useNetwork();
  const { execute, isExecuting, lastError, lastDigest } = useTransactionExecutor();

  const [selectedTaskId, setSelectedTaskId] = useState<string | null>(null);
  // Activity form
  const [requiredProgress, setRequiredProgress] = useState("100");
  const [metadata, setMetadata] = useState("");
  // Eligibility form
  const [allowedAssignee, setAllowedAssignee] = useState("");

  if (!kind) {
    return <p className="muted">Select a controller type on the left.</p>;
  }

  const ctrl = KNOWN_CONTROLLERS.find((c) => c.kind === kind)!;

  // Pending tasks the user owns (eligible for controller attachment)
  const allTasks = [...(ownedTasks.data ?? []), ...(capTasks.data ?? [])];
  const byId = new Map<string, TaskSummary>();
  for (const t of allTasks) byId.set(t.id, t);
  const uniqueTasks = Array.from(byId.values());

  const pendingTasks = uniqueTasks.filter((t) => {
    if (t.state !== "Pending") return false;
    if (t.createdBy !== address) return false;
    if (kind === "activity" && t.activityControllerId) return false;
    if (kind === "eligibility" && t.eligibilityControllerId) return false;
    if (kind === "eligibility" && !t.isShared) return false;
    return true;
  });

  // Resolve capId for selected task
  const capId = selectedTaskId ? capTaskIds.data?.taskToCapId.get(selectedTaskId) ?? null : null;
  // Fallback: if only 1 cap, use it
  const resolvedCapId = capId ?? (ownerCaps.data?.length === 1 ? ownerCaps.data[0].id : null);

  const handleAttachActivity = async () => {
    if (!packageId || !selectedTaskId || !resolvedCapId) return;
    const rp = parseInt(requiredProgress, 10);
    if (isNaN(rp) || rp <= 0) { alert("Required progress must be > 0"); return; }
    const tx = buildCreateAndSetSampleActivity(
      packageId, selectedTaskId, resolvedCapId, rp, metadata.trim() || null,
    );
    const result = await execute(tx);
    if (result.success) setSelectedTaskId(null);
  };

  const handleAttachEligibility = async () => {
    if (!packageId || !selectedTaskId || !resolvedCapId) return;
    const tx = buildCreateAndSetSampleEligibility(
      packageId, selectedTaskId, resolvedCapId, allowedAssignee.trim() || null,
    );
    const result = await execute(tx);
    if (result.success) setSelectedTaskId(null);
  };

  // Tasks that already have this kind of controller
  const tasksWithController = uniqueTasks.filter((t) =>
    kind === "activity" ? !!t.activityControllerId : !!t.eligibilityControllerId,
  );

  return (
    <div style={{ overflowY: "auto", height: "100%" }}>
      <h4>{ctrl.name}</h4>
      <p className="muted" style={{ fontSize: 12, marginBottom: 4 }}>
        Module: <code>{ctrl.moduleName}</code> · Type: {ctrl.kind}
      </p>
      <p style={{ fontSize: 13, lineHeight: 1.5, marginBottom: 12 }}>{ctrl.description}</p>

      {/* Tasks that already have this controller */}
      {tasksWithController.length > 0 && (
        <>
          <div className="divider" />
          <h5>Tasks With {ctrl.name}</h5>
          {tasksWithController.map((t) => (
            <div key={t.id} style={{ padding: "4px 0" }}>
              <strong>{t.name || "(unnamed)"}</strong> <StateBadge state={t.state} />{" "}
              <AddressDisplay address={kind === "activity" ? t.activityControllerId! : t.eligibilityControllerId!} />
            </div>
          ))}
        </>
      )}

      <div className="divider" />
      <h5>Attach to a Pending Task</h5>

      {pendingTasks.length === 0 ? (
        <p className="muted">
          No eligible Pending tasks.
          {kind === "eligibility" && " (Eligibility controllers require shared tasks.)"}
          {" "}Create a task first, or check that existing tasks don't already have a controller.
        </p>
      ) : (
        <>
          <label className="muted" style={{ fontSize: 12 }}>Select a Pending task:</label>
          <div className="task-list" style={{ maxHeight: 150, overflowY: "auto", marginBottom: 8 }}>
            {pendingTasks.map((t) => (
              <div
                key={t.id}
                className={`task-list-item ${selectedTaskId === t.id ? "selected" : ""}`}
                onClick={() => setSelectedTaskId(t.id)}
              >
                <span className="task-list-name">{t.name || "(unnamed)"}</span>
                <StateBadge state={t.state} />
              </div>
            ))}
          </div>

          {selectedTaskId && !resolvedCapId && (
            <p className="muted" style={{ color: "#ff8a65" }}>
              ⚠ Could not resolve OwnerCap for this task. Linked table data may still be loading.
            </p>
          )}

          {selectedTaskId && resolvedCapId && kind === "activity" && (
            <div style={{ marginTop: 8 }}>
              <label>Required Progress</label>
              <input
                type="number"
                value={requiredProgress}
                onChange={(e) => setRequiredProgress(e.target.value)}
                min={1}
                placeholder="e.g. 100"
              />
              <label>Metadata (optional)</label>
              <input
                value={metadata}
                onChange={(e) => setMetadata(e.target.value)}
                placeholder="any text metadata"
              />
              <button
                onClick={handleAttachActivity}
                disabled={isExecuting}
                style={{ marginTop: 8 }}
                title="Creates a SampleActivity core and stores it in the task"
              >
                {isExecuting ? "Attaching..." : "Create & Attach SampleActivity"}
              </button>
            </div>
          )}

          {selectedTaskId && resolvedCapId && kind === "eligibility" && (
            <div style={{ marginTop: 8 }}>
              <label>Allowed Assignee (optional)</label>
              <input
                value={allowedAssignee}
                onChange={(e) => setAllowedAssignee(e.target.value)}
                placeholder="0x... or leave empty for any"
              />
              <button
                onClick={handleAttachEligibility}
                disabled={isExecuting}
                style={{ marginTop: 8 }}
                title="Creates a SampleEligibility core and stores it in the task"
              >
                {isExecuting ? "Attaching..." : "Create & Attach SampleEligibility"}
              </button>
            </div>
          )}

          <TransactionStatus isExecuting={isExecuting} lastDigest={lastDigest} lastError={lastError} />
        </>
      )}
    </div>
  );
}

/* ── Main pane ───────────────────────────────────────────── */

export function ControllersPane() {
  const [selectedKind, setSelectedKind] = useState<ControllerKind | null>(null);

  return (
    <SplitPane
      left={<ControllerList selected={selectedKind} onSelect={setSelectedKind} />}
      right={<ControllerDetail kind={selectedKind} />}
    />
  );
}
