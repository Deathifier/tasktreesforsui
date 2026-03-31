export type SupportedNetwork = "localnet" | "testnet";

export const CLOCK_ID = "0x6";
export const MODULE_NAME = "tasktreesforsui";

interface NetworkConfig {
  graphqlUrl: string;
  grpcUrl: string;
  packageId: string;
}

function env(key: string): string {
  return import.meta.env[key] ?? "";
}

export function getNetworkConfig(network: SupportedNetwork): NetworkConfig {
  if (network === "localnet") {
    return {
      graphqlUrl:
        env("VITE_SUI_GRAPHQL_ENDPOINT_LOCALNET") ||
        "http://127.0.0.1:9125/graphql",
      grpcUrl: env("VITE_SUI_GRPC_URL_LOCALNET") || "http://127.0.0.1:9000",
      packageId: env("VITE_PACKAGE_ID_LOCALNET") || env("VITE_PACKAGE_ID"),
    };
  }
  return {
    graphqlUrl:
      env("VITE_SUI_GRAPHQL_ENDPOINT_TESTNET") ||
      "https://graphql.testnet.sui.io/graphql",
    grpcUrl:
      env("VITE_SUI_GRPC_URL_TESTNET") ||
      "https://fullnode.testnet.sui.io:443",
    packageId: env("VITE_PACKAGE_ID_TESTNET") || env("VITE_PACKAGE_ID"),
  };
}

export function getModuleTarget(packageId: string, fnName: string): string {
  return `${packageId}::${MODULE_NAME}::${fnName}`;
}

export function getModuleType(packageId: string, typeName: string): string {
  return `${packageId}::${MODULE_NAME}::${typeName}`;
}

export function getSampleActivityTarget(
  packageId: string,
  fnName: string,
): string {
  return `${packageId}::sample_activity::${fnName}`;
}

export function getSampleEligibilityTarget(
  packageId: string,
  fnName: string,
): string {
  return `${packageId}::sample_eligibility::${fnName}`;
}
