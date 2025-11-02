;; title: geo-proof
;; GPS + network triangulation attestations for charger location verification
;; Validates and stores cryptographic proofs of physical deployment locations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-coordinates (err u102))
(define-constant err-already-registered (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-signature (err u105))
(define-constant err-stale-proof (err u106))

;; Latitude bounds: -90 to 90 degrees (scaled by 1000000 for precision)
(define-constant min-latitude -90000000)
(define-constant max-latitude 90000000)

;; Longitude bounds: -180 to 180 degrees (scaled by 1000000 for precision)
(define-constant min-longitude -180000000)
(define-constant max-longitude 180000000)

;; Maximum age for location proofs (30 days in blocks, ~10min per block)
(define-constant max-proof-age u4320)

;; Data Variables
(define-data-var total-chargers uint u0)
(define-data-var total-proofs-submitted uint u0)

;; Location data structure
(define-map charger-locations
  { charger-id: (string-ascii 64) }
  {
    latitude: int,
    longitude: int,
    altitude: int,
    accuracy: uint,
    timestamp: uint,
    operator: principal,
    is-active: bool
  }
)

;; Network triangulation attestations
(define-map network-attestations
  { charger-id: (string-ascii 64), proof-index: uint }
  {
    cell-tower-1: (string-ascii 32),
    cell-tower-2: (string-ascii 32),
    cell-tower-3: (string-ascii 32),
    signal-strength-1: uint,
    signal-strength-2: uint,
    signal-strength-3: uint,
    timestamp: uint,
    stacks-block-height: uint
  }
)

;; Location history for audit trail
(define-map location-history
  { charger-id: (string-ascii 64), history-index: uint }
  {
    latitude: int,
    longitude: int,
    timestamp: uint,
    verified: bool
  }
)

;; Track number of proofs per charger
(define-map charger-proof-count
  { charger-id: (string-ascii 64) }
  { count: uint }
)

;; Authorized operators who can submit proofs
(define-map authorized-operators
  { operator: principal }
  { authorized: bool, added-at: uint }
)

;; Private Functions

;; Validate GPS coordinates are within valid ranges
(define-private (is-valid-coordinates (lat int) (lon int))
  (and
    (>= lat min-latitude)
    (<= lat max-latitude)
    (>= lon min-longitude)
    (<= lon max-longitude)
  )
)

;; Check if proof is recent enough
(define-private (is-proof-fresh (timestamp uint))
  (let ((current-height stacks-block-height))
    (< (- current-height timestamp) max-proof-age)
  )
)

;; Calculate distance between two points (simplified, returns approximate distance)
(define-private (calculate-distance (lat1 int) (lon1 int) (lat2 int) (lon2 int))
  (let (
    (lat-diff (if (> lat1 lat2) (- lat1 lat2) (- lat2 lat1)))
    (lon-diff (if (> lon1 lon2) (- lon1 lon2) (- lon2 lon1)))
  )
    (+ lat-diff lon-diff) ;; Simplified Manhattan distance
  )
)

;; Read-Only Functions

;; Get charger location data
(define-read-only (get-charger-location (charger-id (string-ascii 64)))
  (map-get? charger-locations { charger-id: charger-id })
)

;; Get network attestation for a specific proof
(define-read-only (get-network-attestation (charger-id (string-ascii 64)) (proof-index uint))
  (map-get? network-attestations { charger-id: charger-id, proof-index: proof-index })
)

;; Get location history entry
(define-read-only (get-location-history (charger-id (string-ascii 64)) (history-index uint))
  (map-get? location-history { charger-id: charger-id, history-index: history-index })
)

;; Get total number of proofs for a charger
(define-read-only (get-proof-count (charger-id (string-ascii 64)))
  (default-to { count: u0 }
    (map-get? charger-proof-count { charger-id: charger-id })
  )
)

;; Check if operator is authorized
(define-read-only (is-operator-authorized (operator principal))
  (default-to false
    (get authorized (map-get? authorized-operators { operator: operator }))
  )
)

;; Get total statistics
(define-read-only (get-total-chargers)
  (var-get total-chargers)
)

(define-read-only (get-total-proofs)
  (var-get total-proofs-submitted)
)

;; Public Functions

;; Register a new charger with initial location
(define-public (register-charger
  (charger-id (string-ascii 64))
  (latitude int)
  (longitude int)
  (altitude int)
  (accuracy uint)
)
  (let (
    (caller tx-sender)
    (existing-location (map-get? charger-locations { charger-id: charger-id }))
  )
    (asserts! (is-none existing-location) err-already-registered)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-coordinates)
    (asserts! (is-operator-authorized caller) err-unauthorized)
    
    ;; Store location
    (map-set charger-locations
      { charger-id: charger-id }
      {
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        accuracy: accuracy,
        timestamp: stacks-block-height,
        operator: caller,
        is-active: true
      }
    )
    
    ;; Initialize proof count
    (map-set charger-proof-count
      { charger-id: charger-id }
      { count: u0 }
    )
    
    ;; Add to history
    (map-set location-history
      { charger-id: charger-id, history-index: u0 }
      {
        latitude: latitude,
        longitude: longitude,
        timestamp: stacks-block-height,
        verified: true
      }
    )
    
    ;; Update counters
    (var-set total-chargers (+ (var-get total-chargers) u1))
    
    (ok true)
  )
)

