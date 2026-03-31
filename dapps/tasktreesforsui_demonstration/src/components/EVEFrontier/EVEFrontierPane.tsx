import { useState, useCallback, useMemo } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { loadLocalKeypair } from "../../config/localSigner";
import { useTaskOwnerCaps } from "../../hooks/useQueries";
import { useTransactionExecutor } from "../../hooks/useTransactionExecutor";
import { getObjectsByType, type ObjectsByTypeNode } from "../../utils/graphqlClient";
import { buildBatchCreateTree } from "../../utils/batchTransactionBuilder";
import { createTemplateNode, countNodes, type TemplateNode } from "../../types/templates";
import { type EVEAssembly, assemblyTypeName } from "../../types/eve";
import { AddressDisplay } from "../Shared/AddressDisplay";

/* ── Env helpers ─────────────────────────────────────────── */

const EVE_WORLD_PACKAGE_ID = import.meta.env.VITE_EVE_WORLD_PACKAGE_ID ?? "";

function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

/* ── Parse raw JSON into EVEAssembly ─────────────────────── */

function parseAssembly(node: ObjectsByTypeNode): EVEAssembly | null {
  const json = node.asMoveObject?.contents?.json;
  if (!json) return null;

  // status comes as e.g. { variant: "ONLINE" } or a string depending on serialisation
  let status = "Unknown";
  const rawStatus = json.status;
  if (typeof rawStatus === "string") {
    status = rawStatus;
  } else if (rawStatus && typeof rawStatus === "object") {
    const s = rawStatus as Record<string, unknown>;
    status = (s.variant as string) ?? Object.keys(s)[0] ?? "Unknown";
  }

  // metadata may be wrapped in Option
  let name: string | null = null;
  let description: string | null = null;
  const meta = json.metadata as Record<string, unknown> | null | undefined;
  if (meta) {
    // Move Option<Metadata> → { vec: [{ name, description, url }] } or just the inner struct
    const inner = Array.isArray((meta as { vec?: unknown[] }).vec)
      ? ((meta as { vec: unknown[] }).vec[0] as Record<string, unknown> | undefined)
      : meta;
    if (inner) {
      name = (inner.name as string) ?? null;
      description = (inner.description as string) ?? null;
    }
  }

  const typeId = Number(json.type_id ?? 0);
  const ownerCapId = String(json.owner_cap_id ?? "");
  const loc = json.location as Record<string, unknown> | null;
  const locationHash = loc?.location_hash ? String(loc.location_hash) : null;
  const energySrcRaw = json.energy_source_id as Record<string, unknown> | null;
  let energySourceId: string | null = null;
  if (energySrcRaw) {
    const vec = (energySrcRaw as { vec?: string[] }).vec;
    energySourceId = Array.isArray(vec) && vec.length > 0 ? vec[0] : null;
  }

  return {
    id: node.address,
    typeId,
    status,
    ownerCapId,
    name,
    description,
    locationHash,
    energySourceId,
    raw: json,
  };
}

/* ── Main pane ───────────────────────────────────────────── */

type SubView = "search" | "deploy";

