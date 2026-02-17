;; title: YieldGov
;; version: 1.0.0
;; summary: Dividend policy governance with oracle-fed yield optimization and automated payout distribution
;; description:
;;   YieldGov is a decentralized governance protocol that allows token holders to vote on
;;   dividend payout policies. An oracle feeds real-time yield data to optimize distribution
;;   rates, and payouts are automatically distributed to eligible participants based on their
;;   governance token balances and locked stake.

;; ============================================================
;; TRAITS
;; ============================================================

(define-trait oracle-trait
  (
    (get-yield-rate () (response uint uint))
  )
)

;; ============================================================
;; TOKEN DEFINITIONS
;; ============================================================

;; Governance token (YGT) - tracks voting weight
(define-fungible-token ygt)

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ALREADY-INITIALIZED   (err u101))
(define-constant ERR-NOT-INITIALIZED       (err u102))
(define-constant ERR-PROPOSAL-NOT-FOUND    (err u103))
(define-constant ERR-PROPOSAL-EXPIRED      (err u104))
(define-constant ERR-PROPOSAL-ACTIVE       (err u105))
(define-constant ERR-ALREADY-VOTED         (err u106))
(define-constant ERR-INSUFFICIENT-BALANCE  (err u107))
(define-constant ERR-NO-STAKE              (err u108))
(define-constant ERR-PAYOUT-TOO-EARLY      (err u109))
(define-constant ERR-ZERO-AMOUNT           (err u110))
(define-constant ERR-INVALID-RATE          (err u111))
(define-constant ERR-ORACLE-NOT-SET        (err u112))
(define-constant ERR-PROPOSAL-NOT-PASSED   (err u113))
(define-constant ERR-ALREADY-EXECUTED      (err u114))
(define-constant ERR-INVALID-PERIOD        (err u115))

;; Governance parameters (immutable defaults)
(define-constant MIN-PROPOSAL-THRESHOLD   u1000)   ;; minimum YGT to create a proposal
(define-constant VOTING-PERIOD            u1440)   ;; ~10 days in blocks (144 blocks/day)
(define-constant QUORUM-NUMERATOR         u30)     ;; 30% quorum required
(define-constant QUORUM-DENOMINATOR       u100)
(define-constant PASS-NUMERATOR           u50)     ;; >50% yes votes to pass
(define-constant PASS-DENOMINATOR         u100)
(define-constant MIN-PAYOUT-INTERVAL      u144)    ;; minimum blocks between payouts (~1 day)
(define-constant MAX-YIELD-RATE           u5000)   ;; max 50.00% annualized (basis points)
(define-constant BASIS-POINTS-DENOM       u10000)  ;; basis points denominator

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var initialized           bool  false)
(define-data-var oracle-address        (optional principal) none)
(define-data-var current-yield-rate    uint  u0)       ;; in basis points (e.g. 500 = 5.00%)
(define-data-var last-oracle-update    uint  u0)       ;; block height of last oracle update
(define-data-var proposal-count        uint  u0)
(define-data-var total-staked          uint  u0)       ;; total YGT staked for yield eligibility
(define-data-var dividend-pool         uint  u0)       ;; accumulated STX available for distribution
(define-data-var last-payout-block     uint  u0)       ;; block of most recent payout cycle
(define-data-var active-policy-rate    uint  u0)       ;; currently enacted payout rate (basis points)
(define-data-var active-policy-period  uint  u144)     ;; currently enacted payout period in blocks
(define-data-var payout-count          uint  u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Staker records tracking staked amount and claim state
(define-map stakes
  { staker: principal }
  {
    amount:           uint,  ;; YGT tokens staked
    staked-at-block:  uint,  ;; block height when last staked
    last-claim-block: uint   ;; block height of last dividend claim
  }
)

;; Governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    proposer:         principal,
    title:            (string-ascii 64),
    description:      (string-ascii 256),
    proposed-rate:    uint,   ;; suggested yield rate in basis points
    proposed-period:  uint,   ;; suggested payout period in blocks
    yes-votes:        uint,
    no-votes:         uint,
    start-block:      uint,
    end-block:        uint,
    executed:         bool,
    passed:           bool
  }
)

;; Track whether a principal has voted on a proposal
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool }  ;; true = yes, false = no
)

;; Dividend payout history
(define-map payout-history
  { payout-id: uint }
  {
    block-height:  uint,
    total-payout:  uint,
    rate-applied:  uint,
    total-staked:  uint
  }
)

