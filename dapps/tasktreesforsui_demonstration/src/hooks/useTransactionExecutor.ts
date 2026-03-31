import { useState, useCallback } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { useDAppKit, useCurrentAccount } from "@mysten/dapp-kit-react";
import { SuiGrpcClient } from "@mysten/sui/grpc";
import type { Transaction } from "@mysten/sui/transactions";
import { useNetwork } from "../contexts/NetworkContext";
import { loadLocalKeypair } from "../config/localSigner";

interface ExecuteResult {
  digest: string;
  success: boolean;
  rawResult?: unknown;
}

export function useTransactionExecutor() {
  const { network, grpcUrl } = useNetwork();
  const account = useCurrentAccount();
  const queryClient = useQueryClient();

  // Safe to call unconditionally — the hook itself doesn't throw when no provider exists.
  // On localnet we won't use signAndExecuteTransaction anyway.
  let signAndExecuteTransaction: ReturnType<typeof useDAppKit>["signAndExecuteTransaction"] | null = null;
  try {
    const dappKit = useDAppKit();
    signAndExecuteTransaction = dappKit.signAndExecuteTransaction;
  } catch {
    // No DAppKit provider on localnet — that's fine
  }

  const [isExecuting, setIsExecuting] = useState(false);
  const [lastError, setLastError] = useState<string | null>(null);
  const [lastDigest, setLastDigest] = useState<string | null>(null);

  const execute = useCallback(
    async (transaction: Transaction): Promise<ExecuteResult> => {
      setIsExecuting(true);
      setLastError(null);
      setLastDigest(null);

      try {
        let digest: string;
        let rawResult: unknown;

        if (network === "localnet") {
          const keypair = loadLocalKeypair();
          if (!keypair) throw new Error("No private key configured for the active localnet wallet");

          console.log(`[TaskTrees:TX] Executing on localnet via gRPC`, { grpcUrl });
          const client = new SuiGrpcClient({ network: "localnet", baseUrl: grpcUrl });
          const result = await client.signAndExecuteTransaction({
            signer: keypair,
            transaction,
          });
          console.log(`[TaskTrees:TX] Localnet result:`, result);
          rawResult = result;
          // Extract digest from whichever shape the result has
          const r = result as unknown as Record<string, unknown>;
          digest =
            (r["digest"] as string) ??
            ((r["Transaction"] as Record<string, unknown> | undefined)?.["digest"] as string) ??
            "unknown";
        } else {
          if (!signAndExecuteTransaction || !account) {
            throw new Error("Wallet not connected");
          }
          const result = await signAndExecuteTransaction({ transaction });
          console.log(`[TaskTrees:TX] Testnet result:`, result);
          rawResult = result;
          const r = result as unknown as Record<string, unknown>;
          digest =
            (r["digest"] as string) ??
            ((r["Transaction"] as Record<string, unknown> | undefined)?.["digest"] as string) ??
            "unknown";
        }

        setLastDigest(digest);
        console.log(`[TaskTrees:TX] Success, digest=${digest}`);
        // Invalidate all task-related queries so UI refreshes
        await queryClient.invalidateQueries();
        return { digest, success: true, rawResult };
      } catch (err: unknown) {
        const msg = err instanceof Error ? err.message : String(err);
        console.error(`[TaskTrees:TX] Error:`, msg, err);
        setLastError(msg);
        return { digest: "", success: false };
      } finally {
        setIsExecuting(false);
      }
    },
    [network, grpcUrl, signAndExecuteTransaction, account, queryClient],
  );

  return { execute, isExecuting, lastError, lastDigest };
}
