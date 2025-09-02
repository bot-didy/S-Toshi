# S-Toshi

S-Toshi is a Clarity smart contract that implements automated accumulation vaults (DCA-style) for disciplined STX/Bitcoin positions. It provides vault creation, deposits, periodic execution, emergency withdrawals, achievement tracking, and basic admin tooling.

## Key features

- Create and manage per-user accumulation vaults with configurable frequency and targets
- Deposit funds and execute scheduled DCA-like accumulation
- Achievement and milestone tracking with points and badges
- Diamond-hands lock to incentivize long-term holds
- Emergency/panic withdraw with penalty and protocol fee collection
- Admin functions for strategy management and emergency toggles

## Requirements

- Node.js + npm (for Clarinet tooling if used via npm scripts)
- Clarinet (recommended) for running tests and local checks
- Clarity language knowledge for contract interaction

If you don't have Clarinet installed, follow its docs: https://github.com/hirosystems/clarinet

## Project structure

- `contracts/S-Toshi.clar` — main Clarity contract
- `tests/` — Clarinet/Clarity tests (if present)
- `package.json`, `Clarinet.toml` — project metadata and Clarinet config

## Build & Test (local)

Use Clarinet to typecheck and run tests. From the project root (`S-Toshi`):

```powershell
# check the contract compiles and run static checks
clarinet check

# run the test suite (if tests exist)
clarinet test
```

Notes:

- `clarinet check` will run a static validation and compile the contract. Fix any reported errors in `contracts/S-Toshi.clar`.
- Tests (if present) live in the `tests/` folder and use Clarinet's test runner.

## Contract Overview

Main maps and vars (high-level):

- `vaults` — map of vault objects (owner, target, frequency, balances, status, etc.)
- `user-vaults` — list of a user's vault IDs
- `vault-deposits` — deposit records per vault
- `dca-strategies` — configured strategies (admin)
- `user-achievements` — per-user achievement state and points
- `achievement-definitions`, `vault-milestones`, `user-statistics` — supporting data

Key public functions (selected):

- `create-vault(name, target-amount, frequency-blocks, amount-per-execution, strategy)` — create a new vault
- `deposit-to-vault(vault-id, amount)` — deposit STX into a vault
- `execute-dca(vault-id)` — perform the scheduled accumulation (called when ready)
- `withdraw-from-vault(vault-id, amount)` — withdraw accumulated funds (enforces diamond-hands)
- `activate-diamond-hands(vault-id, lock-blocks)` — lock vault to earn bonus achievement points
- `panic-withdraw(vault-id)` — emergency withdraw with penalty
- Admin: `initialize-strategies`, `add-strategy`, `toggle-global-pause`, `toggle-emergency-mode`, `withdraw-protocol-fees`

Read-only helpers are available for checking vaults, user stats, milestones, and computed values (e.g., `calculate-next-execution`, `calculate-accumulated-value`).

## Example interactions (Clarinet / Pseudocode)

Call contract functions using Clarinet or any Stacks / Clarity tooling. Example Clarinet-style pseudocode:

```powershell
# create a vault
clarinet run --contract "S-Toshi" --method "create-vault" --args "\"My Vault\" u100000000 u144 u1000000 \"basic\""

# deposit to a vault
clarinet run --contract "S-Toshi" --method "deposit-to-vault" --args "u1 u1000000"

# execute dca (executor or off-chain agent should call when ready)
clarinet run --contract "S-Toshi" --method "execute-dca" --args "u1"

# withdraw
clarinet run --contract "S-Toshi" --method "withdraw-from-vault" --args "u1 u500000"
```

Replace `clarinet run` usage with your local invocation or tooling. The argument formatting will depend on your Clarinet version and wrappers.

## Development notes

- The contract uses `stacks-block-height` for the current block height. Watch for accidental use of undefined local names.
- `award-achievement` updates the `user-achievements` map and returns a boolean. Keep branch return types consistent to avoid compile-time response-type errors.
