;; title: maintenance-scheduling-system
;; version: 1.0.0
;; summary: Track repair history, schedule preventive maintenance, and prioritize broken fountain repairs
;; description: Comprehensive maintenance management system for tracking repair history,
;; scheduling preventive maintenance, prioritizing repairs, and resource allocation

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-MAINTENANCE-NOT-FOUND (err u301))
(define-constant ERR-INVALID-PRIORITY (err u302))
(define-constant ERR-INVALID-COST (err u303))
(define-constant ERR-ALREADY-COMPLETED (err u304))
(define-constant ERR-FOUNTAIN-NOT-FOUND (err u305))

;; Priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)

;; Maintenance types
(define-constant MAINTENANCE-TYPE-PREVENTIVE u1)
(define-constant MAINTENANCE-TYPE-REPAIR u2)
(define-constant MAINTENANCE-TYPE-INSPECTION u3)
(define-constant MAINTENANCE-TYPE-UPGRADE u4)

;; Status constants
(define-constant STATUS-SCHEDULED u1)
(define-constant STATUS-IN-PROGRESS u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-CANCELLED u4)

;; data vars
(define-data-var maintenance-counter uint u0)
(define-data-var admin principal CONTRACT-OWNER)
(define-data-var total-maintenance-cost uint u0)

;; data maps
(define-map maintenance-records
  { maintenance-id: uint }
  {
    fountain-id: uint,
    maintenance-type: uint,
    priority-level: uint,
    scheduled-date: uint,
    completion-date: uint,
    technician: principal,
    cost: uint,
    status: uint,
    description: (string-utf8 300),
    created-by: principal
  }
)

(define-map fountain-maintenance-history
  { fountain-id: uint, maintenance-id: uint }
  { recorded: bool }
)

(define-map preventive-maintenance-schedule
  { fountain-id: uint }
  {
    last-maintenance: uint,
    next-scheduled: uint,
    frequency-days: uint,
    maintenance-plan: (string-utf8 200)
  }
)

(define-map technician-assignments
  { technician: principal }
  {
    active-assignments: uint,
    completed-tasks: uint,
    certification-level: uint,
    available: bool
  }
)

(define-map repair-priority-queue
  { fountain-id: uint }
  {
    priority: uint,
    reported-date: uint,
    issue-description: (string-utf8 300),
    estimated-cost: uint
  }
)

;; private functions
(define-private (is-valid-priority (priority uint))
  (and (>= priority u1) (<= priority u4))
)

(define-private (is-valid-maintenance-type (mtype uint))
  (and (>= mtype u1) (<= mtype u4))
)

(define-private (is-valid-status (status uint))
  (and (>= status u1) (<= status u4))
)

(define-private (calculate-next-maintenance (last-date uint) (frequency uint))
  (+ last-date frequency)
)

;; public functions
(define-public (schedule-maintenance
    (fountain-id uint)
    (maintenance-type uint)
    (priority-level uint)
    (scheduled-date uint)
    (description (string-utf8 300))
    (estimated-cost uint)
  )
  (let
    (
      (maintenance-id (+ (var-get maintenance-counter) u1))
    )
    (asserts! (is-valid-priority priority-level) ERR-INVALID-PRIORITY)
    (asserts! (is-valid-maintenance-type maintenance-type) ERR-INVALID-PRIORITY)
    (asserts! (> estimated-cost u0) ERR-INVALID-COST)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      {
        fountain-id: fountain-id,
        maintenance-type: maintenance-type,
        priority-level: priority-level,
        scheduled-date: scheduled-date,
        completion-date: u0,
        technician: tx-sender,
        cost: estimated-cost,
        status: STATUS-SCHEDULED,
        description: description,
        created-by: tx-sender
      }
    )
    
    (map-set fountain-maintenance-history
      { fountain-id: fountain-id, maintenance-id: maintenance-id }
      { recorded: true }
    )
    
    (var-set maintenance-counter maintenance-id)
    (ok maintenance-id)
  )
)

(define-public (update-maintenance-status (maintenance-id uint) (new-status uint))
  (let
    (
      (record (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) ERR-MAINTENANCE-NOT-FOUND))
    )
    (asserts! (is-valid-status new-status) ERR-INVALID-PRIORITY)
    (asserts! (or (is-eq tx-sender (var-get admin)) (is-eq tx-sender (get technician record))) ERR-NOT-AUTHORIZED)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge record { status: new-status })
    )
    (ok true)
  )
)

