# Development Notes

## Project Context

Task Trees For Sui was developed for the EVE Frontier Hackathon in March 2026. It targets the Sui blockchain and was built primarily on a Sui localnet running inside the Docker environment provided by the [builder-scaffold](https://github.com/evefrontier/builder-scaffold) repository.

## Local Development Setup

### Prerequisites

- **Docker** (Docker Desktop or Docker Engine with Compose)
- **Git**

### Directory Layout

Clone both repositories as siblings:

```
your-workspace/
├── builder-scaffold/     # https://github.com/evefrontier/builder-scaffold
└── tasktreesforsui/      # This repo
```

### Docker Compose

The builder-scaffold provides a Docker environment that runs a Sui localnet with a Postgres-backed indexer and GraphQL endpoint. The `compose.yml` below is adapted from the scaffold with the tasktreesforsui volume mount added.

Place this in `builder-scaffold/docker/compose.yml` (or verify the existing file includes the tasktreesforsui mount):

```yaml
services:
  sui-dev:
    build: .
    stdin_open: true
    tty: true
    ports:
      # Exposes local Sui node RPC — for local development only
      - "9000:9000"
      - "9001:9001"   # Sui localnet explorer
      - "9125:9125"   # GraphQL
      - "5173:5173"   # dApp
    volumes:
      - sui-config:/root/.sui
      - ../:/workspace/builder-scaffold
      - ./world-contracts:/workspace/world-contracts
      - ../../tasktreesforsui:/workspace/tasktreesforsui

volumes:
  sui-config:
```

The GraphQL overlay (`docker-compose.override.yml`) adds Postgres and exposes the GraphQL endpoint on port 9125. It is included in the scaffold by default.

### Starting the Environment

Follow the instructions in builder-scaffold to get your local environment operational.


### Building and Testing the Move Package

Inside the Docker container, when running on localnet:

```bash
cd /workspace/tasktreesforsui

# Build
sui move build -e localnet

# Run all tests
sui move test -e localnet


```

### Publishing the Contract

```bash
cd /workspace/tasktreesforsui
rm Pub.localnet.toml
sui client test-publish --build-env localnet
```

The output will include the published package ID. Copy it — you will need it for the `.env` file.

### Setting Up .env

Copy your .env as per the builder-scaffold instructions.
Move or copy it to `/workspace/tasktreesforsui/.env`
Add to it the extra parts in the sample env provided with this project.
Set your localnet package in the .env as the chain is erased and you must publish again each time the docker container is started (using the builder-scaffold provided one).

**Important:** `.env` is in `.gitignore`. Never commit your private keys.

### Running the dApp

```bash
cd /workspace/tasktreesforsui/dapps/tasktreesforsui_demonstration
pnpm install
pnpm run dev
```

Vite starts on port 5173, which is already exposed by the Docker compose file. Access the dApp from the host at `http://localhost:5173`.

The dApp provides:
- Task tree visualisation (react-d3-tree).
- Task creation, configuration, and lifecycle management.
- Wallet connection via Mysten dapp-kit.
- GraphQL-based data fetching.

See `dapps/tasktreesforsui_demonstration/readme.md` for additional dApp-specific details.

## Development Approach

### LLM-Assisted Development

Development involved extensive use of Large Language Model coding agents:

- **Move smart contracts:** GitHub Copilot was used throughout, supplemented by Microsoft Copilot and Google's AI Mode for research and problem-solving. The agents were useful for generating initial implementations and especially productive for creating tests. However, they frequently introduced flaws by not fully considering all branching paths when implementing new features. This required significant manual review and correction to keep the code correct and the state machine consistent.

- **dApp (React/TypeScript):** GitHub Copilot handled the vast majority of the dApp code with guidance on architecture and component design. The agents performed well in this more familiar territory (React, TypeScript, standard web patterns), though still needed direction for Sui-specific integration patterns (PTB construction, dapp-kit hooks, GraphQL query structure).

- **Test code:** The agents were keen code generators and produced the bulk of the test suite. However, the generated tests were often verbose with unnecessary indentation, forward-declared variables, and redundant scoping blocks. A cleanup pass was performed to streamline the test code without changing test semantics.

The differences in coding styles between agent versions are visible throughout the codebase, and manual contributions have seamlessly merged with them given the generally short size of each individual function.

The LLM, who were often collectively referred to as LLM Buddies, also generated all the documentation from notes made throughout development.
Whilst the documentation has been reviewed and annotated, trimmed, and corrected where possible, the mere fact that it was machine generated means that there will be documentation and comment inconsistencies, but hopefully they will not be problematic like the fun experience of having an agent suggestion wiping your docker container internals.

This also means there are probably flaws in the Move codebase as although the focus was on reliability, flexiblity, and security, there are a number of pathways and some of them are challenging to comprehensively test. Thus, it is not recommended to deploy this to mainnet.

### Move-Specific Challenges

Key challenges encountered when working with Move on Sui:

- **Borrow semantics:** Move's ownership and borrow rules required careful thinking about when references are held and released. Sharing mutable references across function calls within a single test scenario required explicit scoping.
- **Hot-potato pattern:** Implementing same-transaction enforcement via structs with no abilities was a novel pattern that the LLM agents sometimes struggled with — they would attempt to store or return hot-potatoes across transaction boundaries.
- **test_scenario framework:** Sui's test framework requires explicit transaction boundaries (`next_tx`), shared object take/return patterns, and sender-based object retrieval. This is verbose but ensures tests accurately model real transaction flows.
- **Enum support:** Move's enum types (used for `TaskState` and `AssignmentRequestOutcome`) were relatively new and not always well-supported by the agents.

### Test Organisation

The test suite is organised into themed files:

| File | Tests | Coverage Area |
|------|-------|---------------|
| `tasktreesforsui_tests.move` | ~33 | Core lifecycle, items, rewards, collateral, eligibility, activity controllers |
| `assignment_request_tests.move` | ~13 | Reviewed request flows, stale request handling, cancellation |
| `dispute_tests.move` | ~13 | Dispute initiation, resolution, deadline extension, collateral |
| `cleanup_delete_tests.move` | ~12 | Task deletion, controller cleanup, timing constraints |
| `shared_task_restrictions_tests.move` | ~9 | Operations that require shared tasks |
| `insecure_test_activity_and_test.move` | 1 | Security anti-example (intentionally insecure controller) |

### Known Limitations

- **API ergonomics:** The public API has many functions (~110) due to the combinatorial nature of assignment paths (with/without collateral, eligibility, reviewed requests). This could be simplified with builder patterns or optional parameter structs.
- **On-chain data visibility:** All task data is publicly visible. Encryption is left to third-party controller implementations.
- **No on-chain enforcement of provider/adjudicator fairness.** The system trusts these roles to act in good faith, so choose them wisely as task creators and review them carefully when considering accepting a task.
- **Tree structure is visual only.** Parent/next references are not enforced — circular references and arbitrary topologies are permitted.
- **Single coin type for collateral.** Only one `Coin<T>` type per task, requiring an exact amount. Multi-token collateral or partial deposits are not supported.
- **Localnet-only testing.** The project was developed against a Sui localnet. Testnet and mainnet deployment have not been validated.
