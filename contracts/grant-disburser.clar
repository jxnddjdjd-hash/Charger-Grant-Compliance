;; title: grant-disburser
;; Milestone-based fund release for subsidized charger grants
;; Automates fund disbursement based on verified compliance metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-insufficient-funds (err u303))
(define-constant err-milestone-not-met (err u304))
(define-constant err-already-claimed (err u305))
(define-constant err-grant-suspended (err u306))
(define-constant err-invalid-amount (err u307))
(define-constant err-deadline-passed (err u308))

;; Milestone types
(define-constant milestone-deployment u1)
(define-constant milestone-uptime-30days u2)
(define-constant milestone-uptime-90days u3)
(define-constant milestone-usage-threshold u4)
(define-constant milestone-final u5)

;; Minimum uptime for milestone (95%)
(define-constant required-uptime-percentage u95)

;; Data Variables
(define-data-var total-grants-issued uint u0)
(define-data-var total-funds-disbursed uint u0)
(define-data-var contract-balance uint u0)

;; Grant programs with funding allocations
(define-map grant-programs
  { program-id: uint }
  {
    program-name: (string-ascii 64),
    total-budget: uint,
    disbursed: uint,
    created-at: uint,
    created-by: principal,
    is-active: bool
  }
)

;; Individual grant allocations
(define-map grants
  { charger-id: (string-ascii 64) }
  {
    program-id: uint,
    recipient: principal,
    total-amount: uint,
    disbursed-amount: uint,
    granted-at: uint,
    deadline: uint,
    is-suspended: bool,
    is-active: bool
  }
)

;; Milestone definitions per grant
(define-map milestones
  { charger-id: (string-ascii 64), milestone-id: uint }
  {
    milestone-type: uint,
    required-uptime: uint,
    required-duration: uint,
    disbursement-amount: uint,
    achieved: bool,
    claimed: bool,
    claimed-at: uint,
    verification-data: (string-ascii 128)
  }
)

;; Disbursement history
(define-map disbursement-history
  { charger-id: (string-ascii 64), disbursement-id: uint }
  {
    milestone-id: uint,
    amount: uint,
    recipient: principal,
    disbursed-at: uint,
    transaction-memo: (string-ascii 128)
  }
)

;; Compliance verification data
(define-map compliance-records
  { charger-id: (string-ascii 64), record-id: uint }
  {
    verified-at: uint,
    verifier: principal,
    uptime-percentage: uint,
    location-verified: bool,
    compliant: bool
  }
)

;; Authorized grant administrators
(define-map authorized-admins
  { admin: principal }
  { authorized: bool, added-at: uint }
)

;; Program statistics
(define-data-var next-program-id uint u1)
(define-data-var next-disbursement-id uint u0)
(define-data-var next-compliance-record uint u0)

;; Private Functions

;; Check if milestone requirements are met
(define-private (are-milestone-requirements-met 
  (milestone-type uint)
  (uptime uint)
  (required-uptime uint)
)
  (>= uptime required-uptime)
)

;; Calculate percentage disbursed
(define-private (calculate-disbursement-percentage (disbursed uint) (total uint))
  (if (is-eq total u0)
    u0
    (/ (* disbursed u100) total)
  )
)

;; Validate grant is eligible for disbursement
(define-private (is-grant-eligible (grant-data (tuple 
  (program-id uint)
  (recipient principal)
  (total-amount uint)
  (disbursed-amount uint)
  (granted-at uint)
  (deadline uint)
  (is-suspended bool)
  (is-active bool)
)))
  (and
    (get is-active grant-data)
    (not (get is-suspended grant-data))
    (<= stacks-block-height (get deadline grant-data))
  )
)

;; Read-Only Functions

;; Get grant program details
(define-read-only (get-program (program-id uint))
  (map-get? grant-programs { program-id: program-id })
)

;; Get grant details for a charger
(define-read-only (get-grant (charger-id (string-ascii 64)))
  (map-get? grants { charger-id: charger-id })
)

;; Get milestone details
(define-read-only (get-milestone (charger-id (string-ascii 64)) (milestone-id uint))
  (map-get? milestones { charger-id: charger-id, milestone-id: milestone-id })
)