;; ============================================================
;; PRIVATE FUNCTIONS
;; ============================================================

;; Check if caller is the contract owner
(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

;; Calculate a staker's proportional share of a payout pool
(define-private (calculate-share (staker-amount uint) (total uint) (pool uint))
  (if (or (is-eq total u0) (is-eq pool u0))
    u0
    (/ (* staker-amount pool) total)
  )
)

;; Determine if a proposal has reached quorum (votes cast >= 30% of supply)
(define-private (has-quorum (yes-votes uint) (no-votes uint) (total-supply uint))
  (let (
    (total-votes       (+ yes-votes no-votes))
    (quorum-threshold  (/ (* total-supply QUORUM-NUMERATOR) QUORUM-DENOMINATOR))
  )
    (>= total-votes quorum-threshold)
  )
)

;; Determine if a proposal has passed (yes > 50% of votes cast)
(define-private (has-passed (yes-votes uint) (no-votes uint))
  (let ((total-votes (+ yes-votes no-votes)))
    (if (is-eq total-votes u0)
      false
      (> (* yes-votes PASS-DENOMINATOR) (* total-votes PASS-NUMERATOR))
    )
  )
)

;; Derive the effective payout rate (lower of policy rate and oracle rate when oracle is live)
(define-private (get-effective-rate)
  (let (
    (rate        (var-get active-policy-rate))
    (oracle-rate (var-get current-yield-rate))
  )
    (if (> (var-get last-oracle-update) u0)
      (if (< oracle-rate rate) oracle-rate rate)
      rate
    )
  )
)

;; ============================================================
;; PUBLIC FUNCTIONS
;; ============================================================

;; ----- Initialization -----

;; One-time protocol setup by the contract owner
(define-public (initialize (oracle (optional principal)))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get initialized)) ERR-ALREADY-INITIALIZED)
    (var-set initialized true)
    (var-set oracle-address oracle)
    (var-set last-payout-block stacks-block-height)
    (ok true)
  )
)

;; ----- Oracle Management -----

;; Owner sets or replaces the oracle address
(define-public (set-oracle (new-oracle principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (var-set oracle-address (some new-oracle))
    (ok true)
  )
)

;; Oracle pushes an updated yield rate in basis points (e.g. 500 = 5.00%)
(define-public (update-yield-rate (new-rate uint))
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (asserts! (is-some (var-get oracle-address)) ERR-ORACLE-NOT-SET)
    (asserts! (is-eq tx-sender (unwrap-panic (var-get oracle-address))) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-rate MAX-YIELD-RATE) ERR-INVALID-RATE)
    (var-set current-yield-rate new-rate)
    (var-set last-oracle-update stacks-block-height)
    (ok new-rate)
  )
)

;; ----- Governance Token Management -----

;; Owner mints YGT governance tokens to a recipient
(define-public (mint-governance-tokens (recipient principal) (amount uint))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (try! (ft-mint? ygt amount recipient))
    (ok amount)
  )
)

;; ----- Staking -----

;; Stake YGT tokens to become eligible for yield payouts
(define-public (stake (amount uint))
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (asserts! (>= (ft-get-balance ygt tx-sender) amount) ERR-INSUFFICIENT-BALANCE)
    (let (
      (existing (default-to
        { amount: u0, staked-at-block: stacks-block-height, last-claim-block: stacks-block-height }
        (map-get? stakes { staker: tx-sender })
      ))
    )
      (var-set total-staked (+ (var-get total-staked) amount))
      (map-set stakes { staker: tx-sender }
        {
          amount:           (+ (get amount existing) amount),
          staked-at-block:  stacks-block-height,
          last-claim-block: (get last-claim-block existing)
        }
      )
      (ok amount)
    )
  )
)

;; Unstake YGT tokens (pending yield from in-progress cycle is forfeited)
(define-public (unstake (amount uint))
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (let (
      (stake-record (unwrap! (map-get? stakes { staker: tx-sender }) ERR-NO-STAKE))
    )
      (asserts! (>= (get amount stake-record) amount) ERR-INSUFFICIENT-BALANCE)
      (let ((new-amount (- (get amount stake-record) amount)))
        (var-set total-staked (- (var-get total-staked) amount))
        (map-set stakes { staker: tx-sender }
          (merge stake-record { amount: new-amount })
        )
        (ok new-amount)
      )
    )
  )
)

