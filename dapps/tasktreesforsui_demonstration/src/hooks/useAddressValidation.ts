import { useState, useEffect, useRef } from "react";
import { useNetwork } from "../contexts/NetworkContext";
import { checkAddressExists } from "../utils/graphqlClient";

export type AddressStatus = "idle" | "checking" | "valid" | "invalid" | "error";

/** Validates a Sui address exists on-chain (as object or wallet) via GraphQL. Debounces by 400ms. */
export function useAddressValidation(address: string) {
  const { graphqlUrl } = useNetwork();
  const [status, setStatus] = useState<AddressStatus>("idle");
  const abortRef = useRef<AbortController | null>(null);

  useEffect(() => {
    // Cancel any in-flight request
    abortRef.current?.abort();

    const trimmed = address.trim();

    // Basic format check: must start with 0x and be a valid hex string
    if (!trimmed) {
      setStatus("idle");
      return;
    }

    if (!/^0x[0-9a-fA-F]{1,64}$/.test(trimmed)) {
      setStatus("invalid");
      return;
    }

    setStatus("checking");

    const controller = new AbortController();
    abortRef.current = controller;

    const timer = setTimeout(async () => {
      if (controller.signal.aborted) return;
      try {
        const result = await checkAddressExists(graphqlUrl, trimmed);
        if (controller.signal.aborted) return;
        // Valid if found as either an object or a wallet address
        if (result.data?.object || result.data?.address) {
          setStatus("valid");
        } else {
          setStatus("invalid");
        }
      } catch {
        if (controller.signal.aborted) return;
        setStatus("error");
      }
    }, 400);

    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [address, graphqlUrl]);

  return status;
}
