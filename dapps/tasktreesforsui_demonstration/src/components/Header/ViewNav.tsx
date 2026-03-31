import { useView } from "../../contexts/ViewContext";
import type { ViewId } from "../../types/tasks";

const VIEWS: { id: ViewId; label: string }[] = [
  { id: "overview", label: "Overview" },
  { id: "visualiser", label: "Visualiser" },
  { id: "create", label: "Create" },
  { id: "review", label: "Review" },
  { id: "templates", label: "Templates" },
  { id: "controllers", label: "Controllers" },
  { id: "requests", label: "Requests" },
  { id: "disputes", label: "Disputes" },
  { id: "config", label: "Config" },
  { id: "eve-frontier", label: "EVE Frontier" },
];

export function ViewNav() {
  const { activeView, setActiveView } = useView();

  return (
    <nav className="view-nav">
      {VIEWS.map((v) => (
        <button
          key={v.id}
          className={`view-nav-btn ${activeView === v.id ? "view-nav-btn-active" : ""}`}
          onClick={() => setActiveView(v.id)}
        >
          {v.label}
        </button>
      ))}
    </nav>
  );
}
