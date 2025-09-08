;; service-credits
;; Usage-based service credit system for decentralized internet service provider network
;; Manages credit purchases, consumption tracking, and service access controls

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-insufficient-credits (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-not-authorized (err u103))
(define-constant err-service-not-found (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-duration (err u106))
(define-constant err-session-expired (err u107))
(define-constant err-usage-limit-exceeded (err u108))
(define-constant err-provider-unavailable (err u109))

(define-constant base-credit-cost u1000000) ;; 1 STX per 1000 credits
(define-constant min-purchase-amount u1000) ;; Minimum 1000 credits
(define-constant max-daily-usage u100000) ;; 100k credits per day max
(define-constant credit-expiry-blocks u144000) ;; ~100 days expiry
(define-constant session-timeout u1440) ;; 24 hours session timeout
(define-constant quality-bonus-threshold u90) ;; 90% quality for bonus

;; Data Variables
(define-data-var total-credits-issued uint u0)
(define-data-var total-credits-consumed uint u0)
(define-data-var next-service-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var dynamic-pricing-enabled bool true)
(define-data-var base-service-rate uint u10) ;; 10 credits per MB

;; Data Maps
(define-map user-credit-balances
    { user: principal }
    {
        available-credits: uint,
        total-purchased: uint,
        total-consumed: uint,
        last-purchase: uint,
        expiry-time: uint,
        daily-usage: uint,
        last-usage-date: uint
    }
)

(define-map service-definitions
    { service-id: uint }
    {
        name: (string-ascii 100),
        description: (string-ascii 500),
        credit-rate: uint, ;; credits per unit of service
        service-type: (string-ascii 50),
        quality-tier: uint,
        active: bool,
        provider: principal,
        created-at: uint
    }
)

(define-map usage-sessions
    { session-id: uint }
    {
        user: principal,
        service-id: uint,
        provider: principal,
        start-time: uint,
        end-time: (optional uint),
        credits-allocated: uint,
        credits-consumed: uint,
        bandwidth-used: uint,
        quality-score: uint,
        active: bool,
        session-data: (string-ascii 1000)
    }
)

(define-map service-providers
    { provider: principal }
    {
        name: (string-ascii 100),
        services-offered: uint,
        total-sessions: uint,
        total-earnings: uint,
        average-quality: uint,
        active: bool,
        commission-rate: uint,
        registration-time: uint
    }
)

(define-map credit-packages
    { package-id: uint }
    {
        name: (string-ascii 50),
        credit-amount: uint,
        price-in-stx: uint,
        bonus-credits: uint,
        validity-blocks: uint,
        active: bool,
        purchase-count: uint
    }
)

(define-map usage-analytics
    { user: principal, date: uint }
    {
        credits-used: uint,
        sessions-count: uint,
        total-bandwidth: uint,
        average-quality: uint,
        services-accessed: uint
    }
)

(define-map provider-earnings
    { provider: principal, period: uint }
    {
        credits-earned: uint,
        sessions-served: uint,
        total-bandwidth: uint,
        quality-bonus: uint,
        commission-paid: uint
    }
)

(define-map service-pricing
    { service-type: (string-ascii 50) }
    {
        base-rate: uint,
        peak-multiplier: uint,
        quality-multiplier: uint,
        bulk-discount: uint,
        dynamic-factor: uint
    }
)

;; Private Functions

(define-private (calculate-credit-cost (credit-amount uint) (package-bonus uint))
    (let (
        (base-cost (* credit-amount base-credit-cost))
        (bulk-discount (if (> credit-amount u10000) u90 u100)) ;; 10% discount for bulk
        (total-cost (/ (* base-cost bulk-discount) u100))
    )
        (/ total-cost u1000)
    )
)

(define-private (is-authorized-provider (provider principal))
    (match (map-get? service-providers { provider: provider })
        provider-info (get active provider-info)
        false
    )
)

(define-private (update-daily-usage (user principal) (credits-used uint))
    (let (
        (current-balance (default-to 
            { available-credits: u0, total-purchased: u0, total-consumed: u0, last-purchase: u0, expiry-time: u0, daily-usage: u0, last-usage-date: u0 }
            (map-get? user-credit-balances { user: user })
        ))
        (current-date (/ block-height u144)) ;; Approximate daily blocks
        (is-same-day (is-eq current-date (get last-usage-date current-balance)))
        (new-daily-usage (if is-same-day (+ (get daily-usage current-balance) credits-used) credits-used))
    )
        (map-set user-credit-balances
            { user: user }
            (merge current-balance {
                daily-usage: new-daily-usage,
                last-usage-date: current-date
            })
        )
        true
    )
)

(define-private (calculate-service-cost (service-id uint) (usage-amount uint) (quality-tier uint))
    (let (
        (service-data (unwrap! (map-get? service-definitions { service-id: service-id }) u0))
        (base-rate (get credit-rate service-data))
        (quality-multiplier (if (>= quality-tier quality-bonus-threshold) u80 u100)) ;; 20% discount for high quality
    )
        (/ (* usage-amount base-rate quality-multiplier) u100)
    )
)

(define-private (update-provider-stats (provider principal) (credits-earned uint) (quality-score uint))
    (let (
        (current-stats (default-to 
            { name: "", services-offered: u0, total-sessions: u0, total-earnings: u0, average-quality: u0, active: true, commission-rate: u500, registration-time: block-height }
            (map-get? service-providers { provider: provider })
        ))
        (new-average-quality (/ (+ (get average-quality current-stats) quality-score) u2))
    )
        (map-set service-providers
            { provider: provider }
            (merge current-stats {
                total-sessions: (+ (get total-sessions current-stats) u1),
                total-earnings: (+ (get total-earnings current-stats) credits-earned),
                average-quality: new-average-quality
            })
        )
        true
    )
)

(define-private (validate-credit-expiry (user principal))
    (match (map-get? user-credit-balances { user: user })
        balance (if (> block-height (get expiry-time balance))
            (begin
                (map-set user-credit-balances
                    { user: user }
                    (merge balance { available-credits: u0 })
                )
                false
            )
            true
        )
        false
    )
)

(define-private (calculate-quality-bonus (quality-score uint) (credits-earned uint))
    (if (>= quality-score quality-bonus-threshold)
        (/ (* credits-earned u10) u100) ;; 10% bonus for high quality
        u0
    )
)

;; Public Functions

(define-public (purchase-credits (credit-amount uint))
    (let (
        (cost (calculate-credit-cost credit-amount u0))
        (current-balance (default-to 
            { available-credits: u0, total-purchased: u0, total-consumed: u0, last-purchase: u0, expiry-time: u0, daily-usage: u0, last-usage-date: u0 }
            (map-get? user-credit-balances { user: tx-sender })
        ))
        (new-expiry (+ block-height credit-expiry-blocks))
    )
        (asserts! (>= credit-amount min-purchase-amount) err-invalid-amount)
        
        ;; Payment would be handled here (simplified)
        ;; In practice: (try! (stx-transfer? cost tx-sender contract-owner))
        
        ;; Update user balance
        (map-set user-credit-balances
            { user: tx-sender }
            {
                available-credits: (+ (get available-credits current-balance) credit-amount),
                total-purchased: (+ (get total-purchased current-balance) credit-amount),
                total-consumed: (get total-consumed current-balance),
                last-purchase: block-height,
                expiry-time: new-expiry,
                daily-usage: (get daily-usage current-balance),
                last-usage-date: (get last-usage-date current-balance)
            }
        )
        
        ;; Update global stats
        (var-set total-credits-issued (+ (var-get total-credits-issued) credit-amount))
        
        (print {
            type: "credits-purchased",
            user: tx-sender,
            amount: credit-amount,
            cost: cost,
            expiry: new-expiry
        })
        (ok credit-amount)
    )
)

(define-public (start-service-session
    (service-id uint)
    (provider principal)
    (estimated-usage uint)
    (session-data (string-ascii 1000))
)
    (let (
        (session-id (var-get next-session-id))
        (service-data (unwrap! (map-get? service-definitions { service-id: service-id }) err-service-not-found))
        (user-balance (unwrap! (map-get? user-credit-balances { user: tx-sender }) err-insufficient-credits))
        (required-credits (calculate-service-cost service-id estimated-usage (get quality-tier service-data)))
    )
        (asserts! (get active service-data) err-service-not-found)
        (asserts! (is-authorized-provider provider) err-provider-unavailable)
        (asserts! (>= (get available-credits user-balance) required-credits) err-insufficient-credits)
        (asserts! (validate-credit-expiry tx-sender) err-session-expired)
        (asserts! (<= (+ (get daily-usage user-balance) required-credits) max-daily-usage) err-usage-limit-exceeded)
        
        ;; Reserve credits for session
        (map-set user-credit-balances
            { user: tx-sender }
            (merge user-balance {
                available-credits: (- (get available-credits user-balance) required-credits)
            })
        )
        
        ;; Create session
        (map-set usage-sessions
            { session-id: session-id }
            {
                user: tx-sender,
                service-id: service-id,
                provider: provider,
                start-time: block-height,
                end-time: none,
                credits-allocated: required-credits,
                credits-consumed: u0,
                bandwidth-used: u0,
                quality-score: u0,
                active: true,
                session-data: session-data
            }
        )
        
        (var-set next-session-id (+ session-id u1))
        
        (print {
            type: "session-started",
            session-id: session-id,
            user: tx-sender,
            service-id: service-id,
            provider: provider,
            credits-allocated: required-credits
        })
        (ok session-id)
    )
)

(define-public (end-service-session
    (session-id uint)
    (actual-usage uint)
    (quality-score uint)
)
    (let (
        (session-data (unwrap! (map-get? usage-sessions { session-id: session-id }) err-service-not-found))
        (service-data (unwrap! (map-get? service-definitions { service-id: (get service-id session-data) }) err-service-not-found))
        (actual-credits-used (calculate-service-cost (get service-id session-data) actual-usage (get quality-tier service-data)))
        (credits-to-refund (if (> (get credits-allocated session-data) actual-credits-used)
            (- (get credits-allocated session-data) actual-credits-used)
            u0
        ))
        (user (get user session-data))
        (provider (get provider session-data))
    )
        (asserts! (is-authorized-provider tx-sender) err-not-authorized)
        (asserts! (get active session-data) err-session-expired)
        (asserts! (<= actual-credits-used (get credits-allocated session-data)) err-invalid-amount)
        
        ;; Update session
        (map-set usage-sessions
            { session-id: session-id }
            (merge session-data {
                end-time: (some block-height),
                credits-consumed: actual-credits-used,
                bandwidth-used: actual-usage,
                quality-score: quality-score,
                active: false
            })
        )
        
        ;; Refund unused credits
        (if (> credits-to-refund u0)
            (let (
                (user-balance (unwrap! (map-get? user-credit-balances { user: user }) err-insufficient-credits))
            )
                (map-set user-credit-balances
                    { user: user }
                    (merge user-balance {
                        available-credits: (+ (get available-credits user-balance) credits-to-refund)
                    })
                )
            )
            true
        )
        
        ;; Update consumption tracking
        (let (
            (user-balance (unwrap! (map-get? user-credit-balances { user: user }) err-insufficient-credits))
        )
            (map-set user-credit-balances
                { user: user }
                (merge user-balance {
                    total-consumed: (+ (get total-consumed user-balance) actual-credits-used)
                })
            )
        )
        
        ;; Update daily usage
        (update-daily-usage user actual-credits-used)
        
        ;; Update provider stats
        (update-provider-stats provider actual-credits-used quality-score)
        
        ;; Update global stats
        (var-set total-credits-consumed (+ (var-get total-credits-consumed) actual-credits-used))
        
        (print {
            type: "session-ended",
            session-id: session-id,
            user: user,
            provider: provider,
            credits-consumed: actual-credits-used,
            credits-refunded: credits-to-refund,
            quality-score: quality-score
        })
        (ok actual-credits-used)
    )
)

(define-public (register-service
    (name (string-ascii 100))
    (description (string-ascii 500))
    (credit-rate uint)
    (service-type (string-ascii 50))
    (quality-tier uint)
)
    (let (
        (service-id (var-get next-service-id))
    )
        (asserts! (is-authorized-provider tx-sender) err-not-authorized)
        (asserts! (> credit-rate u0) err-invalid-amount)
        (asserts! (<= quality-tier u100) err-invalid-amount)
        
        (map-set service-definitions
            { service-id: service-id }
            {
                name: name,
                description: description,
                credit-rate: credit-rate,
                service-type: service-type,
                quality-tier: quality-tier,
                active: true,
                provider: tx-sender,
                created-at: block-height
            }
        )
        
        ;; Update provider service count
        (let (
            (provider-stats (default-to 
                { name: "", services-offered: u0, total-sessions: u0, total-earnings: u0, average-quality: u0, active: true, commission-rate: u500, registration-time: block-height }
                (map-get? service-providers { provider: tx-sender })
            ))
        )
            (map-set service-providers
                { provider: tx-sender }
                (merge provider-stats {
                    services-offered: (+ (get services-offered provider-stats) u1)
                })
            )
        )
        
        (var-set next-service-id (+ service-id u1))
        
        (print {
            type: "service-registered",
            service-id: service-id,
            provider: tx-sender,
            name: name,
            credit-rate: credit-rate
        })
        (ok service-id)
    )
)

(define-public (register-provider (name (string-ascii 100)) (commission-rate uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= commission-rate u2000) err-invalid-amount) ;; Max 20% commission
        
        (map-set service-providers
            { provider: tx-sender }
            {
                name: name,
                services-offered: u0,
                total-sessions: u0,
                total-earnings: u0,
                average-quality: u0,
                active: true,
                commission-rate: commission-rate,
                registration-time: block-height
            }
        )
        (ok true)
    )
)

