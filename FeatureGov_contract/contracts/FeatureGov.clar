;; title: FeatureGov
;; version: 1.0.0
;; summary: User feedback aggregation with token-weighted voting and oracle-fed usage analytics for prioritization
;; description: FeatureGov enables decentralized feature prioritization by allowing token holders to submit
;;   feature requests, cast token-weighted votes, and receive oracle-sourced usage analytics that influence
;;   a composite priority score for each feature.

;; traits
;;

;; ============================================================
;; token definitions
;; ============================================================

;; Governance token (fungible) for weighted voting
(define-fungible-token gov-token)

;; ============================================================
;; constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-FEATURE-NOT-FOUND     (err u101))
(define-constant ERR-ALREADY-VOTED         (err u102))
(define-constant ERR-INSUFFICIENT-TOKENS   (err u103))
(define-constant ERR-INVALID-SCORE         (err u104))
(define-constant ERR-FEATURE-CLOSED        (err u105))
(define-constant ERR-INVALID-TITLE         (err u106))
(define-constant ERR-NOT-ORACLE            (err u107))
(define-constant ERR-ZERO-VOTES            (err u108))

;; Voting weight and scoring constants
(define-constant MIN-VOTE-TOKENS      u1)    ;; Minimum tokens needed to vote
(define-constant MAX-USAGE-SCORE      u100)  ;; Oracle usage score ceiling (0-100)
(define-constant INITIAL-TOKEN-GRANT  u1000) ;; Tokens minted on first registration

;; Priority formula weights (out of 100)
;; priority = (vote_score * 70 + usage_score * 30) / 100
(define-constant VOTE-WEIGHT-FACTOR   u70)
(define-constant USAGE-WEIGHT-FACTOR  u30)

;; Normalisation reference: 10 000 committed tokens => vote_score 100
(define-constant VOTE-SCORE-REFERENCE u10000)

;; ============================================================
;; data vars
;; ============================================================

(define-data-var feature-id-nonce uint u0)
(define-data-var oracle-address    principal CONTRACT-OWNER)
(define-data-var contract-paused   bool false)

;; ============================================================
;; data maps
;; ============================================================

;; Core feature storage
(define-map features
  { feature-id: uint }
  {
    title:          (string-ascii 100),
    description:    (string-utf8 500),
    submitter:      principal,
    vote-count:     uint,   ;; number of unique voters
    total-weight:   uint,   ;; sum of gov-tokens committed to votes
    usage-score:    uint,   ;; oracle-supplied usage metric 0-100
    priority-score: uint,   ;; composite score
    is-open:        bool,   ;; false = closed / resolved
    created-at:     uint    ;; block height at submission
  }
)

;; Prevent double-voting: one vote per (voter, feature) pair
(define-map user-votes
  { voter: principal, feature-id: uint }
  { weight: uint }   ;; tokens committed
)

;; Track registered users
(define-map user-registry
  { user: principal }
  { registered: bool }
)

;; ============================================================
;; private functions
;; ============================================================

;; Recalculate composite priority score after a vote or oracle update
(define-private (recalculate-priority (feature-id uint))
  (match (map-get? features { feature-id: feature-id })
    feature
      (let (
        (total-w    (get total-weight feature))
        (usage-s    (get usage-score  feature))
        ;; Normalise vote weight: cap at VOTE-SCORE-REFERENCE => 100
        (vote-score (if (> total-w u0)
                      (if (>= total-w VOTE-SCORE-REFERENCE)
                        u100
                        (/ (* total-w u100) VOTE-SCORE-REFERENCE))
                      u0))
        (composite  (/ (+ (* vote-score VOTE-WEIGHT-FACTOR)
                          (* usage-s   USAGE-WEIGHT-FACTOR))
                       u100))
      )
      (map-set features
        { feature-id: feature-id }
        (merge feature { priority-score: composite }))
      composite)
    u0  ;; feature not found - return 0
  )
)

;; Auto-register caller and mint governance tokens on first interaction
(define-private (ensure-registered (user principal))
  (match (map-get? user-registry { user: user })
    existing true
    (begin
      (map-set user-registry { user: user } { registered: true })
      (unwrap-panic (ft-mint? gov-token INITIAL-TOKEN-GRANT user))
      true)
  )
)

;; ============================================================
;; public functions
;; ============================================================

;; ---------------------------------------------------------------------------
;; Feature submission
;; ---------------------------------------------------------------------------

;; Submit a new feature request.
;; Callers are auto-registered and receive governance tokens on first use.
(define-public (submit-feature
    (title       (string-ascii 100))
    (description (string-utf8 500)))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> (len title) u0) ERR-INVALID-TITLE)
    (ensure-registered tx-sender)
    (let ((new-id (+ (var-get feature-id-nonce) u1)))
      (var-set feature-id-nonce new-id)
      (map-set features
        { feature-id: new-id }
        {
          title:          title,
          description:    description,
          submitter:      tx-sender,
          vote-count:     u0,
          total-weight:   u0,
          usage-score:    u0,
          priority-score: u0,
          is-open:        true,
          created-at:     stacks-block-height
        })
      (ok new-id))
  )
)

;; ---------------------------------------------------------------------------
;; Voting
;; ---------------------------------------------------------------------------