;; Get disbursement history entry
(define-read-only (get-disbursement (charger-id (string-ascii 64)) (disbursement-id uint))
  (map-get? disbursement-history { charger-id: charger-id, disbursement-id: disbursement-id })
)

;; Get compliance record
(define-read-only (get-compliance-record (charger-id (string-ascii 64)) (record-id uint))
  (map-get? compliance-records { charger-id: charger-id, record-id: record-id })
)

;; Check if admin is authorized
(define-read-only (is-admin-authorized (admin principal))
  (default-to false
    (get authorized (map-get? authorized-admins { admin: admin }))
  )
)

;; Calculate remaining grant amount
(define-read-only (get-remaining-grant (charger-id (string-ascii 64)))
  (match (map-get? grants { charger-id: charger-id })
    grant-data (ok (- (get total-amount grant-data) (get disbursed-amount grant-data)))
    err-not-found
  )
)

;; Get total statistics
(define-read-only (get-total-grants)
  (var-get total-grants-issued)
)

(define-read-only (get-total-disbursed)
  (var-get total-funds-disbursed)
)

(define-read-only (get-contract-balance)
  (var-get contract-balance)
)

;; Public Functions

;; Create a new grant program
(define-public (create-program
  (program-name (string-ascii 64))
  (budget uint)
)
  (let (
    (caller tx-sender)
    (program-id (var-get next-program-id))
  )
    (asserts! (or (is-eq caller contract-owner) (is-admin-authorized caller)) err-unauthorized)
    (asserts! (> budget u0) err-invalid-amount)
    
    (map-set grant-programs
      { program-id: program-id }
      {
        program-name: program-name,
        total-budget: budget,
        disbursed: u0,
        created-at: stacks-block-height,
        created-by: caller,
        is-active: true
      }
    )
    
    (var-set next-program-id (+ program-id u1))
    
    (ok program-id)
  )
)

;; Issue a grant to a charger
(define-public (issue-grant
  (charger-id (string-ascii 64))
  (program-id uint)
  (recipient principal)
  (amount uint)
  (deadline uint)
)
  (let (
    (caller tx-sender)
    (existing-grant (map-get? grants { charger-id: charger-id }))
    (program (unwrap! (map-get? grant-programs { program-id: program-id }) err-not-found))
  )
    (asserts! (or (is-eq caller contract-owner) (is-admin-authorized caller)) err-unauthorized)
    (asserts! (is-none existing-grant) err-already-claimed)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (get is-active program) err-grant-suspended)
    
    (map-set grants
      { charger-id: charger-id }
      {
        program-id: program-id,
        recipient: recipient,
        total-amount: amount,
        disbursed-amount: u0,
        granted-at: stacks-block-height,
        deadline: deadline,
        is-suspended: false,
        is-active: true
      }
    )
    
    (var-set total-grants-issued (+ (var-get total-grants-issued) u1))
    
    (ok true)
  )
)

;; Define a milestone for a grant
(define-public (define-milestone
  (charger-id (string-ascii 64))
  (milestone-id uint)
  (milestone-type uint)
  (required-uptime uint)
  (required-duration uint)
  (disbursement-amount uint)
)
  (let (
    (caller tx-sender)
    (grant (unwrap! (map-get? grants { charger-id: charger-id }) err-not-found))
  )
    (asserts! (or (is-eq caller contract-owner) (is-admin-authorized caller)) err-unauthorized)
    (asserts! (> disbursement-amount u0) err-invalid-amount)
    
    (map-set milestones
      { charger-id: charger-id, milestone-id: milestone-id }
      {
        milestone-type: milestone-type,
        required-uptime: required-uptime,
        required-duration: required-duration,
        disbursement-amount: disbursement-amount,
        achieved: false,
        claimed: false,
        claimed-at: u0,
        verification-data: ""
      }
    )
    
    (ok true)
  )
)

