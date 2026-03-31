import type { ReactNode } from "react";

export function SplitPane({
  left,
  right,
  leftWidth = "30%",
}: {
  left: ReactNode;
  right: ReactNode;
  leftWidth?: string;
}) {
  return (
    <div className="split-pane">
      <div className="split-pane-left" style={{ width: leftWidth }}>
        {left}
      </div>
      <div className="split-pane-right" style={{ width: `calc(100% - ${leftWidth})` }}>
        {right}
      </div>
    </div>
  );
}
