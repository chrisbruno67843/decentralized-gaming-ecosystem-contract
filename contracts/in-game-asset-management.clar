;; In-game Asset Management Smart Contract
;; This contract handles creation, trading, and ownership of in-game digital assets

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u500))
(define-constant ERR_NOT_FOUND (err u501))
(define-constant ERR_ALREADY_EXISTS (err u502))
(define-constant ERR_INVALID_PARAMS (err u503))
(define-constant ERR_INSUFFICIENT_BALANCE (err u504))
(define-constant ERR_ASSET_NOT_TRADEABLE (err u505))
(define-constant ERR_ASSET_LOCKED (err u506))
(define-constant ERR_INVALID_RARITY (err u507))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Constants
(define-constant MAX_SUPPLY u1000000)
(define-constant MAX_RARITY u100)
(define-constant PRECISION u1000000)

;; Asset rarity levels
(define-constant RARITY_COMMON u1)
(define-constant RARITY_UNCOMMON u2)
(define-constant RARITY_RARE u3)
(define-constant RARITY_EPIC u4)
(define-constant RARITY_LEGENDARY u5)

;; Data structures
(define-map game-assets
  uint
  {
    asset-id: uint,
    creator: principal,
    owner: principal,
    asset-name: (string-ascii 64),
    asset-type: (string-ascii 32),
    rarity: uint,
    level: uint,
    experience: uint,
    attributes: (string-ascii 512),
    is-tradeable: bool,
    is-locked: bool,
    creation-date: uint,
    last-transfer-date: uint,
    metadata-uri: (string-ascii 256)
  }
)

(define-map asset-marketplace
  uint
  {
    asset-id: uint,
    seller: principal,
    price: uint,
    currency: (string-ascii 16),
    is-active: bool,
    listing-date: uint,
    expiry-date: (optional uint)
  }
)

(define-map user-assets principal (list 500 uint))
(define-map user-created-assets principal (list 100 uint))

(define-map asset-collections
  uint
  {
    collection-id: uint,
    creator: principal,
    collection-name: (string-ascii 64),
    description: (string-ascii 256),
    max-supply: uint,
    current-supply: uint,
    is-active: bool,
    creation-date: uint,
    royalty-rate: uint
  }
)

(define-map collection-assets uint (list 1000 uint))

(define-map trading-history
  {asset-id: uint, trade-id: uint}
  {
    trade-id: uint,
    from-user: principal,
    to-user: principal,
    price: uint,
    trade-date: uint,
    trade-type: (string-ascii 16)
  }
)

;; Variables
(define-data-var next-asset-id uint u1)
(define-data-var next-collection-id uint u1)
(define-data-var next-trade-id uint u1)
(define-data-var total-assets uint u0)
(define-data-var total-collections uint u0)
(define-data-var total-trades uint u0)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT_OWNER)
)

