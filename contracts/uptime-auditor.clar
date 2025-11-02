;; title: uptime-auditor
;; Heartbeat challenges and audits for operational status verification
;; Challenge-response system to prove charger uptime and prevent fraud

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-challenge-expired (err u203))
(define-constant err-invalid-response (err u204))
(define-constant err-already-responded (err u205))
(define-constant err-too-soon (err u206))
(define-constant err-charger-inactive (err u207))

;; Challenge window: 144 blocks (~24 hours at 10min per block)
(define-constant challenge-window u144)

;; Minimum time between challenges: 72 blocks (~12 hours)
(define-constant min-challenge-interval u72)

;; Uptime threshold for compliance (95%)
(define-constant uptime-threshold u95)

;; Data Variables
(define-data-var total-challenges uint u0)
(define-data-var total-responses uint u0)
(define-data-var challenge-nonce uint u0)

;; Charger registration and status
(define-map charger-registry
  { charger-id: (string-ascii 64) }
  {
    operator: principal,
    registered-at: uint,
    is-active: bool,
    last-challenge: uint,
    total-challenges: uint,
    successful-responses: uint,
    failed-challenges: uint
  }
)

;; Active challenges awaiting response
(define-map active-challenges
  { charger-id: (string-ascii 64), challenge-id: uint }
  {
    challenge-hash: (buff 32),
    issued-at: uint,
    expires-at: uint,
    responded: bool,
    response-time: uint
  }
)

;; Challenge history for audit trail
(define-map challenge-history
  { charger-id: (string-ascii 64), history-index: uint }
  {
    challenge-id: uint,
    issued-at: uint,
    responded-at: uint,
    success: bool,
    response-delay: uint
  }
)

;; Uptime statistics per time period
(define-map uptime-statistics
  { charger-id: (string-ascii 64), period-start: uint }
  {
    period-end: uint,
    total-challenges: uint,
    successful-responses: uint,
    uptime-percentage: uint,
    compliant: bool
  }
)

;; Authorized auditors who can issue challenges
(define-map authorized-auditors
  { auditor: principal }
  { authorized: bool, added-at: uint }
)

;; Compliance violations
(define-map violations
  { charger-id: (string-ascii 64), violation-id: uint }
  {
    violation-type: (string-ascii 32),
    timestamp: uint,
    severity: uint,
    resolved: bool
  }
)

;; Private Functions

;; Calculate uptime percentage
(define-private (calculate-uptime (successful uint) (total uint))
  (if (is-eq total u0)
    u100
    (/ (* successful u100) total)
  )
)

;; Check if challenge is still valid
(define-private (is-challenge-valid (expires-at uint))
  (<= stacks-block-height expires-at)
)

;; Generate challenge hash (simplified)
(define-private (generate-challenge-hash (charger-id (string-ascii 64)) (nonce uint))
  (sha256 (concat (unwrap-panic (to-consensus-buff? charger-id))
                  (unwrap-panic (to-consensus-buff? nonce))))
)

;; Check if enough time has passed since last challenge
(define-private (can-issue-challenge (last-challenge uint))
  (or (is-eq last-challenge u0)
      (>= (- stacks-block-height last-challenge) min-challenge-interval))
)

;; Read-Only Functions

;; Get charger registry data
(define-read-only (get-charger-info (charger-id (string-ascii 64)))
  (map-get? charger-registry { charger-id: charger-id })
)

;; Get active challenge
(define-read-only (get-active-challenge (charger-id (string-ascii 64)) (challenge-id uint))
  (map-get? active-challenges { charger-id: charger-id, challenge-id: challenge-id })
)

;; Get challenge history
(define-read-only (get-challenge-history (charger-id (string-ascii 64)) (history-index uint))
  (map-get? challenge-history { charger-id: charger-id, history-index: history-index })
)

;; Get uptime statistics for period
(define-read-only (get-uptime-stats (charger-id (string-ascii 64)) (period-start uint))
  (map-get? uptime-statistics { charger-id: charger-id, period-start: period-start })
)

;; Get violation record
(define-read-only (get-violation (charger-id (string-ascii 64)) (violation-id uint))
  (map-get? violations { charger-id: charger-id, violation-id: violation-id })
)

;; Check if auditor is authorized
(define-read-only (is-auditor-authorized (auditor principal))
  (default-to false
    (get authorized (map-get? authorized-auditors { auditor: auditor }))
  )
)

;; Calculate current uptime percentage for charger
(define-read-only (get-current-uptime (charger-id (string-ascii 64)))
  (match (map-get? charger-registry { charger-id: charger-id })
    registry (ok (calculate-uptime 
                   (get successful-responses registry)
                   (get total-challenges registry)))
    err-not-found
  )
)

;; Check if charger is compliant
(define-read-only (is-compliant (charger-id (string-ascii 64)))
  (match (get-current-uptime charger-id)
    ok-value (>= ok-value uptime-threshold)
    err-value false
  )
)

;; Get global statistics
(define-read-only (get-total-challenges)
  (var-get total-challenges)
)

(define-read-only (get-total-responses)
  (var-get total-responses)
)

;; Public Functions

;; Register a new charger for uptime monitoring
(define-public (register-charger (charger-id (string-ascii 64)))
  (let (
    (caller tx-sender)
    (existing (map-get? charger-registry { charger-id: charger-id }))
  )
    (asserts! (is-none existing) err-already-responded)
    (asserts! (or (is-eq caller contract-owner) (is-auditor-authorized caller)) err-unauthorized)
    
    (map-set charger-registry
      { charger-id: charger-id }
      {
        operator: caller,
        registered-at: stacks-block-height,
        is-active: true,
        last-challenge: u0,
        total-challenges: u0,
        successful-responses: u0,
        failed-challenges: u0
      }
    )
    
    (ok true)
  )
)

