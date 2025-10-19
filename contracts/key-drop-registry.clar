;; title: key-drop-registry
;; version: 1.0
;; summary: Track key drop boxes with security ratings, access protocols, and maintenance schedules
;; description: Registry system for managing secure key drop locations with comprehensive tracking

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-inactive (err u105))
(define-constant min-security-rating u1)
(define-constant max-security-rating u10)
(define-constant maintenance-interval u2628000) ;; ~30 days in blocks

;; data vars
(define-data-var next-drop-id uint u1)
(define-data-var registry-active bool true)
(define-data-var total-drops uint u0)
(define-data-var maintenance-fee uint u1000000) ;; 1 STX in micro-STX

;; data maps
(define-map key-drops
  { drop-id: uint }
  {
    owner: principal,
    location-hash: (string-ascii 64),
    security-rating: uint,
    access-protocol: (string-ascii 128),
    maintenance-due: uint,
    last-maintenance: uint,
    active: bool,
    created-at: uint,
    access-count: uint,
    tamper-alerts: uint
  }
)

(define-map authorized-managers
  { manager: principal }
  { authorized: bool, drops-managed: uint }
)

(define-map location-registry
  { location-hash: (string-ascii 64) }
  { drop-id: uint, occupied: bool }
)

(define-map access-logs
  { drop-id: uint, access-id: uint }
  {
    accessor: principal,
    timestamp: uint,
    access-type: (string-ascii 32),
    success: bool
  }
)

(define-map maintenance-history
  { drop-id: uint, maintenance-id: uint }
  {
    maintainer: principal,
    timestamp: uint,
    maintenance-type: (string-ascii 64),
    cost: uint,
    rating-change: int
  }
)

;; public functions
(define-public (register-key-drop (location-hash (string-ascii 64)) 
                                 (security-rating uint) 
                                 (access-protocol (string-ascii 128)))
  (let (
    (drop-id (var-get next-drop-id))
    (current-block burn-block-height)
  )
    (asserts! (var-get registry-active) err-inactive)
    (asserts! (and (>= security-rating min-security-rating) 
                   (<= security-rating max-security-rating)) err-invalid-input)
    (asserts! (is-none (map-get? location-registry { location-hash: location-hash })) err-already-exists)
    
    (map-set key-drops
      { drop-id: drop-id }
      {
        owner: tx-sender,
        location-hash: location-hash,
        security-rating: security-rating,
        access-protocol: access-protocol,
        maintenance-due: (+ current-block maintenance-interval),
        last-maintenance: current-block,
        active: true,
        created-at: current-block,
        access-count: u0,
        tamper-alerts: u0
      }
    )
    
    (map-set location-registry
      { location-hash: location-hash }
      { drop-id: drop-id, occupied: true }
    )
    
    (var-set next-drop-id (+ drop-id u1))
    (var-set total-drops (+ (var-get total-drops) u1))
    
    (ok drop-id)
  )
)

(define-public (authorize-manager (manager principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-managers
      { manager: manager }
      { authorized: true, drops-managed: u0 }
    )
    (ok true)
  )
)

(define-public (update-security-rating (drop-id uint) (new-rating uint))
  (let (
    (drop-data (unwrap! (map-get? key-drops { drop-id: drop-id }) err-not-found))
  )
    (asserts! (or (is-eq tx-sender (get owner drop-data))
                  (is-authorized-manager tx-sender)) err-unauthorized)
    (asserts! (and (>= new-rating min-security-rating) 
                   (<= new-rating max-security-rating)) err-invalid-input)
    
    (map-set key-drops
      { drop-id: drop-id }
      (merge drop-data { security-rating: new-rating })
    )
    
    (ok true)
  )
)

