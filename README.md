# Task Trees For Sui

**Origin:** EVE Frontier Hackathon, March 2026

---

## What Is It?

Task Trees For Sui is a flexible and extensible hierarchical task system for the Sui blockchain. It addresses the challenges players face when thinking:

- **"I want to do something"** — private task tracking with optional sub-tasks.
- **"We want to do something"** — shared tasks visible on-chain for group coordination.
- **"We want someone else to do something"** — public tasks with rewards, collateral, eligibility gating, and activity tracking.

Originally developed for EVE Frontier, the system is designed to support generic tasks on Sui whilst also supporting EVE Frontier-specific implementations through its pluggable controller architecture.

## Key Features

- **Hierarchical task trees** with optional parent and next references for visual organisation.
- **10-state lifecycle** from creation through assignment, completion, disputes, and cleanup.
- **Pluggable controllers** — third-party packages can define custom eligibility gates and activity criteria.
- **Secure escrow** — collateral, assignee items, and rewards are held by the task object and released only under defined conditions.
- **Terms versioning** — task configuration changes increment a version counter; stale assignment requests are automatically invalidated.
- **Hot-potato enforcement** — Move's type system guarantees atomic operations (collateral deposit + assignment, controller checkout + return) within a single transaction.

## Architecture

The on-chain package consists of five Move modules:

| Module | Purpose |
|--------|---------|
| `tasktreesforsui` | Core task lifecycle, state machine, public API (~110 public functions) |
| `activity_core` | Pluggable activity core pattern — ticket-based completion proof |
| `eligibility_core` | Pluggable eligibility core pattern — ticket-based assignment gating |
| `sample_activity` | Reference activity controller implementation |
| `sample_eligibility` | Reference eligibility controller implementation |

A demonstration dApp is included under `dapps/tasktreesforsui_demonstration/`, built with React 19, Vite, Radix UI, and Mysten's dapp-kit. It provides task creation, configuration, tree visualisation (via react-d3-tree), and lifecycle management.

## Documentation

| Document | Audience |
|----------|----------|
| [State Machine](docs/state-machine.md) | Everyone — visual and textual reference for the task lifecycle |
| [Task Owner Guide](docs/guide-task-owners.md) | Users creating and managing tasks |
| [Assignee Guide](docs/guide-assignees.md) | Users taking on and completing tasks |
| [Developer Guide](docs/guide-developers.md) | Third-party developers building controllers or integrating |
| [Development Notes](docs/development-notes.md) | Contributors — setup, tooling, development approach |

## Quick Start

### Prerequisites

- [builder-scaffold](https://github.com/evefrontier/builder-scaffold) cloned alongside this repo
- Docker (for the Sui localnet environment), this project was built with the container in builder-scaffold provided for the hackathon.


### Directory Layout

```
your-workspace/
├── builder-scaffold/     # EVE Frontier hackathon scaffold
└── tasktreesforsui/      # This repo
```

### Usage

See the development notes for directions on how to setup and use this project.

The real brief version is setup your environment with your chosen flow from builder-scaffold, get your local environment up and running, and get this project setup alongside it.
The instructions were made based on using the docker flow and may have to be adapted for other configurations.

## License

See [LICENSE.txt](LICENSE.txt).
