;; ===========================================
;; ATHLETE REGISTRY SMART CONTRACT
;; ===========================================
;; This contract manages athlete profiles, registration, campaign creation,
;; performance tracking, and reward distribution for the AthFund platform.
;; Provides comprehensive athlete management and sponsorship campaign handling.

;; Error codes for consistent error handling
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-INSUFFICIENT-FUNDS (err u104))
(define-constant ERR-NOT-VERIFIED (err u105))
(define-constant ERR-INVALID-INPUT (err u106))
(define-constant ERR-UNAUTHORIZED (err u107))
(define-constant ERR-CAMPAIGN-INACTIVE (err u108))
(define-constant ERR-GOAL-REACHED (err u109))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-NAME-LENGTH u100)
(define-constant MAX-DESCRIPTION-LENGTH u500)
(define-constant MAX-SPORT-LENGTH u50)
(define-constant MIN-FUNDING-GOAL u100000) ;; $1000 minimum goal
(define-constant MAX-FUNDING-GOAL u10000000) ;; $100k maximum goal
(define-constant PLATFORM-FEE-PERCENT u250) ;; 2.5% platform fee
(define-constant WITHDRAWAL-FEE-PERCENT u100) ;; 1% withdrawal fee

;; Data variables for system state
(define-data-var total-athletes uint u0)
(define-data-var total-campaigns uint u0)
(define-data-var total-funds-raised uint u0)
(define-data-var total-withdrawals uint u0)
(define-data-var platform-fee-balance uint u0)
(define-data-var next-athlete-id uint u1)
(define-data-var next-campaign-id uint u1)

;; Athlete profile data structure
(define-map athletes
  { athlete-id: uint }
  {
    owner: principal,
    name: (string-ascii 100),
    sport: (string-ascii 50),
    description: (string-ascii 500),
    registration-block: uint,
    verification-status: bool,
    total-raised: uint,
    total-withdrawn: uint,
    active-campaigns: uint,
    achievement-count: uint,
    reputation-score: uint
  }
)

;; Campaign data structure
(define-map campaigns
  { campaign-id: uint }
  {
    athlete-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    funding-goal: uint,
    current-funding: uint,
    creation-block: uint,
    end-block: uint,
    status: (string-ascii 20),
    category: (string-ascii 50),
    milestone-count: uint
  }
)

;; Achievement tracking
(define-map achievements
  { achievement-id: uint }
  {
    athlete-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    date-achieved: uint,
    reward-multiplier: uint,
    verification-status: bool
  }
)

;; Withdrawal requests
(define-map withdrawal-requests
  { request-id: uint }
  {
    athlete-id: uint,
    amount: uint,
    purpose: (string-ascii 200),
    request-block: uint,
    status: (string-ascii 20),
    approval-block: (optional uint)
  }
)

;; Athlete lookup by principal
(define-map athlete-principals
  { owner: principal }
  { athlete-id: uint }
)

;; Counter variables for unique IDs
(define-data-var achievement-counter uint u0)
(define-data-var withdrawal-counter uint u0)

;; ===========================================
;; PUBLIC FUNCTIONS - ATHLETE MANAGEMENT
;; ===========================================