;; ----- Dividend Pool Funding -----

;; Deposit STX into the dividend pool (any caller)
(define-public (fund-dividend-pool (amount uint))
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set dividend-pool (+ (var-get dividend-pool) amount))
    (ok (var-get dividend-pool))
  )
)

;; ----- Governance Proposals -----

;; Create a new yield policy proposal
(define-public (create-proposal
  (title (string-ascii 64))
  (description (string-ascii 256))
  (proposed-rate uint)
  (proposed-period uint)
)
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (asserts! (>= (ft-get-balance ygt tx-sender) MIN-PROPOSAL-THRESHOLD) ERR-INSUFFICIENT-BALANCE)
    (asserts! (<= proposed-rate MAX-YIELD-RATE) ERR-INVALID-RATE)
    (asserts! (>= proposed-period MIN-PAYOUT-INTERVAL) ERR-INVALID-PERIOD)
    (let (
      (pid     (+ (var-get proposal-count) u1))
      (end-blk (+ stacks-block-height VOTING-PERIOD))
    )
      (map-set proposals { proposal-id: pid }
        {
          proposer:        tx-sender,
          title:           title,
          description:     description,
          proposed-rate:   proposed-rate,
          proposed-period: proposed-period,
          yes-votes:       u0,
          no-votes:        u0,
          start-block:     stacks-block-height,
          end-block:       end-blk,
          executed:        false,
          passed:          false
        }
      )
      (var-set proposal-count pid)
      (ok pid)
    )
  )
)

;; Vote on a proposal (vote-yes = true for yes, false for no)
;; Weight is proportional to the voter's YGT balance at time of vote
(define-public (vote (proposal-id uint) (vote-yes bool))
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (let (
      (proposal     (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (voter-weight (ft-get-balance ygt tx-sender))
    )
      (asserts! (<= stacks-block-height (get end-block proposal)) ERR-PROPOSAL-EXPIRED)
      (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) ERR-ALREADY-VOTED)
      (asserts! (> voter-weight u0) ERR-INSUFFICIENT-BALANCE)
      (map-set votes { proposal-id: proposal-id, voter: tx-sender } { vote: vote-yes })
      (if vote-yes
        (map-set proposals { proposal-id: proposal-id }
          (merge proposal { yes-votes: (+ (get yes-votes proposal) voter-weight) })
        )
        (map-set proposals { proposal-id: proposal-id }
          (merge proposal { no-votes: (+ (get no-votes proposal) voter-weight) })
        )
      )
      (ok voter-weight)
    )
  )
)

;; Execute a passed proposal to enact the new yield policy
(define-public (execute-proposal (proposal-id uint))
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (let (
      (proposal     (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (total-supply (ft-get-supply ygt))
    )
      (asserts! (> stacks-block-height (get end-block proposal))   ERR-PROPOSAL-ACTIVE)
      (asserts! (not (get executed proposal))               ERR-ALREADY-EXECUTED)
      (asserts!
        (has-quorum (get yes-votes proposal) (get no-votes proposal) total-supply)
        ERR-PROPOSAL-NOT-PASSED
      )
      (asserts!
        (has-passed (get yes-votes proposal) (get no-votes proposal))
        ERR-PROPOSAL-NOT-PASSED
      )
      (var-set active-policy-rate   (get proposed-rate proposal))
      (var-set active-policy-period (get proposed-period proposal))
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { executed: true, passed: true })
      )
      (ok true)
    )
  )
)

;; ----- Automated Payout Distribution -----

;; Trigger a payout cycle once the payout period has elapsed.
;; Anyone may call this. The cycle payout = pool * effective-rate / 10000.
(define-public (trigger-payout)
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (asserts!
      (>= (- stacks-block-height (var-get last-payout-block)) (var-get active-policy-period))
      ERR-PAYOUT-TOO-EARLY
    )
    (let (
      (pool           (var-get dividend-pool))
      (total-stk      (var-get total-staked))
      (effective-rate (get-effective-rate))
    )
      (asserts! (> pool u0)      ERR-ZERO-AMOUNT)
      (asserts! (> total-stk u0) ERR-NO-STAKE)
      (let (
        (cycle-payout (/ (* pool effective-rate) BASIS-POINTS-DENOM))
        (pid          (+ (var-get payout-count) u1))
      )
        (asserts! (<= cycle-payout pool) ERR-ZERO-AMOUNT)
        (map-set payout-history { payout-id: pid }
          {
            block-height: stacks-block-height,
            total-payout: cycle-payout,
            rate-applied: effective-rate,
            total-staked: total-stk
          }
        )
        (var-set payout-count      pid)
        (var-set dividend-pool     (- pool cycle-payout))
        (var-set last-payout-block stacks-block-height)
        (ok { payout-id: pid, cycle-payout: cycle-payout, effective-rate: effective-rate })
      )
    )
  )
)

