# TaskTrees for Sui — Demonstration dApp

This is a demonstration front-end for the **TaskTrees** Sui Move smart contract. It shows what is possible when building a custom UI on top of the on-chain task-tree data model — it is **not** a production application but a working proof-of-concept you can run locally to create, manage, and visualise hierarchical task trees on a Sui localnet or testnet.

## What it does

- **Create** tasks under OwnerCaps, with optional parent/child relationships, deadlines, eligibility providers, collateral, and dispute adjudicators.
- **Visualise** task trees as interactive node graphs with state-based colouring and ownership indicators.
- **Review** tasks — open, assign, complete, cancel, abandon, dispute, and manage the full task lifecycle.
- **Templates** — design reusable task-tree structures and deploy them in a single batch transaction (PTB).
- **Controllers** — attach sample activity and eligibility controllers to tasks.
- **Assignment Requests** — create, send to providers, review, approve/reject, and assign with approved requests.
- **Multi-wallet** — on localnet, switch between ADMIN, PLAYER_A, and PLAYER_B wallets without restarting.
- **Watched Caps** — paste another user's OwnerCap address to view their tasks in the Visualiser and Review tabs.

## Prerequisites

- [Node.js](https://nodejs.org/) (v18+)
- [pnpm](https://pnpm.io/) (v10+)
- A running **Sui localnet** (for localnet mode) — see [Sui docs](https://docs.sui.io/guides/developer/getting-started/local-network)
- The `tasktreesforsui` Move package published to your localnet (the package ID goes in `.env`)

## Installation

From the **workspace root** (`tasktreesforsui/`):

```bash
# Install root dependencies (ts-scripts, shared tooling)
pnpm install

# Install dApp dependencies
cd dapps/tasktreesforsui_demonstration
pnpm install
```

## Environment Variables

The project uses a **single `.env` file at the workspace root** (`tasktreesforsui/.env`). The dApp's Vite config points `envDir` up to the workspace root so both the dApp and the ts-scripts share the same file.

Copy the example and fill in your values:

```bash
cp .env.example .env
```

### Variables you must set

| Variable | Purpose |
|---|---|
| `ADMIN_PRIVATE_KEY` | Sui private key for the admin wallet (`suiprivkey1...` format). Used by ts-scripts directly and exposed to the dApp via `VITE_ADMIN_PRIVATE_KEY`. |
| `TASKTREESFORSUI_PACKAGE_ID` | The object ID of the published `tasktreesforsui` Move package on your localnet/testnet. |

### Optional variables

| Variable | Purpose |
|---|---|
| `PLAYER_A_PRIVATE_KEY` | Second wallet key for multi-wallet testing. |
| `PLAYER_B_PRIVATE_KEY` | Third wallet key for multi-wallet testing. |
| `ADMIN_ADDRESS` | Public address of the admin wallet (convenience, not used by the dApp). |
| `PLAYER_A_ADDRESS` | Public address of player A (convenience). |
| `PLAYER_B_ADDRESS` | Public address of player B (convenience). |

### How the VITE_ variables work

Vite only exposes environment variables prefixed with `VITE_` to browser code. The `.env` file uses dotenv variable expansion so you only maintain each value once:

```dotenv
ADMIN_PRIVATE_KEY=suiprivkey1...
VITE_ADMIN_PRIVATE_KEY=${ADMIN_PRIVATE_KEY}

TASKTREESFORSUI_PACKAGE_ID=0x...
VITE_PACKAGE_ID=${TASKTREESFORSUI_PACKAGE_ID}
```

The `VITE_` entries are **derived automatically** — just set the non-prefixed versions and the expansions handle the rest.

### Network endpoint variables

These have sensible defaults and typically don't need changing:

| Variable | Default |
|---|---|
| `VITE_SUI_GRAPHQL_ENDPOINT_LOCALNET` | `http://127.0.0.1:9125/graphql` |
| `VITE_SUI_GRAPHQL_ENDPOINT_TESTNET` | `https://graphql.testnet.sui.io/graphql` |
| `VITE_SUI_GRAPHQL_ENDPOINT` | `http://127.0.0.1:9125/graphql` (used by EVE dapp-kit) |

> **Security note:** The `VITE_*_PRIVATE_KEY` variables are embedded in the browser bundle at build time. This is acceptable for **localnet development only**. Never use real funded keys here.

## Running the dApp

```bash
cd dapps/tasktreesforsui_demonstration
pnpm dev
```

This starts the Vite dev server (default: `http://localhost:5173`). The app will hot-reload on file changes.

### Network switching

The dApp supports **localnet** and **testnet** modes, switchable from the top bar at runtime. The choice is persisted to localStorage.

- **Localnet**: Uses gRPC for transaction signing with the private key from `.env`. Supports multi-wallet switching (ADMIN / PLAYER_A / PLAYER_B) from the Config tab.
- **Testnet**: Uses the Sui wallet browser extension via dapp-kit for signing. Private keys in `.env` are not used.

### Multi-wallet (localnet only)

If you have `PLAYER_A_PRIVATE_KEY` and/or `PLAYER_B_PRIVATE_KEY` set in `.env`, a wallet selector appears in the **Config** tab. Switching wallets reloads the page so all queries re-derive for the new address.

## Running ts-scripts

The workspace root also includes TypeScript scripts for headless testing against localnet:

```bash
# From workspace root
pnpm test:createbasictasks-graphql
pnpm test:createandaccepttask-graphql
pnpm test:eligibility-provider-graphql
pnpm test:demotree-graphql
pnpm test:mergeownercaps-graphql
```

These scripts use the same `.env` file and interact with the contract via GraphQL + gRPC.

## Building for production

```bash
cd dapps/tasktreesforsui_demonstration
pnpm build
```

Output goes to `dist/` (gitignored). Serve with `pnpm preview` or any static file server.

## Project structure

```
tasktreesforsui/
├── .env                          # Your local config (gitignored)
├── .env.example                  # Template to copy
├── sources/                      # Sui Move smart contract
├── tests/                        # Move unit tests
├── ts-scripts/                   # Headless test scripts
│   └── helpers/                  # Shared GraphQL client & utilities
└── dapps/tasktreesforsui_demonstration/
    └── src/
        ├── components/
        │   ├── Overview/         # Dashboard landing page
        │   ├── Visualiser/       # Interactive tree graph (react-d3-tree)
        │   ├── Creation/         # Task + OwnerCap creation forms
        │   ├── Review/           # Task lifecycle actions & detail view
        │   ├── Templates/        # Template designer & batch deployment
        │   ├── Controllers/      # Activity & eligibility controller management
        │   ├── Config/           # Watched caps & wallet selector
        │   ├── Additional/       # Assignment requests, disputes
        │   ├── Header/           # Top bar with network/wallet display
        │   └── Shared/           # Reusable UI components
        ├── config/               # Network config, local signer
        ├── contexts/             # React contexts (network, view navigation)
        ├── hooks/                # React Query hooks, transaction executor
        ├── types/                # TypeScript interfaces (tasks, templates)
        └── utils/                # GraphQL client, transaction builders, parsing
```