;; Register a new athlete on the platform
(define-public (register-athlete (name (string-ascii 100)) (sport (string-ascii 50)) (description (string-ascii 500)))
  (let (
    (athlete-principal tx-sender)
    (new-athlete-id (var-get next-athlete-id))
  )
    ;; Input validation
    (asserts! (>= (len name) u1) ERR-INVALID-INPUT)
    (asserts! (<= (len name) MAX-NAME-LENGTH) ERR-INVALID-INPUT)
    (asserts! (>= (len sport) u1) ERR-INVALID-INPUT)
    (asserts! (<= (len sport) MAX-SPORT-LENGTH) ERR-INVALID-INPUT)
    (asserts! (<= (len description) MAX-DESCRIPTION-LENGTH) ERR-INVALID-INPUT)
    
    ;; Check if athlete already registered
    (asserts! (is-none (map-get? athlete-principals { owner: athlete-principal })) ERR-ALREADY-EXISTS)
    
    ;; Create athlete profile
    (map-set athletes
      { athlete-id: new-athlete-id }
      {
        owner: athlete-principal,
        name: name,
        sport: sport,
        description: description,
        registration-block: stacks-block-height,
        verification-status: false,
        total-raised: u0,
        total-withdrawn: u0,
        active-campaigns: u0,
        achievement-count: u0,
        reputation-score: u100 ;; Starting reputation
      }
    )
    
    ;; Create principal mapping
    (map-set athlete-principals
      { owner: athlete-principal }
      { athlete-id: new-athlete-id }
    )
    
    ;; Update system counters
    (var-set next-athlete-id (+ new-athlete-id u1))
    (var-set total-athletes (+ (var-get total-athletes) u1))
    
    (ok new-athlete-id)
  )
)

;; Update athlete profile information
(define-public (update-profile (new-name (string-ascii 100)) (new-description (string-ascii 500)))
  (let (
    (athlete-principal tx-sender)
    (athlete-lookup (unwrap! (map-get? athlete-principals { owner: athlete-principal }) ERR-NOT-FOUND))
    (athlete-id (get athlete-id athlete-lookup))
    (existing-athlete (unwrap! (map-get? athletes { athlete-id: athlete-id }) ERR-NOT-FOUND))
  )
    ;; Input validation
    (asserts! (>= (len new-name) u1) ERR-INVALID-INPUT)
    (asserts! (<= (len new-name) MAX-NAME-LENGTH) ERR-INVALID-INPUT)
    (asserts! (<= (len new-description) MAX-DESCRIPTION-LENGTH) ERR-INVALID-INPUT)
    
    ;; Update athlete information
    (map-set athletes
      { athlete-id: athlete-id }
      (merge existing-athlete {
        name: new-name,
        description: new-description
      })
    )
    
    (ok true)
  )
)

;; Create a new crowdfunding campaign
(define-public (create-campaign 
  (title (string-ascii 100)) 
  (description (string-ascii 500)) 
  (funding-goal uint) 
  (duration-blocks uint)
  (category (string-ascii 50))
)
  (let (
    (athlete-principal tx-sender)
    (athlete-lookup (unwrap! (map-get? athlete-principals { owner: athlete-principal }) ERR-NOT-FOUND))
    (athlete-id (get athlete-id athlete-lookup))
    (athlete-data (unwrap! (map-get? athletes { athlete-id: athlete-id }) ERR-NOT-FOUND))
    (new-campaign-id (var-get next-campaign-id))
  )
    ;; Input validation
    (asserts! (>= (len title) u1) ERR-INVALID-INPUT)
    (asserts! (<= (len title) MAX-NAME-LENGTH) ERR-INVALID-INPUT)
    (asserts! (<= (len description) MAX-DESCRIPTION-LENGTH) ERR-INVALID-INPUT)
    (asserts! (>= funding-goal MIN-FUNDING-GOAL) ERR-INVALID-AMOUNT)
    (asserts! (<= funding-goal MAX-FUNDING-GOAL) ERR-INVALID-AMOUNT)
    (asserts! (> duration-blocks u0) ERR-INVALID-INPUT)
    
    ;; Check if athlete is verified
    (asserts! (get verification-status athlete-data) ERR-NOT-VERIFIED)
    
    ;; Create campaign record
    (map-set campaigns
      { campaign-id: new-campaign-id }
      {
        athlete-id: athlete-id,
        title: title,
        description: description,
        funding-goal: funding-goal,
        current-funding: u0,
        creation-block: stacks-block-height,
        end-block: (+ stacks-block-height duration-blocks),
        status: "ACTIVE",
        category: category,
        milestone-count: u0
      }
    )
    
    ;; Update athlete's active campaign count
    (map-set athletes
      { athlete-id: athlete-id }
      (merge athlete-data {
        active-campaigns: (+ (get active-campaigns athlete-data) u1)
      })
    )
    
    ;; Update system counters
    (var-set next-campaign-id (+ new-campaign-id u1))
    (var-set total-campaigns (+ (var-get total-campaigns) u1))
    
    (ok new-campaign-id)
  )
)