(define-private (increment-asset-id)
  (let ((current-id (var-get next-asset-id)))
    (var-set next-asset-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-collection-id)
  (let ((current-id (var-get next-collection-id)))
    (var-set next-collection-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-trade-id)
  (let ((current-id (var-get next-trade-id)))
    (var-set next-trade-id (+ current-id u1))
    current-id
  )
)

(define-private (is-valid-rarity (rarity uint))
  (and (>= rarity RARITY_COMMON) (<= rarity RARITY_LEGENDARY))
)

(define-private (is-asset-owner (asset-id uint) (user principal))
  (match (map-get? game-assets asset-id)
    asset (is-eq (get owner asset) user)
    false
  )
)

;; Public functions - Asset Creation
(define-public (create-game-asset
  (asset-name (string-ascii 64))
  (asset-type (string-ascii 32))
  (rarity uint)
  (attributes (string-ascii 512))
  (metadata-uri (string-ascii 256))
  (collection-id (optional uint))
)
  (let ((asset-id (increment-asset-id))
        (current-user-assets (default-to (list) (map-get? user-assets tx-sender)))
        (current-created-assets (default-to (list) (map-get? user-created-assets tx-sender))))
    (begin
      (asserts! (> (len asset-name) u0) ERR_INVALID_PARAMS)
      (asserts! (> (len asset-type) u0) ERR_INVALID_PARAMS)
      (asserts! (is-valid-rarity rarity) ERR_INVALID_RARITY)
      
      ;; Create asset
      (map-set game-assets asset-id {
        asset-id: asset-id,
        creator: tx-sender,
        owner: tx-sender,
        asset-name: asset-name,
        asset-type: asset-type,
        rarity: rarity,
        level: u1,
        experience: u0,
        attributes: attributes,
        is-tradeable: true,
        is-locked: false,
        creation-date: block-height,
        last-transfer-date: block-height,
        metadata-uri: metadata-uri
      })
      
      ;; Add to user's asset lists
      (map-set user-assets tx-sender
        (unwrap! (as-max-len? (append current-user-assets asset-id) u500) ERR_INVALID_PARAMS))
      (map-set user-created-assets tx-sender
        (unwrap! (as-max-len? (append current-created-assets asset-id) u100) ERR_INVALID_PARAMS))
      
      ;; Add to collection if specified
      (match collection-id
        coll-id
        (let ((collection-assets-list (default-to (list) (map-get? collection-assets coll-id))))
          (map-set collection-assets coll-id
            (unwrap! (as-max-len? (append collection-assets-list asset-id) u1000) ERR_INVALID_PARAMS))
        )
        true
      )
      
      (var-set total-assets (+ (var-get total-assets) u1))
      (ok asset-id)
    )
  )
)

(define-public (create-asset-collection
  (collection-name (string-ascii 64))
  (description (string-ascii 256))
  (max-supply uint)
  (royalty-rate uint)
)
  (let ((collection-id (increment-collection-id)))
    (begin
      (asserts! (> (len collection-name) u0) ERR_INVALID_PARAMS)
      (asserts! (> max-supply u0) ERR_INVALID_PARAMS)
      (asserts! (<= royalty-rate u1000) ERR_INVALID_PARAMS)
      
      (map-set asset-collections collection-id {
        collection-id: collection-id,
        creator: tx-sender,
        collection-name: collection-name,
        description: description,
        max-supply: max-supply,
        current-supply: u0,
        is-active: true,
        creation-date: block-height,
        royalty-rate: royalty-rate
      })
      
      (var-set total-collections (+ (var-get total-collections) u1))
      (ok collection-id)
    )
  )
)

;; Public functions - Asset Management
(define-public (transfer-asset
  (asset-id uint)
  (recipient principal)
)
  (match (map-get? game-assets asset-id)
    asset
    (let (
      (current-recipient-assets (default-to (list) (map-get? user-assets recipient)))
      (trade-id (increment-trade-id))
    )
      (begin
        (asserts! (is-asset-owner asset-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (get is-tradeable asset) ERR_ASSET_NOT_TRADEABLE)
        (asserts! (not (get is-locked asset)) ERR_ASSET_LOCKED)
        
        ;; Update asset ownership
        (map-set game-assets asset-id (merge asset {
          owner: recipient,
          last-transfer-date: block-height
        }))
        
        ;; Update recipient's asset list
        (map-set user-assets recipient
          (unwrap! (as-max-len? (append current-recipient-assets asset-id) u500) ERR_INVALID_PARAMS))
        
        ;; Record trade history
        (map-set trading-history {asset-id: asset-id, trade-id: trade-id} {
          trade-id: trade-id,
          from-user: tx-sender,
          to-user: recipient,
          price: u0,
          trade-date: block-height,
          trade-type: "transfer"
        })
        
        (var-set total-trades (+ (var-get total-trades) u1))
        (ok true)
      )
    )
    ERR_NOT_FOUND
  )
)

(define-public (upgrade-asset
  (asset-id uint)
  (experience-points uint)
)
  (match (map-get? game-assets asset-id)
    asset
    (let (
      (new-experience (+ (get experience asset) experience-points))
      (new-level (+ (get level asset) (/ experience-points u100)))
    )
      (begin
        (asserts! (is-asset-owner asset-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (not (get is-locked asset)) ERR_ASSET_LOCKED)
        (asserts! (> experience-points u0) ERR_INVALID_PARAMS)
        
        (map-set game-assets asset-id (merge asset {
          experience: new-experience,
          level: new-level
        }))
        
        (ok new-level)
      )
    )
    ERR_NOT_FOUND
  )
)

(define-public (lock-asset (asset-id uint))
  (match (map-get? game-assets asset-id)
    asset
    (begin
      (asserts! (is-asset-owner asset-id tx-sender) ERR_UNAUTHORIZED)
      (map-set game-assets asset-id (merge asset { is-locked: true }))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

(define-public (unlock-asset (asset-id uint))
  (match (map-get? game-assets asset-id)
    asset
    (begin
      (asserts! (is-asset-owner asset-id tx-sender) ERR_UNAUTHORIZED)
      (map-set game-assets asset-id (merge asset { is-locked: false }))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

;; Public functions - Marketplace
(define-public (list-asset-for-sale
  (asset-id uint)
  (price uint)
  (currency (string-ascii 16))
  (expiry-days (optional uint))
)
  (match (map-get? game-assets asset-id)
    asset
    (let ((expiry-date (match expiry-days
                         days (some (+ block-height (* days u144)))
                         none)))
      (begin
        (asserts! (is-asset-owner asset-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (get is-tradeable asset) ERR_ASSET_NOT_TRADEABLE)
        (asserts! (not (get is-locked asset)) ERR_ASSET_LOCKED)
        (asserts! (> price u0) ERR_INVALID_PARAMS)
        
        (map-set asset-marketplace asset-id {
          asset-id: asset-id,
          seller: tx-sender,
          price: price,
          currency: currency,
          is-active: true,
          listing-date: block-height,
          expiry-date: expiry-date
        })
        
        (ok true)
      )
    )
    ERR_NOT_FOUND
  )
)

(define-public (cancel-asset-listing (asset-id uint))
  (match (map-get? asset-marketplace asset-id)
    listing
    (begin
      (asserts! (is-eq (get seller listing) tx-sender) ERR_UNAUTHORIZED)
      (map-set asset-marketplace asset-id (merge listing { is-active: false }))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

;; Read-only functions
(define-read-only (get-asset-details (asset-id uint))
  (match (map-get? game-assets asset-id)
    asset (ok asset)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-user-assets (user principal))
  (ok (default-to (list) (map-get? user-assets user)))
)

(define-read-only (get-user-created-assets (user principal))
  (ok (default-to (list) (map-get? user-created-assets user)))
)

(define-read-only (get-collection-details (collection-id uint))
  (match (map-get? asset-collections collection-id)
    collection (ok collection)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-collection-assets (collection-id uint))
  (ok (default-to (list) (map-get? collection-assets collection-id)))
)

(define-read-only (get-marketplace-listing (asset-id uint))
  (match (map-get? asset-marketplace asset-id)
    listing (ok listing)
    ERR_NOT_FOUND
  )
)

(define-read-only (get-asset-trading-history (asset-id uint) (trade-id uint))
  (match (map-get? trading-history {asset-id: asset-id, trade-id: trade-id})
    history (ok history)
    ERR_NOT_FOUND
  )
)

;; Analytics functions
(define-read-only (get-contract-stats)
  (ok {
    total-assets: (var-get total-assets),
    total-collections: (var-get total-collections),
    total-trades: (var-get total-trades),
    next-asset-id: (var-get next-asset-id),
    next-collection-id: (var-get next-collection-id)
  })
)

(define-read-only (get-user-portfolio-stats (user principal))
  (let ((user-asset-list (default-to (list) (map-get? user-assets user)))
        (created-asset-list (default-to (list) (map-get? user-created-assets user))))
    (ok {
      owned-assets: (len user-asset-list),
      created-assets: (len created-asset-list),
      assets: user-asset-list,
      created: created-asset-list
    })
  )
)

(define-read-only (get-collection-stats (collection-id uint))
  (match (map-get? asset-collections collection-id)
    collection
    (let ((collection-asset-list (default-to (list) (map-get? collection-assets collection-id))))
      (ok {
        collection: collection,
        asset-count: (len collection-asset-list),
        supply-utilization: (/ (* (get current-supply collection) PRECISION) (get max-supply collection)),
        assets: collection-asset-list
      })
    )
    ERR_NOT_FOUND
  )
)

;; Emergency functions
(define-public (emergency-lock-asset (asset-id uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (match (map-get? game-assets asset-id)
      asset
      (begin
        (map-set game-assets asset-id (merge asset { is-locked: true }))
        (ok true)
      )
      ERR_NOT_FOUND
    )
  )
)

(define-public (emergency-disable-trading (asset-id uint))
  (begin
    (asserts! (is-contract-owner) ERR_UNAUTHORIZED)
    (match (map-get? game-assets asset-id)
      asset
      (begin
        (map-set game-assets asset-id (merge asset { is-tradeable: false }))
        (ok true)
      )
      ERR_NOT_FOUND
    )
  )
)

;; Initialize contract
(begin
  (print "In-game Asset Management Contract deployed successfully")
)
