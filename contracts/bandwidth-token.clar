;; bandwidth-token
;; Fungible token for representing bandwidth capacity in a decentralized internet service provider network
;; Enables tokenization, trading, and utilization of bandwidth resources

;; Token definition
(define-fungible-token bandwidth-token)

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-token-owner (err u101))
(define-constant err-insufficient-balance (err u102))
(define-constant err-invalid-recipient (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-not-authorized (err u105))
(define-constant err-provider-not-found (err u106))
(define-constant err-already-exists (err u107))
(define-constant err-invalid-bandwidth (err u108))
(define-constant err-staking-failed (err u109))
(define-constant err-insufficient-stake (err u110))

(define-constant token-name "Bandwidth Token")
(define-constant token-symbol "BWD")
(define-constant token-decimals u6)
(define-constant max-supply u10000000000000) ;; 10 million BWD tokens
(define-constant min-provider-stake u10000000) ;; 10 BWD minimum stake
(define-constant base-mint-rate u1000000) ;; 1 BWD per unit bandwidth
(define-constant reward-multiplier u120) ;; 120% reward rate
(define-constant slash-percentage u1000) ;; 10% slash rate

;; Data Variables
(define-data-var total-supply uint u0)
(define-data-var token-uri (optional (string-utf8 256)) none)
(define-data-var next-provider-id uint u1)
(define-data-var total-bandwidth-capacity uint u0)
(define-data-var network-utilization-rate uint u0)
(define-data-var quality-threshold uint u80) ;; 80% minimum quality score

;; Data Maps
(define-map token-balances principal uint)

(define-map bandwidth-providers
    { provider: principal }
    {
        provider-id: uint,
        name: (string-ascii 100),
        bandwidth-capacity: uint, ;; in Mbps
        available-bandwidth: uint,
        location: (string-ascii 100),
        stake-amount: uint,
        reputation-score: uint,
        total-earnings: uint,
        active: bool,
        registration-time: uint,
        last-ping: uint
    }
)

(define-map bandwidth-allocations
    { allocation-id: uint }
    {
        provider: principal,
        consumer: principal,
        bandwidth-amount: uint,
        duration: uint,
        price-per-mb: uint,
        start-time: uint,
        end-time: uint,
        active: bool,
        quality-score: uint
    }
)

(define-map provider-metrics
    { provider: principal, period: uint }
    {
        bandwidth-provided: uint,
        uptime-percentage: uint,
        quality-score: uint,
        earnings: uint,
        penalties: uint,
        consumer-count: uint
    }
)

(define-map staking-positions
    { staker: principal }
    {
        staked-amount: uint,
        stake-time: uint,
        lock-period: uint,
        reward-rate: uint,
        auto-compound: bool
    }
)

(define-map bandwidth-orders
    { order-id: uint }
    {
        buyer: principal,
        bandwidth-required: uint,
        max-price-per-mb: uint,
        duration: uint,
        location-preference: (string-ascii 100),
        quality-requirement: uint,
        created-at: uint,
        expires-at: uint,
        filled: bool
    }
)

(define-map quality-reports
    { report-id: uint }
    {
        reporter: principal,
        provider: principal,
        allocation-id: uint,
        quality-score: uint,
        latency: uint,
        throughput: uint,
        uptime: uint,
        timestamp: uint,
        verified: bool
    }
)

(define-map authorized-validators
    { validator: principal }
    {
        authorized: bool,
        validations-count: uint,
        accuracy-score: uint,
        stake-amount: uint
    }
)

;; Private Functions

(define-private (get-balance-uint (account principal))
    (default-to u0 (map-get? token-balances account))
)

(define-private (set-balance (account principal) (amount uint))
    (map-set token-balances account amount)
)

(define-private (is-authorized-validator (validator principal))
    (match (map-get? authorized-validators { validator: validator })
        validator-info (get authorized validator-info)
        false
    )
)

(define-private (calculate-token-reward (bandwidth-provided uint) (quality-score uint) (duration uint))
    (let (
        (base-reward (* bandwidth-provided base-mint-rate))
        (quality-multiplier (if (>= quality-score (var-get quality-threshold))
            reward-multiplier
            u100))
        (duration-bonus (if (>= duration u1440) u110 u100)) ;; 10% bonus for >24h
    )
        (/ (* base-reward quality-multiplier duration-bonus) u10000)
    )
)

(define-private (update-provider-reputation (provider principal) (quality-score uint))
    (let (
        (provider-data (unwrap! (map-get? bandwidth-providers { provider: provider }) false))
        (current-reputation (get reputation-score provider-data))
        (new-reputation (/ (+ current-reputation quality-score) u2))
    )
        (map-set bandwidth-providers
            { provider: provider }
            (merge provider-data { reputation-score: new-reputation })
        )
        true
    )
)

(define-private (calculate-network-stats)
    (let (
        (total-capacity (var-get total-bandwidth-capacity))
        (current-utilization (var-get network-utilization-rate))
    )
        ;; Update network statistics
        (var-set network-utilization-rate (if (> total-capacity u0)
            (/ (* current-utilization u100) total-capacity)
            u0
        ))
    )
)

(define-private (validate-bandwidth-quality (provider principal) (reported-quality uint))
    (let (
        (provider-data (unwrap! (map-get? bandwidth-providers { provider: provider }) false))
        (reputation (get reputation-score provider-data))
    )
        (and
            (>= reported-quality u50) ;; Minimum 50% quality
            (<= reported-quality u100) ;; Maximum 100% quality
            (>= reputation u60) ;; Minimum reputation requirement
        )
    )
)

;; SIP-010 Compatible Functions

(define-public (transfer (amount uint) (from principal) (to principal) (memo (optional (buff 34))))
    (begin
        (asserts! (or (is-eq tx-sender from) (is-eq contract-caller from)) err-not-token-owner)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (not (is-eq from to)) err-invalid-recipient)
        (asserts! (>= (get-balance-uint from) amount) err-insufficient-balance)
        
        (set-balance from (- (get-balance-uint from) amount))
        (set-balance to (+ (get-balance-uint to) amount))
        
        (print {
            type: "token-transfer",
            from: from,
            to: to,
            amount: amount,
            memo: memo
        })
        (ok true)
    )
)

