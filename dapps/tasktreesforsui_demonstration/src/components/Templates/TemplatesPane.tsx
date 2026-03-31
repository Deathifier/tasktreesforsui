import { useState, useCallback, useEffect } from "react";
import { useCurrentAccount } from "@mysten/dapp-kit-react";
import { useNetwork } from "../../contexts/NetworkContext";
import { loadLocalKeypair } from "../../config/localSigner";
import { useTaskOwnerCaps } from "../../hooks/useQueries";
import { useTransactionExecutor } from "../../hooks/useTransactionExecutor";
import { SplitPane } from "../Shared/SplitPane";
import { AddressDisplay } from "../Shared/AddressDisplay";
import { TransactionStatus } from "../Shared/TransactionStatus";
import { buildBatchCreateTree } from "../../utils/batchTransactionBuilder";
import {
  type TreeTemplate,
  type TemplateNode,
  createTemplate,
  createTemplateNode,
  countNodes,
  getTreeDepth,
} from "../../types/templates";
import {
  loadTemplates,
  saveTemplate,
  deleteTemplate as deleteTemplateFromStorage,
} from "../../utils/templateStorage";

function useWalletAddress(): string | undefined {
  const { network } = useNetwork();
  const account = useCurrentAccount();
  if (network === "localnet") {
    const kp = loadLocalKeypair();
    return kp?.getPublicKey().toSuiAddress();
  }
  return account?.address;
}

/* ── Left pane: Template list ────────────────────────── */

function TemplateList({
  templates,
  selectedId,
  onSelect,
  onCreate,
  onDelete,
  onImport,
}: {
  templates: TreeTemplate[];
  selectedId: string | null;
  onSelect: (id: string) => void;
  onCreate: () => void;
  onDelete: (id: string) => void;
  onImport: (template: TreeTemplate) => void;
}) {
  const handleImportClick = () => {
    const input = document.createElement("input");
    input.type = "file";
    input.accept = ".json";
    input.onchange = async () => {
      const file = input.files?.[0];
      if (!file) return;
      try {
        const text = await file.text();
        const data = JSON.parse(text) as TreeTemplate;
        if (!data.root || !data.name) {
          alert("Invalid template file: missing root or name.");
          return;
        }
        // Give it a fresh ID to avoid collisions
        const imported: TreeTemplate = {
          ...data,
          id: crypto.randomUUID(),
          createdAt: Date.now(),
          updatedAt: Date.now(),
        };
        onImport(imported);
      } catch {
        alert("Failed to parse template file.");
      }
    };
    input.click();
  };

  return (
    <div className="cap-selector">
      <div style={{ display: "flex", gap: 6, marginBottom: 8 }}>
        <button onClick={onCreate} style={{ flex: 1 }}>+ New</button>
        <button onClick={handleImportClick} style={{ flex: 1 }}>Import</button>
      </div>
      <div className="divider" />
      <p>Select a template to edit or deploy.</p>
      {templates.length === 0 && (
        <p className="muted">No templates yet. Create one.</p>
      )}
      {templates.map((t) => {
        const nodeCount = countNodes(t.root);
        const depth = getTreeDepth(t.root);
        return (
          <div
            key={t.id}
            className={`cap-item ${selectedId === t.id ? "selected" : ""}`}
            style={{
              display: "flex",
              justifyContent: "space-between",
              alignItems: "center",
            }}
            onClick={() => onSelect(t.id)}
          >
            <div>
              <strong>{t.name}</strong>
              <br />
              <span className="muted" style={{ fontSize: 12 }}>
                {nodeCount} node{nodeCount !== 1 ? "s" : ""}, depth {depth}
              </span>
            </div>
            <button
              onClick={(e) => {
                e.stopPropagation();
                onDelete(t.id);
              }}
              style={{
                background: "transparent",
                border: "none",
                cursor: "pointer",
                color: "#e55",
                fontSize: 16,
                padding: "4px 8px",
              }}
              title="Delete template"
            >
              ×
            </button>
          </div>
        );
      })}
    </div>
  );
}

/* ── Node editor (recursive) ──────────────────────────── */

