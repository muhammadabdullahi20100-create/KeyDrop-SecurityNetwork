;; title: security-maintenance-monitor
;; version: 1.0
;; summary: Monitor tamper resistance, lock functionality, and coordinate security upgrades
;; description: Advanced monitoring system for key drop security with automated maintenance coordination

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-unauthorized (err u204))
(define-constant err-insufficient-funds (err u205))
(define-constant err-system-inactive (err u206))
(define-constant min-threat-level u1)
(define-constant max-threat-level u5)
(define-constant critical-alert-threshold u3)
(define-constant maintenance-reward u500000) ;; 0.5 STX reward
(define-constant upgrade-cost u2000000) ;; 2 STX for upgrades

;; data vars
(define-data-var monitoring-active bool true)
(define-data-var next-alert-id uint u1)
(define-data-var total-monitored-drops uint u0)
(define-data-var emergency-response-fund uint u10000000) ;; 10 STX emergency fund
(define-data-var system-health-score uint u100) ;; 0-100 scale

;; data maps
(define-map security-monitors
  { drop-id: uint }
  {
    tamper-resistance: uint,
    lock-functionality: uint,
    last-check: uint,
    threat-level: uint,
    monitoring-active: bool,
    sensor-battery: uint,
    upgrade-level: uint,
    alerts-generated: uint
  }
)

(define-map security-alerts
  { alert-id: uint }
  {
    drop-id: uint,
    alert-type: (string-ascii 32),
    threat-level: uint,
    timestamp: uint,
    reporter: principal,
    resolved: bool,
    response-time: uint,
    resolution-cost: uint
  }
)

(define-map authorized-technicians
  { technician: principal }
  {
    authorized: bool,
    specialization: (string-ascii 64),
    completed-jobs: uint,
    rating: uint,
    certification-level: uint
  }
)

(define-map maintenance-requests
  { request-id: uint }
  {
    drop-id: uint,
    requester: principal,
    maintenance-type: (string-ascii 64),
    priority: uint,
    estimated-cost: uint,
    assigned-technician: (optional principal),
    status: (string-ascii 32),
    created-at: uint,
    completed-at: (optional uint)
  }
)

(define-map upgrade-history
  { drop-id: uint, upgrade-id: uint }
  {
    upgrade-type: (string-ascii 64),
    technician: principal,
    cost: uint,
    timestamp: uint,
    performance-improvement: uint,
    warranty-period: uint
  }
)

(define-map system-metrics
  { metric-date: uint }
  {
    total-alerts: uint,
    critical-alerts: uint,
    avg-response-time: uint,
    system-uptime: uint,
    maintenance-efficiency: uint
  }
)

;; public functions
(define-public (register-monitor (drop-id uint) (initial-config (tuple (tamper-resistance uint) (lock-functionality uint))))
  (begin
    (asserts! (var-get monitoring-active) err-system-inactive)
    (asserts! (is-none (map-get? security-monitors { drop-id: drop-id })) err-already-exists)
    (asserts! (and (>= (get tamper-resistance initial-config) u1)
                   (<= (get tamper-resistance initial-config) u10)) err-invalid-input)
    
    (map-set security-monitors
      { drop-id: drop-id }
      {
        tamper-resistance: (get tamper-resistance initial-config),
        lock-functionality: (get lock-functionality initial-config),
        last-check: burn-block-height,
        threat-level: u1,
        monitoring-active: true,
        sensor-battery: u100,
        upgrade-level: u1,
        alerts-generated: u0
      }
    )
    
    (var-set total-monitored-drops (+ (var-get total-monitored-drops) u1))
    (ok true)
  )
)

(define-public (report-security-issue (drop-id uint) (alert-type (string-ascii 32)) (threat-level uint))
  (let (
    (alert-id (var-get next-alert-id))
    (monitor-data (unwrap! (map-get? security-monitors { drop-id: drop-id }) err-not-found))
  )
    (asserts! (and (>= threat-level min-threat-level)
                   (<= threat-level max-threat-level)) err-invalid-input)
    
    (map-set security-alerts
      { alert-id: alert-id }
      {
        drop-id: drop-id,
        alert-type: alert-type,
        threat-level: threat-level,
        timestamp: burn-block-height,
        reporter: tx-sender,
        resolved: false,
        response-time: u0,
        resolution-cost: u0
      }
    )
    
    (map-set security-monitors
      { drop-id: drop-id }
      (merge monitor-data {
        threat-level: threat-level,
        alerts-generated: (+ (get alerts-generated monitor-data) u1)
      })
    )
    
    (var-set next-alert-id (+ alert-id u1))
    
    ;; Auto-trigger emergency response for critical alerts
    (if (>= threat-level critical-alert-threshold)
      (begin
        (unwrap-panic (trigger-emergency-response drop-id alert-id))
        (ok alert-id)
      )
      (ok alert-id)
    )
  )
)

(define-public (authorize-technician (technician principal) (specialization (string-ascii 64)) (certification-level uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-technicians
      { technician: technician }
      {
        authorized: true,
        specialization: specialization,
        completed-jobs: u0,
        rating: u5,
        certification-level: certification-level
      }
    )
    (ok true)
  )
)

(define-public (request-maintenance (drop-id uint) (maintenance-type (string-ascii 64)) (priority uint))
  (let (
    (request-id (var-get next-alert-id))
    (estimated-cost (calculate-maintenance-cost maintenance-type priority))
  )
    (asserts! (is-some (map-get? security-monitors { drop-id: drop-id })) err-not-found)
    (asserts! (and (>= priority u1) (<= priority u5)) err-invalid-input)
    
    (map-set maintenance-requests
      { request-id: request-id }
      {
        drop-id: drop-id,
        requester: tx-sender,
        maintenance-type: maintenance-type,
        priority: priority,
        estimated-cost: estimated-cost,
        assigned-technician: none,
        status: "pending",
        created-at: burn-block-height,
        completed-at: none
      }
    )
    
    (var-set next-alert-id (+ request-id u1))
    (ok request-id)
  )
)

