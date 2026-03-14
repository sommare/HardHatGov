;; title: HardHatGov
;; version: 1.0.0
;; summary: Municipal construction approval and public-works governance contract
;; description: HardHatGov governs municipal construction approvals and
;;              public-works initiative selection through transparent ballot mechanics.
;;              Registered participants may submit proposals, cast ballots, and
;;              finalize outcomes once a voting period has concluded.

;; ============================================================
;; Constants
;; ============================================================

;; Proposal types
(define-constant PROPOSAL-TYPE-CONSTRUCTION u1)
(define-constant PROPOSAL-TYPE-PUBLIC-WORKS  u2)

;; Proposal lifecycle statuses
(define-constant STATUS-ACTIVE   u1)
(define-constant STATUS-APPROVED u2)
(define-constant STATUS-REJECTED u3)
(define-constant STATUS-EXPIRED  u4)   ;; closed without reaching quorum

;; Voting configuration
(define-constant VOTING-PERIOD        u1440)  ;; ~10 days at ~144 blocks/day
(define-constant MIN-QUORUM           u3)     ;; minimum votes required to finalise
(define-constant APPROVAL-THRESHOLD   u66)    ;; percentage of yes-votes required (66 %)

;; Contract deployer is the initial administrator
(define-constant CONTRACT-OWNER tx-sender)

;; ---- Error codes ----
(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-PROPOSAL-NOT-FOUND    (err u101))
(define-constant ERR-ALREADY-VOTED         (err u102))
(define-constant ERR-VOTING-CLOSED         (err u103))
(define-constant ERR-VOTING-STILL-OPEN     (err u104))
(define-constant ERR-INVALID-PROPOSAL-TYPE (err u105))
(define-constant ERR-ALREADY-FINALIZED     (err u106))
(define-constant ERR-EMPTY-TITLE           (err u107))
(define-constant ERR-EMPTY-DESCRIPTION     (err u108))
(define-constant ERR-ALREADY-REGISTERED    (err u109))

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var proposal-count    uint u0)
(define-data-var total-votes-cast  uint u0)
(define-data-var total-approved    uint u0)
(define-data-var total-rejected    uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Core proposal storage
(define-map proposals
  { proposal-id: uint }
  {
    proposer:       principal,
    proposal-type:  uint,               ;; PROPOSAL-TYPE-CONSTRUCTION | PROPOSAL-TYPE-PUBLIC-WORKS
    title:          (string-ascii 100),
    description:    (string-ascii 500),
    location:       (string-ascii 100),
    estimated-cost: uint,               ;; in microSTX
    status:         uint,
    yes-votes:      uint,
    no-votes:       uint,
    start-block:    uint,
    end-block:      uint,
    finalized-at:   uint                ;; 0 while still active
  }
)

;; One record per (proposal, voter) pair
(define-map vote-records
  { proposal-id: uint, voter: principal }
  {
    vote:      bool,   ;; true = yes / for approval
    voted-at:  uint    ;; stacks-block-height at time of vote
  }
)

;; Participant registry - only registered voters may propose or vote
(define-map registered-voters
  { voter: principal }
  { registered-at: uint }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-registered (voter principal))
  (is-some (map-get? registered-voters { voter: voter }))
)

;; Returns the whole-number percentage of yes-votes out of total.
(define-private (approval-pct (yes uint) (total uint))
  (if (is-eq total u0)
    u0
    (/ (* yes u100) total)
  )
)

;; ============================================================
;; Public Functions
;; ============================================================

;; --- Voter Registration ---

;; Any principal may self-register to participate in governance.
(define-public (register-voter)
  (begin
    (asserts! (not (is-registered tx-sender)) ERR-ALREADY-REGISTERED)
    (map-set registered-voters
      { voter: tx-sender }
      { registered-at: stacks-block-height }
    )
    (ok true)
  )
)

;; The contract owner may register a voter on their behalf (e.g. whitelisted entities).
(define-public (register-voter-by-admin (voter principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (map-set registered-voters
      { voter: voter }
      { registered-at: stacks-block-height }
    )
    (ok true)
  )
)

;; --- Proposal Submission ---

;; Submit a new construction-approval or public-works initiative proposal.
;; Voting opens immediately and runs for VOTING-PERIOD blocks.
(define-public (submit-proposal
    (proposal-type  uint)
    (title          (string-ascii 100))
    (description    (string-ascii 500))
    (location       (string-ascii 100))
    (estimated-cost uint))
  (let (
    (new-id    (+ (var-get proposal-count) u1))
    (start-blk stacks-block-height)
    (end-blk   (+ stacks-block-height VOTING-PERIOD))
  )
    (asserts! (is-registered tx-sender)                          ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq proposal-type PROPOSAL-TYPE-CONSTRUCTION)
                  (is-eq proposal-type PROPOSAL-TYPE-PUBLIC-WORKS))
              ERR-INVALID-PROPOSAL-TYPE)
    (asserts! (> (len title) u0)       ERR-EMPTY-TITLE)
    (asserts! (> (len description) u0) ERR-EMPTY-DESCRIPTION)

    (map-set proposals
      { proposal-id: new-id }
      {
        proposer:       tx-sender,
        proposal-type:  proposal-type,
        title:          title,
        description:    description,
        location:       location,
        estimated-cost: estimated-cost,
        status:         STATUS-ACTIVE,
        yes-votes:      u0,
        no-votes:       u0,
        start-block:    start-blk,
        end-block:      end-blk,
        finalized-at:   u0
      }
    )
    (var-set proposal-count new-id)
    (ok new-id)
  )
)

