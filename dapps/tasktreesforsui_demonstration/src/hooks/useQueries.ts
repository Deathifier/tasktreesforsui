import { useQuery } from "@tanstack/react-query";
import {
  getOwnedObjectsByType,
  getObjectWithJson,
  getDynamicFieldKeys,
} from "../utils/graphqlClient";
import { useNetwork } from "../contexts/NetworkContext";
import { getModuleType } from "../config/networks";
import {
  parseTaskFromJson,
  parseOwnerCapFromJson,
  parseAssigneeCapFromJson,
  parseAssignmentRequestFromJson,
  parseDisputeResolutionFromJson,
} from "../utils/taskParsing";
import type {
  TaskSummary,
  TaskOwnerCapSummary,
  AssigneeCapSummary,
  AssignmentRequestSummary,
  DisputeResolutionSummary,
} from "../types/tasks";

/* ── Debug helper ────────────────────────────────────────── */

const DEBUG = true; // flip to false to silence
function dbg(tag: string, ...args: unknown[]) {
  if (DEBUG) console.log(`[TaskTrees:${tag}]`, ...args);
}

/* ── Low-level: fetch owned object addresses by type ─────── */

function useOwnedObjectAddresses(walletAddress: string | undefined, typeName: string) {
  const { packageId, graphqlUrl } = useNetwork();
  const fullType = getModuleType(packageId, typeName);

  return useQuery({
    queryKey: ["ownedObjects", walletAddress, fullType, graphqlUrl],
    queryFn: async () => {
      if (!walletAddress) {
        dbg("ownedAddresses", `SKIP ${typeName} — no wallet address`);
        return [];
      }
      dbg("ownedAddresses", `Fetching ${typeName}`, { walletAddress, fullType, graphqlUrl });
      const result = await getOwnedObjectsByType(graphqlUrl, walletAddress, fullType);
      dbg("ownedAddresses", `Raw result for ${typeName}:`, JSON.stringify(result, null, 2));
      const nodes = result?.data?.address?.objects?.nodes;
      if (!Array.isArray(nodes)) {
        dbg("ownedAddresses", `No nodes found for ${typeName}`);
        return [];
      }
      const addrs = nodes.map((n: { address: string }) => n.address);
      dbg("ownedAddresses", `Found ${addrs.length} ${typeName}(s):`, addrs);
      return addrs;
    },
    enabled: !!walletAddress && !!packageId && !!graphqlUrl,
    staleTime: 10_000,
    refetchInterval: 30_000,
  });
}

/* ── Fetch single object JSON ────────────────────────────── */

async function fetchObjectJson(graphqlUrl: string, objectId: string): Promise<{ json: Record<string, unknown>; type: string } | null> {
  dbg("fetchObj", `Fetching object ${objectId}`);
  const result = await getObjectWithJson(graphqlUrl, objectId);
  const moveObj = result?.data?.object?.asMoveObject;
  if (!moveObj?.contents?.json) {
    dbg("fetchObj", `No JSON contents for ${objectId}`, JSON.stringify(result, null, 2));
    return null;
  }
  dbg("fetchObj", `Got object ${objectId}, type=${moveObj.contents.type?.repr}`);
  return {
    json: moveObj.contents.json as Record<string, unknown>,
    type: moveObj.contents.type?.repr ?? "",
  };
}

/* ── TaskOwnerCaps ───────────────────────────────────────── */

export function useTaskOwnerCaps(walletAddress: string | undefined) {
  const addressQuery = useOwnedObjectAddresses(walletAddress, "TaskOwnerCap");
  const { graphqlUrl } = useNetwork();

  return useQuery<TaskOwnerCapSummary[]>({
    queryKey: ["taskOwnerCaps", walletAddress, addressQuery.data],
    queryFn: async () => {
      const ids = addressQuery.data ?? [];
      dbg("ownerCaps", `Fetching details for ${ids.length} TaskOwnerCap(s)`);
      const results: TaskOwnerCapSummary[] = [];
      for (const id of ids) {
        const obj = await fetchObjectJson(graphqlUrl, id);
        if (obj) {
          results.push(parseOwnerCapFromJson(id, obj.json));
        }
      }
      dbg("ownerCaps", `Parsed ${results.length} TaskOwnerCap(s)`, results);
      return results;
    },
    enabled: !!addressQuery.data && addressQuery.data.length >= 0,
    staleTime: 10_000,
    refetchInterval: 30_000,
  });
}

/* ── AssigneeCaps ──────────────────────────────────────── */

export function useAssigneeCaps(walletAddress: string | undefined) {
  const addressQuery = useOwnedObjectAddresses(walletAddress, "AssigneeCap");
  const { graphqlUrl } = useNetwork();

  return useQuery<AssigneeCapSummary[]>({
    queryKey: ["assigneeCaps", walletAddress, addressQuery.data],
    queryFn: async () => {
      const ids = addressQuery.data ?? [];
      dbg("assigneeCaps", `Fetching details for ${ids.length} AssigneeCap(s)`);
      const results: AssigneeCapSummary[] = [];
      for (const id of ids) {
        const obj = await fetchObjectJson(graphqlUrl, id);
        if (obj) {
          results.push(parseAssigneeCapFromJson(id, obj.json));
        }
      }
      dbg("assigneeCaps", `Parsed ${results.length} AssigneeCap(s)`, results);
      return results;
    },
    enabled: !!addressQuery.data,
    staleTime: 10_000,
    refetchInterval: 30_000,
  });
}