;; Record compliance verification
(define-public (record-compliance
  (charger-id (string-ascii 64))
  (uptime-percentage uint)
  (location-verified bool)
)
  (let (
    (caller tx-sender)
    (grant (unwrap! (map-get? grants { charger-id: charger-id }) err-not-found))
    (record-id (var-get next-compliance-record))
    (is-compliant (and (>= uptime-percentage required-uptime-percentage) location-verified))
  )
    (asserts! (or (is-eq caller contract-owner) (is-admin-authorized caller)) err-unauthorized)
    
    (map-set compliance-records
      { charger-id: charger-id, record-id: record-id }
      {
        verified-at: stacks-block-height,
        verifier: caller,
        uptime-percentage: uptime-percentage,
        location-verified: location-verified,
        compliant: is-compliant
      }
    )
    
    (var-set next-compliance-record (+ record-id u1))
    
    (ok is-compliant)
  )
)

;; Claim milestone disbursement
(define-public (claim-milestone
  (charger-id (string-ascii 64))
  (milestone-id uint)
  (uptime-percentage uint)
)
  (let (
    (caller tx-sender)
    (grant (unwrap! (map-get? grants { charger-id: charger-id }) err-not-found))
    (milestone (unwrap! (map-get? milestones 
                         { charger-id: charger-id, milestone-id: milestone-id }) 
                        err-not-found))
    (disbursement-id (var-get next-disbursement-id))
  )
    (asserts! (is-eq caller (get recipient grant)) err-unauthorized)
    (asserts! (is-grant-eligible grant) err-grant-suspended)
    (asserts! (not (get claimed milestone)) err-already-claimed)
    (asserts! (are-milestone-requirements-met 
                (get milestone-type milestone)
                uptime-percentage
                (get required-uptime milestone)) err-milestone-not-met)
    
    (let ((amount (get disbursement-amount milestone)))
      (asserts! (<= amount (- (get total-amount grant) (get disbursed-amount grant))) 
                err-insufficient-funds)
      
      ;; Update milestone as claimed
      (map-set milestones
        { charger-id: charger-id, milestone-id: milestone-id }
        (merge milestone {
          achieved: true,
          claimed: true,
          claimed-at: stacks-block-height
        })
      )
      
      ;; Update grant disbursed amount
      (map-set grants
        { charger-id: charger-id }
        (merge grant {
          disbursed-amount: (+ (get disbursed-amount grant) amount)
        })
      )
      
      ;; Record disbursement
      (map-set disbursement-history
        { charger-id: charger-id, disbursement-id: disbursement-id }
        {
          milestone-id: milestone-id,
          amount: amount,
          recipient: caller,
          disbursed-at: stacks-block-height,
          transaction-memo: "Milestone disbursement"
        }
      )
      
      ;; Update statistics
      (var-set next-disbursement-id (+ disbursement-id u1))
      (var-set total-funds-disbursed (+ (var-get total-funds-disbursed) amount))
      
      ;; In production, would transfer actual funds here
      ;; (try! (stx-transfer? amount (as-contract tx-sender) caller))
      
      (ok amount)
    )
  )
)

;; Suspend a grant
(define-public (suspend-grant (charger-id (string-ascii 64)))
  (let (
    (caller tx-sender)
    (grant (unwrap! (map-get? grants { charger-id: charger-id }) err-not-found))
  )
    (asserts! (or (is-eq caller contract-owner) (is-admin-authorized caller)) err-unauthorized)
    
    (map-set grants
      { charger-id: charger-id }
      (merge grant { is-suspended: true })
    )
    
    (ok true)
  )
)

;; Reinstate a suspended grant
(define-public (reinstate-grant (charger-id (string-ascii 64)))
  (let (
    (caller tx-sender)
    (grant (unwrap! (map-get? grants { charger-id: charger-id }) err-not-found))
  )
    (asserts! (or (is-eq caller contract-owner) (is-admin-authorized caller)) err-unauthorized)
    
    (map-set grants
      { charger-id: charger-id }
      (merge grant { is-suspended: false })
    )
    
    (ok true)
  )
)

;; Add authorized administrator
(define-public (add-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-admins
      { admin: admin }
      { authorized: true, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

;; Remove authorized administrator
(define-public (remove-admin (admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-admins
      { admin: admin }
      { authorized: false, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

