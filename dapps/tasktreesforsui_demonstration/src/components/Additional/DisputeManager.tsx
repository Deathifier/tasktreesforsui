import { useState } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { loadLocalKeypair } from "../../config/localSigner";
import { useDisputeResolutions, useTaskDetails } from "../../hooks/useQueries";
import { useTransactionExecutor } from "../../hooks/useTransactionExecutor";
import { SplitPane } from "../Shared/SplitPane";
import { AddressDisplay } from "../Shared/AddressDisplay";
import { TransactionStatus } from "../Shared/TransactionStatus";
import {
  buildResolveDispute,
  buildExtendDeadlineDuringDispute,
} from "../../utils/transactionBuilders";


function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

/* ── Left pane: dispute list ─────────────────────────────── */

function DisputeListPanel({
  selectedId,
  onSelect,
}: {
  selectedId: string | null;
  onSelect: (id: string) => void;
}) {
  const address = useWalletAddress();
  const disputes = useDisputeResolutions(address);

  return (
    <div>
      <h4>Dispute Tokens</h4>
      {disputes.isLoading ? (
        <p>Loading...</p>
      ) : (
        <div className="task-list">
          {(disputes.data ?? []).map((d) => (
            <div
              key={d.id}
              className={`task-list-item ${selectedId === d.id ? "selected" : ""}`}
              onClick={() => onSelect(d.id)}
            >
              <span className="task-list-name">
                Dispute for <AddressDisplay address={d.taskId} />
              </span>
              <span className="muted">Active</span>
            </div>
          ))}
          {(disputes.data ?? []).length === 0 && <p className="muted">No dispute tokens.</p>}
        </div>
      )}
    </div>
  );
}

/* ── Right pane: dispute detail ──────────────────────────── */

function DisputeDetailPanel({ disputeId }: { disputeId: string | null }) {
  const address = useWalletAddress();
  const disputes = useDisputeResolutions(address);
  const { packageId } = useNetwork();
  const { execute, isExecuting, lastError, lastDigest } = useTransactionExecutor();
  const [favourOwner, setFavourOwner] = useState(false);
  const [extensionDays, setExtensionDays] = useState(7);

  const dispute = disputeId ? (disputes.data ?? []).find((d) => d.id === disputeId) : undefined;
  const taskDetail = useTaskDetails(dispute?.taskId ?? null);

  if (!disputeId) return <p className="muted">Select a dispute token on the left.</p>;
  if (!dispute) return <p>Dispute not found.</p>;

  const handleResolve = async () => {
    if (!packageId) return;
    const tx = buildResolveDispute(packageId, dispute.taskId, dispute.id, !favourOwner);
    await execute(tx);
  };

  const handleExtend = async () => {
    if (!packageId) return;
    const newDeadline = Date.now() + extensionDays * 24 * 60 * 60 * 1000;
    const tx = buildExtendDeadlineDuringDispute(packageId, dispute.taskId, dispute.id, newDeadline);
    await execute(tx);
  };

  const currentDeadline = taskDetail.data?.deadlineMs;

  return (
    <div className="task-detail">
      <h4>Dispute Resolution</h4>
      <p><strong>ID:</strong> <AddressDisplay address={dispute.id} /></p>
      <p><strong>Task:</strong> <AddressDisplay address={dispute.taskId} /></p>
      <p><strong>Reason:</strong> {dispute.reason || "—"}</p>
      <p><strong>Raised By:</strong> <AddressDisplay address={dispute.disputeRaisedBy} /></p>

      <div className="divider" />
      <h5>Resolve Dispute</h5>
      <label>
        <input
          type="checkbox"
          checked={favourOwner}
          onChange={(e) => setFavourOwner(e.target.checked)}
        />
        {" "}Favour Owner (if unchecked, favours Assignee)
      </label>
      <button onClick={handleResolve} disabled={isExecuting} title={isExecuting ? "Transaction in progress..." : "Resolve this dispute"}>
        {isExecuting ? "Resolving..." : "Resolve"}
      </button>

      <div className="divider" />
      <h5>Extend Deadline</h5>
      {currentDeadline ? (
        <p style={{ fontSize: 13, marginBottom: 6 }}>
          <strong>Current Deadline:</strong>{" "}
          <span style={{ fontFamily: "monospace", opacity: 0.8 }}>
            {new Date(currentDeadline).toLocaleString()}
          </span>
        </p>
      ) : taskDetail.isLoading ? (
        <p className="muted" style={{ fontSize: 12 }}>Loading task deadline...</p>
      ) : null}
      <label>Extension (days)</label>
      <input
        type="number"
        value={extensionDays}
        onChange={(e) => setExtensionDays(Number(e.target.value))}
        min={1}
        max={365}
      />
      <button onClick={handleExtend} disabled={isExecuting} title={isExecuting ? "Transaction in progress..." : "Extend the task deadline during dispute"}>
        {isExecuting ? "Extending..." : "Extend Deadline"}
      </button>

      <TransactionStatus isExecuting={isExecuting} lastDigest={lastDigest} lastError={lastError} />
    </div>
  );
}

/* ── Main pane ───────────────────────────────────────────── */

export function DisputeManager() {
  const [selectedId, setSelectedId] = useState<string | null>(null);

  return (
    <SplitPane
      left={<DisputeListPanel selectedId={selectedId} onSelect={setSelectedId} />}
      right={<DisputeDetailPanel disputeId={selectedId} />}
    />
  );
}
