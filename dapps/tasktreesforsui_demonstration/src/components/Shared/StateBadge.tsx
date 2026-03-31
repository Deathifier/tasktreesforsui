import type { TaskState } from "../../types/tasks";
import { TASK_STATE_LABELS, TASK_STATE_COLORS } from "../../utils/constants";

export function StateBadge({ state }: { state: TaskState }) {
  return (
    <span
      className="state-badge"
      style={{ backgroundColor: TASK_STATE_COLORS[state] }}
    >
      {TASK_STATE_LABELS[state]}
    </span>
  );
}
