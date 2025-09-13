;; Play-to-earn Reward System Smart Contract
;; This contract manages reward distribution and gaming economy mechanics

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u600))
(define-constant ERR_NOT_FOUND (err u601))
(define-constant ERR_ALREADY_EXISTS (err u602))
(define-constant ERR_INVALID_PARAMS (err u603))
(define-constant ERR_INSUFFICIENT_REWARDS (err u604))
(define-constant ERR_REWARD_ALREADY_CLAIMED (err u605))
(define-constant ERR_GAME_NOT_ACTIVE (err u606))
(define-constant ERR_ACHIEVEMENT_LOCKED (err u607))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Constants
(define-constant PRECISION u1000000)
(define-constant MAX_REWARD_POOL u100000000) ;; 100M tokens max pool
(define-constant MIN_ACHIEVEMENT_SCORE u10)
(define-constant LEADERBOARD_SIZE u100)

;; Data structures
(define-map gaming-sessions
  {player: principal, session-id: uint}
  {
    session-id: uint,
    player: principal,
    game-type: (string-ascii 32),
    start-time: uint,
    end-time: uint,
    score: uint,
    experience-gained: uint,
    rewards-earned: uint,
    achievements-unlocked: (list 20 uint),
    session-data: (string-ascii 512)
  }
)

(define-map player-profiles
  principal
  {
    player: principal,
    level: uint,
    total-experience: uint,
    total-rewards: uint,
    games-played: uint,
    achievements-count: uint,
    rank: uint,
    join-date: uint,
    last-active: uint,
    reputation-score: uint
  }
)

(define-map achievements
  uint
  {
    achievement-id: uint,
    name: (string-ascii 64),
    description: (string-ascii 256),
    game-type: (string-ascii 32),
    requirement-type: (string-ascii 32),
    requirement-value: uint,
    reward-amount: uint,
    rarity: uint,
    is-active: bool,
    creation-date: uint,
    unlock-count: uint
  }
)

(define-map player-achievements
  {player: principal, achievement-id: uint}
  {
    player: principal,
    achievement-id: uint,
    unlock-date: uint,
    claimed: bool,
    claim-date: (optional uint)
  }
)

(define-map reward-pools
  (string-ascii 32)
  {
    game-type: (string-ascii 32),
    total-pool: uint,
    distributed: uint,
    remaining: uint,
    pool-manager: principal,
    distribution-rate: uint,
    is-active: bool,
    creation-date: uint,
    last-distribution: uint
  }
)

(define-map leaderboards
  {game-type: (string-ascii 32), rank: uint}
  {
    player: principal,
    score: uint,
    level: uint,
    last-updated: uint
  }
)

(define-map daily-rewards
  {player: principal, reward-date: uint}
  {
    player: principal,
    reward-date: uint,
    base-reward: uint,
    bonus-multiplier: uint,
    total-reward: uint,
    claimed: bool,
    claim-date: (optional uint),
    streak-count: uint
  }
)

(define-map guild-memberships
  principal
  {
    player: principal,
    guild-id: uint,
    role: (string-ascii 16),
    join-date: uint,
    contribution-score: uint,
    is-active: bool
  }
)

;; Variables
(define-data-var next-session-id uint u1)
(define-data-var next-achievement-id uint u1)
(define-data-var next-guild-id uint u1)
(define-data-var total-players uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var total-sessions uint u0)
(define-data-var global-reward-multiplier uint u100) ;; 100 = 1.0x

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (increment-session-id)
  (let ((current-id (var-get next-session-id)))
    (var-set next-session-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-achievement-id)
  (let ((current-id (var-get next-achievement-id)))
    (var-set next-achievement-id (+ current-id u1))
    current-id
  )
)

(define-private (calculate-experience-reward (score uint) (multiplier uint))
  (/ (* score multiplier) u100)
)

(define-private (calculate-level-from-experience (experience uint))
  (if (< experience u1000)
    u1
    (+ u1 (/ experience u1000))
  )
)

(define-private (is-achievement-unlocked (player principal) (achievement-id uint))
  (is-some (map-get? player-achievements {player: player, achievement-id: achievement-id}))
)

;; Public functions - Gaming Sessions
(define-public (start-gaming-session
  (game-type (string-ascii 32))
  (session-data (string-ascii 512))
)
  (let ((session-id (increment-session-id)))
    (begin
      (asserts! (> (len game-type) u0) ERR_INVALID_PARAMS)
      
      ;; Initialize or update player profile
      (match (map-get? player-profiles tx-sender)
        profile
        (map-set player-profiles tx-sender (merge profile {
          games-played: (+ (get games-played profile) u1),
          last-active: block-height
        }))
        (begin
          (map-set player-profiles tx-sender {
            player: tx-sender,
            level: u1,
            total-experience: u0,
            total-rewards: u0,
            games-played: u1,
            achievements-count: u0,
            rank: u0,
            join-date: block-height,
            last-active: block-height,
            reputation-score: u100
          })
          (var-set total-players (+ (var-get total-players) u1))
        )
      )
      
      ;; Create gaming session
      (map-set gaming-sessions {player: tx-sender, session-id: session-id} {
        session-id: session-id,
        player: tx-sender,
        game-type: game-type,
        start-time: block-height,
        end-time: u0,
        score: u0,
        experience-gained: u0,
        rewards-earned: u0,
        achievements-unlocked: (list),
        session-data: session-data
      })
      
      (var-set total-sessions (+ (var-get total-sessions) u1))
      (ok session-id)
    )
  )
)