(define-public (complete-maintenance (maintenance-id uint) (actual-cost uint))
  (let
    (
      (record (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) ERR-MAINTENANCE-NOT-FOUND))
    )
    (asserts! (not (is-eq (get status record) STATUS-COMPLETED)) ERR-ALREADY-COMPLETED)
    (asserts! (or (is-eq tx-sender (var-get admin)) (is-eq tx-sender (get technician record))) ERR-NOT-AUTHORIZED)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge record 
        { 
          status: STATUS-COMPLETED, 
          completion-date: u0,
          cost: actual-cost
        }
      )
    )
    
    ;; Update total maintenance cost
    (var-set total-maintenance-cost (+ (var-get total-maintenance-cost) actual-cost))
    (ok true)
  )
)

(define-public (add-to-priority-queue
    (fountain-id uint)
    (priority uint)
    (issue-description (string-utf8 300))
    (estimated-cost uint)
  )
  (begin
    (asserts! (is-valid-priority priority) ERR-INVALID-PRIORITY)
    
    (map-set repair-priority-queue
      { fountain-id: fountain-id }
      {
        priority: priority,
        reported-date: u0,
        issue-description: issue-description,
        estimated-cost: estimated-cost
      }
    )
    (ok true)
  )
)

(define-public (remove-from-priority-queue (fountain-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? repair-priority-queue { fountain-id: fountain-id })) ERR-FOUNTAIN-NOT-FOUND)
    
    (map-delete repair-priority-queue { fountain-id: fountain-id })
    (ok true)
  )
)

(define-public (set-preventive-maintenance-schedule
    (fountain-id uint)
    (frequency-days uint)
    (maintenance-plan (string-utf8 200))
  )
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set preventive-maintenance-schedule
      { fountain-id: fountain-id }
      {
        last-maintenance: u0,
        next-scheduled: (calculate-next-maintenance u0 frequency-days),
        frequency-days: frequency-days,
        maintenance-plan: maintenance-plan
      }
    )
    (ok true)
  )
)

(define-public (update-preventive-maintenance (fountain-id uint))
  (let
    (
      (schedule (unwrap! (map-get? preventive-maintenance-schedule { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set preventive-maintenance-schedule
      { fountain-id: fountain-id }
      (merge schedule
        {
          last-maintenance: u0,
          next-scheduled: (calculate-next-maintenance u0 (get frequency-days schedule))
        }
      )
    )
    (ok true)
  )
)

(define-public (assign-technician (maintenance-id uint) (technician principal))
  (let
    (
      (record (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) ERR-MAINTENANCE-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge record { technician: technician })
    )
    (ok true)
  )
)

(define-public (register-technician (technician principal) (certification-level uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set technician-assignments
      { technician: technician }
      {
        active-assignments: u0,
        completed-tasks: u0,
        certification-level: certification-level,
        available: true
      }
    )
    (ok true)
  )
)

;; read only functions
(define-read-only (get-maintenance-record (maintenance-id uint))
  (ok (map-get? maintenance-records { maintenance-id: maintenance-id }))
)

(define-read-only (get-priority-queue-item (fountain-id uint))
  (ok (map-get? repair-priority-queue { fountain-id: fountain-id }))
)

(define-read-only (get-preventive-maintenance-schedule (fountain-id uint))
  (ok (map-get? preventive-maintenance-schedule { fountain-id: fountain-id }))
)

(define-read-only (get-technician-info (technician principal))
  (ok (map-get? technician-assignments { technician: technician }))
)

(define-read-only (get-maintenance-counter)
  (ok (var-get maintenance-counter))
)

(define-read-only (get-total-maintenance-cost)
  (ok (var-get total-maintenance-cost))
)

(define-read-only (is-maintenance-due (fountain-id uint))
  (match (map-get? preventive-maintenance-schedule { fountain-id: fountain-id })
    schedule (ok (>= u0 (get next-scheduled schedule)))
    (ok false)
  )
)

(define-read-only (get-admin)
  (ok (var-get admin))
)