;; Staker claims their proportional share from a completed payout cycle
(define-public (claim-payout (payout-id uint))
  (begin
    (asserts! (var-get initialized) ERR-NOT-INITIALIZED)
    (let (
      (payout-record (unwrap! (map-get? payout-history { payout-id: payout-id }) ERR-PROPOSAL-NOT-FOUND))
      (stake-record  (unwrap! (map-get? stakes { staker: tx-sender }) ERR-NO-STAKE))
    )
      (asserts! (> (get amount stake-record) u0) ERR-NO-STAKE)
      ;; Staker must have been staked before the payout was triggered
      (asserts! (<= (get staked-at-block stake-record) (get block-height payout-record)) ERR-PAYOUT-TOO-EARLY)
      ;; Prevent double-claiming
      (asserts! (< (get last-claim-block stake-record) (get block-height payout-record)) ERR-ALREADY-VOTED)
      (let (
        (share (calculate-share
          (get amount stake-record)
          (get total-staked payout-record)
          (get total-payout payout-record)
        ))
      )
        (asserts! (> share u0) ERR-ZERO-AMOUNT)
        (try! (as-contract (stx-transfer? share tx-sender tx-sender)))
        (map-set stakes { staker: tx-sender }
          (merge stake-record { last-claim-block: (get block-height payout-record) })
        )
        (ok share)
      )
    )
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Full protocol state snapshot
(define-read-only (get-protocol-info)
  {
    initialized:          (var-get initialized),
    oracle-address:       (var-get oracle-address),
    current-yield-rate:   (var-get current-yield-rate),
    last-oracle-update:   (var-get last-oracle-update),
    active-policy-rate:   (var-get active-policy-rate),
    active-policy-period: (var-get active-policy-period),
    dividend-pool:        (var-get dividend-pool),
    total-staked:         (var-get total-staked),
    last-payout-block:    (var-get last-payout-block),
    proposal-count:       (var-get proposal-count),
    payout-count:         (var-get payout-count)
  }
)

;; Fetch a proposal by ID
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Fetch a staker's current stake record
(define-read-only (get-stake (staker principal))
  (map-get? stakes { staker: staker })
)

;; Fetch a voter's recorded vote on a proposal
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Fetch a payout record by ID
(define-read-only (get-payout (payout-id uint))
  (map-get? payout-history { payout-id: payout-id })
)

;; YGT balance of any principal
(define-read-only (get-ygt-balance (account principal))
  (ft-get-balance ygt account)
)

;; Total YGT in circulation
(define-read-only (get-total-supply)
  (ft-get-supply ygt)
)

;; Estimate a staker's claim from a specific payout cycle
(define-read-only (estimate-claim (staker principal) (payout-id uint))
  (let (
    (payout-record (map-get? payout-history { payout-id: payout-id }))
    (stake-record  (map-get? stakes { staker: staker }))
  )
    (if (and (is-some payout-record) (is-some stake-record))
      (some (calculate-share
        (get amount (unwrap-panic stake-record))
        (get total-staked (unwrap-panic payout-record))
        (get total-payout (unwrap-panic payout-record))
      ))
      none
    )
  )
)

;; Forecast the next payout cycle given current state
(define-read-only (estimate-next-payout)
  (let (
    (pool           (var-get dividend-pool))
    (effective-rate (get-effective-rate))
    (period         (var-get active-policy-period))
    (last-payout    (var-get last-payout-block))
    (next-payout    (+ last-payout period))
  )
    {
      dividend-pool:        pool,
      effective-rate:       effective-rate,
      estimated-payout:     (/ (* pool effective-rate) BASIS-POINTS-DENOM),
      blocks-until-payout:  (if (>= stacks-block-height next-payout) u0 (- next-payout stacks-block-height))
    }
  )
)

;; Check whether a proposal is within its active voting window
(define-read-only (is-proposal-active (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal (<= stacks-block-height (get end-block proposal))
    false
  )
)
