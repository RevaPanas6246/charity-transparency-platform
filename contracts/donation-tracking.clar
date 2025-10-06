;; Donation Tracking Smart Contract
;; Manages donation collection and transparent fund allocation tracking
;; Processes donor contributions with tax receipt generation
;; Handles multi-stage fund distribution to beneficiaries
;; Maintains immutable records of all financial transactions and fund usage

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INVALID_AMOUNT (err u101))
(define-constant ERR_DONATION_NOT_FOUND (err u102))
(define-constant ERR_INSUFFICIENT_FUNDS (err u103))
(define-constant ERR_INVALID_RECIPIENT (err u104))
(define-constant ERR_ALREADY_DISTRIBUTED (err u105))
(define-constant ERR_INVALID_STATUS (err u106))
(define-constant MIN_DONATION_AMOUNT u1000000) ;; 1 STX minimum

;; Data Variables
(define-data-var next-donation-id uint u1)
(define-data-var total-donations-received uint u0)
(define-data-var total-funds-distributed uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% platform fee

;; Data Maps
;; Donation records with comprehensive tracking
(define-map donations
  uint
  {
    donor: principal,
    amount: uint,
    recipient-organization: principal,
    purpose: (string-ascii 256),
    timestamp: uint,
    status: (string-ascii 20),
    tax-receipt-issued: bool,
    funds-distributed: uint,
    impact-verified: bool,
    distribution-stages: (list 10 {stage: uint, amount: uint, recipient: principal, timestamp: uint})
  }
)

;; Organization verification and tracking
(define-map verified-organizations
  principal
  {
    name: (string-ascii 100),
    verification-date: uint,
    total-received: uint,
    active-donations: uint,
    reputation-score: uint,
    verified-by: principal
  }
)

;; Beneficiary records for final recipients
(define-map beneficiaries
  principal
  {
    name: (string-ascii 100),
    verification-status: bool,
    total-aid-received: uint,
    verified-by: principal,
    registration-date: uint
  }
)

;; Tax receipt tracking
(define-map tax-receipts
  uint
  {
    donation-id: uint,
    receipt-number: (string-ascii 50),
    issue-date: uint,
    tax-year: uint,
    donor: principal,
    amount: uint
  }
)

;; Distribution tracking for transparency
(define-map fund-distributions
  uint
  {
    donation-id: uint,
    from-address: principal,
    to-address: principal,
    amount: uint,
    distribution-type: (string-ascii 50),
    timestamp: uint,
    verified: bool
  }
)

;; Read-only functions

;; Get donation details by ID
(define-read-only (get-donation (donation-id uint))
  (map-get? donations donation-id)
)

;; Get organization verification status
(define-read-only (get-organization-info (org principal))
  (map-get? verified-organizations org)
)

;; Get beneficiary information
(define-read-only (get-beneficiary-info (beneficiary principal))
  (map-get? beneficiaries beneficiary)
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-donations: (var-get total-donations-received),
    total-distributed: (var-get total-funds-distributed),
    next-donation-id: (var-get next-donation-id),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)

;; Get donor's donation history (simplified version)
(define-read-only (get-donor-donations (donor principal))
  (list u1 u2 u3 u4 u5) ;; Simplified for demonstration - returns donation IDs
)

;; Calculate platform fee
(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

;; Public functions

;; Register verified organization
(define-public (register-organization (org principal) (name (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set verified-organizations org
      {
        name: name,
        verification-date: stacks-block-height,
        total-received: u0,
        active-donations: u0,
        reputation-score: u100, ;; Starting reputation score
        verified-by: tx-sender
      }
    )
    (ok true)
  )
)

;; Register verified beneficiary
(define-public (register-beneficiary (beneficiary principal) (name (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set beneficiaries beneficiary
      {
        name: name,
        verification-status: true,
        total-aid-received: u0,
        verified-by: tx-sender,
        registration-date: stacks-block-height
      }
    )
    (ok true)
  )
)

;; Make a donation with comprehensive tracking
(define-public (make-donation 
                (amount uint) 
                (recipient-org principal) 
                (purpose (string-ascii 256)))
  (let (
    (donation-id (var-get next-donation-id))
    (platform-fee (calculate-platform-fee amount))
    (net-amount (- amount platform-fee))
  )
    (asserts! (>= amount MIN_DONATION_AMOUNT) ERR_INVALID_AMOUNT)
    (asserts! (is-some (map-get? verified-organizations recipient-org)) ERR_INVALID_RECIPIENT)
    
    ;; Transfer funds from donor
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Record the donation
    (map-set donations donation-id
      {
        donor: tx-sender,
        amount: amount,
        recipient-organization: recipient-org,
        purpose: purpose,
        timestamp: stacks-block-height,
        status: "pending",
        tax-receipt-issued: false,
        funds-distributed: u0,
        impact-verified: false,
        distribution-stages: (list)
      }
    )
    
    ;; Update platform statistics
    (var-set next-donation-id (+ donation-id u1))
    (var-set total-donations-received (+ (var-get total-donations-received) amount))
    
    ;; Update organization stats
    (match (map-get? verified-organizations recipient-org)
      org-info (map-set verified-organizations recipient-org
                  (merge org-info 
                    {
                      total-received: (+ (get total-received org-info) net-amount),
                      active-donations: (+ (get active-donations org-info) u1)
                    }
                  )
                )
      false
    )
    
    ;; Issue tax receipt
    (try! (issue-tax-receipt donation-id))
    
    (ok donation-id)
  )
)

;; Issue tax receipt for donation
(define-public (issue-tax-receipt (donation-id uint))
  (let (
    (donation (unwrap! (map-get? donations donation-id) ERR_DONATION_NOT_FOUND))
  )
    (asserts! (not (get tax-receipt-issued donation)) ERR_INVALID_STATUS)
    
    ;; Generate receipt number
    (let (
      (receipt-number (concat "TR-" (uint-to-string donation-id)))
    )
      ;; Store tax receipt
      (map-set tax-receipts donation-id
        {
          donation-id: donation-id,
          receipt-number: receipt-number,
          issue-date: stacks-block-height,
          tax-year: (/ stacks-block-height u52560), ;; Approximate blocks per year
          donor: (get donor donation),
          amount: (get amount donation)
        }
      )
      
      ;; Update donation record
      (map-set donations donation-id
        (merge donation { tax-receipt-issued: true })
      )
      
      (ok receipt-number)
    )
  )
)

;; Distribute funds to beneficiary with tracking
(define-public (distribute-funds 
                (donation-id uint) 
                (beneficiary principal) 
                (amount uint)
                (distribution-type (string-ascii 50)))
  (let (
    (donation (unwrap! (map-get? donations donation-id) ERR_DONATION_NOT_FOUND))
    (net-donation-amount (- (get amount donation) (calculate-platform-fee (get amount donation))))
  )
    ;; Verify authorization (organization or contract owner)
    (asserts! (or (is-eq tx-sender (get recipient-organization donation))
                  (is-eq tx-sender CONTRACT_OWNER)) ERR_NOT_AUTHORIZED)
    
    ;; Verify beneficiary is registered
    (asserts! (is-some (map-get? beneficiaries beneficiary)) ERR_INVALID_RECIPIENT)
    
    ;; Check available funds
    (asserts! (<= (+ (get funds-distributed donation) amount) net-donation-amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Transfer funds to beneficiary
    (try! (as-contract (stx-transfer? amount tx-sender beneficiary)))
    
    ;; Record distribution
    (let (
      (distribution-id (var-get next-donation-id))
    )
      (map-set fund-distributions distribution-id
        {
          donation-id: donation-id,
          from-address: (get recipient-organization donation),
          to-address: beneficiary,
          amount: amount,
          distribution-type: distribution-type,
          timestamp: stacks-block-height,
          verified: true
        }
      )
      
      ;; Update donation record
      (map-set donations donation-id
        (merge donation 
          {
            funds-distributed: (+ (get funds-distributed donation) amount),
            status: (if (>= (+ (get funds-distributed donation) amount) net-donation-amount)
                       "completed"
                       "partial")
          }
        )
      )
      
      ;; Update beneficiary stats
      (match (map-get? beneficiaries beneficiary)
        beneficiary-info (map-set beneficiaries beneficiary
                           (merge beneficiary-info 
                             {
                               total-aid-received: (+ (get total-aid-received beneficiary-info) amount)
                             }
                           )
                         )
        false
      )
      
      ;; Update platform stats
      (var-set total-funds-distributed (+ (var-get total-funds-distributed) amount))
      
      (ok distribution-id)
    )
  )
)

;; Verify impact and mark donation as completed
(define-public (verify-impact (donation-id uint) (verified bool))
  (let (
    (donation (unwrap! (map-get? donations donation-id) ERR_DONATION_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    ;; Update donation with impact verification
    (map-set donations donation-id
      (merge donation { impact-verified: verified })
    )
    
    ;; Update organization reputation based on impact
    (match (map-get? verified-organizations (get recipient-organization donation))
      org-info (map-set verified-organizations (get recipient-organization donation)
                  (merge org-info 
                    {
                      reputation-score: (if verified 
                                          (if (> (+ (get reputation-score org-info) u5) u100)
                                              u100
                                              (+ (get reputation-score org-info) u5))
                                          (if (< (- (get reputation-score org-info) u10) u0)
                                              u0
                                              (- (get reputation-score org-info) u10)))
                    }
                  )
                )
      false
    )
    
    (ok verified)
  )
)

;; Emergency withdrawal function (contract owner only)
(define-public (emergency-withdrawal (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT_OWNER)))
    (ok amount)
  )
)

;; Helper function to convert int to string (simplified)
(define-private (uint-to-string (value uint))
  (if (<= value u9)
      (unwrap-panic (element-at "0123456789" value))
      "*") ;; Simplified for demonstration
)


