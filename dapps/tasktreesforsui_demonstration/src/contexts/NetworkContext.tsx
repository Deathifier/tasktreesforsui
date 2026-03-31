import { createContext, useContext, useState, useMemo, useCallback, type ReactNode } from "react";
import type { SupportedNetwork } from "../config/networks";
import { getNetworkConfig } from "../config/networks";

interface NetworkContextValue {
  network: SupportedNetwork;
  graphqlUrl: string;
  grpcUrl: string;
  packageId: string;
  switchNetwork: (n: SupportedNetwork) => void;
}

const NetworkContext = createContext<NetworkContextValue | null>(null);

const STORAGE_KEY = "tasktrees:network";

function loadPersistedNetwork(): SupportedNetwork {
  try {
    const stored = localStorage.getItem(STORAGE_KEY);
    if (stored === "localnet" || stored === "testnet") return stored;
  } catch { /* SSR / private mode */ }
  return "testnet";
}

export function NetworkProvider({ children }: { children: ReactNode }) {
  const [network, setNetwork] = useState<SupportedNetwork>(loadPersistedNetwork);

  const switchNetwork = useCallback((n: SupportedNetwork) => {
    setNetwork(n);
    try { localStorage.setItem(STORAGE_KEY, n); } catch { /* ignore */ }
  }, []);

  const config = useMemo(() => {
    const c = getNetworkConfig(network);
    console.log(`[TaskTrees:Network] Config for "${network}":`, {
      graphqlUrl: c.graphqlUrl,
      grpcUrl: c.grpcUrl,
      packageId: c.packageId || "(EMPTY — check VITE_PACKAGE_ID in .env)",
    });
    return c;
  }, [network]);

  const value = useMemo<NetworkContextValue>(
    () => ({
      network,
      graphqlUrl: config.graphqlUrl,
      grpcUrl: config.grpcUrl,
      packageId: config.packageId,
      switchNetwork,
    }),
    [network, config, switchNetwork],
  );

  return <NetworkContext.Provider value={value}>{children}</NetworkContext.Provider>;
}

export function useNetwork(): NetworkContextValue {
  const ctx = useContext(NetworkContext);
  if (!ctx) throw new Error("useNetwork must be used inside <NetworkProvider>");
  return ctx;
}
