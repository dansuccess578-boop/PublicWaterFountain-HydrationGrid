;; title: water-quality-monitor
;; version: 1.0.0
;; summary: Log testing results, detect contamination, and coordinate emergency shutdowns
;; description: Comprehensive water quality monitoring system that tracks test results,
;; detects contamination events, manages emergency protocols, and maintains historical data

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-TEST-NOT-FOUND (err u201))
(define-constant ERR-INVALID-PH (err u202))
(define-constant ERR-INVALID-TURBIDITY (err u203))
(define-constant ERR-FOUNTAIN-NOT-FOUND (err u204))
(define-constant ERR-ALREADY-SHUTDOWN (err u205))
(define-constant ERR-NOT-CONTAMINATED (err u206))

;; Quality thresholds
(define-constant MIN-SAFE-PH u65)
(define-constant MAX-SAFE-PH u85)
(define-constant MAX-SAFE-TURBIDITY u5)
(define-constant MAX-SAFE-BACTERIA u100)
(define-constant MAX-SAFE-LEAD u15)

;; Test status constants
(define-constant TEST-STATUS-PASS u1)
(define-constant TEST-STATUS-FAIL u2)
(define-constant TEST-STATUS-PENDING u3)

;; data vars
(define-data-var test-counter uint u0)
(define-data-var admin principal CONTRACT-OWNER)
(define-data-var emergency-contact (string-ascii 100) "")

;; data maps
(define-map water-tests
  { test-id: uint }
  {
    fountain-id: uint,
    ph-level: uint,
    turbidity: uint,
    bacteria-count: uint,
    lead-level: uint,
    test-date: uint,
    tested-by: principal,
    test-status: uint,
    notes: (string-utf8 300)
  }
)

(define-map contamination-events
  { event-id: uint }
  {
    fountain-id: uint,
    detection-date: uint,
    contamination-type: (string-ascii 50),
    severity-level: uint,
    reported-by: principal,
    resolved: bool,
    resolution-date: uint
  }
)

(define-map fountain-shutdown-status
  { fountain-id: uint }
  {
    is-shutdown: bool,
    shutdown-date: uint,
    shutdown-reason: (string-utf8 200),
    shutdown-by: principal
  }
)

(define-map fountain-test-history
  { fountain-id: uint, test-id: uint }
  { recorded: bool }
)

(define-map tester-certifications
  { tester: principal }
  {
    certified: bool,
    certification-date: uint,
    expiry-date: uint
  }
)

;; private functions
(define-private (is-valid-ph (ph uint))
  (and (>= ph u0) (<= ph u140))
)

(define-private (is-valid-turbidity (turbidity uint))
  (<= turbidity u100)
)

(define-private (is-contaminated (ph uint) (turbidity uint) (bacteria uint) (lead uint))
  (or
    (< ph MIN-SAFE-PH)
    (> ph MAX-SAFE-PH)
    (> turbidity MAX-SAFE-TURBIDITY)
    (> bacteria MAX-SAFE-BACTERIA)
    (> lead MAX-SAFE-LEAD)
  )
)

(define-private (calculate-test-status (ph uint) (turbidity uint) (bacteria uint) (lead uint))
  (if (is-contaminated ph turbidity bacteria lead)
    TEST-STATUS-FAIL
    TEST-STATUS-PASS
  )
)

;; public functions
(define-public (submit-water-test
    (fountain-id uint)
    (ph-level uint)
    (turbidity uint)
    (bacteria-count uint)
    (lead-level uint)
    (notes (string-utf8 300))
  )
  (let
    (
      (test-id (+ (var-get test-counter) u1))
      (test-status (calculate-test-status ph-level turbidity bacteria-count lead-level))
    )
    (asserts! (is-valid-ph ph-level) ERR-INVALID-PH)
    (asserts! (is-valid-turbidity turbidity) ERR-INVALID-TURBIDITY)
    
    (map-set water-tests
      { test-id: test-id }
      {
        fountain-id: fountain-id,
        ph-level: ph-level,
        turbidity: turbidity,
        bacteria-count: bacteria-count,
        lead-level: lead-level,
        test-date: u0,
        tested-by: tx-sender,
        test-status: test-status,
        notes: notes
      }
    )
    
    (map-set fountain-test-history
      { fountain-id: fountain-id, test-id: test-id }
      { recorded: true }
    )
    
    (var-set test-counter test-id)
    
    ;; Auto-trigger contamination event if test fails
    (if (is-eq test-status TEST-STATUS-FAIL)
      (begin
        (try! (create-contamination-event fountain-id "failed-water-test" u3))
        true
      )
      true
    )
    
    (ok test-id)
  )
)

