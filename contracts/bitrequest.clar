;; Title: BitRequest - Decentralized Bitcoin Payment Request Protocol
;;
;; Summary:
;; BitRequest enables seamless Bitcoin payment requests on Stacks Layer 2,
;; providing a trustless protocol for creating, managing, and fulfilling
;; payment obligations with automatic expiration and state management.
;;
;; Description:
;; This smart contract implements a comprehensive payment request system
;; that leverages sBTC (Stacked Bitcoin) for secure, programmable Bitcoin
;; transactions. Users can create time-bound payment requests with custom
;; amounts, memos, and recipients. The protocol ensures payment integrity
;; through automated state transitions, prevents double-spending, and
;; provides efficient indexing for both creators and recipients.
;;
;; Key Features:
;; - Trustless payment request creation and fulfillment
;; - Automatic expiration handling with configurable timeouts
;; - Comprehensive indexing for efficient query operations
;; - Anti-spam protection with minimum payment thresholds
;; - Event-driven architecture for external integrations
;; - Emergency pause functionality for contract security

;; ERROR CODES

(define-constant ERR-TAG-EXISTS u100)
(define-constant ERR-NOT-PENDING u101)
(define-constant ERR-INSUFFICIENT-FUNDS u102)
(define-constant ERR-NOT-FOUND u103)
(define-constant ERR-UNAUTHORIZED u104)
(define-constant ERR-EXPIRED u105)
(define-constant ERR-INVALID-AMOUNT u106)
(define-constant ERR-EMPTY-MEMO u107)
(define-constant ERR-MAX-EXPIRATION-EXCEEDED u108)
(define-constant ERR-INVALID-RECIPIENT u109)
(define-constant ERR-SELF-PAYMENT u110)

;; STATE CONSTANTS

(define-constant STATE-PENDING "pending")
(define-constant STATE-PAID "paid")
(define-constant STATE-EXPIRED "expired")
(define-constant STATE-CANCELED "canceled")

;; CONTRACT CONFIGURATION

;; sBTC token contract address for Bitcoin-backed transactions
(define-constant SBTC-CONTRACT 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token)

;; Contract deployer for administrative functions
(define-constant CONTRACT-DEPLOYER tx-sender)

;; Maximum expiration time (30 days in blocks, ~10 min per block)
(define-constant MAX-EXPIRATION-BLOCKS u4320)

;; Maximum number of requests per user for efficient indexing
(define-constant MAX-REQUESTS-PER-USER u100)

;; Minimum payment amount to prevent spam (0.00001 sBTC = 1,000 satoshis)
(define-constant MIN-PAYMENT-AMOUNT u1000)

;; DATA STORAGE MAPS

;; Core payment request storage with comprehensive metadata
(define-map payment-requests
  { id: uint }
  {
    creator: principal,
    recipient: principal,
    amount: uint,
    created-at: uint,
    expires-at: uint,
    memo: (optional (string-ascii 256)),
    state: (string-ascii 16),
    payment-tx: (optional (buff 32)),
    payment-block: (optional uint),
  }
)

;; Creator index for efficient querying of user-created requests
(define-map creator-index
  { creator: principal }
  {
    request-ids: (list 100 uint),
    count: uint,
  }
)

;; Recipient index for efficient querying of incoming requests
(define-map recipient-index
  { recipient: principal }
  {
    request-ids: (list 100 uint),
    count: uint,
  }
)

;; Contract analytics and statistics
(define-map contract-stats
  { key: (string-ascii 32) }
  { value: uint }
)

;; STATE VARIABLES

(define-data-var request-counter uint u0)
(define-data-var contract-paused bool false)

;; INTERNAL HELPER FUNCTIONS

;; Validate and sanitize memo input - returns a safe memo or none
(define-private (get-safe-memo (memo (optional (string-ascii 256))))
  (match memo
    some-memo (if (and (> (len some-memo) u0) (<= (len some-memo) u256))
      (some some-memo)
      none
    )
    none
  )
)

;; Add request ID to creator's index for efficient lookups
(define-private (add-to-creator-index
    (creator principal)
    (request-id uint)
  )
  (let (
      (current-data (default-to {
        request-ids: (list),
        count: u0,
      }
        (map-get? creator-index { creator: creator })
      ))
      (current-list (get request-ids current-data))
      (current-count (get count current-data))
    )
    (match (as-max-len? (append current-list request-id) u100)
      new-list (begin
        (map-set creator-index { creator: creator } {
          request-ids: new-list,
          count: (+ current-count u1),
        })
        true
      )
      false
    )
  )
)