;; Record an athletic achievement
(define-public (record-achievement 
  (title (string-ascii 100)) 
  (description (string-ascii 500)) 
  (reward-multiplier uint)
)
  (let (
    (athlete-principal tx-sender)
    (athlete-lookup (unwrap! (map-get? athlete-principals { owner: athlete-principal }) ERR-NOT-FOUND))
    (athlete-id (get athlete-id athlete-lookup))
    (athlete-data (unwrap! (map-get? athletes { athlete-id: athlete-id }) ERR-NOT-FOUND))
    (new-achievement-id (+ (var-get achievement-counter) u1))
  )
    ;; Input validation
    (asserts! (>= (len title) u1) ERR-INVALID-INPUT)
    (asserts! (<= (len title) MAX-NAME-LENGTH) ERR-INVALID-INPUT)
    (asserts! (<= (len description) MAX-DESCRIPTION-LENGTH) ERR-INVALID-INPUT)
    (asserts! (<= reward-multiplier u500) ERR-INVALID-INPUT) ;; Max 5x multiplier
    
    ;; Create achievement record
    (map-set achievements
      { achievement-id: new-achievement-id }
      {
        athlete-id: athlete-id,
        title: title,
        description: description,
        date-achieved: stacks-block-height,
        reward-multiplier: reward-multiplier,
        verification-status: false
      }
    )
    
    ;; Update athlete's achievement count and reputation
    (map-set athletes
      { athlete-id: athlete-id }
      (merge athlete-data {
        achievement-count: (+ (get achievement-count athlete-data) u1),
        reputation-score: (+ (get reputation-score athlete-data) u10)
      })
    )
    
    ;; Update counter
    (var-set achievement-counter new-achievement-id)
    
    (ok new-achievement-id)
  )
)

;; Request withdrawal of funds
(define-public (request-withdrawal (amount uint) (purpose (string-ascii 200)))
  (let (
    (athlete-principal tx-sender)
    (athlete-lookup (unwrap! (map-get? athlete-principals { owner: athlete-principal }) ERR-NOT-FOUND))
    (athlete-id (get athlete-id athlete-lookup))
    (athlete-data (unwrap! (map-get? athletes { athlete-id: athlete-id }) ERR-NOT-FOUND))
    (new-request-id (+ (var-get withdrawal-counter) u1))
    (available-funds (- (get total-raised athlete-data) (get total-withdrawn athlete-data)))
  )
    ;; Input validation
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (len purpose) u1) ERR-INVALID-INPUT)
    (asserts! (<= amount available-funds) ERR-INSUFFICIENT-FUNDS)
    
    ;; Check if athlete is verified
    (asserts! (get verification-status athlete-data) ERR-NOT-VERIFIED)
    
    ;; Create withdrawal request
    (map-set withdrawal-requests
      { request-id: new-request-id }
      {
        athlete-id: athlete-id,
        amount: amount,
        purpose: purpose,
        request-block: stacks-block-height,
        status: "PENDING",
        approval-block: none
      }
    )
    
    ;; Update counter
    (var-set withdrawal-counter new-request-id)
    
    (ok new-request-id)
  )
)

;; ===========================================
;; ADMINISTRATIVE FUNCTIONS
;; ===========================================

;; Verify athlete status (admin only)
(define-public (verify-athlete (athlete-id uint) (approved bool))
  (begin
    ;; Only contract owner can verify athletes
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    
    (let (
      (existing-athlete (unwrap! (map-get? athletes { athlete-id: athlete-id }) ERR-NOT-FOUND))
    )
      ;; Update verification status
      (map-set athletes
        { athlete-id: athlete-id }
        (merge existing-athlete { verification-status: approved })
      )
      
      (ok approved)
    )
  )
)

