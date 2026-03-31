/**
 * Custom GraphQL client for Sui queries.
 * Replaces @evefrontier/dapp-kit helpers which are hardcoded to VITE_SUI_GRAPHQL_ENDPOINT.
 * These accept an explicit endpoint URL so we can switch networks at runtime.
 */

const GET_OWNED_OBJECTS_BY_TYPE = `
  query GetOwnedObjectsByType($owner: SuiAddress!, $object_type: String) {
    address(address: $owner) {
      objects(filter: { type: $object_type }) {
        nodes {
          address
        }
      }
    }
  }
`;

const GET_OBJECT_WITH_JSON = `
  query GetObjectWithJson($address: SuiAddress!) {
    object(address: $address) {
      address
      version
      digest
      asMoveObject {
        contents {
          type { repr }
          json
        }
      }
    }
  }
`;

const GET_OWNED_OBJECTS_BY_PACKAGE = `
  query GetOwnedObjectsByPackage($owner: SuiAddress!, $packageId: SuiAddress!) {
    objects(filter: { owner: $owner, type: { package: $packageId } }) {
      nodes {
        address
        version
        asMoveObject {
          contents {
            type { repr }
            json
          }
        }
      }
    }
  }
`;

const GET_DYNAMIC_FIELD_KEYS = `
  query GetDynamicFieldKeys($address: SuiAddress!) {
    address(address: $address) {
      dynamicFields {
        nodes {
          name { json }
          value {
            ... on MoveValue { json }
          }
        }
      }
    }
  }
`;

const GET_ADDRESS_EXISTS = `
  query GetAddressExists($address: SuiAddress!) {
    object(address: $address) {
      address
    }
    address(address: $address) {
      address
    }
  }
`;

const GET_OBJECTS_BY_TYPE = `
  query GetObjectsByType($type: String!, $first: Int, $after: String) {
    objects(filter: { type: $type }, first: $first, after: $after) {
      pageInfo { hasNextPage endCursor }
      nodes {
        address
        version
        asMoveObject {
          contents {
            type { repr }
            json
          }
        }
      }
    }
  }
`;

async function gql<T = unknown>(
  endpoint: string,
  query: string,
  variables: Record<string, unknown>,
): Promise<{ data?: T }> {
  const response = await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ query, variables }),
  });

  if (!response.ok) {
    throw new Error(`GraphQL HTTP error: ${response.status} ${response.statusText}`);
  }

  return response.json();
}

/* ── Public API ──────────────────────────────────────────── */

export interface OwnedObjectsByTypeResult {
  address?: {
    objects?: {
      nodes?: { address: string }[];
    };
  };
}

export async function getOwnedObjectsByType(
  endpoint: string,
  owner: string,
  objectType: string,
) {
  return gql<OwnedObjectsByTypeResult>(endpoint, GET_OWNED_OBJECTS_BY_TYPE, {
    owner,
    object_type: objectType,
  });
}

export interface ObjectWithJsonResult {
  object?: {
    address?: string;
    version?: number;
    digest?: string;
    asMoveObject?: {
      contents?: {
        type?: { repr?: string };
        json?: Record<string, unknown>;
      };
    };
  };
}

export async function getObjectWithJson(endpoint: string, address: string) {
  return gql<ObjectWithJsonResult>(endpoint, GET_OBJECT_WITH_JSON, { address });
}

export interface OwnedObjectsByPackageResult {
  objects?: {
    nodes?: {
      address?: string;
      version?: number;
      asMoveObject?: {
        contents?: {
          type?: { repr?: string };
          json?: Record<string, unknown>;
        };
      };
    }[];
  };
}

export async function getOwnedObjectsByPackage(
  endpoint: string,
  owner: string,
  packageId: string,
) {
  return gql<OwnedObjectsByPackageResult>(endpoint, GET_OWNED_OBJECTS_BY_PACKAGE, {
    owner,
    packageId,
  });
}

export interface DynamicFieldKeysResult {
  address?: {
    dynamicFields?: {
      nodes?: {
        name?: { json?: unknown };
        value?: { json?: Record<string, unknown> };
      }[];
    };
  };
}

export async function getDynamicFieldKeys(endpoint: string, address: string) {
  return gql<DynamicFieldKeysResult>(endpoint, GET_DYNAMIC_FIELD_KEYS, { address });
}

export interface AddressExistsResult {
  object?: { address?: string } | null;
  address?: { address?: string } | null;
}

/** Check whether a Sui address exists as either an object or a wallet/account. */
export async function checkAddressExists(endpoint: string, address: string) {
  return gql<AddressExistsResult>(endpoint, GET_ADDRESS_EXISTS, { address });
}

/* ── getObjectsByType (all objects, not owner-scoped) ─── */

export interface ObjectsByTypeNode {
  address: string;
  version: number;
  asMoveObject?: {
    contents?: {
      type?: { repr?: string };
      json?: Record<string, unknown>;
    };
  } | null;
}

export interface ObjectsByTypeResult {
  objects?: {
    pageInfo?: { hasNextPage?: boolean; endCursor?: string | null };
    nodes?: ObjectsByTypeNode[];
  };
}

/**
 * Fetch ALL objects of a given Move type, auto-paginating.
 * Use sparingly — may return many results.
 */
export async function getObjectsByType(
  endpoint: string,
  objectType: string,
  pageSize = 50,
): Promise<ObjectsByTypeNode[]> {
  const all: ObjectsByTypeNode[] = [];
  let cursor: string | null = null;

  do {
    const variables: Record<string, unknown> = { type: objectType, first: pageSize };
    if (cursor) variables.after = cursor;

    const result = await gql<ObjectsByTypeResult>(endpoint, GET_OBJECTS_BY_TYPE, variables);
    const page = result.data?.objects;
    if (!page?.nodes) break;

    all.push(...page.nodes);
    cursor = page.pageInfo?.hasNextPage ? (page.pageInfo.endCursor ?? null) : null;
  } while (cursor);

  return all;
}
