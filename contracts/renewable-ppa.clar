;; Renewable Power Purchase Agreement (PPA) Platform
;; Automates payments between renewable energy buyers and producers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-params (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-not-verified (err u107))
(define-constant err-agreement-inactive (err u108))
(define-constant err-delivery-exceeds-capacity (err u109))
(define-constant err-transfer-failed (err u110))

;; Agreement status codes
(define-constant status-pending u0)
(define-constant status-active u1)
(define-constant status-completed u2)
(define-constant status-cancelled u3)

;; Business rules
(define-constant min-term-blocks u4320) ;; ~6 months
(define-constant max-term-blocks u1314000) ;; ~25 years
(define-constant max-rate-per-kwh u1000) ;; max micro-STX per kWh
(define-constant platform-fee-percent u250) ;; 2.5% (basis points)
(define-constant basis-points u10000)

;; Data Variables
(define-data-var agreement-nonce uint u0)
(define-data-var delivery-nonce uint u0)
(define-data-var platform-balance uint u0)

;; Data Maps

;; Producer registry
(define-map producers
  principal
  {
    verified: bool,
    total-capacity-kwh: uint,
    active-agreements: uint,
    total-earnings: uint,
    registration-block: uint
  }
)

;; PPA Agreements
(define-map agreements
  uint
  {
    producer: principal,
    buyer: (optional principal),
    rate-per-kwh: uint,
    total-capacity-kwh: uint,
    term-blocks: uint,
    start-block: uint,
    end-block: uint,
    status: uint,
    locked-payment: uint,
    delivered-energy: uint,
    created-at: uint
  }
)

;; Energy delivery records
(define-map energy-deliveries
  uint
  {
    agreement-id: uint,
    producer: principal,
    energy-kwh: uint,
    delivery-block: uint,
    payment-amount: uint,
    verified: bool
  }
)

;; Buyer's agreement portfolio
(define-map buyer-agreements
  { buyer: principal, agreement-id: uint }
  { active: bool }
)

;; Producer's agreement portfolio
(define-map producer-agreements
  { producer: principal, agreement-id: uint }
  { active: bool }
)

;; Read-only functions

(define-read-only (get-producer (producer principal))
  (map-get? producers producer)
)

(define-read-only (get-agreement (agreement-id uint))
  (map-get? agreements agreement-id)
)

(define-read-only (get-delivery (delivery-id uint))
  (map-get? energy-deliveries delivery-id)
)

(define-read-only (get-platform-balance)
  (var-get platform-balance)
)

(define-read-only (get-agreement-nonce)
  (var-get agreement-nonce)
)

(define-read-only (is-producer-verified (producer principal))
  (match (map-get? producers producer)
    producer-data (get verified producer-data)
    false
  )
)

(define-read-only (calculate-payment (energy-kwh uint) (rate-per-kwh uint))
  (let
    (
      (gross-payment (* energy-kwh rate-per-kwh))
      (platform-fee (/ (* gross-payment platform-fee-percent) basis-points))
      (net-payment (- gross-payment platform-fee))
    )
    { gross: gross-payment, fee: platform-fee, net: net-payment }
  )
)

(define-read-only (get-buyer-agreement (buyer principal) (agreement-id uint))
  (map-get? buyer-agreements { buyer: buyer, agreement-id: agreement-id })
)

(define-read-only (get-producer-agreement (producer principal) (agreement-id uint))
  (map-get? producer-agreements { producer: producer, agreement-id: agreement-id })
)

;; Public functions

;; Admin: Register and verify producer
(define-public (register-producer (producer principal) (capacity-kwh uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> capacity-kwh u0) err-invalid-params)
    (asserts! (is-none (map-get? producers producer)) err-already-exists)
    (ok (map-set producers producer {
      verified: true,
      total-capacity-kwh: capacity-kwh,
      active-agreements: u0,
      total-earnings: u0,
      registration-block: stacks-block-height
    }))
  )
)