;; Cast a token-weighted vote on an open feature.
;; token-amount: the number of governance tokens to commit to this vote.
(define-public (vote-on-feature
    (feature-id   uint)
    (token-amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (ensure-registered tx-sender)
    (asserts! (>= token-amount MIN-VOTE-TOKENS) ERR-INSUFFICIENT-TOKENS)
    (asserts! (>= (ft-get-balance gov-token tx-sender) token-amount) ERR-INSUFFICIENT-TOKENS)
    (asserts! (is-none (map-get? user-votes { voter: tx-sender, feature-id: feature-id }))
              ERR-ALREADY-VOTED)
    (match (map-get? features { feature-id: feature-id })
      feature
        (begin
          (asserts! (get is-open feature) ERR-FEATURE-CLOSED)
          ;; Lock voting tokens in the contract
          (try! (ft-transfer? gov-token token-amount tx-sender (as-contract tx-sender)))
          ;; Record the vote
          (map-set user-votes
            { voter: tx-sender, feature-id: feature-id }
            { weight: token-amount })
          ;; Update feature tallies
          (map-set features
            { feature-id: feature-id }
            (merge feature {
              vote-count:   (+ (get vote-count feature) u1),
              total-weight: (+ (get total-weight feature) token-amount)
            }))
          (ok (recalculate-priority feature-id)))
      ERR-FEATURE-NOT-FOUND)
  )
)

;; Retract a previously cast vote and reclaim committed tokens.
(define-public (retract-vote (feature-id uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (match (map-get? user-votes { voter: tx-sender, feature-id: feature-id })
      vote-record
        (match (map-get? features { feature-id: feature-id })
          feature
            (begin
              (asserts! (get is-open feature) ERR-FEATURE-CLOSED)
              (let ((locked-tokens (get weight vote-record)))
                ;; Return tokens to voter
                (try! (as-contract (ft-transfer? gov-token locked-tokens tx-sender tx-sender)))
                ;; Remove vote record
                (map-delete user-votes { voter: tx-sender, feature-id: feature-id })
                ;; Update tallies (guard against underflow)
                (map-set features
                  { feature-id: feature-id }
                  (merge feature {
                    vote-count:   (if (> (get vote-count feature) u0)
                                    (- (get vote-count feature) u1) u0),
                    total-weight: (if (>= (get total-weight feature) locked-tokens)
                                    (- (get total-weight feature) locked-tokens) u0)
                  }))
                (ok (recalculate-priority feature-id))))
          ERR-FEATURE-NOT-FOUND)
      ERR-ZERO-VOTES)
  )
)

;; ---------------------------------------------------------------------------
;; Oracle integration
;; ---------------------------------------------------------------------------

;; Oracle-only: push a usage analytics score (0-100) for a feature.
;; This updates the oracle-fed component of the composite priority score.
(define-public (update-usage-score
    (feature-id  uint)
    (usage-score uint))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-address)) ERR-NOT-ORACLE)
    (asserts! (<= usage-score MAX-USAGE-SCORE) ERR-INVALID-SCORE)
    (match (map-get? features { feature-id: feature-id })
      feature
        (begin
          (map-set features
            { feature-id: feature-id }
            (merge feature { usage-score: usage-score }))
          (ok (recalculate-priority feature-id)))
      ERR-FEATURE-NOT-FOUND)
  )
)

;; ---------------------------------------------------------------------------
;; Admin functions
;; ---------------------------------------------------------------------------

;; Owner: update the oracle address
(define-public (set-oracle (new-oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set oracle-address new-oracle)
    (ok true)
  )
)

;; Owner: close a feature (e.g. shipped or rejected)
(define-public (close-feature (feature-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (match (map-get? features { feature-id: feature-id })
      feature
        (begin
          (map-set features
            { feature-id: feature-id }
            (merge feature { is-open: false }))
          (ok true))
      ERR-FEATURE-NOT-FOUND)
  )
)

;; Owner: pause or unpause the contract
(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-paused paused)
    (ok true)
  )
)

;; Owner: mint additional governance tokens (e.g. for new participants or incentives)
(define-public (mint-tokens (recipient principal) (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ft-mint? gov-token amount recipient)
  )
)

;; ============================================================
;; read only functions
;; ============================================================

;; Return all stored data for a single feature
(define-read-only (get-feature (feature-id uint))
  (map-get? features { feature-id: feature-id })
)

;; Return only the composite priority score for a feature
(define-read-only (get-priority-score (feature-id uint))
  (match (map-get? features { feature-id: feature-id })
    feature (ok (get priority-score feature))
    ERR-FEATURE-NOT-FOUND)
)

;; Check whether a user has voted on a feature and the weight committed
(define-read-only (get-user-vote (voter principal) (feature-id uint))
  (map-get? user-votes { voter: voter, feature-id: feature-id })
)

;; Return the governance token balance of an address
(define-read-only (get-token-balance (account principal))
  (ft-get-balance gov-token account)
)

;; Return the current total supply of governance tokens
(define-read-only (get-total-supply)
  (ft-get-supply gov-token)
)

;; Return oracle address, pause status, and total features submitted
(define-read-only (get-contract-info)
  {
    oracle:         (var-get oracle-address),
    paused:         (var-get contract-paused),
    total-features: (var-get feature-id-nonce)
  }
)

;; Check if a user is registered
(define-read-only (is-registered (user principal))
  (is-some (map-get? user-registry { user: user }))
)