export function EVEFrontierPane() {
  const { packageId } = useNetwork();
  const address = useWalletAddress();
  const ownerCaps = useTaskOwnerCaps(address);
  const { execute, isExecuting, lastError, lastDigest } = useTransactionExecutor();

  const [assemblies, setAssemblies] = useState<EVEAssembly[]>([]);
  const [loading, setLoading] = useState(false);
  const [fetchError, setFetchError] = useState<string | null>(null);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [typeFilter, setTypeFilter] = useState<number | "all">("all");
  const [statusFilter, setStatusFilter] = useState<string | "all">("all");
  const [subView, setSubView] = useState<SubView>("search");

  // Deploy state
  const [selectedCapId, setSelectedCapId] = useState<string | null>(null);
  const [isShared, setIsShared] = useState(true);
  const [deadlineDays, setDeadlineDays] = useState(364);
  const [treeName, setTreeName] = useState("Search Region");

  /* ── Determine the graphql endpoint — always use testnet for EVE world ── */
  const eveGraphqlUrl = useMemo(() => {
    // EVE world only exists on testnet; use testnet endpoint regardless of current network
    return import.meta.env.VITE_SUI_GRAPHQL_ENDPOINT_TESTNET || "https://graphql.testnet.sui.io/graphql";
  }, []);

  /* ── Fetch assemblies ─────────────────────────────────── */
  const handleFetch = useCallback(async () => {
    if (!EVE_WORLD_PACKAGE_ID) {
      setFetchError("VITE_EVE_WORLD_PACKAGE_ID is not set in .env");
      return;
    }
    setLoading(true);
    setFetchError(null);
    setAssemblies([]);
    setSelected(new Set());
    try {
      const fullType = `${EVE_WORLD_PACKAGE_ID}::assembly::Assembly`;
      const nodes = await getObjectsByType(eveGraphqlUrl, fullType, 50);
      const parsed = nodes
        .map(parseAssembly)
        .filter((a): a is EVEAssembly => a !== null);
      setAssemblies(parsed);
      if (parsed.length === 0) {
        setFetchError("No Assembly objects found. The world may not have any deployed assemblies yet.");
      }
    } catch (err) {
      setFetchError(err instanceof Error ? err.message : String(err));
    } finally {
      setLoading(false);
    }
  }, [eveGraphqlUrl]);

  /* ── Filtering ─────────────────────────────────────────── */
  const filtered = useMemo(() => {
    return assemblies.filter((a) => {
      if (typeFilter !== "all" && a.typeId !== typeFilter) return false;
      if (statusFilter !== "all" && a.status !== statusFilter) return false;
      return true;
    });
  }, [assemblies, typeFilter, statusFilter]);

  const uniqueTypes = useMemo(() => {
    const set = new Set(assemblies.map((a) => a.typeId));
    return Array.from(set).sort((a, b) => a - b);
  }, [assemblies]);

  const uniqueStatuses = useMemo(() => {
    const set = new Set(assemblies.map((a) => a.status));
    return Array.from(set).sort();
  }, [assemblies]);

  /* ── Selection helpers ─────────────────────────────────── */
  const toggleSelect = (id: string) =>
    setSelected((prev) => {
      const next = new Set(prev);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return next;
    });

  const selectAllFiltered = () =>
    setSelected(new Set(filtered.map((a) => a.id)));

  const clearSelection = () => setSelected(new Set());

  /* ── Build task tree from selection ────────────────────── */
  const selectedAssemblies = useMemo(
    () => assemblies.filter((a) => selected.has(a.id)),
    [assemblies, selected],
  );

  function buildSearchTree(): TemplateNode {
    const root = createTemplateNode(treeName, `Search ${selected.size} structure(s) in EVE Frontier`);

    // Group by type for cleaner tree
    const byType = new Map<number, EVEAssembly[]>();
    for (const a of selectedAssemblies) {
      const list = byType.get(a.typeId) ?? [];
      list.push(a);
      byType.set(a.typeId, list);
    }

    if (byType.size === 1) {
      // Single type — flat children
      for (const a of selectedAssemblies) {
        const label = a.name ?? `${assemblyTypeName(a.typeId)} (${a.id.slice(0, 10)}…)`;
        root.children.push(
          createTemplateNode(`Check: ${label}`, `Status: ${a.status} | ID: ${a.id}`),
        );
      }
    } else {
      // Multiple types — group by type
      for (const [typeId, items] of byType) {
        const groupNode = createTemplateNode(
          `${assemblyTypeName(typeId)} (${items.length})`,
          `Search all ${assemblyTypeName(typeId)} structures`,
        );
        for (const a of items) {
          const label = a.name ?? `${a.id.slice(0, 10)}…`;
          groupNode.children.push(
            createTemplateNode(`Check: ${label}`, `Status: ${a.status} | ID: ${a.id}`),
          );
        }
        root.children.push(groupNode);
      }
    }

    return root;
  }

  /* ── Deploy handler ────────────────────────────────────── */
  const handleDeploy = async () => {
    if (!packageId || !selectedCapId || selected.size === 0) return;
    const tree = buildSearchTree();
    const deadlineMs = Date.now() + deadlineDays * 24 * 60 * 60 * 1000;
    const tx = buildBatchCreateTree(packageId, selectedCapId, tree, deadlineMs, isShared);
    await execute(tx);
  };

  /* ── Render: Search view ───────────────────────────────── */
  if (subView === "search") {
    return (
      <div className="eve-frontier-pane">
        <h4>EVE Frontier — Region Search</h4>
        <p className="muted" style={{ fontSize: 12, marginBottom: 8 }}>
          Fetch smart assemblies from the EVE Frontier world on <strong>testnet</strong>,
          then select structures to generate a search task tree.
        </p>

        {/* World Package */}
        <div style={{ marginBottom: 12 }}>
          <span className="muted" style={{ fontSize: 11 }}>
            World Package:{" "}
          </span>
          {EVE_WORLD_PACKAGE_ID ? (
            <AddressDisplay address={EVE_WORLD_PACKAGE_ID} />
          ) : (
            <span style={{ color: "var(--red-9)" }}>Not configured</span>
          )}
        </div>

        {/* Fetch button */}
        <button onClick={handleFetch} disabled={loading || !EVE_WORLD_PACKAGE_ID}>
          {loading ? "Fetching…" : assemblies.length > 0 ? `Refresh (${assemblies.length} found)` : "Fetch Assemblies"}
        </button>

        {fetchError && <p style={{ color: "var(--red-9)", fontSize: 12, marginTop: 4 }}>{fetchError}</p>}

        {/* Filters */}
        {assemblies.length > 0 && (
          <div className="eve-filters" style={{ margin: "12px 0", display: "flex", gap: 12, flexWrap: "wrap", alignItems: "center" }}>
            <label style={{ fontSize: 12 }}>
              Type:{" "}
              <select
                value={typeFilter === "all" ? "all" : String(typeFilter)}
                onChange={(e) => setTypeFilter(e.target.value === "all" ? "all" : Number(e.target.value))}
              >
                <option value="all">All ({assemblies.length})</option>
                {uniqueTypes.map((t) => (
                  <option key={t} value={t}>
                    {assemblyTypeName(t)} ({assemblies.filter((a) => a.typeId === t).length})
                  </option>
                ))}
              </select>
            </label>
            <label style={{ fontSize: 12 }}>
              Status:{" "}
              <select
                value={statusFilter}
                onChange={(e) => setStatusFilter(e.target.value)}
              >
                <option value="all">All</option>
                {uniqueStatuses.map((s) => (
                  <option key={s} value={s}>{s}</option>
                ))}
              </select>
            </label>
            <button style={{ fontSize: 11, padding: "2px 8px" }} onClick={selectAllFiltered}>
              Select all filtered ({filtered.length})
            </button>
            <button style={{ fontSize: 11, padding: "2px 8px" }} onClick={clearSelection} disabled={selected.size === 0}>
              Clear ({selected.size})
            </button>
          </div>
        )}

        {/* Assembly list */}
        {filtered.length > 0 && (
          <div className="eve-assembly-list" style={{ maxHeight: 400, overflowY: "auto", marginBottom: 12 }}>
            <table style={{ width: "100%", fontSize: 12, borderCollapse: "collapse" }}>
              <thead>
                <tr style={{ textAlign: "left", borderBottom: "1px solid var(--gray-6)" }}>
                  <th style={{ width: 28 }}></th>
                  <th>Name / ID</th>
                  <th>Type</th>
                  <th>Status</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((a) => (
                  <tr
                    key={a.id}
                    className={`eve-assembly-row ${selected.has(a.id) ? "eve-selected" : ""}`}
                    onClick={() => toggleSelect(a.id)}
                    style={{ cursor: "pointer", borderBottom: "1px solid var(--gray-4)" }}
                  >
                    <td>
                      <input
                        type="checkbox"
                        checked={selected.has(a.id)}
                        onChange={() => toggleSelect(a.id)}
                        onClick={(e) => e.stopPropagation()}
                      />
                    </td>
                    <td style={{ padding: "4px 4px" }}>
                      {a.name ? (
                        <span>{a.name} <span className="muted">({a.id.slice(0, 10)}…)</span></span>
                      ) : (
                        <AddressDisplay address={a.id} />
                      )}
                    </td>
                    <td>{assemblyTypeName(a.typeId)}</td>
                    <td>
                      <span className={`eve-status eve-status-${a.status.toLowerCase()}`}>
                        {a.status}
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        {/* Generate tree button */}
        {selected.size > 0 && (
          <div style={{ marginTop: 8 }}>
            <div className="divider" />
            <p style={{ fontSize: 12, margin: "8px 0" }}>
              <strong>{selected.size}</strong> structure{selected.size !== 1 ? "s" : ""} selected
              → will generate a tree with {selected.size + (new Set(selectedAssemblies.map((a) => a.typeId)).size > 1 ? new Set(selectedAssemblies.map((a) => a.typeId)).size : 0) + 1} task(s)
            </p>
            <label style={{ display: "block", fontSize: 12, marginBottom: 8 }}>
              Tree name:{" "}
              <input
                type="text"
                value={treeName}
                onChange={(e) => setTreeName(e.target.value)}
                style={{ width: 240 }}
              />
            </label>
            <button onClick={() => setSubView("deploy")} disabled={!address}>
              {!address ? "Connect wallet first" : "Generate & Deploy →"}
            </button>
          </div>
        )}
      </div>
    );
  }

  /* ── Render: Deploy view ───────────────────────────────── */
  const tree = buildSearchTree();
  const nodeCount = countNodes(tree);

  return (
    <div className="eve-frontier-pane">
      <button
        onClick={() => setSubView("search")}
        style={{ fontSize: 12, padding: "4px 10px", marginBottom: 12 }}
      >
        ← Back to Search
      </button>

      <h4>Deploy Search Tree</h4>
      <p className="muted" style={{ fontSize: 12 }}>
        Creating {nodeCount} task{nodeCount !== 1 ? "s" : ""} from {selected.size} selected structure{selected.size !== 1 ? "s" : ""}.
      </p>

      {/* Tree preview */}
      <div style={{ margin: "12px 0", padding: 8, background: "var(--gray-3)", borderRadius: 6, fontSize: 12, maxHeight: 200, overflowY: "auto" }}>
        <TreePreview node={tree} depth={0} />
      </div>

      <div className="divider" />

      {/* Owner Cap selection */}
      <h5>Owner Cap</h5>
      {ownerCaps.isLoading && <p>Loading caps…</p>}
      {ownerCaps.data?.length === 0 && (
        <p className="muted" style={{ fontSize: 12 }}>
          No owner caps found. Create one in the Create tab first.
        </p>
      )}
      {ownerCaps.data?.map((cap) => (
        <label key={cap.id} style={{ display: "block", fontSize: 12, marginBottom: 4, cursor: "pointer" }}>
          <input
            type="radio"
            name="eve-deploy-cap"
            checked={selectedCapId === cap.id}
            onChange={() => setSelectedCapId(cap.id)}
          />{" "}
          <AddressDisplay address={cap.id} />
          <span className="muted"> — {cap.taskCount} task(s)</span>
        </label>
      ))}

      <div className="divider" />

      {/* Options */}
      <div style={{ display: "flex", gap: 16, alignItems: "center", marginBottom: 12 }}>
        <label style={{ fontSize: 12 }}>
          <input type="checkbox" checked={isShared} onChange={(e) => setIsShared(e.target.checked)} />{" "}
          Shared tasks
        </label>
        <label style={{ fontSize: 12 }}>
          Deadline:{" "}
          <input
            type="number"
            min={1}
            max={3650}
            value={deadlineDays}
            onChange={(e) => setDeadlineDays(Number(e.target.value))}
            style={{ width: 60 }}
          />{" "}
          days
        </label>
      </div>

      {/* Deploy */}
      <button
        onClick={handleDeploy}
        disabled={isExecuting || !selectedCapId || !packageId}
      >
        {isExecuting ? "Deploying…" : !selectedCapId ? "Select an Owner Cap" : `Deploy ${nodeCount} tasks`}
      </button>

      {lastError && <p style={{ color: "var(--red-9)", fontSize: 12, marginTop: 4 }}>{lastError}</p>}
      {lastDigest && (
        <p style={{ color: "var(--green-9)", fontSize: 12, marginTop: 4 }}>
          Deployed! Digest: <code style={{ fontSize: 11 }}>{lastDigest}</code>
        </p>
      )}
    </div>
  );
}

/* ── Tree preview helper ─────────────────────────────────── */

function TreePreview({ node, depth }: { node: TemplateNode; depth: number }) {
  return (
    <div style={{ paddingLeft: depth * 16 }}>
      <div>
        {depth > 0 && <span style={{ color: "var(--gray-9)" }}>└─ </span>}
        <strong>{node.name}</strong>
        {node.description && <span className="muted"> — {node.description.slice(0, 60)}</span>}
      </div>
      {node.children.map((child) => (
        <TreePreview key={child.id} node={child} depth={depth + 1} />
      ))}
    </div>
  );
}