;; Admin: Update producer verification status
(define-public (update-producer-verification (producer principal) (verified bool))
  (let
    (
      (producer-data (unwrap! (map-get? producers producer) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set producers producer
      (merge producer-data { verified: verified })
    ))
  )
)

;; Producer: Create new PPA agreement
(define-public (create-agreement (rate-per-kwh uint) (capacity-kwh uint) (term-blocks uint))
  (let
    (
      (producer-data (unwrap! (map-get? producers tx-sender) err-not-verified))
      (new-agreement-id (+ (var-get agreement-nonce) u1))
      (current-height stacks-block-height)
      (end-block (+ current-height term-blocks))
    )
    (asserts! (get verified producer-data) err-not-verified)
    (asserts! (> capacity-kwh u0) err-invalid-params)
    (asserts! (> rate-per-kwh u0) err-invalid-params)
    (asserts! (<= rate-per-kwh max-rate-per-kwh) err-invalid-params)
    (asserts! (>= term-blocks min-term-blocks) err-invalid-params)
    (asserts! (<= term-blocks max-term-blocks) err-invalid-params)
    
    (map-set agreements new-agreement-id {
      producer: tx-sender,
      buyer: none,
      rate-per-kwh: rate-per-kwh,
      total-capacity-kwh: capacity-kwh,
      term-blocks: term-blocks,
      start-block: current-height,
      end-block: end-block,
      status: status-pending,
      locked-payment: u0,
      delivered-energy: u0,
      created-at: current-height
    })
    
    (map-set producer-agreements 
      { producer: tx-sender, agreement-id: new-agreement-id }
      { active: true }
    )
    
    (map-set producers tx-sender
      (merge producer-data { 
        active-agreements: (+ (get active-agreements producer-data) u1)
      })
    )
    
    (var-set agreement-nonce new-agreement-id)
    (ok new-agreement-id)
  )
)

;; Buyer: Purchase PPA agreement
(define-public (purchase-agreement (agreement-id uint) (payment-amount uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (expected-payment (* (get total-capacity-kwh agreement) (get rate-per-kwh agreement)))
    )
    (asserts! (is-eq (get status agreement) status-pending) err-invalid-status)
    (asserts! (is-none (get buyer agreement)) err-already-exists)
    (asserts! (>= payment-amount expected-payment) err-insufficient-funds)
    
    ;; Transfer payment to contract
    (unwrap! (stx-transfer? payment-amount tx-sender (as-contract tx-sender)) err-transfer-failed)
    
    ;; Update agreement
    (map-set agreements agreement-id
      (merge agreement {
        buyer: (some tx-sender),
        status: status-active,
        locked-payment: payment-amount,
        start-block: stacks-block-height
      })
    )
    
    ;; Add to buyer portfolio
    (map-set buyer-agreements
      { buyer: tx-sender, agreement-id: agreement-id }
      { active: true }
    )
    
    (ok true)
  )
)

;; Producer: Record energy delivery
(define-public (record-delivery (agreement-id uint) (energy-kwh uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (producer-data (unwrap! (map-get? producers tx-sender) err-not-verified))
      (new-delivery-id (+ (var-get delivery-nonce) u1))
      (new-delivered-total (+ (get delivered-energy agreement) energy-kwh))
      (payment-calc (calculate-payment energy-kwh (get rate-per-kwh agreement)))
      (net-payment (get net payment-calc))
      (platform-fee (get fee payment-calc))
    )
    (asserts! (is-eq (get producer agreement) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-active) err-agreement-inactive)
    (asserts! (> energy-kwh u0) err-invalid-params)
    (asserts! (<= new-delivered-total (get total-capacity-kwh agreement)) err-delivery-exceeds-capacity)
    (asserts! (> (get locked-payment agreement) u0) err-insufficient-funds)
    
    ;; Transfer payment to producer
    (unwrap! 
      (as-contract (stx-transfer? net-payment tx-sender (get producer agreement)))
      err-transfer-failed
    )
    
    ;; Update platform balance
    (var-set platform-balance (+ (var-get platform-balance) platform-fee))
    
    ;; Record delivery
    (map-set energy-deliveries new-delivery-id {
      agreement-id: agreement-id,
      producer: tx-sender,
      energy-kwh: energy-kwh,
      delivery-block: stacks-block-height,
      payment-amount: net-payment,
      verified: true
    })
    
    ;; Update agreement
    (map-set agreements agreement-id
      (merge agreement {
        delivered-energy: new-delivered-total,
        locked-payment: (- (get locked-payment agreement) (get gross payment-calc)),
        status: (if (>= new-delivered-total (get total-capacity-kwh agreement))
          status-completed
          status-active
        )
      })
    )
    
    ;; Update producer stats
    (map-set producers tx-sender
      (merge producer-data {
        total-earnings: (+ (get total-earnings producer-data) net-payment)
      })
    )
    
    (var-set delivery-nonce new-delivery-id)
    (ok new-delivery-id)
  )
)

;; Buyer: Cancel agreement (only if no energy delivered)
(define-public (cancel-agreement (agreement-id uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (buyer (unwrap! (get buyer agreement) err-unauthorized))
    )
    (asserts! (is-eq tx-sender buyer) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-active) err-invalid-status)
    (asserts! (is-eq (get delivered-energy agreement) u0) err-invalid-status)
    
    ;; Refund locked payment
    (unwrap!
      (as-contract (stx-transfer? (get locked-payment agreement) tx-sender buyer))
      err-transfer-failed
    )
    
    ;; Update agreement status
    (map-set agreements agreement-id
      (merge agreement {
        status: status-cancelled,
        locked-payment: u0
      })
    )
    
    ;; Update buyer portfolio
    (map-set buyer-agreements
      { buyer: buyer, agreement-id: agreement-id }
      { active: false }
    )
    
    (ok true)
  )
)

;; Admin: Withdraw platform fees
(define-public (withdraw-platform-fees (amount uint))
  (let
    (
      (current-balance (var-get platform-balance))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= amount current-balance) err-insufficient-funds)
    
    (unwrap!
      (as-contract (stx-transfer? amount tx-sender contract-owner))
      err-transfer-failed
    )
    
    (var-set platform-balance (- current-balance amount))
    (ok true)
  )
)

;; Producer: Update capacity
(define-public (update-capacity (new-capacity-kwh uint))
  (let
    (
      (producer-data (unwrap! (map-get? producers tx-sender) err-not-found))
    )
    (asserts! (> new-capacity-kwh u0) err-invalid-params)
    (ok (map-set producers tx-sender
      (merge producer-data { total-capacity-kwh: new-capacity-kwh })
    ))
  )
)

;; Buyer: Get refund for remaining locked payment (after agreement completion)
(define-public (claim-refund (agreement-id uint))
  (let
    (
      (agreement (unwrap! (map-get? agreements agreement-id) err-not-found))
      (buyer (unwrap! (get buyer agreement) err-unauthorized))
      (refund-amount (get locked-payment agreement))
    )
    (asserts! (is-eq tx-sender buyer) err-unauthorized)
    (asserts! (is-eq (get status agreement) status-completed) err-invalid-status)
    (asserts! (> refund-amount u0) err-insufficient-funds)
    
    ;; Transfer remaining funds back to buyer
    (unwrap!
      (as-contract (stx-transfer? refund-amount tx-sender buyer))
      err-transfer-failed
    )
    
    ;; Update agreement
    (map-set agreements agreement-id
      (merge agreement { locked-payment: u0 })
    )
    
    (ok refund-amount)
  )
)

;; title: renewable-ppa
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