/* ── AssignmentRequests ──────────────────────────────────── */

export function useAssignmentRequests(walletAddress: string | undefined) {
  const addressQuery = useOwnedObjectAddresses(walletAddress, "AssignmentRequest");
  const { graphqlUrl } = useNetwork();

  return useQuery<AssignmentRequestSummary[]>({
    queryKey: ["assignmentRequests", walletAddress, addressQuery.data],
    queryFn: async () => {
      const ids = addressQuery.data ?? [];
      dbg("requests", `Fetching details for ${ids.length} AssignmentRequest(s)`);
      const results: AssignmentRequestSummary[] = [];
      for (const id of ids) {
        const obj = await fetchObjectJson(graphqlUrl, id);
        if (obj) {
          results.push(parseAssignmentRequestFromJson(id, obj.json));
        }
      }
      return results;
    },
    enabled: !!addressQuery.data,
    staleTime: 10_000,
  });
}

/* ── DisputeResolutions ──────────────────────────────────── */

export function useDisputeResolutions(walletAddress: string | undefined) {
  const addressQuery = useOwnedObjectAddresses(walletAddress, "DisputeResolution");
  const { graphqlUrl } = useNetwork();

  return useQuery<DisputeResolutionSummary[]>({
    queryKey: ["disputeResolutions", walletAddress, addressQuery.data],
    queryFn: async () => {
      const ids = addressQuery.data ?? [];
      dbg("disputes", `Fetching details for ${ids.length} DisputeResolution(s)`);
      const results: DisputeResolutionSummary[] = [];
      for (const id of ids) {
        const obj = await fetchObjectJson(graphqlUrl, id);
        if (obj) {
          results.push(parseDisputeResolutionFromJson(id, obj.json));
        }
      }
      return results;
    },
    enabled: !!addressQuery.data,
    staleTime: 10_000,
  });
}

/* ── Single task detail ──────────────────────────────────── */

export function useTaskDetails(taskId: string | null) {
  const { graphqlUrl } = useNetwork();

  return useQuery<TaskSummary | null>({
    queryKey: ["taskDetail", taskId],
    queryFn: async () => {
      if (!taskId) return null;
      dbg("taskDetail", `Fetching task ${taskId}`);
      const obj = await fetchObjectJson(graphqlUrl, taskId);
      if (!obj) return null;
      const parsed = parseTaskFromJson(obj.json);
      dbg("taskDetail", `Parsed task:`, parsed);
      return parsed;
    },
    enabled: !!taskId,
    staleTime: 5_000,
    refetchInterval: 15_000,
  });
}

/* ── All tasks for a wallet (via package ownership) ──────── */

export function useAllOwnedTasks(walletAddress: string | undefined) {
  const addressQuery = useOwnedObjectAddresses(walletAddress, "TreeTask");
  const { graphqlUrl } = useNetwork();

  return useQuery<TaskSummary[]>({
    queryKey: ["allOwnedTasks", walletAddress, addressQuery.data],
    queryFn: async () => {
      const ids = addressQuery.data ?? [];
      dbg("allTasks", `Fetching ${ids.length} directly-owned TreeTask(s)`);
      const tasks: TaskSummary[] = [];
      for (const id of ids) {
        try {
          const obj = await fetchObjectJson(graphqlUrl, id);
          if (obj) tasks.push(parseTaskFromJson(obj.json));
        } catch (e) {
          dbg("allTasks", `Failed to fetch task ${id}:`, e);
        }
      }
      dbg("allTasks", `Parsed ${tasks.length} TreeTask(s)`);
      return tasks;
    },
    enabled: !!addressQuery.data && !!graphqlUrl,
    staleTime: 10_000,
    refetchInterval: 30_000,
  });
}

/* ── Tasks from OwnerCaps (via linked table dynamic fields) ─ */

export interface CapTaskIdsResult {
  allTaskIds: string[];
  taskToCapId: Map<string, string>; // taskId → capId
}

