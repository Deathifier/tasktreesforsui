import { useState } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { useView } from "../../contexts/ViewContext";
import { loadLocalKeypair } from "../../config/localSigner";
import { useTaskOwnerCaps } from "../../hooks/useQueries";
import { useTransactionExecutor } from "../../hooks/useTransactionExecutor";
import { SplitPane } from "../Shared/SplitPane";
import { AddressDisplay } from "../Shared/AddressDisplay";
import { TransactionStatus } from "../Shared/TransactionStatus";
import {
  buildNewOwnerCap,
  buildCreateAndShareTask,
  buildCreateUnsharedTask,
  buildConfigureEligibility,
} from "../../utils/transactionBuilders";
import { ValidatedAddressInput } from "../Shared/ValidatedAddressInput";

function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

/* ── Left pane: OwnerCap selector ────────────────────────── */

function OwnerCapSelector({
  selectedCapId,
  onSelect,
}: {
  selectedCapId: string | null;
  onSelect: (id: string) => void;
}) {
  const address = useWalletAddress();
  const caps = useTaskOwnerCaps(address);
  const { packageId } = useNetwork();
  const { execute, isExecuting, lastError, lastDigest } = useTransactionExecutor();

  const handleCreateCap = async () => {
    if (!packageId) return;
    const sender = address;
    if (!sender) return;
    const tx = buildNewOwnerCap(packageId, sender);
    await execute(tx);
  };

  return (
    <div className="cap-selector">
      <button
        onClick={handleCreateCap}
        disabled={isExecuting || !packageId}
        title={
          !packageId ? "Package ID not configured — check VITE_PACKAGE_ID in .env"
          : isExecuting ? "Transaction in progress..."
          : "Create a new TaskOwnerCap"
        }
      >
        + New OwnerCap
      </button>
      <TransactionStatus isExecuting={isExecuting} lastDigest={lastDigest} lastError={lastError} />

      <div className="divider" />

      <p>
        Select an OwnerCap to create tasks under.
      </p>

      {caps.isLoading && <p>Loading caps...</p>}
      {caps.data?.map((cap) => (
        <div
          key={cap.id}
          className={`cap-item ${selectedCapId === cap.id ? "selected" : ""}`}
          onClick={() => onSelect(cap.id)}
        >
          <AddressDisplay address={cap.id} />
          <span className="muted"> — {cap.taskCount} task(s)</span>
        </div>
      ))}
      {caps.data?.length === 0 && <p className="muted">No owner caps. Create one first.</p>}
    </div>
  );
}

/* ── Right pane: Task creation form ──────────────────────── */

