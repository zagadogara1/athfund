;; ===========================================
;; SPONSORSHIP FUNDING SMART CONTRACT
;; ===========================================
;; This contract handles crowdfunding, token management, sponsor contributions,
;; milestone tracking, and reward distribution for the AthFund platform.
;; Provides comprehensive sponsorship and funding management capabilities.

;; Error codes for consistent error handling
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-ALREADY-EXISTS (err u202))
(define-constant ERR-INVALID-AMOUNT (err u203))
(define-constant ERR-INSUFFICIENT-BALANCE (err u204))
(define-constant ERR-CAMPAIGN-ENDED (err u205))
(define-constant ERR-CAMPAIGN-INACTIVE (err u206))
(define-constant ERR-UNAUTHORIZED (err u207))
(define-constant ERR-INVALID-INPUT (err u208))
(define-constant ERR-MILESTONE-NOT-MET (err u209))
(define-constant ERR-TOKEN-TRANSFER-FAILED (err u210))
(define-constant ERR-ALREADY-CLAIMED (err u211))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MIN-CONTRIBUTION u1000) ;; $10 minimum contribution
(define-constant MAX-CONTRIBUTION u1000000) ;; $10k maximum single contribution
(define-constant TOKEN-DECIMALS u6) ;; 6 decimal places for tokens
(define-constant BASE-TOKEN-RATE u100) ;; 1 token per $1 contributed
(define-constant PLATFORM-FEE-PERCENT u250) ;; 2.5% platform fee
(define-constant MAX-MILESTONE-REWARD u5000) ;; Max 50x reward multiplier

;; Data variables for system state
(define-data-var total-sponsors uint u0)
(define-data-var total-contributions uint u0)
(define-data-var total-tokens-issued uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var platform-revenue uint u0)
(define-data-var next-contribution-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var next-reward-id uint u1)

;; Sponsor information
(define-map sponsors
  { sponsor: principal }
  {
    total-contributed: uint,
    total-tokens: uint,
    contributions-count: uint,
    first-contribution-block: uint,
    reputation-level: uint,
    rewards-claimed: uint
  }
)

;; Individual contributions tracking
(define-map contributions
  { contribution-id: uint }
  {
    sponsor: principal,
    campaign-id: uint,
    amount: uint,
    tokens-issued: uint,
    contribution-block: uint,
    contribution-type: (string-ascii 30),
    message: (string-ascii 200)
  }
)

;; Campaign funding tracking
(define-map campaign-funding
  { campaign-id: uint }
  {
    total-raised: uint,
    total-contributors: uint,
    tokens-issued: uint,
    platform-fees-collected: uint,
    funding-start-block: uint,
    last-contribution-block: uint
  }
)

;; Milestone definitions and tracking
(define-map milestones
  { milestone-id: uint }
  {
    campaign-id: uint,
    target-amount: uint,
    reward-multiplier: uint,
    description: (string-ascii 200),
    achieved: bool,
    achievement-block: (optional uint),
    total-rewards-distributed: uint
  }
)

;; Token balances for sponsors
(define-map token-balances
  { sponsor: principal, campaign-id: uint }
  {
    balance: uint,
    earned-tokens: uint,
    milestone-rewards: uint,
    last-reward-claim: uint
  }
)

;; Reward distribution tracking
(define-map reward-distributions
  { reward-id: uint }
  {
    milestone-id: uint,
    sponsor: principal,
    amount: uint,
    distribution-block: uint,
    reward-type: (string-ascii 30)
  }
)

;; Campaign sponsor lists
(define-map campaign-sponsors
  { campaign-id: uint, sponsor: principal }
  {
    total-contribution: uint,
    token-balance: uint,
    first-contribution-block: uint,
    contribution-count: uint
  }
)

;; ===========================================
;; PUBLIC FUNCTIONS - SPONSORSHIP MANAGEMENT
;; ===========================================