(define-read-only (get-name)
    (ok token-name)
)

(define-read-only (get-symbol)
    (ok token-symbol)
)

(define-read-only (get-decimals)
    (ok token-decimals)
)

(define-read-only (get-balance (account principal))
    (ok (get-balance-uint account))
)

(define-read-only (get-total-supply)
    (ok (var-get total-supply))
)

(define-read-only (get-token-uri)
    (ok (var-get token-uri))
)

;; Extended Functionality

(define-public (register-bandwidth-provider
    (name (string-ascii 100))
    (bandwidth-capacity uint)
    (location (string-ascii 100))
    (stake-amount uint)
)
    (let (
        (provider-id (var-get next-provider-id))
    )
        (asserts! (>= stake-amount min-provider-stake) err-insufficient-stake)
        (asserts! (>= (get-balance-uint tx-sender) stake-amount) err-insufficient-balance)
        (asserts! (is-none (map-get? bandwidth-providers { provider: tx-sender })) err-already-exists)
        
        ;; Stake tokens
        (set-balance tx-sender (- (get-balance-uint tx-sender) stake-amount))
        
        ;; Register provider
        (map-set bandwidth-providers
            { provider: tx-sender }
            {
                provider-id: provider-id,
                name: name,
                bandwidth-capacity: bandwidth-capacity,
                available-bandwidth: bandwidth-capacity,
                location: location,
                stake-amount: stake-amount,
                reputation-score: u100,
                total-earnings: u0,
                active: true,
                registration-time: block-height,
                last-ping: block-height
            }
        )
        
        ;; Update network capacity
        (var-set total-bandwidth-capacity (+ (var-get total-bandwidth-capacity) bandwidth-capacity))
        (var-set next-provider-id (+ provider-id u1))
        
        (print {
            type: "provider-registered",
            provider: tx-sender,
            provider-id: provider-id,
            bandwidth-capacity: bandwidth-capacity,
            stake-amount: stake-amount
        })
        (ok provider-id)
    )
)

(define-public (mint-bandwidth-tokens
    (provider principal)
    (bandwidth-provided uint)
    (quality-score uint)
    (duration uint)
)
    (let (
        (provider-data (unwrap! (map-get? bandwidth-providers { provider: provider }) err-provider-not-found))
        (reward-amount (calculate-token-reward bandwidth-provided quality-score duration))
        (new-supply (+ (var-get total-supply) reward-amount))
    )
        (asserts! (is-authorized-validator tx-sender) err-not-authorized)
        (asserts! (get active provider-data) err-not-authorized)
        (asserts! (validate-bandwidth-quality provider quality-score) err-invalid-bandwidth)
        (asserts! (<= new-supply max-supply) err-invalid-amount)
        
        ;; Mint tokens to provider
        (set-balance provider (+ (get-balance-uint provider) reward-amount))
        (var-set total-supply new-supply)
        
        ;; Update provider stats
        (map-set bandwidth-providers
            { provider: provider }
            (merge provider-data {
                total-earnings: (+ (get total-earnings provider-data) reward-amount),
                last-ping: block-height
            })
        )
        
        ;; Update reputation
        (update-provider-reputation provider quality-score)
        
        (print {
            type: "tokens-minted",
            provider: provider,
            amount: reward-amount,
            bandwidth-provided: bandwidth-provided,
            quality-score: quality-score
        })
        (ok reward-amount)
    )
)

