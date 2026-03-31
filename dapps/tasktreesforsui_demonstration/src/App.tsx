import { Box } from "@radix-ui/themes";
import { useView } from "./contexts/ViewContext";
import { TopBar } from "./components/Header/TopBar";
import { ViewNav } from "./components/Header/ViewNav";
import { OverviewPane } from "./components/Overview/OverviewPane";
import { VisualiserPane } from "./components/Visualiser/VisualiserPane";
import { CreationPane } from "./components/Creation/CreationPane";
import { ReviewPane } from "./components/Review/ReviewPane";
import { ControllersPane } from "./components/Controllers/ControllersPane";
import { TemplatesPane } from "./components/Templates/TemplatesPane";
import { AssignmentRequests } from "./components/Additional/AssignmentRequests";
import { DisputeManager } from "./components/Additional/DisputeManager";
import { ConfigPane } from "./components/Config/ConfigPane";
import { EVEFrontierPane } from "./components/EVEFrontier/EVEFrontierPane";

function App() {
  const { activeView } = useView();

  return (
    <Box className="app-shell">
      {/* ── Header (two horizontal rows) ─── */}
      <header className="app-header">
        <TopBar />
        <ViewNav />
      </header>

      {/* ── View area ─── */}
      <main className="app-main">
        {activeView === "overview" && <OverviewPane />}
        {activeView === "visualiser" && <VisualiserPane />}
        {activeView === "create" && <CreationPane />}
        {activeView === "review" && <ReviewPane />}
        {activeView === "templates" && <TemplatesPane />}
        {activeView === "controllers" && <ControllersPane />}
        {activeView === "requests" && <AssignmentRequests />}
        {activeView === "disputes" && <DisputeManager />}
        {activeView === "config" && <ConfigPane />}
        {activeView === "eve-frontier" && <EVEFrontierPane />}
      </main>
    </Box>
  );
}

export default App;
