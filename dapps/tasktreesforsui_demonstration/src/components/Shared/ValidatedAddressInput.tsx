import { useAddressValidation, type AddressStatus } from "../../hooks/useAddressValidation";

const STATUS_INDICATOR: Record<AddressStatus, { symbol: string; color: string; title: string }> = {
  idle: { symbol: "", color: "transparent", title: "" },
  checking: { symbol: "⟳", color: "#aaa", title: "Checking address…" },
  valid: { symbol: "✓", color: "#66bb6a", title: "Address found on-chain" },
  invalid: { symbol: "✗", color: "#ef5350", title: "Address not found on-chain" },
  error: { symbol: "?", color: "#ff8a65", title: "Could not verify address" },
};

interface ValidatedAddressInputProps {
  value: string;
  onChange: (value: string) => void;
  placeholder?: string;
  /** Skip on-chain lookup (e.g. when field is optional and empty is valid) */
  skipValidation?: boolean;
  style?: React.CSSProperties;
  onKeyDown?: (e: React.KeyboardEvent) => void;
}

export function ValidatedAddressInput({
  value,
  onChange,
  placeholder = "0x...",
  skipValidation = false,
  style,
  onKeyDown,
}: ValidatedAddressInputProps) {
  const status = useAddressValidation(skipValidation ? "" : value);
  const indicator = STATUS_INDICATOR[status];

  const borderColor =
    status === "valid"
      ? "rgba(102,187,106,0.5)"
      : status === "invalid"
        ? "rgba(239,83,80,0.5)"
        : "rgba(250,250,229,0.3)";

  return (
    <div style={{ position: "relative", display: "flex", alignItems: "center" }}>
      <input
        value={value}
        onChange={(e) => onChange(e.target.value)}
        onKeyDown={onKeyDown}
        placeholder={placeholder}
        style={{
          width: "100%",
          fontFamily: '"ABC Favorit Mono", monospace',
          fontSize: 13,
          padding: "6px 30px 6px 8px",
          background: "rgba(250,250,229,0.06)",
          color: "#FAFAE5",
          border: `1px solid ${borderColor}`,
          borderRadius: 4,
          ...style,
        }}
      />
      {indicator.symbol && (
        <span
          title={indicator.title}
          style={{
            position: "absolute",
            right: 8,
            color: indicator.color,
            fontSize: 16,
            fontWeight: "bold",
            lineHeight: 1,
            pointerEvents: "none",
            animation: status === "checking" ? "spin 1s linear infinite" : undefined,
          }}
        >
          {indicator.symbol}
        </span>
      )}
    </div>
  );
}