export function useOwnerCapTaskIds(ownerCaps: TaskOwnerCapSummary[] | undefined) {
  const { graphqlUrl } = useNetwork();
  const caps = ownerCaps ?? [];
  const tableIds = caps.filter((c) => c.linkedTableId).map((c) => c.linkedTableId);

  return useQuery<CapTaskIdsResult>({
    queryKey: ["ownerCapTaskIds", tableIds],
    queryFn: async () => {
      const allIds: string[] = [];
      const taskToCapId = new Map<string, string>();
      for (const cap of caps) {
        if (!cap.linkedTableId) continue;
        try {
          const result = await getDynamicFieldKeys(graphqlUrl, cap.linkedTableId);
          dbg("capTaskIds", `Raw response for table ${cap.linkedTableId}:`, JSON.stringify(result, null, 2));
          const nodes = result?.data?.address?.dynamicFields?.nodes ?? [];
          dbg("capTaskIds", `Got ${nodes.length} dynamic field node(s) for table ${cap.linkedTableId}`);
          for (const node of nodes) {
            const id = extractLinkedTableTaskId(node);
            dbg("capTaskIds", `  node:`, JSON.stringify(node), `→ id=`, id);
            if (id) {
              allIds.push(id);
              taskToCapId.set(id, cap.id);
            }
          }
        } catch (e) {
          dbg("capTaskIds", `Failed to query linked table ${cap.linkedTableId}:`, e);
        }
      }
      dbg("capTaskIds", `Found ${allIds.length} task ID(s) from ${caps.length} cap(s), mapping:`, Object.fromEntries(taskToCapId));
      return { allTaskIds: [...new Set(allIds)], taskToCapId };
    },
    enabled: tableIds.length > 0 && !!graphqlUrl,
    staleTime: 10_000,
    refetchInterval: 30_000,
  });
}

/* ── Tasks for a single OwnerCap (via its linked table) ──── */

/**
 * Extract a task ID from a linked-table dynamic field node.
 * Each node has { name: { json }, value: { json: { prev, next, value } } }.
 * The "value" field inside the linked-list node holds the actual task ID.
 * Falls back to name.json if value extraction fails.
 */
function extractLinkedTableTaskId(node: { name?: { json?: unknown }; value?: { json?: Record<string, unknown> } }): string | null {
  // Primary: value.json.value (the linked-list node's stored value)
  const valJson = node.value?.json;
  if (valJson && typeof valJson === "object") {
    const v = valJson["value"];
    if (typeof v === "string") return v;
  }
  // Fallback: name.json (the key itself, which is also the task ID in this linked table)
  const nameJson = node.name?.json;
  if (typeof nameJson === "string") return nameJson;
  if (typeof nameJson === "object" && nameJson !== null) {
    const obj = nameJson as Record<string, unknown>;
    if (typeof obj["bytes"] === "string") return obj["bytes"];
    if (typeof obj["id"] === "string") return obj["id"];
  }
  return null;
}

export function useSingleCapTaskIds(cap: TaskOwnerCapSummary | null | undefined) {
  const { graphqlUrl } = useNetwork();
  const tableId = cap?.linkedTableId ?? "";

  return useQuery<string[]>({
    queryKey: ["singleCapTaskIds", tableId],
    queryFn: async () => {
      if (!tableId) return [];
      try {
        const result = await getDynamicFieldKeys(graphqlUrl, tableId);
        dbg("singleCapIds", `Raw response for table ${tableId}:`, JSON.stringify(result, null, 2));
        const nodes = result?.data?.address?.dynamicFields?.nodes ?? [];
        dbg("singleCapIds", `Got ${nodes.length} dynamic field node(s) for table ${tableId}`);
        const ids: string[] = [];
        for (const node of nodes) {
          const id = extractLinkedTableTaskId(node);
          dbg("singleCapIds", `  node:`, JSON.stringify(node), `→ id=`, id);
          if (id) ids.push(id);
        }
        dbg("singleCapIds", `Found ${ids.length} task ID(s) for cap table ${tableId}`);
        return ids;
      } catch (e) {
        dbg("singleCapIds", `Failed to query linked table ${tableId}:`, e);
        return [];
      }
    },
    enabled: !!tableId && !!graphqlUrl,
    staleTime: 10_000,
    refetchInterval: 30_000,
  });
}

export function useTasksByIds(taskIds: string[] | undefined) {
  const { graphqlUrl } = useNetwork();

  return useQuery<TaskSummary[]>({
    queryKey: ["tasksByIds", taskIds],
    queryFn: async () => {
      const ids = taskIds ?? [];
      dbg("tasksByIds", `Fetching ${ids.length} task(s) by ID`);
      const results: TaskSummary[] = [];
      for (const id of ids) {
        try {
          const obj = await fetchObjectJson(graphqlUrl, id);
          if (obj) results.push(parseTaskFromJson(obj.json));
        } catch (e) {
          dbg("tasksByIds", `Failed to fetch task ${id}:`, e);
        }
      }
      return results;
    },
    enabled: !!taskIds && taskIds.length > 0 && !!graphqlUrl,
    staleTime: 10_000,
    refetchInterval: 30_000,
  });
}

/* ── External OwnerCap lookup (for watched addresses) ────── */

export function useExternalOwnerCaps(capIds: string[]) {
  const { graphqlUrl } = useNetwork();

  return useQuery<TaskOwnerCapSummary[]>({
    queryKey: ["externalOwnerCaps", capIds],
    queryFn: async () => {
      const results: TaskOwnerCapSummary[] = [];
      for (const capId of capIds) {
        try {
          const obj = await fetchObjectJson(graphqlUrl, capId);
          if (obj) results.push(parseOwnerCapFromJson(capId, obj.json));
        } catch (e) {
          dbg("extCaps", `Failed to fetch external cap ${capId}:`, e);
        }
      }
      return results;
    },
    enabled: capIds.length > 0 && !!graphqlUrl,
    staleTime: 30_000,
  });
}