;; --- Ballot Casting ---

;; Cast a ballot on an active proposal.
;; `vote` = true  -> yes / approve
;; `vote` = false -> no  / reject
(define-public (cast-vote (proposal-id uint) (vote bool))
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id })
                       ERR-PROPOSAL-NOT-FOUND))
  )
    (asserts! (is-registered tx-sender)                             ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE)           ERR-VOTING-CLOSED)
    (asserts! (<= stacks-block-height (get end-block proposal))     ERR-VOTING-CLOSED)
    (asserts! (is-none (map-get? vote-records
                        { proposal-id: proposal-id, voter: tx-sender }))
              ERR-ALREADY-VOTED)

    ;; Record the ballot
    (map-set vote-records
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote, voted-at: stacks-block-height }
    )

    ;; Update the running tally
    (if vote
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { yes-votes: (+ (get yes-votes proposal) u1) }))
      (map-set proposals { proposal-id: proposal-id }
        (merge proposal { no-votes: (+ (get no-votes proposal) u1) }))
    )

    (var-set total-votes-cast (+ (var-get total-votes-cast) u1))
    (ok true)
  )
)

;; --- Proposal Finalisation ---

;; Close a proposal after its voting window has elapsed and determine the outcome.
;; Anyone may call this function once the end-block has passed.
;;   - Quorum not reached -> STATUS-EXPIRED
;;   - yes-votes >= APPROVAL-THRESHOLD % of total -> STATUS-APPROVED
;;   - otherwise                                  -> STATUS-REJECTED
(define-public (finalize-proposal (proposal-id uint))
  (let (
    (proposal   (unwrap! (map-get? proposals { proposal-id: proposal-id })
                         ERR-PROPOSAL-NOT-FOUND))
    (yes        (get yes-votes proposal))
    (no         (get no-votes  proposal))
    (total      (+ yes no))
    (pct        (approval-pct yes total))
  )
    (asserts! (is-eq (get status proposal) STATUS-ACTIVE)       ERR-ALREADY-FINALIZED)
    (asserts! (> stacks-block-height (get end-block proposal))  ERR-VOTING-STILL-OPEN)

    (if (< total MIN-QUORUM)
      ;; Quorum not reached - proposal expires without effect
      (begin
        (map-set proposals { proposal-id: proposal-id }
          (merge proposal { status: STATUS-EXPIRED, finalized-at: stacks-block-height }))
        (ok STATUS-EXPIRED)
      )
      ;; Quorum reached - apply threshold check
      (if (>= pct APPROVAL-THRESHOLD)
        (begin
          (map-set proposals { proposal-id: proposal-id }
            (merge proposal { status: STATUS-APPROVED, finalized-at: stacks-block-height }))
          (var-set total-approved (+ (var-get total-approved) u1))
          (ok STATUS-APPROVED)
        )
        (begin
          (map-set proposals { proposal-id: proposal-id }
            (merge proposal { status: STATUS-REJECTED, finalized-at: stacks-block-height }))
          (var-set total-rejected (+ (var-get total-rejected) u1))
          (ok STATUS-REJECTED)
        )
      )
    )
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

;; Returns full details for a proposal, or none if it does not exist.
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Returns a voter's ballot for a given proposal, or none if they have not voted.
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? vote-records { proposal-id: proposal-id, voter: voter })
)

;; Returns true when the principal is a registered participant.
(define-read-only (is-voter (voter principal))
  (is-registered voter)
)

;; Returns a live vote tally for an active proposal.
(define-read-only (get-vote-tally (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (let (
        (yes   (get yes-votes proposal))
        (no    (get no-votes  proposal))
        (total (+ yes no))
      )
        (ok {
          yes-votes:      yes,
          no-votes:       no,
          total-votes:    total,
          approval-pct:   (approval-pct yes total),
          quorum-reached: (>= total MIN-QUORUM)
        })
      )
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; Returns true when a proposal's voting window is still open.
(define-read-only (is-voting-open (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (and
        (is-eq (get status proposal) STATUS-ACTIVE)
        (<= stacks-block-height (get end-block proposal))
      )
    false
  )
)

;; Returns the total number of proposals ever submitted.
(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

;; Returns aggregate governance metrics.
(define-read-only (get-governance-stats)
  {
    total-proposals:       (var-get proposal-count),
    total-votes-cast:      (var-get total-votes-cast),
    total-approved:        (var-get total-approved),
    total-rejected:        (var-get total-rejected),
    voting-period-blocks:  VOTING-PERIOD,
    min-quorum:            MIN-QUORUM,
    approval-threshold-pct: APPROVAL-THRESHOLD
  }
)
