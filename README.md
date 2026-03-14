# HardHatGov

A Stacks smart contract that governs municipal construction approvals and public-works initiative selection through transparent, on-chain ballot mechanics. Registered participants may submit proposals, cast ballots, and finalize outcomes once a voting period has concluded.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Contract Architecture](#contract-architecture)
  - [Constants](#constants)
  - [Data Storage](#data-storage)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Error Codes](#error-codes)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Governance Parameters](#governance-parameters)
- [License](#license)

---

## Overview

HardHatGov is a permissioned governance contract written in Clarity for the Stacks blockchain. It provides a structured lifecycle for two categories of municipal proposals — construction approvals and public-works initiatives — each subject to a time-boxed voting window, a minimum quorum requirement, and a configurable approval threshold. All proposal data, vote records, and aggregated statistics are stored transparently on-chain.

---

## Features

- **Dual proposal types** — supports Construction and Public Works categories.
- **Self-registration** — any principal may register as a voter, or an admin may whitelist entities directly.
- **Time-boxed voting** — each proposal has a fixed voting window (approximately 10 days at ~144 blocks per day).
- **Quorum enforcement** — proposals that fail to attract a minimum number of votes expire without effect.
- **Configurable approval threshold** — proposals must receive at least 66% yes-votes to be approved.
- **Permissionless finalization** — any caller may finalize a proposal once its voting window has closed.
- **Aggregate statistics** — on-chain counters track total proposals submitted, votes cast, approvals, and rejections.
- **Fully on-chain** — all logic, state, and vote records are stored and executed on the Stacks blockchain with no off-chain dependencies.

---

## Contract Architecture

### Constants

| Constant | Value | Description |
|---|---|---|
| `PROPOSAL-TYPE-CONSTRUCTION` | `u1` | Identifier for construction approval proposals |
| `PROPOSAL-TYPE-PUBLIC-WORKS` | `u2` | Identifier for public-works initiative proposals |
| `STATUS-ACTIVE` | `u1` | Proposal is open for voting |
| `STATUS-APPROVED` | `u2` | Proposal passed quorum and threshold checks |
| `STATUS-REJECTED` | `u3` | Proposal reached quorum but failed threshold |
| `STATUS-EXPIRED` | `u4` | Voting closed without reaching quorum |
| `VOTING-PERIOD` | `u1440` | Voting window in blocks (~10 days) |
| `MIN-QUORUM` | `u3` | Minimum votes required to finalize |
| `APPROVAL-THRESHOLD` | `u66` | Minimum yes-vote percentage (66%) required for approval |
| `CONTRACT-OWNER` | `tx-sender` | The deploying principal; acts as contract administrator |

---

### Data Storage

**`proposals` map** — keyed by `proposal-id`; stores the full proposal record including proposer, type, title, description, location, estimated cost in microSTX, status, yes/no vote tallies, start block, end block, and finalization block.

**`vote-records` map** — keyed by `(proposal-id, voter)`; stores each participant's vote direction (`true` = yes, `false` = no) and the block height at which the vote was cast.

**`registered-voters` map** — keyed by `voter` principal; records the block height at which a participant registered.

**Data variables**

| Variable | Type | Description |
|---|---|---|
| `proposal-count` | `uint` | Total number of proposals ever submitted |
| `total-votes-cast` | `uint` | Cumulative vote count across all proposals |
| `total-approved` | `uint` | Number of proposals that reached approved status |
| `total-rejected` | `uint` | Number of proposals that reached rejected status |

---

### Public Functions

#### `register-voter`

```
(register-voter) -> (response bool uint)
```

Allows any principal to self-register as a governance participant. Registration is a prerequisite for submitting proposals and casting votes. Fails if the caller is already registered.

| Parameter | Type | Description |
|---|---|---|
| — | — | No parameters; uses `tx-sender` |

**Returns** `(ok true)` on success.  
**Errors** `ERR-ALREADY-REGISTERED` if the caller is already registered.

---

#### `register-voter-by-admin`

```
(register-voter-by-admin (voter principal)) -> (response bool uint)
```

Allows the contract owner to register a voter on their behalf. Intended for whitelisting known entities such as municipal bodies or institutional partners.

| Parameter | Type | Description |
|---|---|---|
| `voter` | `principal` | The principal to register |

**Returns** `(ok true)` on success.  
**Errors** `ERR-NOT-AUTHORIZED` if the caller is not the contract owner.

---

#### `submit-proposal`

```
(submit-proposal
  (proposal-type  uint)
  (title          (string-ascii 100))
  (description    (string-ascii 500))
  (location       (string-ascii 100))
  (estimated-cost uint))
-> (response uint uint)
```

Submits a new governance proposal. Voting opens immediately and runs for `VOTING-PERIOD` blocks from the current block height. Only registered participants may submit proposals.

| Parameter | Type | Description |
|---|---|---|
| `proposal-type` | `uint` | `u1` for Construction, `u2` for Public Works |
| `title` | `string-ascii 100` | Short descriptive title (must not be empty) |
| `description` | `string-ascii 500` | Detailed description of the proposal (must not be empty) |
| `location` | `string-ascii 100` | Physical location or area of impact |
| `estimated-cost` | `uint` | Projected cost in microSTX |

**Returns** `(ok proposal-id)` — the auto-incremented ID assigned to the new proposal.  
**Errors** `ERR-NOT-AUTHORIZED`, `ERR-INVALID-PROPOSAL-TYPE`, `ERR-EMPTY-TITLE`, `ERR-EMPTY-DESCRIPTION`.

---

#### `cast-vote`

```
(cast-vote (proposal-id uint) (vote bool)) -> (response bool uint)
```

Casts a ballot on an active proposal. Each registered participant may vote once per proposal. Pass `true` to vote in favor and `false` to vote against.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the target proposal |
| `vote` | `bool` | `true` = yes / approve, `false` = no / reject |

**Returns** `(ok true)` on success.  
**Errors** `ERR-NOT-AUTHORIZED`, `ERR-PROPOSAL-NOT-FOUND`, `ERR-VOTING-CLOSED`, `ERR-ALREADY-VOTED`.

---

#### `finalize-proposal`

```
(finalize-proposal (proposal-id uint)) -> (response uint uint)
```

Closes a proposal after its voting window has elapsed and resolves its outcome. Any caller may invoke this function once the end block has passed. The outcome is determined as follows:

- If total votes cast is below `MIN-QUORUM`, the proposal is marked `STATUS-EXPIRED`.
- If yes-votes represent at least `APPROVAL-THRESHOLD` percent of total votes, the proposal is marked `STATUS-APPROVED`.
- Otherwise the proposal is marked `STATUS-REJECTED`.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The ID of the proposal to finalize |

**Returns** `(ok status)` where status is `u2` (approved), `u3` (rejected), or `u4` (expired).  
**Errors** `ERR-PROPOSAL-NOT-FOUND`, `ERR-ALREADY-FINALIZED`, `ERR-VOTING-STILL-OPEN`.

---

### Read-Only Functions

#### `get-proposal`

```
(get-proposal (proposal-id uint)) -> (optional {...})
```

Returns the full proposal record for the given ID, or `none` if no such proposal exists.

---

#### `get-vote`

```
(get-vote (proposal-id uint) (voter principal)) -> (optional {...})
```

Returns a voter's ballot record for the specified proposal, or `none` if the voter has not yet voted.

---

#### `is-voter`

```
(is-voter (voter principal)) -> bool
```

Returns `true` if the given principal is a registered governance participant.

---

#### `get-vote-tally`

```
(get-vote-tally (proposal-id uint)) -> (response {...} uint)
```

Returns a live vote tally for the specified proposal including `yes-votes`, `no-votes`, `total-votes`, `approval-pct`, and a boolean `quorum-reached` flag.

---

#### `is-voting-open`

```
(is-voting-open (proposal-id uint)) -> bool
```

Returns `true` if the proposal exists, has `STATUS-ACTIVE`, and the current block height has not yet exceeded its end block.

---

#### `get-proposal-count`

```
(get-proposal-count) -> uint
```

Returns the total number of proposals ever submitted to the contract.

---

#### `get-governance-stats`

```
(get-governance-stats) -> {...}
```

Returns an aggregate statistics tuple containing `total-proposals`, `total-votes-cast`, `total-approved`, `total-rejected`, `voting-period-blocks`, `min-quorum`, and `approval-threshold-pct`.

---

### Error Codes

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller is not permitted to perform this action |
| `u101` | `ERR-PROPOSAL-NOT-FOUND` | No proposal exists with the given ID |
| `u102` | `ERR-ALREADY-VOTED` | Caller has already cast a ballot on this proposal |
| `u103` | `ERR-VOTING-CLOSED` | The proposal's voting window has ended or its status is not active |
| `u104` | `ERR-VOTING-STILL-OPEN` | The voting window has not yet elapsed; finalization is not permitted |
| `u105` | `ERR-INVALID-PROPOSAL-TYPE` | The provided proposal type is not `u1` or `u2` |
| `u106` | `ERR-ALREADY-FINALIZED` | The proposal has already been finalized |
| `u107` | `ERR-EMPTY-TITLE` | The proposal title must not be an empty string |
| `u108` | `ERR-EMPTY-DESCRIPTION` | The proposal description must not be an empty string |
| `u109` | `ERR-ALREADY-REGISTERED` | The caller is already a registered voter |

---

## Installation

### Prerequisites

- [Node.js](https://nodejs.org/) v18 or later
- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later

### Install Clarinet

**macOS (Homebrew)**

```bash
brew install clarinet
```

**Linux / Windows (via cargo)**

```bash
cargo install clarinet
```

Verify the installation:

```bash
clarinet --version
```

### Clone and Initialize

```bash
git clone https://github.com/your-org/hardhatgov.git
cd hardhatgov
clarinet check
```

`clarinet check` parses and type-checks all Clarity contracts in the project. A clean output confirms that the contract is syntactically valid and ready for testing.

---

## Running Tests

Place unit tests in the `tests/` directory using Clarinet's Vitest integration or the built-in test framework.

```bash
clarinet test
```

To run tests with a detailed trace of every contract call:

```bash
clarinet test --coverage
```

---

## Deployment

### Local Development (Clarinet Console)

Launch an interactive REPL with the contract pre-deployed to a simulated chain:

```bash
clarinet console
```

Inside the console you can call any public or read-only function directly:

```clarity
(contract-call? .hardhatgov register-voter)
```

### Testnet Deployment

1. Configure your deployer account in `settings/Testnet.toml`. Add your mnemonic under the `[accounts.deployer]` section.

2. Deploy to the Stacks testnet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

3. Confirm the deployment by querying the contract on the [Stacks Explorer](https://explorer.hiro.so/?chain=testnet).

### Mainnet Deployment

1. Configure your deployer account in `settings/Mainnet.toml`.

2. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

Mainnet transactions require STX for fees. Ensure your deployer account is funded before proceeding.

---

## Usage Examples

The following examples use the Clarinet console (`clarinet console`) against a simulated chain.

**Register as a voter**

```clarity
(contract-call? .hardhatgov register-voter)
```

**Submit a construction approval proposal**

```clarity
(contract-call? .hardhatgov submit-proposal
  u1
  "Bridge Reinforcement - 5th Ave"
  "Structural reinforcement of the 5th Avenue bridge spanning Millbrook River."
  "5th Avenue, Downtown District"
  u5000000000)
```

**Cast a yes vote on proposal 1**

```clarity
(contract-call? .hardhatgov cast-vote u1 true)
```

**Check the live vote tally**

```clarity
(contract-call? .hardhatgov get-vote-tally u1)
```

**Finalize proposal 1 after the voting window closes**

```clarity
(contract-call? .hardhatgov finalize-proposal u1)
```

**Retrieve governance statistics**

```clarity
(contract-call? .hardhatgov get-governance-stats)
```

---

## Governance Parameters

The following values are defined as compile-time constants. To change them, update the relevant `define-constant` expressions before deployment.

| Parameter | Default | Location in Contract |
|---|---|---|
| Voting period | 1440 blocks (~10 days) | `VOTING-PERIOD` |
| Minimum quorum | 3 votes | `MIN-QUORUM` |
| Approval threshold | 66% | `APPROVAL-THRESHOLD` |

These values cannot be changed after the contract is deployed to mainnet. If updated governance parameters are required, a new contract version must be deployed and participants migrated accordingly.

---

## License

This project is released under the [MIT License](LICENSE).