import { Ed25519Keypair } from "@mysten/sui/keypairs/ed25519";

/**
 * Multi-wallet support for localnet development.
 * Reads VITE_ADMIN_PRIVATE_KEY, VITE_PLAYER_A_PRIVATE_KEY, VITE_PLAYER_B_PRIVATE_KEY.
 * Persists the active wallet name to localStorage.
 *
 * SECURITY NOTE: This is for **localnet development only**.
 * Never expose real private keys in browser apps.
 */

export type WalletName = "ADMIN" | "PLAYER_A" | "PLAYER_B";

const STORAGE_KEY = "tasktrees:activeWallet";

const WALLET_ENV_KEYS: Record<WalletName, string> = {
  ADMIN: "VITE_ADMIN_PRIVATE_KEY",
  PLAYER_A: "VITE_PLAYER_A_PRIVATE_KEY",
  PLAYER_B: "VITE_PLAYER_B_PRIVATE_KEY",
};

function parseKeypair(raw: string | undefined): Ed25519Keypair | null {
  if (!raw || typeof raw !== "string" || raw.trim() === "") return null;
  const trimmed = raw.trim();
  try {
    if (trimmed.startsWith("suiprivkey")) {
      return Ed25519Keypair.fromSecretKey(trimmed);
    }
    const bytes = Uint8Array.from(atob(trimmed), (c) => c.charCodeAt(0));
    return Ed25519Keypair.fromSecretKey(bytes);
  } catch {
    return null;
  }
}

/** Returns the list of wallet names that have a valid private key configured. */
export function getAvailableWallets(): WalletName[] {
  return (Object.keys(WALLET_ENV_KEYS) as WalletName[]).filter(
    (name) => parseKeypair(import.meta.env[WALLET_ENV_KEYS[name]]) !== null,
  );
}

/** Returns the currently active wallet name (defaults to ADMIN). */
export function getActiveWalletName(): WalletName {
  try {
    const stored = localStorage.getItem(STORAGE_KEY);
    if (stored === "ADMIN" || stored === "PLAYER_A" || stored === "PLAYER_B") {
      // Only return stored if that key is actually configured
      if (parseKeypair(import.meta.env[WALLET_ENV_KEYS[stored]])) return stored;
    }
  } catch { /* ignore */ }
  return "ADMIN";
}

/** Sets the active wallet. */
export function setActiveWalletName(name: WalletName): void {
  try { localStorage.setItem(STORAGE_KEY, name); } catch { /* ignore */ }
}

/** Load the keypair for the currently active wallet. */
export function loadLocalKeypair(): Ed25519Keypair | null {
  const active = getActiveWalletName();
  const envKey = WALLET_ENV_KEYS[active];
  const kp = parseKeypair(import.meta.env[envKey]);
  if (!kp) {
    console.warn(`Failed to parse ${envKey} — localnet signing disabled`);
  }
  return kp;
}