;; Add request ID to recipient's index for efficient lookups
(define-private (add-to-recipient-index
    (recipient principal)
    (request-id uint)
  )
  (let (
      (current-data (default-to {
        request-ids: (list),
        count: u0,
      }
        (map-get? recipient-index { recipient: recipient })
      ))
      (current-list (get request-ids current-data))
      (current-count (get count current-data))
    )
    (match (as-max-len? (append current-list request-id) u100)
      new-list (begin
        (map-set recipient-index { recipient: recipient } {
          request-ids: new-list,
          count: (+ current-count u1),
        })
        true
      )
      false
    )
  )
)

;; Check if payment request has expired based on current block height
(define-private (is-request-expired (expires-at uint))
  (>= stacks-block-height expires-at)
)

;; Increment contract statistics for analytics
(define-private (increment-stat (stat-key (string-ascii 32)))
  (let ((current-value (default-to u0 (get value (map-get? contract-stats { key: stat-key })))))
    (map-set contract-stats { key: stat-key } { value: (+ current-value u1) })
  )
)

;; Safe helper for batch operations to prevent errors
(define-private (get-request-safe (request-id uint))
  (map-get? payment-requests { id: request-id })
)

;; READ-ONLY FUNCTIONS

;; Get current request counter for tracking total requests
(define-read-only (get-request-counter)
  (var-get request-counter)
)

;; Get specific payment request details by ID
(define-read-only (get-payment-request (request-id uint))
  (match (map-get? payment-requests { id: request-id })
    request-data (ok request-data)
    (err ERR-NOT-FOUND)
  )
)

;; Get all requests created by a specific user
(define-read-only (get-creator-requests (creator principal))
  (match (map-get? creator-index { creator: creator })
    index-data (ok (get request-ids index-data))
    (ok (list))
  )
)

;; Get all requests where user is the recipient
(define-read-only (get-recipient-requests (recipient principal))
  (match (map-get? recipient-index { recipient: recipient })
    index-data (ok (get request-ids index-data))
    (ok (list))
  )
)

;; Check if a request can be marked as expired
(define-read-only (can-expire-request (request-id uint))
  (match (map-get? payment-requests { id: request-id })
    request-data (if (and
        (is-eq (get state request-data) STATE-PENDING)
        (is-request-expired (get expires-at request-data))
      )
      (ok true)
      (ok false)
    )
    (err ERR-NOT-FOUND)
  )
)

;; Get contract statistics for analytics
(define-read-only (get-contract-stats (stat-key (string-ascii 32)))
  (match (map-get? contract-stats { key: stat-key })
    stat-data (ok (get value stat-data))
    (ok u0)
  )
)

