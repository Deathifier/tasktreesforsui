import { useState, useMemo, useRef, useLayoutEffect, useEffect, useCallback } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import Tree from "react-d3-tree";
import { useNetwork } from "../../contexts/NetworkContext";
import { useView } from "../../contexts/ViewContext";
import { loadLocalKeypair } from "../../config/localSigner";
import {
  useAllOwnedTasks,
  useAssigneeCaps,
  useTaskOwnerCaps,
  useOwnerCapTaskIds,
  useTasksByIds,
  useExternalOwnerCaps,
} from "../../hooks/useQueries";
import { useWatchedCaps } from "../../hooks/useWatchedCaps";
import { SplitPane } from "../Shared/SplitPane";
import { StateBadge } from "../Shared/StateBadge";
import type { TaskSummary } from "../../types/tasks";

type SubTab = "owned" | "capTasks" | "assignee" | "roots" | "all" | "watched";

function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

function TaskList({
  tasks,
  selectedId,
  onSelect,
  isLoading,
}: {
  tasks: TaskSummary[];
  selectedId: string | null;
  onSelect: (id: string) => void;
  isLoading?: boolean;
}) {
  return (
    <div className="task-list">
      {isLoading && <p className="muted">Loading tasks...</p>}
      {tasks.map((t) => (
        <div
          key={t.id}
          className={`task-list-item ${selectedId === t.id ? "selected" : ""}`}
          onClick={() => onSelect(t.id)}
        >
          <span className="task-list-name">{t.name || "(unnamed)"}</span>
          <StateBadge state={t.state} />
        </div>
      ))}
      {!isLoading && tasks.length === 0 && <p className="muted">No tasks</p>}
    </div>
  );
}

/* ── Constants ───────────────────────────────────────────── */

const NODE_W = 180;
const NODE_H = 52;
const MAX_ANCESTOR_DEPTH = 1000;
const MAX_DESCENDANT_DEPTH = 1000;

const STATE_COLORS: Record<string, string> = {
  Pending: "#a0a0a0",
  Open: "#4fc3f7",
  Assigned: "#aed581",
  Disputed: "#ff8a65",
  DisputeResolvedInFavourOfAssignee: "#ffb74d",
  AssigneeEndedAfterFavourableDispute: "#ce93d8",
  Abandoned: "#ef5350",
  Complete: "#66bb6a",
  Cancelled: "#bdbdbd",
  Cleanup: "#78909c",
};

/* ── Tree helpers ────────────────────────────────────────── */

/** Walk up parentId chain to find the root (up to MAX_ANCESTOR_DEPTH). */
function findRoot(task: TaskSummary, taskById: Map<string, TaskSummary>): TaskSummary {
  let current = task;
  let depth = 0;
  while (current.parentId && depth < MAX_ANCESTOR_DEPTH) {
    const parent = taskById.get(current.parentId);
    if (!parent) break;
    current = parent;
    depth++;
  }
  return current;
}

/** Order a list of sibling tasks by following their nextId linked-list chain. */
function orderByNext(children: TaskSummary[]): TaskSummary[] {
  if (children.length <= 1) return children;
  const nextTargets = new Set(
    children.filter((c) => c.nextId).map((c) => c.nextId!),
  );
  // Head = the child NOT pointed at by any sibling's nextId
  let head = children.find((c) => !nextTargets.has(c.id));
  if (!head) head = children[0];

  const ordered: TaskSummary[] = [];
  const byId = new Map(children.map((c) => [c.id, c]));
  let current: TaskSummary | undefined = head;
  const visited = new Set<string>();
  while (current && !visited.has(current.id)) {
    ordered.push(current);
    visited.add(current.id);
    current = current.nextId ? byId.get(current.nextId) : undefined;
  }
  // Append any children not reached by the chain
  for (const c of children) {
    if (!visited.has(c.id)) ordered.push(c);
  }
  return ordered;
}

/* ── Tree data builder ───────────────────────────────────── */

interface TreeNodeDatum {
  name: string;
  attributes?: Record<string, string | number | boolean>;
  children?: TreeNodeDatum[];
}