(define-public (complete-gaming-session
  (session-id uint)
  (final-score uint)
  (bonus-multiplier uint)
)
  (match (map-get? gaming-sessions {player: tx-sender, session-id: session-id})
    session
    (match (map-get? player-profiles tx-sender)
      profile
      (let (
        (experience-reward (calculate-experience-reward final-score bonus-multiplier))
        (new-total-experience (+ (get total-experience profile) experience-reward))
        (new-level (calculate-level-from-experience new-total-experience))
        (base-reward (* final-score u10)) ;; 10 tokens per point
        (multiplied-reward (/ (* base-reward (var-get global-reward-multiplier)) u100))
      )
        (begin
          (asserts! (is-eq (get end-time session) u0) ERR_INVALID_PARAMS)
          (asserts! (> final-score u0) ERR_INVALID_PARAMS)
          
          ;; Update gaming session
          (map-set gaming-sessions {player: tx-sender, session-id: session-id} (merge session {
            end-time: block-height,
            score: final-score,
            experience-gained: experience-reward,
            rewards-earned: multiplied-reward
          }))
          
          ;; Update player profile
          (map-set player-profiles tx-sender (merge profile {
            level: new-level,
            total-experience: new-total-experience,
            total-rewards: (+ (get total-rewards profile) multiplied-reward),
            last-active: block-height
          }))
          
          ;; Update global statistics
          (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) multiplied-reward))
          
          (ok {
            experience-gained: experience-reward,
            rewards-earned: multiplied-reward,
            new-level: new-level
          })
        )
      )
      ERR_NOT_FOUND
    )
    ERR_NOT_FOUND
  )
)