;; Get current contract pause status
(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Batch retrieve multiple requests for efficient frontend operations
(define-read-only (get-multiple-requests (request-ids (list 20 uint)))
  (ok (map get-request-safe request-ids))
)

;; Get comprehensive contract information
(define-read-only (get-contract-info)
  (ok {
    name: "BitRequest",
    version: "1.0.0",
    deployer: CONTRACT-DEPLOYER,
    total-requests: (var-get request-counter),
    paused: (var-get contract-paused),
    min-amount: MIN-PAYMENT-AMOUNT,
    max-expiration: MAX-EXPIRATION-BLOCKS,
  })
)

;; PUBLIC FUNCTIONS

;; Create a new Bitcoin payment request with specified parameters
(define-public (create-payment-request
    (recipient principal)
    (amount uint)
    (expires-in-blocks uint)
    (memo (optional (string-ascii 256)))
  )
  (let (
      (new-request-id (+ (var-get request-counter) u1))
      (expiration-block (+ stacks-block-height expires-in-blocks))
      (safe-memo (get-safe-memo memo))
    )
    (begin
      ;; Contract state validation
      (asserts! (not (var-get contract-paused)) (err ERR-UNAUTHORIZED))
      ;; Input validation
      (asserts! (>= amount MIN-PAYMENT-AMOUNT) (err ERR-INVALID-AMOUNT))
      (asserts! (<= expires-in-blocks MAX-EXPIRATION-BLOCKS)
        (err ERR-MAX-EXPIRATION-EXCEEDED)
      )
      (asserts! (> expires-in-blocks u0) (err ERR-INVALID-AMOUNT))
      (asserts! (not (is-eq tx-sender recipient)) (err ERR-SELF-PAYMENT))
      ;; Validate memo if provided - reject empty memos
      (if (is-some memo)
        (asserts! (is-some safe-memo) (err ERR-EMPTY-MEMO))
        true
      )
      ;; Create the payment request with validated data
      (map-set payment-requests { id: new-request-id } {
        creator: tx-sender,
        recipient: recipient,
        amount: amount,
        created-at: stacks-block-height,
        expires-at: expiration-block,
        memo: safe-memo,
        state: STATE-PENDING,
        payment-tx: none,
        payment-block: none,
      })
      ;; Update counter and indexes
      (var-set request-counter new-request-id)
      (add-to-creator-index tx-sender new-request-id)
      (add-to-recipient-index recipient new-request-id)
      ;; Update statistics
      (increment-stat "requests-created")
      ;; Emit creation event for external monitoring
      (print {
        event: "payment-request-created",
        request-id: new-request-id,
        creator: tx-sender,
        recipient: recipient,
        amount: amount,
        expires-at: expiration-block,
        memo: safe-memo,
      })
      (ok new-request-id)
    )
  )
)

;; Fulfill a payment request by transferring sBTC to recipient
(define-public (fulfill-payment-request (request-id uint))
  (let ((request-data (unwrap! (map-get? payment-requests { id: request-id }) (err ERR-NOT-FOUND))))
    (begin
      ;; Contract state validation
      (asserts! (not (var-get contract-paused)) (err ERR-UNAUTHORIZED))
      ;; Input validation
      (asserts! (> request-id u0) (err ERR-INVALID-AMOUNT))
      (asserts! (<= request-id (var-get request-counter)) (err ERR-NOT-FOUND))
      ;; Request state validation
      (asserts! (is-eq (get state request-data) STATE-PENDING)
        (err ERR-NOT-PENDING)
      )
      (asserts! (< stacks-block-height (get expires-at request-data))
        (err ERR-EXPIRED)
      )
      ;; Execute sBTC transfer to recipient
      (try! (contract-call? SBTC-CONTRACT transfer (get amount request-data) tx-sender
        (get recipient request-data) none
      ))
      ;; Update request state to paid
      (map-set payment-requests { id: request-id }
        (merge request-data {
          state: STATE-PAID,
          payment-block: (some stacks-block-height),
        })
      )
      ;; Update statistics
      (increment-stat "requests-fulfilled")
      ;; Emit fulfillment event
      (print {
        event: "payment-request-fulfilled",
        request-id: request-id,
        payer: tx-sender,
        recipient: (get recipient request-data),
        amount: (get amount request-data),
        payment-block: stacks-block-height,
      })
      (ok request-id)
    )
  )
)

;; Cancel a payment request (creator only)
(define-public (cancel-payment-request (request-id uint))
  (let ((request-data (unwrap! (map-get? payment-requests { id: request-id }) (err ERR-NOT-FOUND))))
    (begin
      ;; Input validation
      (asserts! (> request-id u0) (err ERR-INVALID-AMOUNT))
      (asserts! (<= request-id (var-get request-counter)) (err ERR-NOT-FOUND))
      ;; Authorization check - only creator can cancel
      (asserts! (is-eq tx-sender (get creator request-data))
        (err ERR-UNAUTHORIZED)
      )
      ;; State validation - can only cancel pending requests
      (asserts! (is-eq (get state request-data) STATE-PENDING)
        (err ERR-NOT-PENDING)
      )
      ;; Update request state to canceled
      (map-set payment-requests { id: request-id }
        (merge request-data { state: STATE-CANCELED })
      )
      ;; Update statistics
      (increment-stat "requests-canceled")
      ;; Emit cancellation event
      (print {
        event: "payment-request-canceled",
        request-id: request-id,
        creator: tx-sender,
      })
      (ok request-id)
    )
  )
)

;; Mark an expired request (callable by anyone for cleanup)
(define-public (expire-payment-request (request-id uint))
  (let ((request-data (unwrap! (map-get? payment-requests { id: request-id }) (err ERR-NOT-FOUND))))
    (begin
      ;; Input validation
      (asserts! (> request-id u0) (err ERR-INVALID-AMOUNT))
      (asserts! (<= request-id (var-get request-counter)) (err ERR-NOT-FOUND))
      ;; State validation - can only expire pending requests
      (asserts! (is-eq (get state request-data) STATE-PENDING)
        (err ERR-NOT-PENDING)
      )
      (asserts! (is-request-expired (get expires-at request-data))
        (err ERR-EXPIRED)
      )
      ;; Update request state to expired
      (map-set payment-requests { id: request-id }
        (merge request-data { state: STATE-EXPIRED })
      )
      ;; Update statistics
      (increment-stat "requests-expired")
      ;; Emit expiration event
      (print {
        event: "payment-request-expired",
        request-id: request-id,
        expired-by: tx-sender,
      })
      (ok request-id)
    )
  )
)

;; ADMINISTRATIVE FUNCTIONS

;; Emergency pause/unpause contract (deployer only)
(define-public (toggle-contract-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) (err ERR-UNAUTHORIZED))
    (var-set contract-paused (not (var-get contract-paused)))
    (print {
      event: "contract-pause-toggled",
      paused: (var-get contract-paused),
    })
    (ok (var-get contract-paused))
  )
)