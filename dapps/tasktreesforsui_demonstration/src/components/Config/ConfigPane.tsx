import { useState, useCallback } from "react";
import { useNetwork } from "../../contexts/NetworkContext";
import { useWatchedCaps } from "../../hooks/useWatchedCaps";
import { useExternalOwnerCaps } from "../../hooks/useQueries";
import { AddressDisplay } from "../Shared/AddressDisplay";
import { ValidatedAddressInput } from "../Shared/ValidatedAddressInput";
import {
  getAvailableWallets,
  getActiveWalletName,
  setActiveWalletName,
  type WalletName,
} from "../../config/localSigner";

/* ── Wallet selector (localnet only) ─────────────────────── */

function WalletSelector() {
  const available = getAvailableWallets();
  const [active, setActive] = useState<WalletName>(getActiveWalletName);

  const handleChange = useCallback((name: WalletName) => {
    setActiveWalletName(name);
    setActive(name);
    // Reload to re-derive addresses, queries, etc.
    window.location.reload();
  }, []);

  if (available.length <= 1) return null;

  return (
    <div style={{ marginBottom: 24 }}>
      <h4>Active Wallet (localnet)</h4>
      <p className="muted">
        Multiple private keys detected. Choose which wallet to use.
        Switching will reload the page.
      </p>
      <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
        {available.map((name) => (
          <button
            key={name}
            onClick={() => handleChange(name)}
            style={{
              padding: "6px 14px",
              fontWeight: active === name ? "bold" : "normal",
              border: active === name ? "2px solid #4fc3f7" : "1px solid rgba(250,250,229,0.25)",
              background: active === name ? "rgba(79,195,247,0.12)" : "transparent",
            }}
          >
            {name.replace("_", " ")}
            {active === name ? " ✓" : ""}
          </button>
        ))}
      </div>
    </div>
  );
}

export function ConfigPane() {
  const { network } = useNetwork();
  const { watchedCaps, addCap, removeCap } = useWatchedCaps();
  const externalCaps = useExternalOwnerCaps(watchedCaps);
  const [newAddress, setNewAddress] = useState("");

  const handleAdd = () => {
    const trimmed = newAddress.trim();
    if (trimmed) {
      addCap(trimmed);
      setNewAddress("");
    }
  };

  const handleKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === "Enter") handleAdd();
  };

  return (
    <div style={{ maxWidth: 600 }}>
      {network === "localnet" && <WalletSelector />}
      <h4>Watched OwnerCaps</h4>
      <p className="muted">
        Add the addresses of other people's TaskOwnerCaps here. Their tasks
        will appear in the Visualiser under the "Watched" tab.
      </p>

      <div style={{ display: "flex", gap: 8, marginBottom: 16 }}>
        <div style={{ flex: 1 }}>
          <ValidatedAddressInput
            value={newAddress}
            onChange={setNewAddress}
            placeholder="0x... (OwnerCap address)"
            onKeyDown={handleKeyDown}
          />
        </div>
        <button onClick={handleAdd} disabled={!newAddress.trim()}>
          Add
        </button>
      </div>

      {watchedCaps.length === 0 && (
        <p className="muted">No watched OwnerCaps yet.</p>
      )}

      {watchedCaps.map((addr) => {
        const capInfo = externalCaps.data?.find((c) => c.id === addr);
        return (
          <div
            key={addr}
            style={{
              display: "flex",
              alignItems: "center",
              gap: 8,
              padding: "6px 0",
              borderBottom: "1px solid rgba(250,250,229,0.1)",
            }}
          >
            <AddressDisplay address={addr} />
            {capInfo ? (
              <span className="muted"> — {capInfo.taskCount} task(s)</span>
            ) : externalCaps.isLoading ? (
              <span className="muted"> — loading...</span>
            ) : (
              <span className="muted" style={{ color: "#eb5757" }}>
                {" "}
                — not found
              </span>
            )}
            <button
              onClick={() => removeCap(addr)}
              style={{ marginLeft: "auto", padding: "4px 10px", fontSize: 13 }}
            >
              ×
            </button>
          </div>
        );
      })}
    </div>
  );
}