(define-public (create-contamination-event
    (fountain-id uint)
    (contamination-type (string-ascii 50))
    (severity-level uint)
  )
  (let
    (
      (event-id (+ (var-get test-counter) u1))
    )
    (map-set contamination-events
      { event-id: event-id }
      {
        fountain-id: fountain-id,
        detection-date: u0,
        contamination-type: contamination-type,
        severity-level: severity-level,
        reported-by: tx-sender,
        resolved: false,
        resolution-date: u0
      }
    )
    
    ;; Auto-shutdown if severity is high (>= 3)
    (if (>= severity-level u3)
      (try! (emergency-shutdown fountain-id u"High contamination detected - automatic shutdown"))
      true
    )
    
    (ok event-id)
  )
)

(define-public (emergency-shutdown (fountain-id uint) (reason (string-utf8 200)))
  (let
    (
      (shutdown-status (map-get? fountain-shutdown-status { fountain-id: fountain-id }))
    )
    ;; Check if already shutdown
    (asserts! 
      (or
        (is-none shutdown-status)
        (not (get is-shutdown (unwrap-panic shutdown-status)))
      )
      ERR-ALREADY-SHUTDOWN
    )
    
    (map-set fountain-shutdown-status
      { fountain-id: fountain-id }
      {
        is-shutdown: true,
        shutdown-date: u0,
        shutdown-reason: reason,
        shutdown-by: tx-sender
      }
    )
    (ok true)
  )
)

(define-public (restore-fountain-operation (fountain-id uint))
  (let
    (
      (shutdown-status (unwrap! (map-get? fountain-shutdown-status { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (get is-shutdown shutdown-status) ERR-NOT-CONTAMINATED)
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set fountain-shutdown-status
      { fountain-id: fountain-id }
      (merge shutdown-status { is-shutdown: false })
    )
    (ok true)
  )
)

(define-public (resolve-contamination-event (event-id uint))
  (let
    (
      (event (unwrap! (map-get? contamination-events { event-id: event-id }) ERR-TEST-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    (asserts! (not (get resolved event)) ERR-NOT-CONTAMINATED)
    
    (map-set contamination-events
      { event-id: event-id }
      (merge event { resolved: true, resolution-date: u0 })
    )
    (ok true)
  )
)

(define-public (certify-tester (tester principal) (expiry-date uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set tester-certifications
      { tester: tester }
      {
        certified: true,
        certification-date: u0,
        expiry-date: expiry-date
      }
    )
    (ok true)
  )
)

;; read only functions
(define-read-only (get-water-test (test-id uint))
  (ok (map-get? water-tests { test-id: test-id }))
)

(define-read-only (get-contamination-event (event-id uint))
  (ok (map-get? contamination-events { event-id: event-id }))
)

(define-read-only (get-fountain-shutdown-status (fountain-id uint))
  (ok (map-get? fountain-shutdown-status { fountain-id: fountain-id }))
)

(define-read-only (is-fountain-shutdown (fountain-id uint))
  (match (map-get? fountain-shutdown-status { fountain-id: fountain-id })
    status (ok (get is-shutdown status))
    (ok false)
  )
)

(define-read-only (get-test-counter)
  (ok (var-get test-counter))
)

(define-read-only (is-tester-certified (tester principal))
  (match (map-get? tester-certifications { tester: tester })
    cert (ok (and (get certified cert) (> (get expiry-date cert) u0)))
    (ok false)
  )
)

(define-read-only (get-admin)
  (ok (var-get admin))
)