;; Approve withdrawal request (admin only)
(define-public (approve-withdrawal (request-id uint) (approved bool))
  (begin
    ;; Only contract owner can approve withdrawals
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    
    (let (
      (withdrawal-request (unwrap! (map-get? withdrawal-requests { request-id: request-id }) ERR-NOT-FOUND))
      (athlete-id (get athlete-id withdrawal-request))
      (athlete-data (unwrap! (map-get? athletes { athlete-id: athlete-id }) ERR-NOT-FOUND))
    )
      ;; Update request status
      (map-set withdrawal-requests
        { request-id: request-id }
        (merge withdrawal-request {
          status: (if approved "APPROVED" "DENIED"),
          approval-block: (some stacks-block-height)
        })
      )
      
      ;; If approved, update athlete's withdrawal total
      (if approved
        (begin
          (map-set athletes
            { athlete-id: athlete-id }
            (merge athlete-data {
              total-withdrawn: (+ (get total-withdrawn athlete-data) (get amount withdrawal-request))
            })
          )
          (var-set total-withdrawals (+ (var-get total-withdrawals) (get amount withdrawal-request)))
        )
        true
      )
      
      (ok approved)
    )
  )
)

;; Verify achievement (admin only)
(define-public (verify-achievement (achievement-id uint) (verified bool))
  (begin
    ;; Only contract owner can verify achievements
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    
    (let (
      (existing-achievement (unwrap! (map-get? achievements { achievement-id: achievement-id }) ERR-NOT-FOUND))
    )
      ;; Update verification status
      (map-set achievements
        { achievement-id: achievement-id }
        (merge existing-achievement { verification-status: verified })
      )
      
      (ok verified)
    )
  )
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get athlete information by ID
(define-read-only (get-athlete-info (athlete-id uint))
  (map-get? athletes { athlete-id: athlete-id })
)

;; Get athlete ID by principal
(define-read-only (get-athlete-id-by-principal (owner principal))
  (map-get? athlete-principals { owner: owner })
)

;; Get campaign details
(define-read-only (get-campaign-details (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

;; Get achievement details
(define-read-only (get-achievement-details (achievement-id uint))
  (map-get? achievements { achievement-id: achievement-id })
)

;; Get withdrawal request details
(define-read-only (get-withdrawal-request (request-id uint))
  (map-get? withdrawal-requests { request-id: request-id })
)

;; Check if athlete is verified
(define-read-only (is-verified-athlete (athlete-id uint))
  (match (map-get? athletes { athlete-id: athlete-id })
    athlete-data (get verification-status athlete-data)
    false
  )
)

;; Get total amount raised by athlete
(define-read-only (get-total-funded (athlete-id uint))
  (match (map-get? athletes { athlete-id: athlete-id })
    athlete-data (ok (get total-raised athlete-data))
    ERR-NOT-FOUND
  )
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-athletes: (var-get total-athletes),
    total-campaigns: (var-get total-campaigns),
    total-funds-raised: (var-get total-funds-raised),
    total-withdrawals: (var-get total-withdrawals),
    platform-fee-balance: (var-get platform-fee-balance)
  }
)

;; Get campaign funding progress
(define-read-only (get-campaign-progress (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign-data 
    (let (
      (current (get current-funding campaign-data))
      (goal (get funding-goal campaign-data))
    )
      (ok {
        current-funding: current,
        funding-goal: goal,
        progress-percent: (/ (* current u100) goal),
        remaining: (- goal current)
      })
    )
    ERR-NOT-FOUND
  )
)

;; Calculate platform fee for amount
(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-PERCENT) u10000)
)

;; Calculate withdrawal fee for amount
(define-read-only (calculate-withdrawal-fee (amount uint))
  (/ (* amount WITHDRAWAL-FEE-PERCENT) u10000)
)