;; Contribute to an athlete's campaign
(define-public (contribute-to-campaign 
  (campaign-id uint) 
  (amount uint) 
  (message (string-ascii 200))
)
  (let (
    (sponsor-principal tx-sender)
    (new-contribution-id (var-get next-contribution-id))
    (platform-fee (calculate-platform-fee amount))
    (net-contribution (- amount platform-fee))
    (tokens-to-issue (calculate-tokens-for-amount net-contribution))
    (existing-sponsor (default-to 
      {
        total-contributed: u0,
        total-tokens: u0,
        contributions-count: u0,
        first-contribution-block: stacks-block-height,
        reputation-level: u1,
        rewards-claimed: u0
      }
      (map-get? sponsors { sponsor: sponsor-principal })
    ))
    (is-new-sponsor (is-eq (get contributions-count existing-sponsor) u0))
  )
    ;; Input validation
    (asserts! (>= amount MIN-CONTRIBUTION) ERR-INVALID-AMOUNT)
    (asserts! (<= amount MAX-CONTRIBUTION) ERR-INVALID-AMOUNT)
    (asserts! (<= (len message) u200) ERR-INVALID-INPUT)
    
    ;; Update sponsor information
    (map-set sponsors
      { sponsor: sponsor-principal }
      (merge existing-sponsor {
        total-contributed: (+ (get total-contributed existing-sponsor) amount),
        total-tokens: (+ (get total-tokens existing-sponsor) tokens-to-issue),
        contributions-count: (+ (get contributions-count existing-sponsor) u1),
        reputation-level: (calculate-reputation-level (+ (get total-contributed existing-sponsor) amount))
      })
    )
    
    ;; Record the contribution
    (map-set contributions
      { contribution-id: new-contribution-id }
      {
        sponsor: sponsor-principal,
        campaign-id: campaign-id,
        amount: amount,
        tokens-issued: tokens-to-issue,
        contribution-block: stacks-block-height,
        contribution-type: "CAMPAIGN_FUNDING",
        message: message
      }
    )
    
    ;; Update campaign funding totals
    (let (
      (existing-funding (default-to
        {
          total-raised: u0,
          total-contributors: u0,
          tokens-issued: u0,
          platform-fees-collected: u0,
          funding-start-block: stacks-block-height,
          last-contribution-block: stacks-block-height
        }
        (map-get? campaign-funding { campaign-id: campaign-id })
      ))
    )
      (map-set campaign-funding
        { campaign-id: campaign-id }
        (merge existing-funding {
          total-raised: (+ (get total-raised existing-funding) net-contribution),
          total-contributors: (+ (get total-contributors existing-funding) u1),
          tokens-issued: (+ (get tokens-issued existing-funding) tokens-to-issue),
          platform-fees-collected: (+ (get platform-fees-collected existing-funding) platform-fee),
          last-contribution-block: stacks-block-height
        })
      )
    )
    
    ;; Update or create campaign-sponsor relationship
    (let (
      (existing-campaign-sponsor (default-to
        {
          total-contribution: u0,
          token-balance: u0,
          first-contribution-block: stacks-block-height,
          contribution-count: u0
        }
        (map-get? campaign-sponsors { campaign-id: campaign-id, sponsor: sponsor-principal })
      ))
    )
      (map-set campaign-sponsors
        { campaign-id: campaign-id, sponsor: sponsor-principal }
        (merge existing-campaign-sponsor {
          total-contribution: (+ (get total-contribution existing-campaign-sponsor) amount),
          token-balance: (+ (get token-balance existing-campaign-sponsor) tokens-to-issue),
          contribution-count: (+ (get contribution-count existing-campaign-sponsor) u1)
        })
      )
    )
    
    ;; Update sponsor's token balance for this campaign
    (let (
      (existing-balance (default-to
        {
          balance: u0,
          earned-tokens: u0,
          milestone-rewards: u0,
          last-reward-claim: u0
        }
        (map-get? token-balances { sponsor: sponsor-principal, campaign-id: campaign-id })
      ))
    )
      (map-set token-balances
        { sponsor: sponsor-principal, campaign-id: campaign-id }
        (merge existing-balance {
          balance: (+ (get balance existing-balance) tokens-to-issue),
          earned-tokens: (+ (get earned-tokens existing-balance) tokens-to-issue)
        })
      )
    )
    
    ;; Update system counters
    (var-set next-contribution-id (+ new-contribution-id u1))
    (var-set total-contributions (+ (var-get total-contributions) u1))
    (var-set total-tokens-issued (+ (var-get total-tokens-issued) tokens-to-issue))
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    
    ;; Check if this is a new sponsor
    (if is-new-sponsor
      (var-set total-sponsors (+ (var-get total-sponsors) u1))
      true
    )
    
    (ok {
      contribution-id: new-contribution-id,
      tokens-issued: tokens-to-issue,
      net-contribution: net-contribution,
      platform-fee: platform-fee
    })
  )
)

