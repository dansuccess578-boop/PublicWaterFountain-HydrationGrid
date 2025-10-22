;; title: hydration-access-rewards
;; version: 1.0.0
;; summary: Token incentives for reporting issues, water testing volunteers, and fountain installation sponsors
;; description: Gamified reward system that distributes tokens for community engagement,
;; including issue reporting, volunteer testing, and sponsorship contributions

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-INSUFFICIENT-BALANCE (err u401))
(define-constant ERR-ALREADY-CLAIMED (err u402))
(define-constant ERR-INVALID-AMOUNT (err u403))
(define-constant ERR-REWARD-NOT-FOUND (err u404))
(define-constant ERR-USER-NOT-FOUND (err u405))

;; Reward amounts
(define-constant REWARD-ISSUE-REPORT u10)
(define-constant REWARD-WATER-TEST u25)
(define-constant REWARD-INSTALLATION-SPONSOR u1000)
(define-constant REWARD-MAINTENANCE-HELP u15)
(define-constant REWARD-QUALITY-CHECK u20)

;; Achievement levels
(define-constant LEVEL-BEGINNER u1)
(define-constant LEVEL-CONTRIBUTOR u2)
(define-constant LEVEL-CHAMPION u3)
(define-constant LEVEL-GUARDIAN u4)

;; data vars
(define-data-var reward-pool uint u1000000)
(define-data-var total-distributed uint u0)
(define-data-var admin principal CONTRACT-OWNER)
(define-data-var rewards-enabled bool true)

;; data maps
(define-map user-balances
  { user: principal }
  {
    balance: uint,
    total-earned: uint,
    level: uint,
    contribution-count: uint,
    last-reward-date: uint
  }
)

(define-map reward-claims
  { user: principal, activity-id: uint }
  {
    claimed: bool,
    claim-date: uint,
    reward-amount: uint,
    activity-type: (string-ascii 50)
  }
)

(define-map sponsor-contributions
  { sponsor: principal }
  {
    total-contributed: uint,
    fountain-count: uint,
    sponsor-level: uint,
    first-contribution: uint
  }
)

(define-map activity-rewards
  { activity-id: uint }
  {
    user: principal,
    reward-amount: uint,
    activity-type: (string-ascii 50),
    fountain-id: uint,
    timestamp: uint,
    approved: bool
  }
)

(define-map leaderboard
  { user: principal }
  {
    rank: uint,
    total-points: uint,
    badges: uint
  }
)

;; Activity counter
(define-data-var activity-counter uint u0)

;; private functions
(define-private (calculate-level (contribution-count uint))
  (if (>= contribution-count u100)
    LEVEL-GUARDIAN
    (if (>= contribution-count u50)
      LEVEL-CHAMPION
      (if (>= contribution-count u10)
        LEVEL-CONTRIBUTOR
        LEVEL-BEGINNER
      )
    )
  )
)

(define-private (update-user-level (user principal) (contribution-count uint))
  (let
    (
      (user-data (default-to 
        { balance: u0, total-earned: u0, level: LEVEL-BEGINNER, contribution-count: u0, last-reward-date: u0 }
        (map-get? user-balances { user: user })
      ))
    )
    (map-set user-balances
      { user: user }
      (merge user-data { level: (calculate-level contribution-count) })
    )
  )
)