(define-public (allocate-bandwidth
    (provider principal)
    (bandwidth-amount uint)
    (duration uint)
    (price-per-mb uint)
)
    (let (
        (provider-data (unwrap! (map-get? bandwidth-providers { provider: provider }) err-provider-not-found))
        (allocation-id (var-get next-provider-id))
        (total-cost (* bandwidth-amount price-per-mb))
    )
        (asserts! (get active provider-data) err-not-authorized)
        (asserts! (>= (get available-bandwidth provider-data) bandwidth-amount) err-insufficient-balance)
        (asserts! (>= (get-balance-uint tx-sender) total-cost) err-insufficient-balance)
        
        ;; Pay for bandwidth
        (try! (transfer total-cost tx-sender provider none))
        
        ;; Update available bandwidth
        (map-set bandwidth-providers
            { provider: provider }
            (merge provider-data {
                available-bandwidth: (- (get available-bandwidth provider-data) bandwidth-amount)
            })
        )
        
        ;; Create allocation record
        (map-set bandwidth-allocations
            { allocation-id: allocation-id }
            {
                provider: provider,
                consumer: tx-sender,
                bandwidth-amount: bandwidth-amount,
                duration: duration,
                price-per-mb: price-per-mb,
                start-time: block-height,
                end-time: (+ block-height duration),
                active: true,
                quality-score: u0
            }
        )
        
        (var-set next-provider-id (+ allocation-id u1))
        
        (print {
            type: "bandwidth-allocated",
            allocation-id: allocation-id,
            provider: provider,
            consumer: tx-sender,
            bandwidth-amount: bandwidth-amount,
            duration: duration
        })
        (ok allocation-id)
    )
)

(define-public (stake-tokens (amount uint) (lock-period uint))
    (let (
        (current-balance (get-balance-uint tx-sender))
        (reward-rate (if (>= lock-period u1008) u150 ;; 1 week = 150% APR
                     (if (>= lock-period u144) u120 u100))) ;; 1 day = 120% APR, default 100%
    )
        (asserts! (>= current-balance amount) err-insufficient-balance)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (>= lock-period u144) err-invalid-amount) ;; Minimum 1 day lock
        
        ;; Lock tokens
        (set-balance tx-sender (- current-balance amount))
        
        ;; Create staking position
        (map-set staking-positions
            { staker: tx-sender }
            {
                staked-amount: amount,
                stake-time: block-height,
                lock-period: lock-period,
                reward-rate: reward-rate,
                auto-compound: false
            }
        )
        
        (print {
            type: "tokens-staked",
            staker: tx-sender,
            amount: amount,
            lock-period: lock-period,
            reward-rate: reward-rate
        })
        (ok true)
    )
)

(define-public (slash-provider (provider principal) (reason (string-ascii 200)))
    (let (
        (provider-data (unwrap! (map-get? bandwidth-providers { provider: provider }) err-provider-not-found))
        (slash-amount (/ (* (get stake-amount provider-data) slash-percentage) u10000))
        (remaining-stake (- (get stake-amount provider-data) slash-amount))
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> slash-amount u0) err-invalid-amount)
        
        ;; Update provider stake
        (map-set bandwidth-providers
            { provider: provider }
            (merge provider-data {
                stake-amount: remaining-stake,
                reputation-score: (/ (get reputation-score provider-data) u2),
                active: (> remaining-stake min-provider-stake)
            })
        )
        
        (print {
            type: "provider-slashed",
            provider: provider,
            slash-amount: slash-amount,
            reason: reason
        })
        (ok slash-amount)
    )
)

(define-public (authorize-validator (validator principal) (stake-required uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (>= (get-balance-uint validator) stake-required) err-insufficient-balance)
        
        (map-set authorized-validators
            { validator: validator }
            {
                authorized: true,
                validations-count: u0,
                accuracy-score: u100,
                stake-amount: stake-required
            }
        )
        (ok true)
    )
)

(define-public (set-token-uri (new-uri (optional (string-utf8 256))))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set token-uri new-uri)
        (ok true)
    )
)

;; Read-only Functions

(define-read-only (get-provider-info (provider principal))
    (map-get? bandwidth-providers { provider: provider })
)

(define-read-only (get-bandwidth-allocation (allocation-id uint))
    (map-get? bandwidth-allocations { allocation-id: allocation-id })
)

(define-read-only (get-provider-metrics (provider principal) (period uint))
    (map-get? provider-metrics { provider: provider, period: period })
)

(define-read-only (get-staking-position (staker principal))
    (map-get? staking-positions { staker: staker })
)

(define-read-only (get-network-stats)
    {
        total-supply: (var-get total-supply),
        total-bandwidth-capacity: (var-get total-bandwidth-capacity),
        network-utilization-rate: (var-get network-utilization-rate),
        active-providers: (- (var-get next-provider-id) u1)
    }
)

(define-read-only (calculate-staking-reward (staker principal))
    (match (map-get? staking-positions { staker: staker })
        position (let (
            (blocks-staked (- block-height (get stake-time position)))
            (reward-rate (get reward-rate position))
            (staked-amount (get staked-amount position))
        )
            (/ (* staked-amount blocks-staked reward-rate) u1000000)
        )
        u0
    )
)