function buildTreeData(
  selectedTask: TaskSummary,
  allTasks: TaskSummary[],
  selectedId: string,
  walletAddress?: string,
): TreeNodeDatum {
  const taskById = new Map(allTasks.map((t) => [t.id, t]));
  const root = findRoot(selectedTask, taskById);

  const childrenByParent = new Map<string, TaskSummary[]>();
  for (const t of allTasks) {
    if (t.parentId) {
      const list = childrenByParent.get(t.parentId) ?? [];
      list.push(t);
      childrenByParent.set(t.parentId, list);
    }
  }

  function toNode(task: TaskSummary, depth: number): TreeNodeDatum {
    const isMine = walletAddress ? task.createdBy === walletAddress : false;
    const baseAttrs = {
      state: task.state,
      id: task.id,
      __sel: task.id === selectedId ? 1 : 0,
      __nxt: 0,
      __mine: isMine ? 1 : 0,
    };
    if (depth > MAX_DESCENDANT_DEPTH) {
      return { name: task.name || "(unnamed)", attributes: baseAttrs };
    }
    const kids = childrenByParent.get(task.id) ?? [];
    const orderedKids = orderByNext(kids);
    return {
      name: task.name || "(unnamed)",
      attributes: baseAttrs,
      children: orderedKids.map((c, i) => {
        const node = toNode(c, depth + 1);
        // Mark all but the last ordered child as having a next-sibling arrow
        if (i < orderedKids.length - 1 && c.nextId) {
          node.attributes = { ...node.attributes!, __nxt: 1 };
        }
        return node;
      }),
    };
  }

  return toNode(root, 0);
}

/* ── Custom path function (avoids drawing into nodes) ───── */

function customPathFunc(linkDatum: any, _orientation: string) {
  const { source, target } = linkDatum;
  const sy = source.y + NODE_H / 2;   // bottom edge of parent
  const ty = target.y - NODE_H / 2;   // top edge of child
  const midY = (sy + ty) / 2;
  return `M${source.x},${sy} L${source.x},${midY} L${target.x},${midY} L${target.x},${ty}`;
}

/* ── Custom node renderer ────────────────────────────────── */

function renderCustomNode({ nodeDatum, onNodeClick }: { nodeDatum: TreeNodeDatum; onNodeClick?: (id: string) => void }) {
  const state = String(nodeDatum.attributes?.state ?? "");
  const isSelected = nodeDatum.attributes?.__sel === 1;
  const hasNextSibling = nodeDatum.attributes?.__nxt === 1;
  const isMine = nodeDatum.attributes?.__mine === 1;
  const color = STATE_COLORS[state] ?? "#FAFAE5";
  const label = nodeDatum.name.length > 22 ? nodeDatum.name.slice(0, 22) + "…" : nodeDatum.name;
  const nodeId = String(nodeDatum.attributes?.id ?? "");

  return (
    <g
      onClick={(e) => { e.stopPropagation(); if (onNodeClick && nodeId) onNodeClick(nodeId); }}
      style={{ cursor: "pointer" }}
    >
      <rect
        width={NODE_W}
        height={NODE_H}
        x={-NODE_W / 2}
        y={-NODE_H / 2}
        rx={6}
        fill="#0B0B0B"
        stroke={isSelected ? "#FFD700" : color}
        strokeWidth={isSelected ? 3 : 1.5}
      />
      {/* Ownership indicator: top-right corner */}
      <circle
        cx={NODE_W / 2 - 10}
        cy={-NODE_H / 2 + 10}
        r={5}
        fill={isMine ? "#4fc3f7" : "transparent"}
        stroke={isMine ? "#4fc3f7" : "rgba(250,250,229,0.3)"}
        strokeWidth={1.5}
      />
      {isMine && (
        <title>Created by you</title>
      )}
      <text
        fill="#FAFAE5"
        x={0}
        y={-4}
        textAnchor="middle"
        fontSize={12}
        fontFamily="monospace"
      >
        {label}
      </text>
      <text
        fill={color}
        x={0}
        y={14}
        textAnchor="middle"
        fontSize={10}
        fontFamily="monospace"
      >
        {state}
      </text>
      {/* Sibling next-pointer arrow → */}
      {hasNextSibling && (
        <g>
          <line
            x1={NODE_W / 2 + 4}
            y1={0}
            x2={NODE_W / 2 + 28}
            y2={0}
            stroke="rgba(250, 250, 229, 0.45)"
            strokeWidth={1.5}
          />
          <polygon
            points={`${NODE_W / 2 + 22},-4 ${NODE_W / 2 + 30},0 ${NODE_W / 2 + 22},4`}
            fill="rgba(250, 250, 229, 0.45)"
          />
        </g>
      )}
    </g>
  );
}