;; public functions
(define-public (claim-reward (activity-type (string-ascii 50)) (fountain-id uint) (reward-amount uint))
  (let
    (
      (activity-id (+ (var-get activity-counter) u1))
      (user-data (default-to 
        { balance: u0, total-earned: u0, level: LEVEL-BEGINNER, contribution-count: u0, last-reward-date: u0 }
        (map-get? user-balances { user: tx-sender })
      ))
    )
    (asserts! (var-get rewards-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (<= reward-amount (var-get reward-pool)) ERR-INSUFFICIENT-BALANCE)
    (asserts! (> reward-amount u0) ERR-INVALID-AMOUNT)
    
    ;; Record activity
    (map-set activity-rewards
      { activity-id: activity-id }
      {
        user: tx-sender,
        reward-amount: reward-amount,
        activity-type: activity-type,
        fountain-id: fountain-id,
        timestamp: u0,
        approved: true
      }
    )
    
    ;; Update user balance
    (map-set user-balances
      { user: tx-sender }
      {
        balance: (+ (get balance user-data) reward-amount),
        total-earned: (+ (get total-earned user-data) reward-amount),
        level: (get level user-data),
        contribution-count: (+ (get contribution-count user-data) u1),
        last-reward-date: u0
      }
    )
    
    ;; Record claim
    (map-set reward-claims
      { user: tx-sender, activity-id: activity-id }
      {
        claimed: true,
        claim-date: u0,
        reward-amount: reward-amount,
        activity-type: activity-type
      }
    )
    
    ;; Update pool and totals
    (var-set reward-pool (- (var-get reward-pool) reward-amount))
    (var-set total-distributed (+ (var-get total-distributed) reward-amount))
    (var-set activity-counter activity-id)
    
    ;; Update user level
    (update-user-level tx-sender (+ (get contribution-count user-data) u1))
    
    (ok activity-id)
  )
)

(define-public (report-issue-reward (fountain-id uint))
  (claim-reward "issue-report" fountain-id REWARD-ISSUE-REPORT)
)

(define-public (water-test-reward (fountain-id uint))
  (claim-reward "water-test" fountain-id REWARD-WATER-TEST)
)

(define-public (maintenance-help-reward (fountain-id uint))
  (claim-reward "maintenance-help" fountain-id REWARD-MAINTENANCE-HELP)
)

(define-public (register-sponsor (fountain-id uint) (contribution-amount uint))
  (let
    (
      (sponsor-data (default-to
        { total-contributed: u0, fountain-count: u0, sponsor-level: u1, first-contribution: u0 }
        (map-get? sponsor-contributions { sponsor: tx-sender })
      ))
    )
    (asserts! (>= contribution-amount u1000) ERR-INVALID-AMOUNT)
    
    (map-set sponsor-contributions
      { sponsor: tx-sender }
      {
        total-contributed: (+ (get total-contributed sponsor-data) contribution-amount),
        fountain-count: (+ (get fountain-count sponsor-data) u1),
        sponsor-level: (if (>= (+ (get total-contributed sponsor-data) contribution-amount) u10000) u3
                          (if (>= (+ (get total-contributed sponsor-data) contribution-amount) u5000) u2 u1)),
        first-contribution: (get first-contribution sponsor-data)
      }
    )
    
    ;; Grant sponsor reward
    (try! (claim-reward "installation-sponsor" fountain-id REWARD-INSTALLATION-SPONSOR))
    (ok true)
  )
)

(define-public (add-to-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok true)
  )
)

(define-public (toggle-rewards (enabled bool))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    (var-set rewards-enabled enabled)
    (ok true)
  )
)

(define-public (update-leaderboard (user principal) (points uint) (badges uint))
  (begin
    (asserts! (is-eq tx-sender (var-get admin)) ERR-NOT-AUTHORIZED)
    
    (map-set leaderboard
      { user: user }
      {
        rank: u0,
        total-points: points,
        badges: badges
      }
    )
    (ok true)
  )
)

;; read only functions
(define-read-only (get-user-balance (user principal))
  (ok (map-get? user-balances { user: user }))
)

(define-read-only (get-activity-reward (activity-id uint))
  (ok (map-get? activity-rewards { activity-id: activity-id }))
)

(define-read-only (get-sponsor-info (sponsor principal))
  (ok (map-get? sponsor-contributions { sponsor: sponsor }))
)

(define-read-only (has-claimed (user principal) (activity-id uint))
  (match (map-get? reward-claims { user: user, activity-id: activity-id })
    claim (ok (get claimed claim))
    (ok false)
  )
)

(define-read-only (get-reward-pool)
  (ok (var-get reward-pool))
)

(define-read-only (get-total-distributed)
  (ok (var-get total-distributed))
)

(define-read-only (get-user-level (user principal))
  (match (map-get? user-balances { user: user })
    data (ok (get level data))
    (ok LEVEL-BEGINNER)
  )
)

(define-read-only (get-leaderboard-position (user principal))
  (ok (map-get? leaderboard { user: user }))
)

(define-read-only (are-rewards-enabled)
  (ok (var-get rewards-enabled))
)

(define-read-only (get-admin)
  (ok (var-get admin))
)

