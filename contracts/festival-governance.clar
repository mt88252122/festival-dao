;; Festival DAO - Tokenized Music Festival Governance Contract
;; Enables community-driven decision making for festival planning

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-insufficient-balance (err u101))
(define-constant err-already-voted (err u102))
(define-constant err-proposal-not-found (err u103))
(define-constant err-voting-closed (err u104))
(define-constant err-insufficient-tokens (err u105))
(define-constant err-invalid-category (err u106))
(define-constant err-proposal-not-active (err u107))
(define-constant err-transfer-failed (err u108))
(define-constant err-self-transfer (err u109))
(define-constant err-zero-amount (err u110))
(define-constant err-proposal-already-executed (err u111))

;; Governance parameters
(define-constant min-proposal-tokens u1000)
(define-constant voting-period u1440) ;; blocks (~10 days)
(define-constant quorum-percentage u20) ;; 20% of total supply
(define-constant max-token-distribution u10000)

;; Data Variables
(define-data-var total-supply uint u0)
(define-data-var proposal-count uint u0)
(define-data-var total-distributed uint u0)

;; Proposal categories
(define-constant category-artist u1)
(define-constant category-stage-design u2)
(define-constant category-logistics u3)
(define-constant category-general u4)

;; Data Maps
(define-map token-balances principal uint)
(define-map proposals 
  uint 
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    category: uint,
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool,
    active: bool
  }
)

(define-map votes 
  { proposal-id: uint, voter: principal } 
  { amount: uint, support: bool }
)

(define-map voter-participation
  principal
  { proposals-created: uint, votes-cast: uint }
)

;; Read-only functions

(define-read-only (get-balance (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? proposals proposal-id))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-proposal-count)
  (ok (var-get proposal-count))
)

(define-read-only (calculate-quorum)
  (ok (/ (* (var-get total-supply) quorum-percentage) u100))
)

(define-read-only (is-proposal-passed (proposal-id uint))
  (let
    (
      (proposal-data (unwrap! (map-get? proposals proposal-id) (err err-proposal-not-found)))
      (total-votes (+ (get votes-for proposal-data) (get votes-against proposal-data)))
      (required-quorum (/ (* (var-get total-supply) quorum-percentage) u100))
    )
    (ok (and 
      (>= total-votes required-quorum)
      (> (get votes-for proposal-data) (get votes-against proposal-data))
    ))
  )
)

(define-read-only (get-voting-power (account principal))
  (ok (default-to u0 (map-get? token-balances account)))
)

(define-read-only (get-participation-stats (account principal))
  (ok (default-to 
    { proposals-created: u0, votes-cast: u0 }
    (map-get? voter-participation account)
  ))
)

(define-read-only (is-voting-active (proposal-id uint))
  (let
    (
      (proposal-data (unwrap! (map-get? proposals proposal-id) (err err-proposal-not-found)))
      (current-height stacks-block-height)
    )
    (ok (and
      (get active proposal-data)
      (<= current-height (get end-block proposal-data))
    ))
  )
)

(define-read-only (get-proposal-status (proposal-id uint))
  (let
    (
      (proposal-data (unwrap! (map-get? proposals proposal-id) (err err-proposal-not-found)))
      (current-height stacks-block-height)
      (is-active (and 
        (get active proposal-data) 
        (<= current-height (get end-block proposal-data))
      ))
      (total-votes (+ (get votes-for proposal-data) (get votes-against proposal-data)))
      (required-quorum (/ (* (var-get total-supply) quorum-percentage) u100))
      (passed (and 
        (>= total-votes required-quorum)
        (> (get votes-for proposal-data) (get votes-against proposal-data))
      ))
    )
    (ok {
      is-active: is-active,
      is-passed: passed,
      executed: (get executed proposal-data),
      votes-for: (get votes-for proposal-data),
      votes-against: (get votes-against proposal-data),
      total-votes: total-votes,
      quorum-met: (>= total-votes required-quorum)
    })
  )
)

;; Private functions

(define-private (update-participation (account principal) (increment-proposals bool) (increment-votes bool))
  (let
    (
      (current-stats (default-to 
        { proposals-created: u0, votes-cast: u0 }
        (map-get? voter-participation account)
      ))
    )
    (map-set voter-participation account {
      proposals-created: (if increment-proposals 
        (+ (get proposals-created current-stats) u1)
        (get proposals-created current-stats)
      ),
      votes-cast: (if increment-votes
        (+ (get votes-cast current-stats) u1)
        (get votes-cast current-stats)
      )
    })
    (ok true)
  )
)

;; Public functions

