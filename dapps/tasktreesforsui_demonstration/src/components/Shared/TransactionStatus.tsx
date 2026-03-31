export function TransactionStatus({
  isExecuting,
  lastDigest,
  lastError,
}: {
  isExecuting: boolean;
  lastDigest: string | null;
  lastError: string | null;
}) {
  if (isExecuting) {
    return <div className="tx-status tx-pending">Submitting transaction...</div>;
  }
  if (lastError) {
    return <div className="tx-status tx-error">Error: {lastError}</div>;
  }
  if (lastDigest) {
    return (
      <div className="tx-status tx-success">
        Success — digest: <code>{lastDigest.slice(0, 16)}...</code>
      </div>
    );
  }
  return null;
}