/* ── Tree visualisation panel ────────────────────────────── */

function TaskTreeView({
  selectedTask,
  allTasks,
  treeSelectedId,
  onTreeNodeClick,
}: {
  selectedTask: TaskSummary;
  allTasks: TaskSummary[];
  treeSelectedId: string;
  onTreeNodeClick: (id: string) => void;
}) {
  const walletAddress = useWalletAddress();
  const containerRef = useRef<HTMLDivElement>(null);
  const [dimensions, setDimensions] = useState({ width: 0, height: 0 });

  useLayoutEffect(() => {
    if (containerRef.current) {
      setDimensions({
        width: containerRef.current.offsetWidth,
        height: containerRef.current.offsetHeight,
      });
    }
  }, []);

  // Inject arrowhead marker into the tree's own SVG once mounted
  useEffect(() => {
    if (!containerRef.current) return;
    const svg = containerRef.current.querySelector("svg");
    if (!svg || svg.querySelector("#tree-defs")) return;
    const ns = "http://www.w3.org/2000/svg";
    const defs = document.createElementNS(ns, "defs");
    defs.id = "tree-defs";
    const marker = document.createElementNS(ns, "marker");
    marker.setAttribute("id", "arrowhead");
    marker.setAttribute("viewBox", "0 0 10 7");
    marker.setAttribute("refX", "10");
    marker.setAttribute("refY", "3.5");
    marker.setAttribute("markerWidth", "8");
    marker.setAttribute("markerHeight", "6");
    marker.setAttribute("orient", "auto");
    const poly = document.createElementNS(ns, "polygon");
    poly.setAttribute("points", "0 0, 10 3.5, 0 7");
    poly.setAttribute("fill", "rgba(250,250,229,0.45)");
    marker.appendChild(poly);
    defs.appendChild(marker);
    svg.prepend(defs);
  }, [dimensions.width]);

  const treeData = useMemo(
    () => buildTreeData(selectedTask, allTasks, treeSelectedId, walletAddress),
    [selectedTask, allTasks, treeSelectedId, walletAddress],
  );

  const translate = useMemo(
    () => ({ x: dimensions.width / 2, y: 40 }),
    [dimensions.width],
  );

  return (
    <div ref={containerRef} className="tree-container">
      {dimensions.width > 0 && (
        <Tree
          data={treeData}
          orientation="vertical"
          pathFunc={customPathFunc}
          translate={translate}
          nodeSize={{ x: 220, y: 90 }}
          separation={{ siblings: 1.1, nonSiblings: 1.4 }}
          renderCustomNodeElement={(rd3tProps: any) =>
            renderCustomNode({ nodeDatum: rd3tProps.nodeDatum as TreeNodeDatum, onNodeClick: onTreeNodeClick })
          }
          zoomable
          draggable
          collapsible={false}
          pathClassFunc={() => "tree-link"}
        />
      )}
    </div>
  );
}

