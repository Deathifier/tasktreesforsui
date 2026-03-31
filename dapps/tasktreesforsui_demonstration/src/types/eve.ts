/** Parsed EVE Frontier smart assembly from raw Sui GraphQL JSON. */
export interface EVEAssembly {
  /** On-chain object address. */
  id: string;
  /** Assembly type numeric ID (77917 = SSU, 83907 = Gatekeeper, 88092 = Network Node, etc.) */
  typeId: number;
  /** Status variant name — "ONLINE", "OFFLINE", "NULL". */
  status: string;
  /** Owner cap object ID (raw hex). */
  ownerCapId: string;
  /** Metadata name (if revealed). */
  name: string | null;
  /** Metadata description (if revealed). */
  description: string | null;
  /** Location hash (raw bytes, not decoded coordinates). */
  locationHash: string | null;
  /** Energy source ID if connected to a network node. */
  energySourceId: string | null;
  /** The raw JSON blob for anything we didn't parse. */
  raw: Record<string, unknown>;
}

/** Known assembly type IDs from EVE Frontier TYPEIDS enum. */
export const ASSEMBLY_TYPE_NAMES: Record<number, string> = {
  77917: "Smart Storage Unit",
  83907: "Gatekeeper",
  88092: "Network Node",
  87161: "Portable Refinery",
  87162: "Portable Printer",
  87566: "Portable Storage",
  87160: "Refuge",
  85249: "Protocol Depot",
};

export function assemblyTypeName(typeId: number): string {
  return ASSEMBLY_TYPE_NAMES[typeId] ?? `Type ${typeId}`;
}