;; Create a milestone for a campaign
(define-public (create-milestone 
  (campaign-id uint) 
  (target-amount uint) 
  (reward-multiplier uint) 
  (description (string-ascii 200))
)
  (let (
    (milestone-creator tx-sender)
    (new-milestone-id (var-get next-milestone-id))
  )
    ;; Input validation
    (asserts! (> target-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= reward-multiplier MAX-MILESTONE-REWARD) ERR-INVALID-INPUT)
    (asserts! (>= (len description) u1) ERR-INVALID-INPUT)
    (asserts! (<= (len description) u200) ERR-INVALID-INPUT)
    
    ;; Create milestone record
    (map-set milestones
      { milestone-id: new-milestone-id }
      {
        campaign-id: campaign-id,
        target-amount: target-amount,
        reward-multiplier: reward-multiplier,
        description: description,
        achieved: false,
        achievement-block: none,
        total-rewards-distributed: u0
      }
    )
    
    ;; Update counter
    (var-set next-milestone-id (+ new-milestone-id u1))
    
    (ok new-milestone-id)
  )
)

;; Mark milestone as achieved and trigger reward distribution
(define-public (achieve-milestone (milestone-id uint))
  (begin
    ;; Only contract owner can mark milestones as achieved
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    
    (let (
      (existing-milestone (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR-NOT-FOUND))
    )
      ;; Check if milestone is not already achieved
      (asserts! (not (get achieved existing-milestone)) ERR-ALREADY-EXISTS)
      
      ;; Update milestone status
      (map-set milestones
        { milestone-id: milestone-id }
        (merge existing-milestone {
          achieved: true,
          achievement-block: (some stacks-block-height)
        })
      )
      
      (ok true)
    )
  )
)

;; Transfer tokens between sponsors
(define-public (transfer-tokens 
  (to principal) 
  (campaign-id uint) 
  (amount uint)
)
  (let (
    (from-principal tx-sender)
    (from-balance-data (unwrap! (map-get? token-balances { sponsor: from-principal, campaign-id: campaign-id }) ERR-NOT-FOUND))
    (from-balance (get balance from-balance-data))
  )
    ;; Input validation
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= from-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (not (is-eq from-principal to)) ERR-INVALID-INPUT)
    
    ;; Update sender's balance
    (map-set token-balances
      { sponsor: from-principal, campaign-id: campaign-id }
      (merge from-balance-data {
        balance: (- from-balance amount)
      })
    )
    
    ;; Update recipient's balance
    (let (
      (to-balance-data (default-to
        {
          balance: u0,
          earned-tokens: u0,
          milestone-rewards: u0,
          last-reward-claim: u0
        }
        (map-get? token-balances { sponsor: to, campaign-id: campaign-id })
      ))
    )
      (map-set token-balances
        { sponsor: to, campaign-id: campaign-id }
        (merge to-balance-data {
          balance: (+ (get balance to-balance-data) amount)
        })
      )
    )
    
    (ok true)
  )
)