export function VisualiserPane() {
  const address = useWalletAddress();
  const ownedTasks = useAllOwnedTasks(address);
  const assigneeCaps = useAssigneeCaps(address);
  const ownerCaps = useTaskOwnerCaps(address);
  const capTaskIds = useOwnerCapTaskIds(ownerCaps.data);
  const capTasks = useTasksByIds(capTaskIds.data?.allTaskIds);

  // Watched (external) caps
  const { watchedCaps } = useWatchedCaps();
  const extCaps = useExternalOwnerCaps(watchedCaps);
  const extCapTaskIds = useOwnerCapTaskIds(extCaps.data);
  const watchedTasks = useTasksByIds(extCapTaskIds.data?.allTaskIds);

  const [subTab, setSubTab] = useState<SubTab>("owned");
  const [selectedTaskId, setSelectedTaskId] = useState<string | null>(null);
  const [treeSelectedId, setTreeSelectedId] = useState<string | null>(null);
  const { navigateTo } = useView();

  // When a task is selected in the left pane, also highlight it in the tree
  const handleLeftPaneSelect = useCallback((id: string) => {
    setSelectedTaskId(id);
    setTreeSelectedId(id);
  }, []);

  // When a node in the tree is clicked, update the tree highlight
  const handleTreeNodeClick = useCallback((id: string) => {
    setTreeSelectedId(id);
  }, []);

  // Merge directly-owned + OwnerCap tasks, dedup by ID
  const allMerged = useMemo(() => {
    const byId = new Map<string, TaskSummary>();
    for (const t of ownedTasks.data ?? []) byId.set(t.id, t);
    for (const t of capTasks.data ?? []) byId.set(t.id, t);
    return Array.from(byId.values());
  }, [ownedTasks.data, capTasks.data]);

  // All tasks including watched — for tree traversal lookups
  const allIncludingWatched = useMemo(() => {
    const byId = new Map<string, TaskSummary>();
    for (const t of allMerged) byId.set(t.id, t);
    for (const t of watchedTasks.data ?? []) byId.set(t.id, t);
    return Array.from(byId.values());
  }, [allMerged, watchedTasks.data]);

  // Find the selected task from the full set (including watched)
  const selectedTask = useMemo(
    () => allIncludingWatched.find((t) => t.id === selectedTaskId) ?? null,
    [allIncludingWatched, selectedTaskId],
  );

  const filteredTasks = useMemo(() => {
    switch (subTab) {
      case "owned":
        return ownedTasks.data ?? [];
      case "capTasks":
        return capTasks.data ?? [];
      case "roots":
        return allMerged.filter((t) => !t.parentId);
      case "assignee": {
        const assigneeTaskIds = new Set(
          (assigneeCaps.data ?? []).map((c) => c.taskId),
        );
        return allMerged.filter((t) => assigneeTaskIds.has(t.id));
      }
      case "watched":
        return watchedTasks.data ?? [];
      case "all":
      default:
        return allMerged;
    }
  }, [ownedTasks.data, capTasks.data, allMerged, assigneeCaps.data, watchedTasks.data, subTab]);

  const isLoading =
    subTab === "owned" ? ownedTasks.isLoading :
    subTab === "capTasks" ? (ownerCaps.isLoading || capTaskIds.isLoading || capTasks.isLoading) :
    subTab === "watched" ? (extCaps.isLoading || extCapTaskIds.isLoading || watchedTasks.isLoading) :
    ownedTasks.isLoading;

  if (!address) {
    return <div className="pane-empty">Connect wallet to visualise tasks.</div>;
  }

  return (
    <SplitPane
      left={
        <div>
          <div className="sub-tabs">
            {([
              ["owned", "My Owned"],
              ["capTasks", "OwnerCap Tasks"],
              ["roots", "Root Tasks"],
              ["all", "All Tasks"],
              ["assignee", "Assigned"],
              ["watched", "Watched"],
            ] as [SubTab, string][]).map(([tab, label]) => (
              <button
                key={tab}
                className={`sub-tab-btn ${subTab === tab ? "sub-tab-btn-active" : ""}`}
                onClick={() => setSubTab(tab)}
              >
                {label}
              </button>
            ))}
          </div>
          <TaskList
            tasks={filteredTasks}
            selectedId={selectedTaskId}
            onSelect={handleLeftPaneSelect}
            isLoading={isLoading}
          />
        </div>
      }
      right={
        selectedTask ? (
          <div style={{ display: "flex", flexDirection: "column", height: "100%" }}>
            {treeSelectedId && (
              <div style={{ padding: "6px 12px", borderBottom: "1px solid rgba(250,250,229,0.15)", display: "flex", alignItems: "center", gap: 8, flexShrink: 0 }}>
                <span className="muted" style={{ fontSize: 12 }}>
                  Selected: {treeSelectedId.slice(0, 6)}...{treeSelectedId.slice(-4)}
                </span>
                <button
                  className="action-btn"
                  style={{ fontSize: 11, padding: "2px 8px" }}
                  onClick={() => navigateTo("review", treeSelectedId)}
                >
                  View in Review →
                </button>
              </div>
            )}
            <div style={{ flex: 1, minHeight: 0 }}>
              <TaskTreeView
                selectedTask={selectedTask}
                allTasks={allIncludingWatched}
                treeSelectedId={treeSelectedId ?? selectedTask.id}
                onTreeNodeClick={handleTreeNodeClick}
              />
            </div>
          </div>
        ) : (
          <p className="muted" style={{ padding: 12 }}>Select a task to visualise its tree</p>
        )
      }
    />
  );
}