(define-public (record-access (drop-id uint) (access-type (string-ascii 32)))
  (let (
    (drop-data (unwrap! (map-get? key-drops { drop-id: drop-id }) err-not-found))
    (access-id (get access-count drop-data))
  )
    (asserts! (get active drop-data) err-inactive)
    
    (map-set access-logs
      { drop-id: drop-id, access-id: access-id }
      {
        accessor: tx-sender,
        timestamp: burn-block-height,
        access-type: access-type,
        success: true
      }
    )
    
    (map-set key-drops
      { drop-id: drop-id }
      (merge drop-data { access-count: (+ access-id u1) })
    )
    
    (ok access-id)
  )
)

(define-public (report-tamper (drop-id uint))
  (let (
    (drop-data (unwrap! (map-get? key-drops { drop-id: drop-id }) err-not-found))
  )
    (map-set key-drops
      { drop-id: drop-id }
      (merge drop-data { tamper-alerts: (+ (get tamper-alerts drop-data) u1) })
    )
    
    (ok true)
  )
)

(define-public (schedule-maintenance (drop-id uint) (maintenance-type (string-ascii 64)))
  (let (
    (drop-data (unwrap! (map-get? key-drops { drop-id: drop-id }) err-not-found))
    (maintenance-id (get access-count drop-data))
  )
    (asserts! (or (is-eq tx-sender (get owner drop-data))
                  (is-authorized-manager tx-sender)) err-unauthorized)
    
    (try! (stx-transfer? (var-get maintenance-fee) tx-sender contract-owner))
    
    (map-set maintenance-history
      { drop-id: drop-id, maintenance-id: maintenance-id }
      {
        maintainer: tx-sender,
        timestamp: burn-block-height,
        maintenance-type: maintenance-type,
        cost: (var-get maintenance-fee),
        rating-change: 0
      }
    )
    
    (map-set key-drops
      { drop-id: drop-id }
      (merge drop-data {
        last-maintenance: burn-block-height,
        maintenance-due: (+ burn-block-height maintenance-interval)
      })
    )
    
    (ok maintenance-id)
  )
)

(define-public (deactivate-drop (drop-id uint))
  (let (
    (drop-data (unwrap! (map-get? key-drops { drop-id: drop-id }) err-not-found))
  )
    (asserts! (or (is-eq tx-sender (get owner drop-data))
                  (is-eq tx-sender contract-owner)) err-unauthorized)
    
    (map-set key-drops
      { drop-id: drop-id }
      (merge drop-data { active: false })
    )
    
    (map-set location-registry
      { location-hash: (get location-hash drop-data) }
      { drop-id: drop-id, occupied: false }
    )
    
    (ok true)
  )
)

;; read only functions
(define-read-only (get-drop-info (drop-id uint))
  (map-get? key-drops { drop-id: drop-id })
)

(define-read-only (get-drop-by-location (location-hash (string-ascii 64)))
  (match (map-get? location-registry { location-hash: location-hash })
    location-info (map-get? key-drops { drop-id: (get drop-id location-info) })
    none
  )
)

(define-read-only (get-access-log (drop-id uint) (access-id uint))
  (map-get? access-logs { drop-id: drop-id, access-id: access-id })
)

(define-read-only (get-maintenance-record (drop-id uint) (maintenance-id uint))
  (map-get? maintenance-history { drop-id: drop-id, maintenance-id: maintenance-id })
)

(define-read-only (is-authorized-manager (manager principal))
  (default-to false (get authorized (map-get? authorized-managers { manager: manager })))
)

(define-read-only (get-registry-stats)
  {
    total-drops: (var-get total-drops),
    next-drop-id: (var-get next-drop-id),
    registry-active: (var-get registry-active),
    maintenance-fee: (var-get maintenance-fee)
  }
)

(define-read-only (needs-maintenance (drop-id uint))
  (match (map-get? key-drops { drop-id: drop-id })
    drop-data (>= burn-block-height (get maintenance-due drop-data))
    false
  )
)

;; private functions
(define-private (is-drop-owner (drop-id uint) (user principal))
  (match (map-get? key-drops { drop-id: drop-id })
    drop-data (is-eq user (get owner drop-data))
    false
  )
)