(define-public (distribute-tokens (recipient principal) (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-zero-amount)
    (asserts! (<= amount max-token-distribution) err-insufficient-tokens)
    (let
      (
        (current-balance (default-to u0 (map-get? token-balances recipient)))
        (new-balance (+ current-balance amount))
        (new-total (+ (var-get total-supply) amount))
      )
      (map-set token-balances recipient new-balance)
      (var-set total-supply new-total)
      (var-set total-distributed (+ (var-get total-distributed) amount))
      (ok new-balance)
    )
  )
)

(define-public (transfer (amount uint) (sender principal) (recipient principal))
  (let
    (
      (sender-balance (default-to u0 (map-get? token-balances sender)))
    )
    (asserts! (is-eq tx-sender sender) err-owner-only)
    (asserts! (not (is-eq sender recipient)) err-self-transfer)
    (asserts! (> amount u0) err-zero-amount)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (let
      (
        (recipient-balance (default-to u0 (map-get? token-balances recipient)))
      )
      (map-set token-balances sender (- sender-balance amount))
      (map-set token-balances recipient (+ recipient-balance amount))
      (ok true)
    )
  )
)

(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)) (category uint))
  (let
    (
      (proposer-balance (default-to u0 (map-get? token-balances tx-sender)))
      (new-proposal-id (+ (var-get proposal-count) u1))
      (current-height stacks-block-height)
    )
    (asserts! (>= proposer-balance min-proposal-tokens) err-insufficient-tokens)
    (asserts! (or 
      (is-eq category category-artist)
      (or (is-eq category category-stage-design)
        (or (is-eq category category-logistics)
          (is-eq category category-general)
        )
      )
    ) err-invalid-category)
    (map-set proposals new-proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      category: category,
      votes-for: u0,
      votes-against: u0,
      start-block: current-height,
      end-block: (+ current-height voting-period),
      executed: false,
      active: true
    })
    (var-set proposal-count new-proposal-id)
    (unwrap! (update-participation tx-sender true false) err-transfer-failed)
    (ok new-proposal-id)
  )
)

(define-public (vote (proposal-id uint) (support bool) (token-amount uint))
  (let
    (
      (proposal-data (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (voter-balance (default-to u0 (map-get? token-balances tx-sender)))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
      (current-height stacks-block-height)
    )
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (get active proposal-data) err-proposal-not-active)
    (asserts! (<= current-height (get end-block proposal-data)) err-voting-closed)
    (asserts! (> token-amount u0) err-zero-amount)
    (asserts! (>= voter-balance token-amount) err-insufficient-balance)
    (map-set votes 
      { proposal-id: proposal-id, voter: tx-sender }
      { amount: token-amount, support: support }
    )
    (map-set proposals proposal-id
      (merge proposal-data {
        votes-for: (if support 
          (+ (get votes-for proposal-data) token-amount)
          (get votes-for proposal-data)
        ),
        votes-against: (if support
          (get votes-against proposal-data)
          (+ (get votes-against proposal-data) token-amount)
        )
      })
    )
    (unwrap! (update-participation tx-sender false true) err-transfer-failed)
    (ok true)
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal-data (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (current-height stacks-block-height)
      (total-votes (+ (get votes-for proposal-data) (get votes-against proposal-data)))
      (required-quorum (/ (* (var-get total-supply) quorum-percentage) u100))
      (passed (and 
        (>= total-votes required-quorum)
        (> (get votes-for proposal-data) (get votes-against proposal-data))
      ))
    )
    (asserts! (get active proposal-data) err-proposal-not-active)
    (asserts! (> current-height (get end-block proposal-data)) err-voting-closed)
    (map-set proposals proposal-id
      (merge proposal-data { active: false })
    )
    (ok passed)
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal-data (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
      (total-votes (+ (get votes-for proposal-data) (get votes-against proposal-data)))
      (required-quorum (/ (* (var-get total-supply) quorum-percentage) u100))
      (passed (and 
        (>= total-votes required-quorum)
        (> (get votes-for proposal-data) (get votes-against proposal-data))
      ))
    )
    (asserts! (not (get active proposal-data)) err-proposal-not-active)
    (asserts! (not (get executed proposal-data)) err-proposal-already-executed)
    (asserts! passed err-voting-closed)
    (map-set proposals proposal-id
      (merge proposal-data { executed: true })
    )
    (ok true)
  )
)

(define-public (withdraw-tokens (amount uint))
  (let
    (
      (sender-balance (default-to u0 (map-get? token-balances tx-sender)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-zero-amount)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (map-set token-balances tx-sender (- sender-balance amount))
    (var-set total-supply (- (var-get total-supply) amount))
    (ok true)
  )
)

;; title: festival-governance
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

