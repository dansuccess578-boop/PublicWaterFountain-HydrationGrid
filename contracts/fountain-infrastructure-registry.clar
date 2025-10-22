;; title: fountain-infrastructure-registry
;; version: 1.0.0
;; summary: Track fountain locations with operational status, water pressure, and accessibility ratings
;; description: Manages a registry of public water fountains including location data,
;; operational metrics, water pressure readings, and accessibility information

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-FOUNTAIN-NOT-FOUND (err u101))
(define-constant ERR-FOUNTAIN-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-LATITUDE (err u103))
(define-constant ERR-INVALID-LONGITUDE (err u104))
(define-constant ERR-INVALID-PRESSURE (err u105))
(define-constant ERR-INVALID-ACCESSIBILITY (err u106))

;; Status constants
(define-constant STATUS-OPERATIONAL u1)
(define-constant STATUS-MAINTENANCE u2)
(define-constant STATUS-BROKEN u3)
(define-constant STATUS-DECOMMISSIONED u4)

;; data vars
(define-data-var fountain-counter uint u0)
(define-data-var admin principal CONTRACT-OWNER)

;; data maps
(define-map fountains
  { fountain-id: uint }
  {
    name: (string-ascii 100),
    latitude: int,
    longitude: int,
    operational-status: uint,
    water-pressure: uint,
    accessibility-rating: uint,
    installation-date: uint,
    last-inspection: uint,
    registered-by: principal,
    active: bool
  }
)

(define-map fountain-metadata
  { fountain-id: uint }
  {
    address: (string-ascii 200),
    notes: (string-utf8 500),
    flow-rate: uint,
    fountain-type: (string-ascii 50)
  }
)

(define-map operator-fountains
  { operator: principal, fountain-id: uint }
  { assigned: bool }
)

;; private functions
(define-private (is-valid-latitude (lat int))
  (and (>= lat -90000000) (<= lat 90000000))
)

(define-private (is-valid-longitude (lon int))
  (and (>= lon -180000000) (<= lon 180000000))
)

(define-private (is-valid-status (status uint))
  (and (>= status u1) (<= status u4))
)

(define-private (is-valid-accessibility (rating uint))
  (and (>= rating u1) (<= rating u10))
)

;; public functions
(define-public (register-fountain
    (name (string-ascii 100))
    (latitude int)
    (longitude int)
    (accessibility-rating uint)
    (address (string-ascii 200))
  )
  (let
    (
      (fountain-id (+ (var-get fountain-counter) u1))
    )
    (asserts! (is-valid-latitude latitude) ERR-INVALID-LATITUDE)
    (asserts! (is-valid-longitude longitude) ERR-INVALID-LONGITUDE)
    (asserts! (is-valid-accessibility accessibility-rating) ERR-INVALID-ACCESSIBILITY)
    
    (map-set fountains
      { fountain-id: fountain-id }
      {
        name: name,
        latitude: latitude,
        longitude: longitude,
        operational-status: STATUS-OPERATIONAL,
        water-pressure: u100,
        accessibility-rating: accessibility-rating,
        installation-date: u0,
        last-inspection: u0,
        registered-by: tx-sender,
        active: true
      }
    )
    
    (map-set fountain-metadata
      { fountain-id: fountain-id }
      {
        address: address,
        notes: u"",
        flow-rate: u50,
        fountain-type: "standard"
      }
    )
    
    (var-set fountain-counter fountain-id)
    (ok fountain-id)
  )
)

(define-public (update-operational-status (fountain-id uint) (new-status uint))
  (let
    (
      (fountain (unwrap! (map-get? fountains { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (is-valid-status new-status) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq tx-sender (var-get admin)) (is-eq tx-sender (get registered-by fountain))) ERR-NOT-AUTHORIZED)
    
    (map-set fountains
      { fountain-id: fountain-id }
      (merge fountain { operational-status: new-status, last-inspection: u0 })
    )
    (ok true)
  )
)

(define-public (update-water-pressure (fountain-id uint) (pressure uint))
  (let
    (
      (fountain (unwrap! (map-get? fountains { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (> pressure u0) ERR-INVALID-PRESSURE)
    (asserts! (or (is-eq tx-sender (var-get admin)) (is-eq tx-sender (get registered-by fountain))) ERR-NOT-AUTHORIZED)
    
    (map-set fountains
      { fountain-id: fountain-id }
      (merge fountain { water-pressure: pressure, last-inspection: u0 })
    )
    (ok true)
  )
)

(define-public (update-accessibility-rating (fountain-id uint) (rating uint))
  (let
    (
      (fountain (unwrap! (map-get? fountains { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (is-valid-accessibility rating) ERR-INVALID-ACCESSIBILITY)
    (asserts! (or (is-eq tx-sender (var-get admin)) (is-eq tx-sender (get registered-by fountain))) ERR-NOT-AUTHORIZED)
    
    (map-set fountains
      { fountain-id: fountain-id }
      (merge fountain { accessibility-rating: rating })
    )
    (ok true)
  )
)

(define-public (deactivate-fountain (fountain-id uint))
  (let
    (
      (fountain (unwrap! (map-get? fountains { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set fountains
      { fountain-id: fountain-id }
      (merge fountain { active: false, operational-status: STATUS-DECOMMISSIONED })
    )
    (ok true)
  )
)

(define-public (update-fountain-metadata
    (fountain-id uint)
    (notes (string-utf8 500))
    (flow-rate uint)
    (fountain-type (string-ascii 50))
  )
  (let
    (
      (fountain (unwrap! (map-get? fountains { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
      (metadata (unwrap! (map-get? fountain-metadata { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (var-get admin)) (is-eq tx-sender (get registered-by fountain))) ERR-NOT-AUTHORIZED)
    
    (map-set fountain-metadata
      { fountain-id: fountain-id }
      {
        address: (get address metadata),
        notes: notes,
        flow-rate: flow-rate,
        fountain-type: fountain-type
      }
    )
    (ok true)
  )
)

(define-public (assign-operator (fountain-id uint) (operator principal))
  (let
    (
      (fountain (unwrap! (map-get? fountains { fountain-id: fountain-id }) ERR-FOUNTAIN-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set operator-fountains
      { operator: operator, fountain-id: fountain-id }
      { assigned: true }
    )
    (ok true)
  )
)

;; read only functions
(define-read-only (get-fountain (fountain-id uint))
  (ok (map-get? fountains { fountain-id: fountain-id }))
)

(define-read-only (get-fountain-metadata (fountain-id uint))
  (ok (map-get? fountain-metadata { fountain-id: fountain-id }))
)

(define-read-only (get-fountain-counter)
  (ok (var-get fountain-counter))
)

(define-read-only (is-fountain-operational (fountain-id uint))
  (match (map-get? fountains { fountain-id: fountain-id })
    fountain (ok (and (is-eq (get operational-status fountain) STATUS-OPERATIONAL) (get active fountain)))
    (ok false)
  )
)

(define-read-only (get-fountain-location (fountain-id uint))
  (match (map-get? fountains { fountain-id: fountain-id })
    fountain (ok { latitude: (get latitude fountain), longitude: (get longitude fountain) })
    ERR-FOUNTAIN-NOT-FOUND
  )
)

(define-read-only (is-operator-assigned (operator principal) (fountain-id uint))
  (default-to false (get assigned (map-get? operator-fountains { operator: operator, fountain-id: fountain-id })))
)

(define-read-only (get-admin)
  (ok (var-get admin))
)

