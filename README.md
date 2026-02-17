# YieldGov

Dividend policy governance with oracle-fed yield optimization and automated payout distribution.

YieldGov is a decentralized governance protocol on the Stacks blockchain that empowers token holders to vote on dividend payout policies. An external oracle feeds real-time yield data to optimize distribution rates, and payouts are automatically distributed to eligible participants based on their governance token balances and locked stake.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
  - [Initialization](#initialization)
  - [Oracle Management](#oracle-management)
  - [Governance Token Management](#governance-token-management)
  - [Staking](#staking)
  - [Dividend Pool](#dividend-pool)
  - [Governance Proposals](#governance-proposals)
  - [Payout Distribution](#payout-distribution)
  - [Read-Only Functions](#read-only-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)

---

## Features

- **Governance Token (YGT)**: A fungible token used for voting weight, proposal creation eligibility, and staking to qualify for dividend distributions.
- **On-Chain Proposal Voting**: Token holders can submit and vote on yield policy proposals. Voting weight is proportional to each voter's YGT balance at the time of the vote.
- **Quorum and Majority Enforcement**: Proposals require at least 30% of the total YGT supply to cast votes (quorum) and must receive more than 50% yes votes to pass.
- **Oracle-Fed Yield Optimization**: An authorized external oracle pushes real-time yield rates in basis points. The protocol uses the lower of the oracle rate and the active governance policy rate to determine the effective payout rate, protecting against policy-oracle rate divergence.
- **Staking for Yield Eligibility**: Participants stake YGT tokens to become eligible for dividend payouts. Staked amounts and timestamps are tracked on-chain.
- **Dividend Pool Funding**: Any account may deposit STX into the on-chain dividend pool, which accumulates funds for periodic distribution.
- **Permissionless Payout Triggering**: Any caller may trigger a payout cycle once the configured payout period has elapsed. The cycle distributes a percentage of the pool proportional to the effective rate.
- **Per-Staker Claim Mechanism**: After a payout cycle is recorded, stakers claim their proportional share by referencing the specific payout ID. Proportional share is based on the staker's balance relative to total staked at payout time.
- **Payout History Ledger**: Every payout cycle is logged on-chain with block height, total payout, rate applied, and total staked at the time.
- **Forecasting Utilities**: Read-only functions allow anyone to estimate upcoming payout amounts and blocks remaining until the next cycle.

---

## Technical Specifications

| Parameter | Value |
|---|---|
| Blockchain | Stacks |
| Language | Clarity 3 |
| Token | YGT (Governance Token, fungible) |
| Minimum Proposal Threshold | 1,000 YGT |
| Voting Period | 1,440 blocks (approximately 10 days at 144 blocks/day) |
| Quorum Requirement | 30% of total YGT supply must vote |
| Pass Threshold | Greater than 50% yes votes of votes cast |
| Minimum Payout Interval | 144 blocks (approximately 1 day) |
| Maximum Yield Rate | 5,000 basis points (50.00% annualized) |
| Yield Rate Unit | Basis points (1 basis point = 0.01%) |
| Payout Currency | STX |
| Clarinet SDK | v3.6.0 |
| Stacks Transactions | v7.2.0 |
| Test Framework | Vitest + vitest-environment-clarinet |

### Contract Constants

| Constant | Value | Description |
|---|---|---|
| `MIN-PROPOSAL-THRESHOLD` | 1,000 YGT | Minimum YGT balance to create a proposal |
| `VOTING-PERIOD` | 1,440 blocks | Duration of the voting window |
| `QUORUM-NUMERATOR` | 30 | Numerator for 30% quorum calculation |
| `PASS-NUMERATOR` | 50 | Numerator for >50% pass threshold |
| `MIN-PAYOUT-INTERVAL` | 144 blocks | Minimum blocks between payout cycles |
| `MAX-YIELD-RATE` | 5,000 bps | Maximum allowable yield rate (50.00%) |
| `BASIS-POINTS-DENOM` | 10,000 | Denominator for basis point calculations |

### Error Codes

| Code | Constant | Description |
|---|---|---|
| u100 | `ERR-NOT-AUTHORIZED` | Caller is not the contract owner or oracle |
| u101 | `ERR-ALREADY-INITIALIZED` | Protocol has already been initialized |
| u102 | `ERR-NOT-INITIALIZED` | Protocol has not been initialized yet |
| u103 | `ERR-PROPOSAL-NOT-FOUND` | Proposal ID does not exist |
| u104 | `ERR-PROPOSAL-EXPIRED` | Voting period has ended |
| u105 | `ERR-PROPOSAL-ACTIVE` | Proposal is still in the voting window |
| u106 | `ERR-ALREADY-VOTED` | Caller has already voted on this proposal |
| u107 | `ERR-INSUFFICIENT-BALANCE` | Caller lacks the required token balance |
| u108 | `ERR-NO-STAKE` | Caller has no active stake record |
| u109 | `ERR-PAYOUT-TOO-EARLY` | Payout period has not elapsed yet |
| u110 | `ERR-ZERO-AMOUNT` | Amount must be greater than zero |
| u111 | `ERR-INVALID-RATE` | Yield rate exceeds the maximum allowed |
| u112 | `ERR-ORACLE-NOT-SET` | No oracle address has been configured |
| u113 | `ERR-PROPOSAL-NOT-PASSED` | Proposal did not meet quorum or majority |
| u114 | `ERR-ALREADY-EXECUTED` | Proposal has already been executed |
| u115 | `ERR-INVALID-PERIOD` | Proposed period is below the minimum interval |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- Node.js v18 or later
- npm v9 or later

### Clone the Repository

```bash
git clone <repository-url>
cd YieldGov/YieldGov_contract
```

### Install Dependencies

```bash
npm install
```

### Verify the Contract

```bash
clarinet check
```

### Run Tests

```bash
npm test
```

To run tests with coverage and cost reports:

```bash
npm run test:report
```

To watch for changes and re-run tests automatically:

```bash
npm run test:watch
```

### Start a Local Devnet

```bash
clarinet devnet start
```

The devnet configuration in `settings/Devnet.toml` pre-provisions the following accounts:

| Account | Role | STX Balance |
|---|---|---|
| deployer | Contract deployer | 100,000,000,000 |
| wallet_1 | Test user | 100,000,000,000 |
| wallet_2 | Test user | 100,000,000,000 |
| wallet_3 | Test user | 100,000,000,000 |
| wallet_4-8 | Test users | 100,000,000,000 each |
| faucet | Faucet | 100,000,000,000 |

---

## Usage Examples

All examples use the Clarinet console (`clarinet console`) connected to devnet or a Stacks testnet/mainnet node. Replace principal addresses with actual values from your deployment environment.

### Initialize the Protocol

After deployment, the contract owner must call `initialize` once to activate the protocol and optionally set an oracle address.

```clarity
;; Initialize without an oracle
(contract-call? .YieldGov initialize none)

;; Initialize with an oracle address
(contract-call? .YieldGov initialize (some 'ST2ORACLE...PRINCIPAL))
```

### Mint Governance Tokens

Only the contract owner can mint YGT tokens.

```clarity
(contract-call? .YieldGov mint-governance-tokens 'ST1USER...PRINCIPAL u10000)
```

### Stake YGT Tokens

Token holders stake YGT to become eligible for dividend payouts.

```clarity
(contract-call? .YieldGov stake u5000)
```

### Fund the Dividend Pool

Any account can deposit STX into the dividend pool.

```clarity
(contract-call? .YieldGov fund-dividend-pool u1000000)
```

### Create a Governance Proposal

Callers must hold at least 1,000 YGT to submit a proposal.

```clarity
(contract-call? .YieldGov create-proposal
  "Increase yield to 3%"
  "Proposal to set the dividend yield rate to 300 bps (3.00%) with a 288 block payout period."
  u300
  u288
)
```

### Vote on a Proposal

Vote weight is the caller's YGT balance at the time of the transaction.

```clarity
;; Vote yes on proposal 1
(contract-call? .YieldGov vote u1 true)

;; Vote no on proposal 1
(contract-call? .YieldGov vote u1 false)
```

### Execute a Passed Proposal

After the voting period ends and a proposal has passed, any caller can execute it to enact the new policy.

```clarity
(contract-call? .YieldGov execute-proposal u1)
```

### Trigger a Payout Cycle

Any caller can trigger a payout once the active payout period has elapsed.

```clarity
(contract-call? .YieldGov trigger-payout)
```

### Claim a Payout

After a payout cycle is recorded, eligible stakers claim their proportional share.

```clarity
(contract-call? .YieldGov claim-payout u1)
```

### Query Protocol State

```clarity
;; Full protocol snapshot
(contract-call? .YieldGov get-protocol-info)

;; Estimate the next payout
(contract-call? .YieldGov estimate-next-payout)

;; Check a staker's record
(contract-call? .YieldGov get-stake 'ST1USER...PRINCIPAL)

;; Estimate a claim for a specific payout
(contract-call? .YieldGov estimate-claim 'ST1USER...PRINCIPAL u1)
```

---

## Contract Functions

### Initialization

#### `initialize`

```clarity
(define-public (initialize (oracle (optional principal))) (response bool uint))
```

One-time protocol setup. Sets the initialized flag, optionally configures the oracle address, and records the current block as the starting point for payout tracking. Only the contract owner can call this function.

**Parameters**

| Name | Type | Description |
|---|---|---|
| oracle | `(optional principal)` | The oracle principal address, or `none` if not yet determined |

**Returns**: `(ok true)` on success.

**Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-ALREADY-INITIALIZED` (u101).

---

### Oracle Management

#### `set-oracle`

```clarity
(define-public (set-oracle (new-oracle principal)) (response bool uint))
```

Sets or replaces the authorized oracle address. Only the contract owner may call this.

**Parameters**

| Name | Type | Description |
|---|---|---|
| new-oracle | `principal` | The new oracle principal |

**Returns**: `(ok true)` on success.

**Errors**: `ERR-NOT-AUTHORIZED` (u100).

---

#### `update-yield-rate`

```clarity
(define-public (update-yield-rate (new-rate uint)) (response uint uint))
```

Called by the authorized oracle to push an updated yield rate. The rate is expressed in basis points (e.g., `500` = 5.00%). The rate must not exceed `MAX-YIELD-RATE` (5,000 bps).

**Parameters**

| Name | Type | Description |
|---|---|---|
| new-rate | `uint` | New yield rate in basis points |

**Returns**: `(ok new-rate)` on success.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-ORACLE-NOT-SET` (u112), `ERR-NOT-AUTHORIZED` (u100), `ERR-INVALID-RATE` (u111).

---

### Governance Token Management

#### `mint-governance-tokens`

```clarity
(define-public (mint-governance-tokens (recipient principal) (amount uint)) (response uint uint))
```

Mints the specified amount of YGT tokens to the recipient. Only the contract owner can call this.

**Parameters**

| Name | Type | Description |
|---|---|---|
| recipient | `principal` | The address to receive the minted tokens |
| amount | `uint` | Number of YGT tokens to mint |

**Returns**: `(ok amount)` on success.

**Errors**: `ERR-NOT-AUTHORIZED` (u100), `ERR-NOT-INITIALIZED` (u102), `ERR-ZERO-AMOUNT` (u110).

---

### Staking

#### `stake`

```clarity
(define-public (stake (amount uint)) (response uint uint))
```

Stakes the specified amount of YGT tokens from the caller's balance. Staked tokens make the caller eligible for dividend payouts. Multiple stake calls are additive; the staked-at-block is updated to the current block on each call.

**Parameters**

| Name | Type | Description |
|---|---|---|
| amount | `uint` | Amount of YGT to stake |

**Returns**: `(ok amount)` on success.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-ZERO-AMOUNT` (u110), `ERR-INSUFFICIENT-BALANCE` (u107).

---

#### `unstake`

```clarity
(define-public (unstake (amount uint)) (response uint uint))
```

Removes the specified amount of YGT from the caller's stake. Any yield accrued during the current in-progress payout cycle is forfeited for the unstaked portion.

**Parameters**

| Name | Type | Description |
|---|---|---|
| amount | `uint` | Amount of YGT to unstake |

**Returns**: `(ok new-amount)` where `new-amount` is the remaining staked balance.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-ZERO-AMOUNT` (u110), `ERR-NO-STAKE` (u108), `ERR-INSUFFICIENT-BALANCE` (u107).

---

### Dividend Pool

#### `fund-dividend-pool`

```clarity
(define-public (fund-dividend-pool (amount uint)) (response uint uint))
```

Transfers STX from the caller to the contract's dividend pool. Any principal may call this function.

**Parameters**

| Name | Type | Description |
|---|---|---|
| amount | `uint` | Amount of STX (in microSTX) to deposit |

**Returns**: `(ok total-pool)` reflecting the updated pool balance.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-ZERO-AMOUNT` (u110).

---

### Governance Proposals

#### `create-proposal`

```clarity
(define-public (create-proposal
  (title (string-ascii 64))
  (description (string-ascii 256))
  (proposed-rate uint)
  (proposed-period uint)
) (response uint uint))
```

Creates a new yield policy governance proposal. The caller must hold at least `MIN-PROPOSAL-THRESHOLD` (1,000) YGT. The proposed rate must not exceed `MAX-YIELD-RATE`, and the proposed period must be at least `MIN-PAYOUT-INTERVAL`. The voting window is set to `VOTING-PERIOD` blocks from the current block.

**Parameters**

| Name | Type | Description |
|---|---|---|
| title | `(string-ascii 64)` | Short title for the proposal |
| description | `(string-ascii 256)` | Detailed description of the proposal |
| proposed-rate | `uint` | Proposed yield rate in basis points |
| proposed-period | `uint` | Proposed payout interval in blocks |

**Returns**: `(ok proposal-id)` on success.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-INSUFFICIENT-BALANCE` (u107), `ERR-INVALID-RATE` (u111), `ERR-INVALID-PERIOD` (u115).

---

#### `vote`

```clarity
(define-public (vote (proposal-id uint) (vote-yes bool)) (response uint uint))
```

Casts a vote on an active proposal. Each principal may vote once per proposal. The vote weight is the caller's full YGT balance at the time of the transaction. Voting closes when `stacks-block-height` exceeds the proposal's `end-block`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| proposal-id | `uint` | ID of the proposal to vote on |
| vote-yes | `bool` | `true` for a yes vote, `false` for a no vote |

**Returns**: `(ok voter-weight)` reflecting the YGT balance applied as vote weight.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-PROPOSAL-NOT-FOUND` (u103), `ERR-PROPOSAL-EXPIRED` (u104), `ERR-ALREADY-VOTED` (u106), `ERR-INSUFFICIENT-BALANCE` (u107).

---

#### `execute-proposal`

```clarity
(define-public (execute-proposal (proposal-id uint)) (response bool uint))
```

Executes a proposal after its voting period has ended. Both the quorum requirement (30% of total supply must have voted) and the majority requirement (more than 50% yes of votes cast) must be satisfied. On success, the contract updates `active-policy-rate` and `active-policy-period`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| proposal-id | `uint` | ID of the proposal to execute |

**Returns**: `(ok true)` on success.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-PROPOSAL-NOT-FOUND` (u103), `ERR-PROPOSAL-ACTIVE` (u105), `ERR-ALREADY-EXECUTED` (u114), `ERR-PROPOSAL-NOT-PASSED` (u113).

---

### Payout Distribution

#### `trigger-payout`

```clarity
(define-public (trigger-payout)
  (response { payout-id: uint, cycle-payout: uint, effective-rate: uint } uint))
```

Initiates a new payout cycle. Any caller may invoke this once `active-policy-period` blocks have elapsed since the last payout. The cycle payout amount equals `dividend-pool * effective-rate / 10000`. The effective rate is the lower of the active policy rate and the current oracle rate when an oracle is active. A record is written to `payout-history` for stakers to claim against.

**Returns**: `(ok { payout-id, cycle-payout, effective-rate })` on success.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-PAYOUT-TOO-EARLY` (u109), `ERR-ZERO-AMOUNT` (u110), `ERR-NO-STAKE` (u108).

---

#### `claim-payout`

```clarity
(define-public (claim-payout (payout-id uint)) (response uint uint))
```

Claims the caller's proportional share of a completed payout cycle. The caller must have been staked before the payout was triggered (verified by comparing `staked-at-block` to the payout's `block-height`) and must not have already claimed from this cycle. The share is calculated as `(staker-amount / total-staked-at-payout) * cycle-payout`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| payout-id | `uint` | ID of the payout cycle to claim from |

**Returns**: `(ok share)` where `share` is the STX amount transferred to the caller.

**Errors**: `ERR-NOT-INITIALIZED` (u102), `ERR-PROPOSAL-NOT-FOUND` (u103), `ERR-NO-STAKE` (u108), `ERR-PAYOUT-TOO-EARLY` (u109), `ERR-ALREADY-VOTED` (u106), `ERR-ZERO-AMOUNT` (u110).

---

### Read-Only Functions

#### `get-protocol-info`

```clarity
(define-read-only (get-protocol-info) { ... })
```

Returns a full snapshot of the protocol's current state, including initialization status, oracle address, current yield rate, active policy parameters, dividend pool balance, total staked, last payout block, proposal count, and payout count.

---

#### `get-proposal`

```clarity
(define-read-only (get-proposal (proposal-id uint)) (optional { ... }))
```

Returns the full proposal record for the given ID, or `none` if not found.

---

#### `get-stake`

```clarity
(define-read-only (get-stake (staker principal)) (optional { ... }))
```

Returns the stake record for the given principal, including staked amount, staked-at-block, and last-claim-block.

---

#### `get-vote`

```clarity
(define-read-only (get-vote (proposal-id uint) (voter principal)) (optional { vote: bool }))
```

Returns the recorded vote for a specific voter on a specific proposal, or `none` if they have not voted.

---

#### `get-payout`

```clarity
(define-read-only (get-payout (payout-id uint)) (optional { ... }))
```

Returns the payout history record for the given payout ID, including block height, total payout, rate applied, and total staked.

---

#### `get-ygt-balance`

```clarity
(define-read-only (get-ygt-balance (account principal)) uint)
```

Returns the YGT token balance of the specified account.

---

#### `get-total-supply`

```clarity
(define-read-only (get-total-supply) uint)
```

Returns the total YGT tokens in circulation.

---

#### `estimate-claim`

```clarity
(define-read-only (estimate-claim (staker principal) (payout-id uint)) (optional uint))
```

Estimates the STX claim amount a staker would receive from a specific payout cycle, based on their current staked balance and the recorded payout totals. Returns `none` if either record does not exist.

---

#### `estimate-next-payout`

```clarity
(define-read-only (estimate-next-payout)
  { dividend-pool: uint, effective-rate: uint, estimated-payout: uint, blocks-until-payout: uint })
```

Forecasts the next payout cycle using current state. Returns the dividend pool balance, the effective rate that would apply, the estimated payout amount, and the number of blocks remaining until the next payout can be triggered (0 if it is already past due).

---

#### `is-proposal-active`

```clarity
(define-read-only (is-proposal-active (proposal-id uint)) bool)
```

Returns `true` if the specified proposal is currently within its voting window, `false` otherwise.

---

## Deployment Guide

### Deploying to Devnet

1. Start a local Clarinet devnet:

   ```bash
   cd YieldGov_contract
   clarinet devnet start
   ```

2. The contract is automatically deployed to the devnet deployer address configured in `Clarinet.toml`.

3. Open the Clarinet console in a separate terminal to interact with the contract:

   ```bash
   clarinet console
   ```

4. Initialize the protocol from the deployer address:

   ```clarity
   (contract-call? .YieldGov initialize none)
   ```

### Deploying to Testnet

1. Update `settings/Testnet.toml` with your testnet account mnemonic.

2. Deploy using the Clarinet deploy command:

   ```bash
   clarinet deployments apply --testnet
   ```

3. Verify the deployment on the [Stacks Testnet Explorer](https://explorer.hiro.so/?chain=testnet).

4. Call `initialize` via the Stacks Explorer, a Stacks wallet, or a deployment script using `@stacks/transactions`.

### Deploying to Mainnet

1. Update `settings/Mainnet.toml` with your mainnet account mnemonic. Handle this file with care and never commit mnemonics to version control.

2. Run the pre-deployment checklist:
   - Review all constants, particularly `MAX-YIELD-RATE` and `MIN-PAYOUT-INTERVAL`, to confirm they match your intended policy.
   - Ensure the contract has been independently audited.
   - Confirm the oracle address is known and the oracle service is operational.

3. Deploy:

   ```bash
   clarinet deployments apply --mainnet
   ```

4. Immediately call `initialize` with the oracle principal after deployment confirms.

5. Distribute YGT tokens to initial governance participants via `mint-governance-tokens`.

6. Fund the dividend pool via `fund-dividend-pool` or announce the pool address to protocol participants.

### Oracle Integration

The oracle is an external service or contract that calls `update-yield-rate` periodically. The oracle principal must be set either during `initialize` or via `set-oracle`. The oracle must:

- Call `update-yield-rate` with a value in basis points not exceeding 5,000.
- Have its principal address registered in the contract before pushing updates.
- Push updates at a cadence appropriate for the governance policy period.

The contract enforces that only the registered oracle principal can push rate updates. Any attempt from an unauthorized caller is rejected with `ERR-NOT-AUTHORIZED`.

---

## Security Notes

### Access Control

- The `CONTRACT-OWNER` constant is set to `tx-sender` at deploy time and is immutable. Ensure the deploying address is a securely controlled account.
- Administrative functions (`initialize`, `set-oracle`, `mint-governance-tokens`) are restricted to `CONTRACT-OWNER`. There is no ownership transfer mechanism; plan deployer key management accordingly.
- The oracle address is set by the owner and can be updated at any time via `set-oracle`. Compromising the oracle address allows manipulation of the yield rate up to the `MAX-YIELD-RATE` ceiling.

### Oracle Trust

- The protocol uses the lower of the oracle rate and the active policy rate as the effective rate. This limits the oracle's ability to unilaterally inflate payouts above what governance has approved.
- The oracle cannot push a rate exceeding `MAX-YIELD-RATE` (50.00%). Attempts to push higher rates are rejected with `ERR-INVALID-RATE`.
- If no oracle update has been recorded (`last-oracle-update == 0`), the active policy rate is used directly, meaning payout behavior is fully determined by governance until the oracle pushes its first update.

### Governance Attack Vectors

- Voting weight is based on the YGT balance at the time of the vote transaction. Large token holders can dominate votes. Consider token distribution carefully during initial minting.
- There is no time-lock between proposal execution and its effect on payouts. A newly enacted policy takes effect immediately on the next payout cycle.
- Proposal creation requires only 1,000 YGT. In low-supply environments, this threshold may be trivially achievable. Monitor token distribution and consider whether the threshold is appropriate for the token economy at launch.

### Payout Mechanics

- Stakers who unstake before claiming from an in-progress cycle forfeit their yield for that cycle, as `staked-at-block` is updated on each stake call.
- The `claim-payout` function verifies that the staker was staked before the payout block (`staked-at-block <= payout block-height`). Staking after a payout has been triggered does not grant eligibility for that payout.
- Double-claiming is prevented by updating `last-claim-block` upon a successful claim. The guard uses `ERR-ALREADY-VOTED` (u106) as the error code for this check, which is a reuse of an existing error constant rather than a distinct error.
- Payout amounts use integer division, so small rounding remainders may accumulate in the dividend pool across cycles.

### STX Custody

- The `claim-payout` function transfers STX from the contract to the caller using `as-contract`. Ensure the contract holds sufficient STX from `fund-dividend-pool` deposits to cover all outstanding claims.
- There is no administrative withdrawal function to remove excess or unclaimed STX from the contract outside of the payout cycle. Unclaimed portions remain in the pool for subsequent cycles.

### Reentrancy

- Clarity does not support reentrancy by design. Each public function executes atomically, so there is no risk of reentrancy-based exploits.

### Initialization Window

- The contract must be initialized before most functions are usable. Calling uninitialize functions returns `ERR-NOT-INITIALIZED`. Deploy and initialize the contract in the same session or as close together as possible to minimize the window during which the contract is deployed but inactive.
