import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { useView } from "../../contexts/ViewContext";
import { loadLocalKeypair } from "../../config/localSigner";
import {
  useTaskOwnerCaps,
  useAssigneeCaps,
  useAssignmentRequests,
  useDisputeResolutions,
} from "../../hooks/useQueries";
// StateBadge intentionally not imported here — overview shows summaries only
import { AddressDisplay } from "../Shared/AddressDisplay";

function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

export function OverviewPane() {
  const address = useWalletAddress();
  const { navigateTo } = useView();
  const ownerCaps = useTaskOwnerCaps(address);
  const assigneeCaps = useAssigneeCaps(address);
  const requests = useAssignmentRequests(address);
  const disputes = useDisputeResolutions(address);

  if (!address) {
    return <div className="pane-empty">Connect a wallet or configure a local key to see your objects.</div>;
  }

  return (
    <div className="overview-pane">
      <h4>Your Address</h4>
      <p><AddressDisplay address={address} /></p>

      {/* ── TaskOwnerCaps ─────────────────────────────── */}
      <section className="overview-section">
        <h4>
          TaskOwnerCaps{" "}
          <span className="badge-count">{ownerCaps.data?.length ?? "…"}</span>
        </h4>
        {ownerCaps.isLoading && <p>Loading...</p>}
        {ownerCaps.data?.map((cap) => (
          <div
            key={cap.id}
            className="overview-item clickable"
            onClick={() => navigateTo("create", cap.id)}
          >
            <AddressDisplay address={cap.id} />
            <span className="muted"> — {cap.taskCount} task(s)</span>
          </div>
        ))}
        {ownerCaps.data?.length === 0 && <p className="muted">None found</p>}
      </section>

      {/* ── AssigneeCaps ──────────────────────────────── */}
      <section className="overview-section">
        <h4>
          AssigneeCaps{" "}
          <span className="badge-count">{assigneeCaps.data?.length ?? "…"}</span>
        </h4>
        {assigneeCaps.isLoading && <p>Loading...</p>}
        {assigneeCaps.data?.map((cap) => (
          <div
            key={cap.id}
            className="overview-item clickable"
            onClick={() => navigateTo("review", cap.taskId)}
          >
            <AddressDisplay address={cap.id} />
            <span className="muted"> → task </span>
            <AddressDisplay address={cap.taskId} />
          </div>
        ))}
        {assigneeCaps.data?.length === 0 && <p className="muted">None found</p>}
      </section>

      {/* ── AssignmentRequests ────────────────────────── */}
      <section className="overview-section">
        <h4>
          Assignment Requests{" "}
          <span className="badge-count">{requests.data?.length ?? "…"}</span>
        </h4>
        {requests.isLoading && <p>Loading...</p>}
        {requests.data?.map((req) => (
          <div
            key={req.id}
            className="overview-item clickable"
            onClick={() => navigateTo("requests", req.id)}
          >
            <AddressDisplay address={req.id} />
            <span className="muted"> — {req.outcome}</span>
          </div>
        ))}
        {requests.data?.length === 0 && <p className="muted">None found</p>}
      </section>

      {/* ── DisputeResolutions ────────────────────────── */}
      <section className="overview-section">
        <h4>
          Dispute Tokens{" "}
          <span className="badge-count">{disputes.data?.length ?? "…"}</span>
        </h4>
        {disputes.isLoading && <p>Loading...</p>}
        {disputes.data?.map((d) => (
          <div
            key={d.id}
            className="overview-item clickable"
            onClick={() => navigateTo("disputes", d.id)}
          >
            <AddressDisplay address={d.id} />
            <span className="muted"> — task </span>
            <AddressDisplay address={d.taskId} />
          </div>
        ))}
        {disputes.data?.length === 0 && <p className="muted">None found</p>}
      </section>
    </div>
  );
}
