# FeatureGov

User feedback aggregation with token-weighted voting and oracle-fed usage analytics for prioritization.

FeatureGov is a decentralized feature governance contract built on the Stacks blockchain using the Clarity smart contract language. It allows token holders to submit feature requests, cast token-weighted votes, and receive oracle-sourced usage analytics that together drive a composite priority score for each feature. Product teams can use the resulting priority rankings to make transparent, community-driven decisions about what to build next.

---

## Table of Contents

- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions Documentation](#contract-functions-documentation)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)

---

## Features

- **Token-Weighted Voting** - Governance tokens (`gov-token`) determine the weight of each vote. Users who commit more tokens have proportionally greater influence on a feature's priority score.
- **Automatic User Registration** - Any principal that interacts with the contract for the first time is automatically registered and receives an initial grant of 1,000 governance tokens, lowering the barrier to participation.
- **Feature Request Submission** - Any registered user can submit feature requests with a title (ASCII, up to 100 characters) and a description (UTF-8, up to 500 characters).
- **Vote Retraction** - Voters can withdraw a previously cast vote on any still-open feature and reclaim their committed governance tokens.
- **Oracle-Fed Usage Analytics** - A designated oracle address can push an external usage score (0-100) per feature. This represents real-world usage data such as API call frequency or active user counts.
- **Composite Priority Score** - Each feature's priority is calculated from a weighted combination of on-chain vote weight (70%) and oracle-supplied usage score (30%), yielding a single comparable ranking signal.
- **Feature Lifecycle Management** - The contract owner can close features once they are shipped, rejected, or otherwise resolved, permanently preventing further votes or score changes.
- **Emergency Pause** - The contract owner can pause all write operations in one transaction to protect users in the event of a discovered vulnerability or required upgrade.
- **Admin Token Minting** - The contract owner can mint additional governance tokens to distribute to new participants or as incentive rewards.
- **Read-Only Queries** - All feature data, priority scores, user vote records, token balances, and contract state are accessible via read-only functions that do not consume gas.

---

## Technical Specifications

| Property              | Value                                                      |
|-----------------------|------------------------------------------------------------|
| Blockchain            | Stacks                                                     |
| Language              | Clarity 3                                                  |
| Epoch                 | Latest                                                     |
| Token Standard        | Native fungible token (`define-fungible-token gov-token`)  |
| Minimum Vote Tokens   | 1 `gov-token`                                              |
| Initial Token Grant   | 1,000 `gov-token` per newly registered address             |
| Max Usage Score       | 100 (oracle-supplied, 0-100 range)                         |
| Vote Score Reference  | 10,000 tokens committed = normalised vote score of 100     |
| Priority Formula      | `(vote_score * 70 + usage_score * 30) / 100`               |
| Feature Title Limit   | 100 characters (ASCII)                                     |
| Feature Desc Limit    | 500 characters (UTF-8)                                     |
| Test Framework        | Vitest + `vitest-environment-clarinet`                     |
| SDK                   | `@hirosystems/clarinet-sdk` ^3.6.0                         |
| Stacks Transactions   | `@stacks/transactions` ^7.2.0                              |

### Priority Score Formula

The composite priority score for a feature is computed as follows:

```
vote_score = min(total_weight / 10000, 1) * 100     (normalised 0-100)
priority   = (vote_score * 70 + usage_score * 30) / 100
```

- `total_weight` is the sum of all governance tokens committed to votes on the feature.
- `usage_score` is the latest value pushed by the oracle (0-100).
- The result is an integer in the range 0-100.

### Error Codes

| Constant                | Code  | Meaning                                                         |
|-------------------------|-------|-----------------------------------------------------------------|
| `ERR-NOT-AUTHORIZED`    | u100  | Caller is not the contract owner or the contract is paused      |
| `ERR-FEATURE-NOT-FOUND` | u101  | No feature exists for the supplied feature ID                   |
| `ERR-ALREADY-VOTED`     | u102  | The caller has already cast a vote on this feature              |
| `ERR-INSUFFICIENT-TOKENS` | u103 | Caller lacks the required governance token balance             |
| `ERR-INVALID-SCORE`     | u104  | Oracle score exceeds the maximum allowed value of 100           |
| `ERR-FEATURE-CLOSED`    | u105  | The target feature has been closed and no longer accepts votes  |
| `ERR-INVALID-TITLE`     | u106  | Feature title is empty                                          |
| `ERR-NOT-ORACLE`        | u107  | Caller is not the designated oracle address                     |
| `ERR-ZERO-VOTES`        | u108  | Caller has no existing vote to retract on this feature          |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later
- npm v9 or later

### Clone and Install

```bash
git clone <repository-url>
cd FeatureGov/FeatureGov_contract
npm install
```

### Verify the Contract

Use Clarinet to check the contract for syntax and type errors:

```bash
clarinet check
```

### Run Tests

```bash
npm test
```

To run tests with coverage and cost analysis:

```bash
npm run test:report
```

To automatically re-run tests on file changes:

```bash
npm run test:watch
```

---

## Usage Examples

The examples below use the Clarinet console (`clarinet console`) to illustrate typical interactions. In production, replace principal addresses with real Stacks addresses and use an appropriate transaction-signing library such as `@stacks/transactions`.

### 1. Start the Clarinet Console

```bash
clarinet console
```

### 2. Register Implicitly by Submitting a Feature

Any principal that calls a write function for the first time is auto-registered and receives 1,000 governance tokens.

```clarity
;; As wallet_1 - submit a feature request
(contract-call? .FeatureGov submit-feature
    "Dark Mode Support"
    u"Allow users to switch to a dark colour scheme in the web UI.")
;; Returns: (ok u1)  -- feature ID 1 was created
```

### 3. Vote on a Feature

```clarity
;; As wallet_2 - vote on feature ID 1 with 500 governance tokens
(contract-call? .FeatureGov vote-on-feature u1 u500)
;; Returns: (ok u3)  -- updated priority score after vote
```

### 4. Retract a Vote

```clarity
;; As wallet_2 - retract the vote on feature ID 1
(contract-call? .FeatureGov retract-vote u1)
;; Returns: (ok u0)  -- priority score after tokens were returned
```

### 5. Push a Usage Score (Oracle)

The oracle address must call this function. By default the oracle is the contract deployer.

```clarity
;; As the oracle address - update usage score for feature ID 1 to 75
(contract-call? .FeatureGov update-usage-score u1 u75)
;; Returns: (ok u52)  -- recalculated priority score
```

### 6. Query Feature Data

```clarity
;; Read all stored data for feature ID 1
(contract-call? .FeatureGov get-feature u1)

;; Read only the priority score
(contract-call? .FeatureGov get-priority-score u1)

;; Check wallet_2's vote on feature ID 1
(contract-call? .FeatureGov get-user-vote 'ST2JHG361ZXG51QTKY2NQCVBPPRRE2KZB1HR05NNC u1)

;; Check governance token balance
(contract-call? .FeatureGov get-token-balance 'ST2JHG361ZXG51QTKY2NQCVBPPRRE2KZB1HR05NNC)

;; Get contract-wide info
(contract-call? .FeatureGov get-contract-info)
```

### 7. Admin: Close a Feature

```clarity
;; As the contract owner - close feature ID 1 (shipped or rejected)
(contract-call? .FeatureGov close-feature u1)
;; Returns: (ok true)
```

### 8. Admin: Pause the Contract

```clarity
;; Pause all write operations
(contract-call? .FeatureGov set-paused true)

;; Resume operations
(contract-call? .FeatureGov set-paused false)
```

### 9. Admin: Update the Oracle Address

```clarity
;; Delegate oracle duties to a dedicated oracle principal
(contract-call? .FeatureGov set-oracle 'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE)
;; Returns: (ok true)
```

---

## Contract Functions Documentation

### Public Functions

#### `submit-feature`

```clarity
(define-public (submit-feature (title (string-ascii 100)) (description (string-utf8 500)))
```

Submits a new feature request. Auto-registers the caller if not already registered and mints 1,000 governance tokens to them. Increments the global feature ID nonce and stores the feature with an initial `priority-score` of 0.

| Parameter     | Type                | Description                                 |
|---------------|---------------------|---------------------------------------------|
| `title`       | `(string-ascii 100)` | Non-empty title for the feature (max 100 chars) |
| `description` | `(string-utf8 500)`  | Detailed description (max 500 UTF-8 chars)  |

Returns: `(ok uint)` - the newly assigned feature ID.
Errors: `ERR-NOT-AUTHORIZED` (paused), `ERR-INVALID-TITLE` (empty title).

---

#### `vote-on-feature`

```clarity
(define-public (vote-on-feature (feature-id uint) (token-amount uint))
```

Casts a token-weighted vote on an open feature. Transfers `token-amount` governance tokens from the caller to the contract as a commitment. Each caller may vote on a given feature only once.

| Parameter      | Type   | Description                                  |
|----------------|--------|----------------------------------------------|
| `feature-id`   | `uint` | ID of the target feature                     |
| `token-amount` | `uint` | Number of governance tokens to commit (>= 1) |

Returns: `(ok uint)` - the recalculated priority score.
Errors: `ERR-NOT-AUTHORIZED` (paused), `ERR-INSUFFICIENT-TOKENS`, `ERR-ALREADY-VOTED`, `ERR-FEATURE-NOT-FOUND`, `ERR-FEATURE-CLOSED`.

---

#### `retract-vote`

```clarity
(define-public (retract-vote (feature-id uint))
```

Withdraws a previously cast vote on an open feature. Returns the committed governance tokens to the caller, decrements the feature vote tallies, and recalculates the priority score.

| Parameter    | Type   | Description                  |
|--------------|--------|------------------------------|
| `feature-id` | `uint` | ID of the feature to un-vote |

Returns: `(ok uint)` - the recalculated priority score.
Errors: `ERR-NOT-AUTHORIZED` (paused), `ERR-ZERO-VOTES`, `ERR-FEATURE-NOT-FOUND`, `ERR-FEATURE-CLOSED`.

---

#### `update-usage-score`

```clarity
(define-public (update-usage-score (feature-id uint) (usage-score uint))
```

Oracle-only. Pushes a new usage analytics score (0-100) for a feature and triggers a priority score recalculation. Only callable by the address stored in `oracle-address`.

| Parameter     | Type   | Description                           |
|---------------|--------|---------------------------------------|
| `feature-id`  | `uint` | ID of the feature to update           |
| `usage-score` | `uint` | Oracle usage metric in range [0, 100] |

Returns: `(ok uint)` - the recalculated priority score.
Errors: `ERR-NOT-ORACLE`, `ERR-INVALID-SCORE`, `ERR-FEATURE-NOT-FOUND`.

---

#### `set-oracle`

```clarity
(define-public (set-oracle (new-oracle principal))
```

Owner-only. Replaces the current oracle address with `new-oracle`.

Returns: `(ok true)`.
Errors: `ERR-NOT-AUTHORIZED`.

---

#### `close-feature`

```clarity
(define-public (close-feature (feature-id uint))
```

Owner-only. Sets `is-open` to `false` for the specified feature. Closed features reject all future votes and vote retractions.

Returns: `(ok true)`.
Errors: `ERR-NOT-AUTHORIZED`, `ERR-FEATURE-NOT-FOUND`.

---

#### `set-paused`

```clarity
(define-public (set-paused (paused bool))
```

Owner-only. Toggles the global pause state of the contract. When `paused` is `true`, all calls to `submit-feature`, `vote-on-feature`, and `retract-vote` return `ERR-NOT-AUTHORIZED`.

Returns: `(ok true)`.
Errors: `ERR-NOT-AUTHORIZED`.

---

#### `mint-tokens`

```clarity
(define-public (mint-tokens (recipient principal) (amount uint))
```

Owner-only. Mints `amount` additional governance tokens to `recipient`. Useful for onboarding new participants or distributing incentive rewards.

Returns: `(ok true)`.
Errors: `ERR-NOT-AUTHORIZED`.

---

### Read-Only Functions

#### `get-feature`

```clarity
(define-read-only (get-feature (feature-id uint))
```

Returns the full feature record as an optional tuple, or `none` if the feature does not exist.

Fields returned: `title`, `description`, `submitter`, `vote-count`, `total-weight`, `usage-score`, `priority-score`, `is-open`, `created-at`.

---

#### `get-priority-score`

```clarity
(define-read-only (get-priority-score (feature-id uint))
```

Returns `(ok uint)` containing only the composite priority score, or `ERR-FEATURE-NOT-FOUND` if the feature does not exist.

---

#### `get-user-vote`

```clarity
(define-read-only (get-user-vote (voter principal) (feature-id uint))
```

Returns an optional tuple `{ weight: uint }` representing the governance tokens the `voter` has committed to the specified feature, or `none` if no vote exists.

---

#### `get-token-balance`

```clarity
(define-read-only (get-token-balance (account principal))
```

Returns the current `gov-token` balance of `account` as a `uint`.

---

#### `get-total-supply`

```clarity
(define-read-only (get-total-supply)
```

Returns the current total supply of `gov-token` as a `uint`.

---

#### `get-contract-info`

```clarity
(define-read-only (get-contract-info)
```

Returns a tuple containing:
- `oracle` - the current oracle principal
- `paused` - the current pause state (`bool`)
- `total-features` - the number of features submitted so far (`uint`)

---

#### `is-registered`

```clarity
(define-read-only (is-registered (user principal))
```

Returns `true` if `user` has been registered (i.e. has previously interacted with the contract), otherwise `false`.

---

## Deployment Guide

### 1. Install Clarinet

Follow the [official Clarinet installation guide](https://docs.hiro.so/clarinet/getting-started) for your operating system.

### 2. Configure the Deployment Environment

Edit `FeatureGov_contract/settings/Devnet.toml` (or `Testnet.toml` / `Mainnet.toml`) to set the deployer wallet and network parameters.

### 3. Deploy to Devnet (Local)

Start a local Stacks devnet with Clarinet:

```bash
cd FeatureGov_contract
clarinet integrate
```

In a separate terminal, deploy the contract:

```bash
clarinet deployments apply --devnet
```

### 4. Deploy to Testnet

```bash
clarinet deployments apply --testnet
```

You will be prompted to sign the deployment transaction with your Testnet private key. Ensure the deployer address holds sufficient STX for transaction fees.

### 5. Deploy to Mainnet

```bash
clarinet deployments apply --mainnet
```

Carefully review the deployment plan output before confirming. Mainnet deployments are permanent and irreversible.

### 6. Post-Deployment Configuration

After deployment, perform the following steps as the contract owner:

1. **Set the oracle address** - Designate the trusted oracle principal that will supply usage analytics:
   ```clarity
   (contract-call? .FeatureGov set-oracle '<oracle-principal>)
   ```

2. **Verify the oracle** - Confirm the address was stored correctly:
   ```clarity
   (contract-call? .FeatureGov get-contract-info)
   ```

3. **Mint initial tokens** (optional) - Pre-distribute governance tokens to known participants:
   ```clarity
   (contract-call? .FeatureGov mint-tokens '<participant-principal> u1000)
   ```

4. **Run a smoke test** - Submit a test feature and verify the ID increments correctly:
   ```clarity
   (contract-call? .FeatureGov submit-feature "Test Feature" u"Deployment smoke test.")
   ```

---

## Security Notes

### Access Control
- All administrative functions (`set-oracle`, `close-feature`, `set-paused`, `mint-tokens`) are guarded by an `is-eq tx-sender CONTRACT-OWNER` check. `CONTRACT-OWNER` is bound at deploy time to `tx-sender` and cannot be changed. There is no ownership transfer mechanism, so the deployer wallet must be kept secure.
- The oracle address is mutable via `set-oracle` and controls the usage score input to the priority formula. Compromise of the oracle address allows manipulation of priority scores for all features; protect it accordingly.

### Token Custody
- Governance tokens committed during a vote are held by the contract itself (transferred to `(as-contract tx-sender)`). They are returned only via `retract-vote`. If a feature is closed while votes are outstanding, those tokens are permanently locked in the contract.

### No Vote Retraction on Closed Features
- Once a feature is closed, its `is-open` flag is irreversible. Any tokens committed to a closed feature before it was closed cannot be recovered. Consider notifying voters before closing a feature.

### Oracle Score Validation
- The contract validates that the oracle score is in `[0, 100]`, but it does not validate the authenticity or freshness of the data. Consider using a time-stamped or commit-reveal oracle pattern in production to prevent stale data manipulation.

### Integer Arithmetic
- Clarity uses unsigned integer arithmetic with no overflow, but can produce division-by-zero errors. The `recalculate-priority` function guards against zero `total-weight` explicitly. The priority formula divides by `u100`, which is always non-zero, so no division-by-zero risk exists there.
- Underflow in `retract-vote` is guarded with explicit conditional checks before subtraction.

### Re-entrancy
- Clarity's execution model is sequential and does not support re-entrant calls, so classic re-entrancy attacks are not applicable.

### Emergency Pause
- Use `set-paused true` immediately if a vulnerability is discovered. This blocks `submit-feature`, `vote-on-feature`, and `retract-vote` but does not block admin functions, allowing the owner to continue managing the contract state while a fix is prepared.

### Deployment Key Management
- Keep the deployer (contract owner) private key in cold storage after deployment. All sensitive owner operations should be performed via a hardware wallet or multi-sig arrangement where possible.