;; Issue a heartbeat challenge to a charger
(define-public (issue-challenge (charger-id (string-ascii 64)))
  (let (
    (caller tx-sender)
    (registry (unwrap! (map-get? charger-registry { charger-id: charger-id }) err-not-found))
    (current-nonce (var-get challenge-nonce))
    (challenge-hash (generate-challenge-hash charger-id current-nonce))
  )
    (asserts! (is-auditor-authorized caller) err-unauthorized)
    (asserts! (get is-active registry) err-charger-inactive)
    (asserts! (can-issue-challenge (get last-challenge registry)) err-too-soon)
    
    ;; Create new challenge
    (map-set active-challenges
      { charger-id: charger-id, challenge-id: current-nonce }
      {
        challenge-hash: challenge-hash,
        issued-at: stacks-block-height,
        expires-at: (+ stacks-block-height challenge-window),
        responded: false,
        response-time: u0
      }
    )
    
    ;; Update registry
    (map-set charger-registry
      { charger-id: charger-id }
      (merge registry {
        last-challenge: stacks-block-height,
        total-challenges: (+ (get total-challenges registry) u1)
      })
    )
    
    ;; Update counters
    (var-set challenge-nonce (+ current-nonce u1))
    (var-set total-challenges (+ (var-get total-challenges) u1))
    
    (ok current-nonce)
  )
)

;; Respond to a heartbeat challenge
(define-public (respond-to-challenge 
  (charger-id (string-ascii 64))
  (challenge-id uint)
  (response-data (buff 32))
)
  (let (
    (caller tx-sender)
    (challenge (unwrap! (map-get? active-challenges 
                          { charger-id: charger-id, challenge-id: challenge-id }) 
                        err-not-found))
    (registry (unwrap! (map-get? charger-registry { charger-id: charger-id }) err-not-found))
    (history-index (get total-challenges registry))
  )
    (asserts! (is-eq caller (get operator registry)) err-unauthorized)
    (asserts! (not (get responded challenge)) err-already-responded)
    (asserts! (is-challenge-valid (get expires-at challenge)) err-challenge-expired)
    
    ;; Verify response (simplified - in production would verify cryptographic proof)
    (let (
      (is-valid (is-eq response-data (get challenge-hash challenge)))
      (response-delay (- stacks-block-height (get issued-at challenge)))
    )
      ;; Update challenge
      (map-set active-challenges
        { charger-id: charger-id, challenge-id: challenge-id }
        (merge challenge {
          responded: true,
          response-time: stacks-block-height
        })
      )
      
      ;; Record in history
      (map-set challenge-history
        { charger-id: charger-id, history-index: history-index }
        {
          challenge-id: challenge-id,
          issued-at: (get issued-at challenge),
          responded-at: stacks-block-height,
          success: is-valid,
          response-delay: response-delay
        }
      )
      
      ;; Update registry
      (map-set charger-registry
        { charger-id: charger-id }
        (merge registry {
          successful-responses: (if is-valid 
                                  (+ (get successful-responses registry) u1)
                                  (get successful-responses registry)),
          failed-challenges: (if is-valid
                               (get failed-challenges registry)
                               (+ (get failed-challenges registry) u1))
        })
      )
      
      ;; Update global counter
      (var-set total-responses (+ (var-get total-responses) u1))
      
      (ok is-valid)
    )
  )
)

;; Record a compliance violation
(define-public (record-violation
  (charger-id (string-ascii 64))
  (violation-type (string-ascii 32))
  (severity uint)
)
  (let (
    (caller tx-sender)
    (registry (unwrap! (map-get? charger-registry { charger-id: charger-id }) err-not-found))
    (violation-id (get failed-challenges registry))
  )
    (asserts! (is-auditor-authorized caller) err-unauthorized)
    
    (map-set violations
      { charger-id: charger-id, violation-id: violation-id }
      {
        violation-type: violation-type,
        timestamp: stacks-block-height,
        severity: severity,
        resolved: false
      }
    )
    
    (ok violation-id)
  )
)

;; Calculate and store uptime statistics for a period
(define-public (calculate-period-stats
  (charger-id (string-ascii 64))
  (period-start uint)
  (period-end uint)
)
  (let (
    (caller tx-sender)
    (registry (unwrap! (map-get? charger-registry { charger-id: charger-id }) err-not-found))
    (uptime-pct (calculate-uptime 
                  (get successful-responses registry)
                  (get total-challenges registry)))
  )
    (asserts! (is-auditor-authorized caller) err-unauthorized)
    
    (map-set uptime-statistics
      { charger-id: charger-id, period-start: period-start }
      {
        period-end: period-end,
        total-challenges: (get total-challenges registry),
        successful-responses: (get successful-responses registry),
        uptime-percentage: uptime-pct,
        compliant: (>= uptime-pct uptime-threshold)
      }
    )
    
    (ok uptime-pct)
  )
)

;; Deactivate a charger
(define-public (deactivate-charger (charger-id (string-ascii 64)))
  (let (
    (caller tx-sender)
    (registry (unwrap! (map-get? charger-registry { charger-id: charger-id }) err-not-found))
  )
    (asserts! (or (is-eq caller contract-owner) (is-auditor-authorized caller)) err-unauthorized)
    
    (map-set charger-registry
      { charger-id: charger-id }
      (merge registry { is-active: false })
    )
    
    (ok true)
  )
)

;; Add authorized auditor (admin only)
(define-public (add-auditor (auditor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-auditors
      { auditor: auditor }
      { authorized: true, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

;; Remove authorized auditor (admin only)
(define-public (remove-auditor (auditor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-auditors
      { auditor: auditor }
      { authorized: false, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