function NodeEditor({
  node,
  depth,
  onUpdate,
  onRemove,
}: {
  node: TemplateNode;
  depth: number;
  onUpdate: (updated: TemplateNode) => void;
  onRemove: (() => void) | null;
}) {
  const [collapsed, setCollapsed] = useState(false);

  const updateField = (field: "name" | "description", value: string) => {
    onUpdate({ ...node, [field]: value });
  };

  const addChild = () => {
    onUpdate({
      ...node,
      children: [...node.children, createTemplateNode()],
    });
  };

  const updateChild = (index: number, updated: TemplateNode) => {
    const newChildren = [...node.children];
    newChildren[index] = updated;
    onUpdate({ ...node, children: newChildren });
  };

  const removeChild = (index: number) => {
    onUpdate({
      ...node,
      children: node.children.filter((_, i) => i !== index),
    });
  };

  const hasChildren = node.children.length > 0;

  return (
    <div
      style={{
        marginLeft: depth > 0 ? 20 : 0,
        borderLeft: depth > 0 ? "1px solid #444" : "none",
        paddingLeft: depth > 0 ? 10 : 0,
        marginBottom: 6,
      }}
    >
      <div style={{ display: "flex", gap: 6, alignItems: "center" }}>
        {hasChildren ? (
          <button
            onClick={() => setCollapsed(!collapsed)}
            style={{
              background: "transparent",
              border: "none",
              cursor: "pointer",
              color: "#aaa",
              fontSize: 12,
              padding: 0,
              width: 16,
            }}
          >
            {collapsed ? "▶" : "▼"}
          </button>
        ) : (
          <span
            style={{
              width: 16,
              display: "inline-block",
              textAlign: "center",
              color: "#555",
              fontSize: 12,
            }}
          >
            •
          </span>
        )}
        <input
          value={node.name}
          onChange={(e) => updateField("name", e.target.value)}
          placeholder="Task name"
          style={{ flex: 1, padding: "3px 6px", fontSize: 13 }}
        />
        <button
          onClick={addChild}
          title="Add child task"
          style={{ padding: "2px 8px", fontSize: 12 }}
        >
          +
        </button>
        {onRemove && (
          <button
            onClick={onRemove}
            title="Remove this node and all children"
            style={{
              padding: "2px 8px",
              fontSize: 12,
              color: "#e55",
              background: "transparent",
              border: "1px solid #555",
            }}
          >
            ×
          </button>
        )}
      </div>

      <div style={{ marginLeft: 22, marginTop: 2 }}>
        <input
          value={node.description}
          onChange={(e) => updateField("description", e.target.value)}
          placeholder="Description (optional)"
          style={{ width: "100%", padding: "2px 6px", fontSize: 12, opacity: 0.8 }}
        />
      </div>

      {!collapsed &&
        node.children.map((child, i) => (
          <NodeEditor
            key={child.id}
            node={child}
            depth={depth + 1}
            onUpdate={(updated) => updateChild(i, updated)}
            onRemove={() => removeChild(i)}
          />
        ))}
    </div>
  );
}

/* ── Template editor ──────────────────────────────────── */