;; Submit network triangulation proof
(define-public (submit-network-proof
  (charger-id (string-ascii 64))
  (tower-1 (string-ascii 32))
  (tower-2 (string-ascii 32))
  (tower-3 (string-ascii 32))
  (signal-1 uint)
  (signal-2 uint)
  (signal-3 uint)
)
  (let (
    (caller tx-sender)
    (location (map-get? charger-locations { charger-id: charger-id }))
    (current-count (get count (get-proof-count charger-id)))
  )
    (asserts! (is-some location) err-not-found)
    (asserts! (is-operator-authorized caller) err-unauthorized)
    
    ;; Store attestation
    (map-set network-attestations
      { charger-id: charger-id, proof-index: current-count }
      {
        cell-tower-1: tower-1,
        cell-tower-2: tower-2,
        cell-tower-3: tower-3,
        signal-strength-1: signal-1,
        signal-strength-2: signal-2,
        signal-strength-3: signal-3,
        timestamp: stacks-block-height,
        stacks-block-height: stacks-block-height
      }
    )
    
    ;; Update counters
    (map-set charger-proof-count
      { charger-id: charger-id }
      { count: (+ current-count u1) }
    )
    
    (var-set total-proofs-submitted (+ (var-get total-proofs-submitted) u1))
    
    (ok true)
  )
)

;; Update charger location (for mobile chargers or corrections)
(define-public (update-location
  (charger-id (string-ascii 64))
  (latitude int)
  (longitude int)
  (altitude int)
  (accuracy uint)
)
  (let (
    (caller tx-sender)
    (location (map-get? charger-locations { charger-id: charger-id }))
    (current-count (get count (get-proof-count charger-id)))
  )
    (asserts! (is-some location) err-not-found)
    (asserts! (is-operator-authorized caller) err-unauthorized)
    (asserts! (is-valid-coordinates latitude longitude) err-invalid-coordinates)
    
    ;; Update location
    (map-set charger-locations
      { charger-id: charger-id }
      (merge (unwrap-panic location)
        {
          latitude: latitude,
          longitude: longitude,
          altitude: altitude,
          accuracy: accuracy,
          timestamp: stacks-block-height
        }
      )
    )
    
    ;; Add to history
    (map-set location-history
      { charger-id: charger-id, history-index: current-count }
      {
        latitude: latitude,
        longitude: longitude,
        timestamp: stacks-block-height,
        verified: false
      }
    )
    
    (ok true)
  )
)

;; Deactivate a charger
(define-public (deactivate-charger (charger-id (string-ascii 64)))
  (let (
    (caller tx-sender)
    (location (map-get? charger-locations { charger-id: charger-id }))
  )
    (asserts! (is-some location) err-not-found)
    (asserts! (or (is-eq caller contract-owner) (is-operator-authorized caller)) err-unauthorized)
    
    (map-set charger-locations
      { charger-id: charger-id }
      (merge (unwrap-panic location) { is-active: false })
    )
    
    (ok true)
  )
)

;; Add authorized operator (admin only)
(define-public (add-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-operators
      { operator: operator }
      { authorized: true, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

;; Remove authorized operator (admin only)
(define-public (remove-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-operators
      { operator: operator }
      { authorized: false, added-at: stacks-block-height }
    )
    
    (ok true)
  )
)