(define-public (assign-maintenance (request-id uint) (technician principal))
  (let (
    (request-data (unwrap! (map-get? maintenance-requests { request-id: request-id }) err-not-found))
    (tech-data (unwrap! (map-get? authorized-technicians { technician: technician }) err-not-found))
  )
    (asserts! (get authorized tech-data) err-unauthorized)
    (asserts! (is-eq (get status request-data) "pending") err-invalid-input)
    
    (map-set maintenance-requests
      { request-id: request-id }
      (merge request-data {
        assigned-technician: (some technician),
        status: "assigned"
      })
    )
    
    (ok true)
  )
)

(define-public (complete-maintenance (request-id uint) (actual-cost uint))
  (let (
    (request-data (unwrap! (map-get? maintenance-requests { request-id: request-id }) err-not-found))
    (technician (unwrap! (get assigned-technician request-data) err-unauthorized))
  )
    (asserts! (is-eq tx-sender technician) err-unauthorized)
    (asserts! (is-eq (get status request-data) "assigned") err-invalid-input)
    
    ;; Transfer maintenance reward to technician
    (try! (as-contract (stx-transfer? maintenance-reward (as-contract tx-sender) technician)))
    
    (map-set maintenance-requests
      { request-id: request-id }
      (merge request-data {
        status: "completed",
        completed-at: (some burn-block-height)
      })
    )
    
    ;; Update technician record
    (match (map-get? authorized-technicians { technician: technician })
      tech-data (map-set authorized-technicians
        { technician: technician }
        (merge tech-data { completed-jobs: (+ (get completed-jobs tech-data) u1) })
      )
      false
    )
    
    (ok true)
  )
)

(define-public (perform-security-upgrade (drop-id uint) (upgrade-type (string-ascii 64)))
  (let (
    (monitor-data (unwrap! (map-get? security-monitors { drop-id: drop-id }) err-not-found))
    (upgrade-id (get alerts-generated monitor-data))
  )
    (asserts! (is-authorized-technician tx-sender) err-unauthorized)
    
    ;; Charge upgrade cost
    (try! (stx-transfer? upgrade-cost tx-sender contract-owner))
    
    (map-set upgrade-history
      { drop-id: drop-id, upgrade-id: upgrade-id }
      {
        upgrade-type: upgrade-type,
        technician: tx-sender,
        cost: upgrade-cost,
        timestamp: burn-block-height,
        performance-improvement: u20,
        warranty-period: u525600 ;; ~1 year in blocks
      }
    )
    
    (map-set security-monitors
      { drop-id: drop-id }
      (merge monitor-data {
        upgrade-level: (+ (get upgrade-level monitor-data) u1),
        tamper-resistance: (if (> (+ (get tamper-resistance monitor-data) u2) u10) u10 (+ (get tamper-resistance monitor-data) u2))
      })
    )
    
    (ok upgrade-id)
  )
)

(define-public (resolve-alert (alert-id uint) (resolution-cost uint))
  (let (
    (alert-data (unwrap! (map-get? security-alerts { alert-id: alert-id }) err-not-found))
  )
    (asserts! (is-authorized-technician tx-sender) err-unauthorized)
    (asserts! (not (get resolved alert-data)) err-invalid-input)
    
    (map-set security-alerts
      { alert-id: alert-id }
      (merge alert-data {
        resolved: true,
        response-time: (- burn-block-height (get timestamp alert-data)),
        resolution-cost: resolution-cost
      })
    )
    
    (ok true)
  )
)

;; read only functions
(define-read-only (get-monitor-status (drop-id uint))
  (map-get? security-monitors { drop-id: drop-id })
)

(define-read-only (get-alert-details (alert-id uint))
  (map-get? security-alerts { alert-id: alert-id })
)

(define-read-only (get-maintenance-request (request-id uint))
  (map-get? maintenance-requests { request-id: request-id })
)

(define-read-only (get-technician-info (technician principal))
  (map-get? authorized-technicians { technician: technician })
)

(define-read-only (is-authorized-technician (technician principal))
  (default-to false (get authorized (map-get? authorized-technicians { technician: technician })))
)

(define-read-only (get-system-stats)
  {
    monitoring-active: (var-get monitoring-active),
    total-monitored-drops: (var-get total-monitored-drops),
    next-alert-id: (var-get next-alert-id),
    emergency-fund: (var-get emergency-response-fund),
    system-health: (var-get system-health-score)
  }
)

(define-read-only (calculate-threat-level (drop-id uint))
  (match (map-get? security-monitors { drop-id: drop-id })
    monitor-data 
    (let (
      (tamper-score (get tamper-resistance monitor-data))
      (alert-count (get alerts-generated monitor-data))
    )
      (if (> (+ u1 (/ alert-count u3)) u5) u5 (+ u1 (/ alert-count u3)))
    )
    u0
  )
)

;; private functions
(define-private (trigger-emergency-response (drop-id uint) (alert-id uint))
  (let (
    (response-cost u1000000) ;; 1 STX emergency response
  )
    (if (>= (var-get emergency-response-fund) response-cost)
      (begin
        (var-set emergency-response-fund (- (var-get emergency-response-fund) response-cost))
        (ok true)
      )
      err-insufficient-funds
    )
  )
)

(define-private (calculate-maintenance-cost (maintenance-type (string-ascii 64)) (priority uint))
  (let (
    (base-cost u500000) ;; 0.5 STX base cost
    (priority-multiplier priority)
  )
    (* base-cost priority-multiplier)
  )
)
