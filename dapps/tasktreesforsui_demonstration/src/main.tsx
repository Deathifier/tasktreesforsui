import React from "react";
import ReactDOM from "react-dom/client";
import "./main.css";

import { QueryClient } from "@tanstack/react-query";
import App from "./App.tsx";
import { EveFrontierProvider } from "@evefrontier/dapp-kit";
import { Theme } from "@radix-ui/themes";
import { NetworkProvider } from "./contexts/NetworkContext";
import { ViewProvider } from "./contexts/ViewContext";

const queryClient = new QueryClient();

/**
 * Provider hierarchy:
 *  Theme → EveFrontierProvider (QueryClient, DAppKit, EVE Vault/SmartObject/Notification)
 *    → NetworkProvider (localnet / testnet toggle, persists to localStorage)
 *      → ViewProvider (active view + navigation state)
 *        → App
 *
 * On localnet the EVE / wallet providers are still mounted but unused —
 * useTransactionExecutor bypasses them and signs with the local keypair.
 */
ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <Theme appearance="dark">
      <EveFrontierProvider queryClient={queryClient}>
        <NetworkProvider>
          <ViewProvider>
            <App />
          </ViewProvider>
        </NetworkProvider>
      </EveFrontierProvider>
    </Theme>
  </React.StrictMode>,
);