;; Public functions - Achievement System
(define-public (create-achievement
  (name (string-ascii 64))
  (description (string-ascii 256))
  (game-type (string-ascii 32))
  (requirement-type (string-ascii 32))
  (requirement-value uint)
  (reward-amount uint)
  (rarity uint)
)
  (let ((achievement-id (increment-achievement-id)))
    (begin
      (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
      (asserts! (> (len name) u0) ERR_INVALID_PARAMS)
      (asserts! (> requirement-value u0) ERR_INVALID_PARAMS)
      (asserts! (> reward-amount u0) ERR_INVALID_PARAMS)
      
      (map-set achievements achievement-id {
        achievement-id: achievement-id,
        name: name,
        description: description,
        game-type: game-type,
        requirement-type: requirement-type,
        requirement-value: requirement-value,
        reward-amount: reward-amount,
        rarity: rarity,
        is-active: true,
        creation-date: block-height,
        unlock-count: u0
      })
      
      (ok achievement-id)
    )
  )
)

(define-public (unlock-achievement
  (achievement-id uint)
  (player principal)
)
  (match (map-get? achievements achievement-id)
    achievement
    (begin
      (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
      (asserts! (get is-active achievement) ERR_ACHIEVEMENT_LOCKED)
      (asserts! (not (is-achievement-unlocked player achievement-id)) ERR_ALREADY_EXISTS)
      
      ;; Create achievement unlock record
      (map-set player-achievements {player: player, achievement-id: achievement-id} {
        player: player,
        achievement-id: achievement-id,
        unlock-date: block-height,
        claimed: false,
        claim-date: none
      })
      
      ;; Update achievement statistics
      (map-set achievements achievement-id (merge achievement {
        unlock-count: (+ (get unlock-count achievement) u1)
      }))
      
      ;; Update player profile
      (match (map-get? player-profiles player)
        profile
        (begin
          (map-set player-profiles player (merge profile {
            achievements-count: (+ (get achievements-count profile) u1)
          }))
          true
        )
        false
      )
      
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

(define-public (claim-achievement-reward (achievement-id uint))
  (match (map-get? player-achievements {player: tx-sender, achievement-id: achievement-id})
    player-achievement
    (match (map-get? achievements achievement-id)
      achievement
      (begin
        (asserts! (not (get claimed player-achievement)) ERR_REWARD_ALREADY_CLAIMED)
        
        ;; Mark as claimed
        (map-set player-achievements {player: tx-sender, achievement-id: achievement-id}
          (merge player-achievement {
            claimed: true,
            claim-date: (some block-height)
          }))
        
        ;; Update player rewards
        (match (map-get? player-profiles tx-sender)
          profile
          (begin
            (map-set player-profiles tx-sender (merge profile {
              total-rewards: (+ (get total-rewards profile) (get reward-amount achievement))
            }))
            (ok (get reward-amount achievement))
          )
          ERR_NOT_FOUND
        )
      )
      ERR_NOT_FOUND
    )
    ERR_NOT_FOUND
  )
)

;; Public functions - Reward Pool Management
(define-public (create-reward-pool
  (game-type (string-ascii 32))
  (initial-pool uint)
  (distribution-rate uint)
)
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (> initial-pool u0) ERR_INVALID_PARAMS)
    (asserts! (> distribution-rate u0) ERR_INVALID_PARAMS)
    (asserts! (<= initial-pool MAX_REWARD_POOL) ERR_INVALID_PARAMS)
    
    (map-set reward-pools game-type {
      game-type: game-type,
      total-pool: initial-pool,
      distributed: u0,
      remaining: initial-pool,
      pool-manager: tx-sender,
      distribution-rate: distribution-rate,
      is-active: true,
      creation-date: block-height,
      last-distribution: block-height
    })
    
    (ok true)
  )
)

;; Public functions - Daily Rewards
(define-public (claim-daily-reward)
  (let (
    (today (/ block-height u144)) ;; Assuming 144 blocks per day
    (existing-claim (map-get? daily-rewards {player: tx-sender, reward-date: today}))
  )
    (match existing-claim
      claim ERR_REWARD_ALREADY_CLAIMED
      (match (map-get? player-profiles tx-sender)
        profile
        (let (
          (base-reward u100) ;; Base daily reward
          (level-bonus (get level profile))
          (total-reward (+ base-reward level-bonus))
        )
          (begin
            ;; Create daily reward record
            (map-set daily-rewards {player: tx-sender, reward-date: today} {
              player: tx-sender,
              reward-date: today,
              base-reward: base-reward,
              bonus-multiplier: level-bonus,
              total-reward: total-reward,
              claimed: true,
              claim-date: (some block-height),
              streak-count: u1 ;; Simplified streak tracking
            })
            
            ;; Update player profile
            (map-set player-profiles tx-sender (merge profile {
              total-rewards: (+ (get total-rewards profile) total-reward),
              last-active: block-height
            }))
            
            (ok total-reward)
          )
        )
        ERR_NOT_FOUND
      )
    )
  )
)

;; Read-only functions
(define-read-only (get-player-profile (player principal))
  (match (map-get? player-profiles player)
    profile (ok profile)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-gaming-session (player principal) (session-id uint))
  (match (map-get? gaming-sessions {player: player, session-id: session-id})
    session (ok session)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-achievement-details (achievement-id uint))
  (match (map-get? achievements achievement-id)
    achievement (ok achievement)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-player-achievement (player principal) (achievement-id uint))
  (match (map-get? player-achievements {player: player, achievement-id: achievement-id})
    player-achievement (ok player-achievement)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-reward-pool (game-type (string-ascii 32)))
  (match (map-get? reward-pools game-type)
    pool (ok pool)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-daily-reward-status (player principal) (reward-date uint))
  (match (map-get? daily-rewards {player: player, reward-date: reward-date})
    reward (ok reward)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-leaderboard-entry (game-type (string-ascii 32)) (rank uint))
  (match (map-get? leaderboards {game-type: game-type, rank: rank})
    entry (ok entry)
    ERR_NOT_FOUND
  )
)

;; Analytics functions
(define-read-only (get-contract-stats)
  (ok {
    total-players: (var-get total-players),
    total-rewards-distributed: (var-get total-rewards-distributed),
    total-sessions: (var-get total-sessions),
    global-reward-multiplier: (var-get global-reward-multiplier),
    next-session-id: (var-get next-session-id),
    next-achievement-id: (var-get next-achievement-id)
  })
)

(define-read-only (get-player-stats (player principal))
  (match (map-get? player-profiles player)
    profile
    (ok {
      profile: profile,
      level-progress: (mod (get total-experience profile) u1000),
      next-level-requirement: u1000,
      achievements-unlocked: (get achievements-count profile)
    })
    ERR_NOT_FOUND
  )
)

;; Admin functions
(define-public (update-global-reward-multiplier (new-multiplier uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (asserts! (> new-multiplier u0) ERR_INVALID_PARAMS)
    (asserts! (<= new-multiplier u500) ERR_INVALID_PARAMS) ;; Max 5x multiplier
    
    (var-set global-reward-multiplier new-multiplier)
    (ok true)
  )
)

(define-public (emergency-pause-achievement (achievement-id uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (match (map-get? achievements achievement-id)
      achievement
      (begin
        (map-set achievements achievement-id (merge achievement { is-active: false }))
        (ok true)
      )
      ERR_NOT_FOUND
    )
  )
)

;; Initialize contract
(begin
  (print "Play-to-earn Reward System Contract deployed successfully")
)
