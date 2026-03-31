import type { SupportedNetwork } from "../../config/networks";
import { useNetwork } from "../../contexts/NetworkContext";
import { abbreviateAddress, useConnection } from "@evefrontier/dapp-kit";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { loadLocalKeypair } from "../../config/localSigner";
import { AddressDisplay } from "../Shared/AddressDisplay";

export function TopBar() {
  const { network, switchNetwork } = useNetwork();
  const { handleConnect, handleDisconnect } = useConnection();
  const account = useCurrentAccount();

  const localKeypair = network === "localnet" ? loadLocalKeypair() : null;
  const displayAddress =
    network === "localnet" && localKeypair
      ? localKeypair.getPublicKey().toSuiAddress()
      : account?.address;
  const displayPackage = import.meta.env.VITE_PACKAGE_ID;

  return (
    <div className="top-bar">
      <h3 className="app-title">TaskTreesForSui</h3>

      <div className="network-switcher">
        {(["localnet", "testnet"] as SupportedNetwork[]).map((n) => (
          <button
            key={n}
            className={`net-btn ${network === n ? "net-btn-active" : ""}`}
            onClick={() => switchNetwork(n)}
          >
            {n}
          </button>
        ))}
      </div>

      <div className="wallet-area">
        {network === "testnet" ? (
          <>
            <button
              onClick={() =>
                account?.address ? handleDisconnect() : handleConnect()
              }
            >
              {account ? abbreviateAddress(account.address) : "Connect Wallet"}
            </button>
            {account?.address && (
              <span style={{ marginLeft: 8 }}>
                <AddressDisplay address={account.address} />
              </span>
            )}
          </>
        ) : (
          <div>
            <span className="local-address">
              Local:{" "}
              {displayAddress ? (
                <AddressDisplay address={displayAddress} />
              ) : (
                "No local key"
              )}
            </span>
            <span className="local-address" style={{ marginLeft: 10 }}>
              Package:{" "}
              {displayPackage ? (
                <AddressDisplay address={displayPackage} />
              ) : (
                "No local package"
              )}
            </span>
          </div>
        )}
      </div>
    </div>
  );
}