(define-public (create-credit-package
    (name (string-ascii 50))
    (credit-amount uint)
    (price-in-stx uint)
    (bonus-credits uint)
    (validity-blocks uint)
)
    (let (
        (package-id (var-get next-service-id))
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set credit-packages
            { package-id: package-id }
            {
                name: name,
                credit-amount: credit-amount,
                price-in-stx: price-in-stx,
                bonus-credits: bonus-credits,
                validity-blocks: validity-blocks,
                active: true,
                purchase-count: u0
            }
        )
        (ok package-id)
    )
)

(define-public (set-service-pricing
    (service-type (string-ascii 50))
    (base-rate uint)
    (peak-multiplier uint)
    (quality-multiplier uint)
    (bulk-discount uint)
)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set service-pricing
            { service-type: service-type }
            {
                base-rate: base-rate,
                peak-multiplier: peak-multiplier,
                quality-multiplier: quality-multiplier,
                bulk-discount: bulk-discount,
                dynamic-factor: u100
            }
        )
        (ok true)
    )
)

;; Read-only Functions

(define-read-only (get-user-credits (user principal))
    (map-get? user-credit-balances { user: user })
)

(define-read-only (get-service-info (service-id uint))
    (map-get? service-definitions { service-id: service-id })
)

(define-read-only (get-session-info (session-id uint))
    (map-get? usage-sessions { session-id: session-id })
)

(define-read-only (get-provider-info (provider principal))
    (map-get? service-providers { provider: provider })
)

(define-read-only (get-credit-package (package-id uint))
    (map-get? credit-packages { package-id: package-id })
)

(define-read-only (get-usage-analytics (user principal) (date uint))
    (map-get? usage-analytics { user: user, date: date })
)

(define-read-only (get-system-stats)
    {
        total-credits-issued: (var-get total-credits-issued),
        total-credits-consumed: (var-get total-credits-consumed),
        total-services: (- (var-get next-service-id) u1),
        total-sessions: (- (var-get next-session-id) u1),
        base-service-rate: (var-get base-service-rate)
    }
)

(define-read-only (calculate-session-cost (service-id uint) (usage-amount uint))
    (match (map-get? service-definitions { service-id: service-id })
        service-data (calculate-service-cost service-id usage-amount (get quality-tier service-data))
        u0
    )
)
