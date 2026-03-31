import { useState, useMemo, useEffect } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { loadLocalKeypair } from "../../config/localSigner";
import { useAssignmentRequests, useTaskDetails } from "../../hooks/useQueries";
import { useTransactionExecutor } from "../../hooks/useTransactionExecutor";
import { SplitPane } from "../Shared/SplitPane";
import { AddressDisplay } from "../Shared/AddressDisplay";
import { TransactionStatus } from "../Shared/TransactionStatus";
import { ValidatedAddressInput } from "../Shared/ValidatedAddressInput";
import {
  buildCancelAssignmentRequest,
  buildTransferAssignmentRequest,
  buildReviewAssignmentRequest,
  buildAssignWithReviewedRequest,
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

/* ── Left pane: request list ─────────────────────────────── */

type ListTab = "mine" | "toreview";

function RequestListPanel({
  selectedId,
  onSelect,
}: {
  selectedId: string | null;
  onSelect: (id: string) => void;
}) {
  const address = useWalletAddress();
  const requests = useAssignmentRequests(address);
  const [tab, setTab] = useState<ListTab>("mine");

  const filtered = useMemo(() => {
    const all = requests.data ?? [];
    if (tab === "mine") {
      return all.filter((r) => r.requester === address);
    }
    // "toreview" — requests on tasks I own
    return all.filter((r) => r.requester !== address);
  }, [requests.data, address, tab]);

  return (
    <div>
      <div className="sub-tabs">
        <button
          className={`sub-tab-btn ${tab === "mine" ? "sub-tab-btn-active" : ""}`}
          onClick={() => setTab("mine")}
        >
          My Requests
        </button>
        <button
          className={`sub-tab-btn ${tab === "toreview" ? "sub-tab-btn-active" : ""}`}
          onClick={() => setTab("toreview")}
        >
          To Review
        </button>
      </div>

      {requests.isLoading ? (
        <p>Loading...</p>
      ) : (
        <div className="task-list">
          {filtered.map((r) => (
            <div
              key={r.id}
              className={`task-list-item ${selectedId === r.id ? "selected" : ""}`}
              onClick={() => onSelect(r.id)}
            >
              <span className="task-list-name">
                Request for <AddressDisplay address={r.taskId} />
              </span>
              <span className="muted">{r.outcome}</span>
            </div>
          ))}
          {filtered.length === 0 && <p className="muted">No requests.</p>}
        </div>
      )}
    </div>
  );
}

/* ── Right pane: request detail ──────────────────────────── */

function RequestDetailPanel({ requestId }: { requestId: string | null }) {
  const address = useWalletAddress();
  const requests = useAssignmentRequests(address);
  const { packageId } = useNetwork();
  const { execute, isExecuting, lastError, lastDigest } = useTransactionExecutor();
  const [providerAddr, setProviderAddr] = useState("");

  const request = (requests.data ?? []).find((r) => r.id === requestId);
  const taskDetail = useTaskDetails(request?.taskId ?? null);
  const configuredProvider = taskDetail.data?.eligibilityProvider ?? null;

  // Auto-fill provider address when task details load
  useEffect(() => {
    if (configuredProvider && !providerAddr) {
      setProviderAddr(configuredProvider);
    }
  }, [configuredProvider]);

  // Reset provider address when switching requests
  useEffect(() => {
    setProviderAddr(configuredProvider ?? "");
  }, [requestId]);

  if (!requestId) return <p className="muted">Select a request on the left.</p>;
  if (!request) return <p>Request not found.</p>;

  const isMine = request.requester === address;

  const handleDelete = async () => {
    if (!packageId) return;
    const tx = buildCancelAssignmentRequest(packageId, request.id);
    await execute(tx);
  };

  const handleSendToProvider = async () => {
    if (!providerAddr.trim()) { alert("Enter the provider address"); return; }
    const tx = buildTransferAssignmentRequest(request.id, providerAddr.trim());
    await execute(tx);
  };

  const handleSendBackToRequester = async () => {
    const tx = buildTransferAssignmentRequest(request.id, request.requester);
    await execute(tx);
  };

  const handleUseRequest = async () => {
    if (!packageId) return;
    const tx = buildAssignWithReviewedRequest(packageId, request.taskId, request.id);
    await execute(tx);
  };

  const handleReview = async (approve: boolean) => {
    if (!packageId) return;
    const tx = buildReviewAssignmentRequest(packageId, request.taskId, request.id, approve);
    await execute(tx);
  };

  return (
    <div className="task-detail">
      <h4>Assignment Request</h4>
      <p><strong>ID:</strong> <AddressDisplay address={request.id} /></p>
      <p><strong>Task:</strong> <AddressDisplay address={request.taskId} /></p>
      <p><strong>Requester:</strong> <AddressDisplay address={request.requester} /></p>
      <p><strong>Outcome:</strong>{" "}
        <span style={{ color: request.outcome === "Approved" ? "#66bb6a" : request.outcome === "Rejected" ? "#ef5350" : "#a0a0a0" }}>
          {request.outcome}
        </span>
      </p>
      <p><strong>Terms Version:</strong> {request.termsVersion}</p>
      {request.reviewedBy && <p><strong>Reviewed By:</strong> <AddressDisplay address={request.reviewedBy} /></p>}
      {request.reviewedMs && <p><strong>Reviewed:</strong> {new Date(request.reviewedMs).toLocaleString()}</p>}

      <div className="divider" />
      <h5>Actions</h5>

      {isMine && request.outcome === "Pending" && (
        <>
          <div style={{ marginBottom: 8 }}>
            {configuredProvider ? (
              <p style={{ fontSize: 12, marginBottom: 4 }}>
                <span className="muted">Task's eligibility provider: </span>
                <AddressDisplay address={configuredProvider} />
              </p>
            ) : (
              <p className="muted" style={{ fontSize: 12, marginBottom: 4 }}>
                {taskDetail.isLoading ? "Loading task provider..." : "No eligibility provider configured on this task."}
              </p>
            )}
            <label className="muted" style={{ fontSize: 12 }}>Provider address (eligibility provider for the task):</label>
            <ValidatedAddressInput
              value={providerAddr}
              onChange={setProviderAddr}
              placeholder="0x..."
              style={{ marginBottom: 4 }}
            />
            <div className="action-buttons">
              <button className="action-btn" disabled={isExecuting || !providerAddr.trim()} onClick={handleSendToProvider}>
                Send to Provider
              </button>
              <button className="action-btn" disabled={isExecuting} onClick={handleDelete}>
                Delete Request
              </button>
            </div>
          </div>
        </>
      )}

      {isMine && request.outcome === "Approved" && (
        <div className="action-buttons">
          <button className="action-btn" disabled={isExecuting} onClick={handleUseRequest}>
            Use (Assign with Request)
          </button>
          <button className="action-btn" disabled={isExecuting} onClick={handleDelete}>
            Delete Request
          </button>
        </div>
      )}

      {isMine && request.outcome === "Rejected" && (
        <div className="action-buttons">
          <button className="action-btn" disabled={isExecuting} onClick={handleDelete}>
            Delete Request
          </button>
        </div>
      )}

      {!isMine && request.outcome === "Pending" && (
        <div className="action-buttons">
          <button className="action-btn" disabled={isExecuting} onClick={() => handleReview(true)}>
            Approve
          </button>
          <button className="action-btn" disabled={isExecuting} onClick={() => handleReview(false)}>
            Reject
          </button>
        </div>
      )}

      {!isMine && (request.outcome === "Approved" || request.outcome === "Rejected") && (
        <div className="action-buttons">
          <button className="action-btn" disabled={isExecuting} onClick={handleSendBackToRequester}>
            Send Back to Requester
          </button>
        </div>
      )}

      <TransactionStatus isExecuting={isExecuting} lastDigest={lastDigest} lastError={lastError} />
    </div>
  );
}

/* ── Main pane ───────────────────────────────────────────── */

export function AssignmentRequests() {
  const [selectedId, setSelectedId] = useState<string | null>(null);

  return (
    <SplitPane
      left={<RequestListPanel selectedId={selectedId} onSelect={setSelectedId} />}
      right={<RequestDetailPanel requestId={selectedId} />}
    />
  );
}