function TemplateEditor({
  template,
  onSave,
  onDeploy,
  selectedCapId,
  onSelectCap,
}: {
  template: TreeTemplate;
  onSave: (updated: TreeTemplate) => void;
  onDeploy: () => void;
  selectedCapId: string | null;
  onSelectCap: (id: string) => void;
}) {
  const address = useWalletAddress();
  const caps = useTaskOwnerCaps(address);
  const [draft, setDraft] = useState<TreeTemplate>(template);
  const [dirty, setDirty] = useState(false);

  // key={template.id} on mount ensures correct initial state.
  // This effect handles the case where the same template is re-saved externally.
  useEffect(() => {
    setDraft(template);
    setDirty(false);
  }, [template]);

  const handleNameChange = useCallback((name: string) => {
    setDraft((d) => ({ ...d, name }));
    setDirty(true);
  }, []);

  const handleRootUpdate = useCallback((root: TemplateNode) => {
    setDraft((d) => ({ ...d, root }));
    setDirty(true);
  }, []);

  const handleSave = () => {
    onSave(draft);
    setDirty(false);
  };

  const handleExport = () => {
    const blob = new Blob([JSON.stringify(draft, null, 2)], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `${draft.name.replace(/[^a-zA-Z0-9_-]/g, "_") || "template"}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const nodeCount = countNodes(draft.root);
  const depth = getTreeDepth(draft.root);

  return (
    <div style={{ padding: 16, overflowY: "auto", height: "100%" }}>
      <h4>Edit Template</h4>

      <label>Template Name</label>
      <input
        value={draft.name}
        onChange={(e) => handleNameChange(e.target.value)}
        placeholder="Template name"
      />

      <div style={{ margin: "8px 0", fontSize: 12 }} className="muted">
        {nodeCount} node{nodeCount !== 1 ? "s" : ""} · depth {depth}
        {nodeCount > 200 && (
          <span style={{ color: "#e55" }}>
            {" "}
            — Warning: large trees may exceed transaction limits
          </span>
        )}
      </div>

      <div className="divider" />
      <h5>Task Tree Structure</h5>

      <NodeEditor
        node={draft.root}
        depth={0}
        onUpdate={handleRootUpdate}
        onRemove={null}
      />

      <div className="divider" />
      <h5>Owner Cap for Deployment</h5>
      {caps.isLoading && <p className="muted" style={{ fontSize: 12 }}>Loading caps...</p>}
      {caps.data?.length === 0 && (
        <p className="muted" style={{ fontSize: 12 }}>No owner caps found. Create one in the Create tab first.</p>
      )}
      {(caps.data ?? []).map((cap) => (
        <div
          key={cap.id}
          className={`cap-item ${selectedCapId === cap.id ? "selected" : ""}`}
          onClick={() => onSelectCap(cap.id)}
          style={{ display: "flex", alignItems: "center", gap: 6, padding: "4px 6px", cursor: "pointer" }}
        >
          <span style={{ width: 16, textAlign: "center", fontSize: 14 }}>
            {selectedCapId === cap.id ? "●" : "○"}
          </span>
          <AddressDisplay address={cap.id} />
          <span className="muted"> — {cap.taskCount} task(s)</span>
        </div>
      ))}

      <div className="divider" />
      <div style={{ display: "flex", gap: 8 }}>
        <button onClick={handleSave} disabled={!dirty}>
          {dirty ? "Save Template" : "Saved"}
        </button>
        <button onClick={handleExport}>
          Export JSON
        </button>
        <button onClick={onDeploy} disabled={dirty || !selectedCapId}>
          {dirty ? "Save first to deploy" : !selectedCapId ? "Select a cap to deploy" : "Deploy →"}
        </button>
      </div>
    </div>
  );
}

/* ── Deploy panel ─────────────────────────────────────── */

function DeployPanel({
  template,
  onBack,
  initialCapId,
}: {
  template: TreeTemplate;
  onBack: () => void;
  initialCapId: string | null;
}) {
  const address = useWalletAddress();
  const { packageId } = useNetwork();
  const caps = useTaskOwnerCaps(address);
  const { execute, isExecuting, lastError, lastDigest } =
    useTransactionExecutor();

  const [selectedCapId, setSelectedCapId] = useState<string | null>(initialCapId);
  const [isShared, setIsShared] = useState(true);
  const [deadlineDays, setDeadlineDays] = useState(364);

  const nodeCount = countNodes(template.root);

  const handleDeploy = async () => {
    if (!packageId || !selectedCapId) return;
    const deadlineMs = Date.now() + deadlineDays * 24 * 60 * 60 * 1000;
    const tx = buildBatchCreateTree(
      packageId,
      selectedCapId,
      template.root,
      deadlineMs,
      isShared,
    );
    await execute(tx);
  };

  return (
    <div style={{ padding: 16, overflowY: "auto", height: "100%" }}>
      <button
        onClick={onBack}
        style={{ fontSize: 12, padding: "4px 10px", marginBottom: 12 }}
      >
        ← Back to Editor
      </button>

      <h4>Deploy: {template.name}</h4>
      <p className="muted" style={{ fontSize: 12 }}>
        This will create {nodeCount} task{nodeCount !== 1 ? "s" : ""} in a
        single transaction.
      </p>

      <div className="divider" />
      <h5>Owner Cap</h5>
      {caps.isLoading && <p>Loading caps...</p>}
      {caps.data?.length === 0 && (
        <p className="muted">
          No owner caps found. Create one in the Create tab first.
        </p>
      )}
      <div className="cap-selector">
        {caps.data?.map((cap) => (
          <div
            key={cap.id}
            className={`cap-item ${selectedCapId === cap.id ? "selected" : ""}`}
            onClick={() => setSelectedCapId(cap.id)}
            style={{ display: "flex", alignItems: "center", gap: 6 }}
          >
            <span style={{ width: 16, textAlign: "center", fontSize: 14 }}>
              {selectedCapId === cap.id ? "●" : "○"}
            </span>
            <AddressDisplay address={cap.id} />
            <span className="muted"> — {cap.taskCount} task(s)</span>
          </div>
        ))}
      </div>
      {selectedCapId && (
        <p className="muted" style={{ fontSize: 12, marginTop: 4 }}>
          Selected: <AddressDisplay address={selectedCapId} />
        </p>
      )}

      <div className="divider" />
      <label>
        <input
          type="checkbox"
          checked={isShared}
          onChange={(e) => setIsShared(e.target.checked)}
        />{" "}
        Shared (recommended for collaborative tasks)
      </label>

      <div className="divider" />
      <h5>Deadline</h5>
      <label>Days from now (applied to all tasks)</label>
      <input
        type="number"
        value={deadlineDays}
        onChange={(e) => setDeadlineDays(Number(e.target.value))}
        min={1}
        max={3650}
      />

      <div className="divider" />
      <button
        onClick={handleDeploy}
        disabled={isExecuting || !selectedCapId || !packageId}
        title={
          !packageId
            ? "Package ID not configured"
            : !selectedCapId
              ? "Select an OwnerCap first"
              : isExecuting
                ? "Deploying..."
                : `Deploy ${nodeCount} tasks`
        }
      >
        {isExecuting
          ? `Deploying ${nodeCount} tasks...`
          : `Deploy ${nodeCount} Tasks`}
      </button>
      <TransactionStatus
        isExecuting={isExecuting}
        lastDigest={lastDigest}
        lastError={lastError}
      />
    </div>
  );
}

/* ── Main pane ───────────────────────────────────────── */

export function TemplatesPane() {
  const [templates, setTemplates] = useState<TreeTemplate[]>(loadTemplates);
  const [selectedTemplateId, setSelectedTemplateId] = useState<string | null>(
    null,
  );
  const [mode, setMode] = useState<"edit" | "deploy">("edit");
  const [selectedCapId, setSelectedCapId] = useState<string | null>(null);

  const selectedTemplate =
    templates.find((t) => t.id === selectedTemplateId) ?? null;

  const refresh = () => setTemplates(loadTemplates());

  const handleCreate = () => {
    const t = createTemplate();
    saveTemplate(t);
    refresh();
    setSelectedTemplateId(t.id);
    setMode("edit");
  };

  const handleDelete = (id: string) => {
    deleteTemplateFromStorage(id);
    if (selectedTemplateId === id) setSelectedTemplateId(null);
    refresh();
  };

  const handleSave = (updated: TreeTemplate) => {
    saveTemplate(updated);
    refresh();
  };

  const handleImport = (imported: TreeTemplate) => {
    saveTemplate(imported);
    refresh();
    setSelectedTemplateId(imported.id);
    setMode("edit");
  };

  return (
    <SplitPane
      left={
        <TemplateList
          templates={templates}
          selectedId={selectedTemplateId}
          onSelect={(id) => {
            setSelectedTemplateId(id);
            setMode("edit");
          }}
          onCreate={handleCreate}
          onDelete={handleDelete}
          onImport={handleImport}
        />
      }
      right={
        selectedTemplate ? (
          mode === "edit" ? (
            <TemplateEditor
              key={selectedTemplate.id}
              template={selectedTemplate}
              onSave={handleSave}
              onDeploy={() => setMode("deploy")}
              selectedCapId={selectedCapId}
              onSelectCap={setSelectedCapId}
            />
          ) : (
            <DeployPanel
              template={selectedTemplate}
              onBack={() => setMode("edit")}
              initialCapId={selectedCapId}
            />
          )
        ) : (
          <div className="pane-empty">
            Select or create a template on the left.
          </div>
        )
      }
    />
  );
}