function TaskForm({ ownerCapId }: { ownerCapId: string | null }) {
  const { packageId } = useNetwork();
  const { execute, isExecuting, lastError, lastDigest } = useTransactionExecutor();
  const { navigateTo } = useView();

  const [name, setName] = useState("");
  const [description, setDescription] = useState("");
  const [isShared, setIsShared] = useState(false);
  const [parentId, setParentId] = useState("");
  const [nextId, setNextId] = useState("");
  const [deadlineDays, setDeadlineDays] = useState(364);

  // Eligibility
  const [eligibilityMode, setEligibilityMode] = useState<"none" | "provider">("none");
  const [eligProvider, setEligProvider] = useState("");
  const [eligPolicyRef, setEligPolicyRef] = useState("");

  // Collateral
  const [requireCollateral, setRequireCollateral] = useState(false);
  const [collateralType, setCollateralType] = useState("0x2::sui::SUI");
  const [collateralAmount, setCollateralAmount] = useState("");

  // Dispute
  const [adjudicator, setAdjudicator] = useState("");

  // Status for multi-step creation
  const [eligStatus, setEligStatus] = useState<string | null>(null);

  /**
   * Best-effort extraction of created/shared object IDs from transaction effects.
   * Works with Sui gRPC and DAppKit response shapes.
   */
  function extractCreatedObjectIds(rawResult: unknown): string[] {
    if (!rawResult || typeof rawResult !== "object") return [];
    const ids: string[] = [];
    try {
      const r = rawResult as Record<string, unknown>;
      // gRPC: result.effects.created[].reference.objectId
      const effects = (r["effects"] ?? (r["Transaction"] as Record<string, unknown>)?.["effects"]) as Record<string, unknown> | undefined;
      if (effects) {
        const created = effects["created"] as { reference?: { objectId?: string }; objectId?: string }[] | undefined;
        if (Array.isArray(created)) {
          for (const c of created) {
            const id = c?.reference?.objectId ?? c?.objectId;
            if (id) ids.push(id);
          }
        }
        const shared = effects["sharedObjects"] as { objectId?: string }[] | undefined;
        if (Array.isArray(shared)) {
          for (const s of shared) {
            if (s?.objectId) ids.push(s.objectId);
          }
        }
      }
      // DAppKit / objectChanges format
      const changes = r["objectChanges"] as { type?: string; objectId?: string }[] | undefined;
      if (Array.isArray(changes)) {
        for (const c of changes) {
          if ((c?.type === "created" || c?.type === "shared") && c?.objectId) {
            ids.push(c.objectId);
          }
        }
      }
    } catch { /* best effort */ }
    return [...new Set(ids)];
  }

  const handleSubmit = async () => {
    if (!packageId || !ownerCapId || !name.trim()) return;
    setEligStatus(null);

    const deadlineMs = Date.now() + deadlineDays * 24 * 60 * 60 * 1000;

    const tx = isShared
      ? buildCreateAndShareTask(
          packageId,
          ownerCapId,
          name.trim(),
          description.trim(),
          parentId.trim() || null,
          nextId.trim() || null,
          deadlineMs,
        )
      : buildCreateUnsharedTask(
          packageId,
          ownerCapId,
          name.trim(),
          description.trim(),
          parentId.trim() || null,
          nextId.trim() || null,
          deadlineMs,
        );

    const result = await execute(tx);

    if (result.success && isShared && eligibilityMode === "provider" && eligProvider.trim()) {
      // Chain a second transaction to configure the eligibility provider
      const createdIds = extractCreatedObjectIds(result.rawResult);
      if (createdIds.length > 0) {
        // The newly created shared task should be among the created IDs.
        // Try the first one — in most cases only one new object is a TreeTask.
        const taskId = createdIds[0];
        setEligStatus(`Configuring eligibility on ${taskId.slice(0, 10)}…`);
        const eligTx = buildConfigureEligibility(
          packageId,
          taskId,
          ownerCapId,
          eligProvider.trim(),
          eligPolicyRef.trim() || null,
        );
        const eligResult = await execute(eligTx);
        if (eligResult.success) {
          setEligStatus("Eligibility provider configured.");
        } else {
          setEligStatus("Task created but eligibility config failed. Use the Review tab to configure it.");
        }
      } else {
        setEligStatus("Task created but could not auto-configure eligibility. Use the Review tab to set it.");
      }
    }

    if (result.success) {
      setName("");
      setDescription("");
    }
  };

  if (!ownerCapId) {
    return <div className="pane-empty">Select or create an OwnerCap on the left.</div>;
  }

  return (
    <div className="task-form" style={{ overflowY: "auto" }}>
      <h4>Create Task For Selected OwnerCap</h4>

      <label>Name *</label>
      <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Task name" />

      <label>Description</label>
      <textarea value={description} onChange={(e) => setDescription(e.target.value)} rows={3} placeholder="Task description" />

      <label>
        <input type="checkbox" checked={isShared} onChange={(e) => setIsShared(e.target.checked)} />
        {" "}Shared (visible to others, allows greater variety of options for tasks open to anyone)
      </label>

      <div className="divider" />
      <h5>Tree Position</h5>
      <label>Parent Task ID</label>
      <ValidatedAddressInput value={parentId} onChange={setParentId} placeholder="0x... (optional)" />
      <label>Next Task ID</label>
      <ValidatedAddressInput value={nextId} onChange={setNextId} placeholder="0x... (optional)" />

      <div className="divider" />
      <h5>Deadline</h5>
      <label>Days from now</label>
      <input type="number" value={deadlineDays} onChange={(e) => setDeadlineDays(Number(e.target.value))} min={1} max={364} />

      {isShared && (
        <>
          <div className="divider" />
          <h5>Eligibility Provider</h5>
          <select value={eligibilityMode} onChange={(e) => setEligibilityMode(e.target.value as "none" | "provider")}>
            <option value="none">None (anyone can assign unless an eligibility controller is later configured)</option>
            <option value="provider">Provider-based</option>
          </select>
          {eligibilityMode === "provider" && (
            <>
              <label>Provider Address</label>
              <ValidatedAddressInput value={eligProvider} onChange={setEligProvider} placeholder="0x..." />
              <label>Policy Reference (optional)</label>
              <input value={eligPolicyRef} onChange={(e) => setEligPolicyRef(e.target.value)} placeholder="e.g. policy-v1" />
            </>
          )}

          <div className="divider" />
          <h5>Eligibility Controller</h5>
          <p className="muted" style={{ fontSize: 12 }}>
            Eligibility controllers (e.g. SampleEligibility) manage who is allowed to be assigned.
            Mutually exclusive with provider-based eligibility. Attach via the Controllers tab.
          </p>
      
          <div className="divider" />
          <h5>Collateral</h5>
          <label>
            <input type="checkbox" checked={requireCollateral} onChange={(e) => setRequireCollateral(e.target.checked)} />
            {" "}Require Collateral
          </label>
          {requireCollateral && (
            <>
              <label>Coin Type</label>
              <input value={collateralType} onChange={(e) => setCollateralType(e.target.value)} />
              <label>Amount</label>
              <input type="number" value={collateralAmount} onChange={(e) => setCollateralAmount(e.target.value)} min={1} />
            </>
          )}

          <div className="divider" />
          <h5>Dispute Adjudicator</h5>
          <ValidatedAddressInput value={adjudicator} onChange={setAdjudicator} placeholder="0x... (optional)" />
        </>
      )}

      <div className="divider" />
      <h5>Activity Controller</h5>
      <p className="muted" style={{ fontSize: 12 }}>
        Activity controllers (e.g. SampleActivity) track assignee progress and gate completion.
        Attach one after creating the task while it is still in Pending state.
        Once attached, you can also toggle "open to all" from the Review tab.
      </p>
      <p className="muted" style={{ fontSize: 12 }}>
        <strong>Open to All:</strong> When enabled, anyone (not just the assignee) may take the controller.
        This is configured after creation via the Review tab → "Toggle Open to All" action.
      </p>
      <button
        type="button"
        onClick={() => navigateTo("controllers")}
        style={{ fontSize: 12, padding: "4px 10px", opacity: 0.8 }}
      >
        Go to Controllers tab →
      </button>

      <div className="divider" />
      <h5>Reward &amp; Assignee Items</h5>
      <p className="muted" style={{ fontSize: 12 }}>
        Reward items incentivise completion; assignee items are provided upon assignment.
        Both are configured after creation while the task is Pending.
        Use the <strong>Review</strong> tab to manage items on existing tasks.
      </p>

      <div className="divider" />
      <button
        onClick={handleSubmit}
        disabled={isExecuting || !name.trim()}
        title={
          !name.trim() ? "Enter a task name first"
          : isExecuting ? "Transaction in progress..."
          : "Create a new task under the selected OwnerCap"
        }
      >
        {isExecuting ? "Creating..." : "Create Task"}
      </button>
      <TransactionStatus isExecuting={isExecuting} lastDigest={lastDigest} lastError={lastError} />
      {eligStatus && (
        <p className="muted" style={{ marginTop: 8, fontSize: 12 }}>{eligStatus}</p>
      )}
    </div>
  );
}

/* ── Main pane ───────────────────────────────────────────── */

export function CreationPane() {
  const { selectedId } = useView();
  const [selectedCapId, setSelectedCapId] = useState<string | null>(selectedId);

  return (
    <SplitPane
      left={<OwnerCapSelector selectedCapId={selectedCapId} onSelect={setSelectedCapId} />}
      right={<TaskForm ownerCapId={selectedCapId} />}
    />
  );
}