;; Claim milestone rewards
(define-public (claim-milestone-rewards (milestone-id uint))
  (let (
    (sponsor-principal tx-sender)
    (milestone-data (unwrap! (map-get? milestones { milestone-id: milestone-id }) ERR-NOT-FOUND))
    (campaign-id (get campaign-id milestone-data))
    (sponsor-balance-data (unwrap! (map-get? token-balances { sponsor: sponsor-principal, campaign-id: campaign-id }) ERR-NOT-FOUND))
  )
    ;; Check if milestone is achieved
    (asserts! (get achieved milestone-data) ERR-MILESTONE-NOT-MET)
    
    ;; Calculate reward amount
    (let (
      (base-tokens (get earned-tokens sponsor-balance-data))
      (reward-multiplier (get reward-multiplier milestone-data))
      (reward-amount (/ (* base-tokens reward-multiplier) u100))
      (new-reward-id (var-get next-reward-id))
    )
      ;; Update sponsor's milestone rewards
      (map-set token-balances
        { sponsor: sponsor-principal, campaign-id: campaign-id }
        (merge sponsor-balance-data {
          balance: (+ (get balance sponsor-balance-data) reward-amount),
          milestone-rewards: (+ (get milestone-rewards sponsor-balance-data) reward-amount),
          last-reward-claim: stacks-block-height
        })
      )
      
      ;; Record reward distribution
      (map-set reward-distributions
        { reward-id: new-reward-id }
        {
          milestone-id: milestone-id,
          sponsor: sponsor-principal,
          amount: reward-amount,
          distribution-block: stacks-block-height,
          reward-type: "MILESTONE_ACHIEVEMENT"
        }
      )
      
      ;; Update counters
      (var-set next-reward-id (+ new-reward-id u1))
      (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) reward-amount))
      
      (ok reward-amount)
    )
  )
)

;; ===========================================
;; READ-ONLY FUNCTIONS
;; ===========================================

;; Get sponsor information
(define-read-only (get-sponsor-info (sponsor principal))
  (map-get? sponsors { sponsor: sponsor })
)

;; Get contribution details
(define-read-only (get-contribution-details (contribution-id uint))
  (map-get? contributions { contribution-id: contribution-id })
)

;; Get campaign funding statistics
(define-read-only (get-campaign-funding-stats (campaign-id uint))
  (map-get? campaign-funding { campaign-id: campaign-id })
)

;; Get milestone details
(define-read-only (get-milestone-details (milestone-id uint))
  (map-get? milestones { milestone-id: milestone-id })
)

;; Get sponsor's token balance for a campaign
(define-read-only (get-sponsor-balance (sponsor principal) (campaign-id uint))
  (map-get? token-balances { sponsor: sponsor, campaign-id: campaign-id })
)

;; Get campaign-sponsor relationship details
(define-read-only (get-campaign-sponsor-info (campaign-id uint) (sponsor principal))
  (map-get? campaign-sponsors { campaign-id: campaign-id, sponsor: sponsor })
)

;; Get reward distribution details
(define-read-only (get-reward-distribution (reward-id uint))
  (map-get? reward-distributions { reward-id: reward-id })
)

;; Get system funding statistics
(define-read-only (get-funding-stats)
  {
    total-sponsors: (var-get total-sponsors),
    total-contributions: (var-get total-contributions),
    total-tokens-issued: (var-get total-tokens-issued),
    total-rewards-distributed: (var-get total-rewards-distributed),
    platform-revenue: (var-get platform-revenue)
  }
)

;; Calculate tokens for contribution amount
(define-read-only (calculate-tokens-for-amount (amount uint))
  (* amount BASE-TOKEN-RATE)
)

;; Calculate platform fee
(define-read-only (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-PERCENT) u10000)
)

;; ===========================================
;; PRIVATE HELPER FUNCTIONS
;; ===========================================

;; Calculate reputation level based on total contributions
(define-private (calculate-reputation-level (total-contributed uint))
  (if (>= total-contributed u1000000)
    u5 ;; $10k+ = Level 5
    (if (>= total-contributed u500000)
      u4 ;; $5k+ = Level 4
      (if (>= total-contributed u100000)
        u3 ;; $1k+ = Level 3
        (if (>= total-contributed u50000)
          u2 ;; $500+ = Level 2
          u1 ;; Default = Level 1
        )
      )
    )
  )
)

;; Calculate bonus multiplier based on reputation
(define-private (calculate-bonus-multiplier (reputation-level uint))
  (+ u100 (* reputation-level u10)) ;; 10% bonus per level
)

;; Check if campaign is active
(define-private (is-campaign-active (campaign-id uint))
  ;; This would typically check against athlete-registry contract
  ;; For now, returning true for simplicity
  true
)
