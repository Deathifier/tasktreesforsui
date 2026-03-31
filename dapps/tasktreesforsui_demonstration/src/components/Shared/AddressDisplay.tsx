import { useState, useCallback } from "react";

export function AddressDisplay({ address }: { address: string }) {
  const [copied, setCopied] = useState(false);

  const abbrev =
    address.length > 12
      ? `${address.slice(0, 6)}...${address.slice(-4)}`
      : address;

  const copy = useCallback(() => {
    navigator.clipboard.writeText(address).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    });
  }, [address]);

  return (
    <span className="address-display" onClick={copy} title={address}>
      {abbrev} {copied && <span className="copied-label">copied</span>}
    </span>
  );
}
