;; Retail Loyalty Coalition Manager Contract
;; Manages retail coalition partnerships, point exchange rates, and governance
;; Enables seamless collaboration between multiple retail brands in loyalty programs

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u500))
(define-constant ERR_PARTNER_NOT_FOUND (err u501))
(define-constant ERR_PARTNER_EXISTS (err u502))
(define-constant ERR_INVALID_PARAMS (err u503))
(define-constant ERR_INSUFFICIENT_BALANCE (err u504))
(define-constant ERR_PARTNER_INACTIVE (err u505))
(define-constant ERR_INVALID_EXCHANGE_RATE (err u506))
(define-constant ERR_COALITION_LOCKED (err u507))
(define-constant ERR_AGREEMENT_EXPIRED (err u508))

;; Partner Status Constants
(define-constant STATUS_PENDING "pending")
(define-constant STATUS_ACTIVE "active")
(define-constant STATUS_SUSPENDED "suspended")
(define-constant STATUS_TERMINATED "terminated")

;; Partner Tier Constants
(define-constant TIER_BRONZE "bronze")
(define-constant TIER_SILVER "silver")
(define-constant TIER_GOLD "gold")
(define-constant TIER_PLATINUM "platinum")

;; Data Variables
(define-data-var coalition-fee-rate uint u250) ;; 2.5% in basis points
(define-data-var partner-counter uint u0)
(define-data-var exchange-rate-counter uint u0)
(define-data-var next-partner-id uint u1)
(define-data-var next-rate-id uint u1)
(define-data-var coalition-locked bool false)

;; Coalition Partners
(define-map coalition-partners
    uint
    {
        brand-name: (string-ascii 100),
        business-type: (string-ascii 50),
        contact-principal: principal,
        partnership-tier: (string-ascii 20),
        status: (string-ascii 20),
        join-date: uint,
        agreement-expiry: uint,
        monthly-fee: uint,
        point-currency: (string-ascii 10),
        base-exchange-rate: uint,
        total-points-issued: uint,
        total-points-redeemed: uint,
        customer-count: uint,
        revenue-share-percentage: uint,
        is-founding-member: bool
    }
)

;; Exchange Rate Management
(define-map exchange-rates
    { from-partner: uint, to-partner: uint }
    {
        rate: uint,
        effective-date: uint,
        expiry-date: uint,
        rate-type: (string-ascii 20),
        last-updated: uint,
        updated-by: principal,
        is-active: bool
    }
)

;; Coalition Governance
(define-map governance-proposals
    uint
    {
        proposal-type: (string-ascii 50),
        description: (string-ascii 500),
        proposed-by: uint,
        proposal-date: uint,
        voting-deadline: uint,
        votes-for: uint,
        votes-against: uint,
        status: (string-ascii 20),
        implementation-date: uint
    }
)

;; Partner Votes
(define-map partner-votes
    { proposal-id: uint, partner-id: uint }
    {
        vote: bool,
        voting-power: uint,
        vote-date: uint,
        vote-reason: (string-ascii 200)
    }
)

;; Revenue Sharing
(define-map revenue-sharing
    uint
    {
        partner-id: uint,
        period-start: uint,
        period-end: uint,
        total-transactions: uint,
        coalition-revenue: uint,
        partner-share: uint,
        distribution-date: uint,
        distributed: bool
    }
)

;; Public Functions

;; Register new coalition partner
(define-public (register-partner
    (brand-name (string-ascii 100))
    (business-type (string-ascii 50))
    (contact-principal principal)
    (partnership-tier (string-ascii 20))
    (monthly-fee uint)
    (point-currency (string-ascii 10))
    (base-exchange-rate uint)
    (revenue-share-percentage uint)
)
    (let (
        (partner-id (var-get next-partner-id))
        (current-time (get-block-info? time (- block-height u1)))
    )
        (asserts! (> (len brand-name) u0) ERR_INVALID_PARAMS)
        (asserts! (> base-exchange-rate u0) ERR_INVALID_PARAMS)
        (asserts! (<= revenue-share-percentage u100) ERR_INVALID_PARAMS)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        
        (map-set coalition-partners partner-id {
            brand-name: brand-name,
            business-type: business-type,
            contact-principal: contact-principal,
            partnership-tier: partnership-tier,
            status: STATUS_PENDING,
            join-date: (default-to u0 current-time),
            agreement-expiry: (+ (default-to u0 current-time) u31536000), ;; 1 year
            monthly-fee: monthly-fee,
            point-currency: point-currency,
            base-exchange-rate: base-exchange-rate,
            total-points-issued: u0,
            total-points-redeemed: u0,
            customer-count: u0,
            revenue-share-percentage: revenue-share-percentage,
            is-founding-member: (< partner-id u10)
        })
        
        (var-set next-partner-id (+ partner-id u1))
        (var-set partner-counter (+ (var-get partner-counter) u1))
        (ok partner-id)
    )
)

;; Update partner status
(define-public (update-partner-status (partner-id uint) (new-status (string-ascii 20)))
    (let (
        (partner (unwrap! (map-get? coalition-partners partner-id) ERR_PARTNER_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        
        (map-set coalition-partners partner-id (merge partner {
            status: new-status
        }))
        
        (ok true)
    )
)

;; Set exchange rate between partners
(define-public (set-exchange-rate
    (from-partner uint)
    (to-partner uint)
    (rate uint)
    (effective-date uint)
    (expiry-date uint)
)
    (let (
        (from-partner-data (unwrap! (map-get? coalition-partners from-partner) ERR_PARTNER_NOT_FOUND))
        (to-partner-data (unwrap! (map-get? coalition-partners to-partner) ERR_PARTNER_NOT_FOUND))
        (current-time (get-block-info? time (- block-height u1)))
    )
        (asserts! (> rate u0) ERR_INVALID_EXCHANGE_RATE)
        (asserts! (< effective-date expiry-date) ERR_INVALID_PARAMS)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        
        (map-set exchange-rates { from-partner: from-partner, to-partner: to-partner } {
            rate: rate,
            effective-date: effective-date,
            expiry-date: expiry-date,
            rate-type: "standard",
            last-updated: (default-to u0 current-time),
            updated-by: tx-sender,
            is-active: true
        })
        
        (var-set next-rate-id (+ (var-get next-rate-id) u1))
        (ok true)
    )
)

;; Create governance proposal
(define-public (create-proposal
    (proposal-type (string-ascii 50))
    (description (string-ascii 500))
    (proposer-partner-id uint)
    (voting-period uint)
)
    (let (
        (proposal-id (var-get next-rate-id))
        (partner (unwrap! (map-get? coalition-partners proposer-partner-id) ERR_PARTNER_NOT_FOUND))
        (current-time (get-block-info? time (- block-height u1)))
    )
        (asserts! (is-eq (get status partner) STATUS_ACTIVE) ERR_PARTNER_INACTIVE)
        (asserts! (> (len description) u0) ERR_INVALID_PARAMS)
        (asserts! (> voting-period u0) ERR_INVALID_PARAMS)
        
        (map-set governance-proposals proposal-id {
            proposal-type: proposal-type,
            description: description,
            proposed-by: proposer-partner-id,
            proposal-date: (default-to u0 current-time),
            voting-deadline: (+ (default-to u0 current-time) voting-period),
            votes-for: u0,
            votes-against: u0,
            status: "active",
            implementation-date: u0
        })
        
        (ok proposal-id)
    )
)

;; Vote on governance proposal
(define-public (vote-on-proposal
    (proposal-id uint)
    (voter-partner-id uint)
    (vote bool)
    (vote-reason (string-ascii 200))
)
    (let (
        (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR_PARTNER_NOT_FOUND))
        (voter-partner (unwrap! (map-get? coalition-partners voter-partner-id) ERR_PARTNER_NOT_FOUND))
        (current-time (get-block-info? time (- block-height u1)))
        (voting-power (calculate-voting-power voter-partner-id))
    )
        (asserts! (is-eq tx-sender (get contact-principal voter-partner)) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status voter-partner) STATUS_ACTIVE) ERR_PARTNER_INACTIVE)
        (asserts! (< (default-to u0 current-time) (get voting-deadline proposal)) ERR_INVALID_PARAMS)
        
        (map-set partner-votes { proposal-id: proposal-id, partner-id: voter-partner-id } {
            vote: vote,
            voting-power: voting-power,
            vote-date: (default-to u0 current-time),
            vote-reason: vote-reason
        })
        
        ;; Update proposal vote counts
        (map-set governance-proposals proposal-id (merge proposal {
            votes-for: (if vote (+ (get votes-for proposal) voting-power) (get votes-for proposal)),
            votes-against: (if vote (get votes-against proposal) (+ (get votes-against proposal) voting-power))
        }))
        
        (ok true)
    )
)

;; Update partner metrics
(define-public (update-partner-metrics
    (partner-id uint)
    (points-issued uint)
    (points-redeemed uint)
    (customer-count uint)
)
    (let (
        (partner (unwrap! (map-get? coalition-partners partner-id) ERR_PARTNER_NOT_FOUND))
    )
        (asserts! (or (is-eq tx-sender (get contact-principal partner))
                     (is-eq tx-sender CONTRACT_OWNER)) ERR_NOT_AUTHORIZED)
        
        (map-set coalition-partners partner-id (merge partner {
            total-points-issued: (+ (get total-points-issued partner) points-issued),
            total-points-redeemed: (+ (get total-points-redeemed partner) points-redeemed),
            customer-count: customer-count
        }))
        
        (ok true)
    )
)

;; Distribute revenue share
(define-public (distribute-revenue-share
    (partner-id uint)
    (period-start uint)
    (period-end uint)
    (coalition-revenue uint)
)
    (let (
        (partner (unwrap! (map-get? coalition-partners partner-id) ERR_PARTNER_NOT_FOUND))
        (partner-share (/ (* coalition-revenue (get revenue-share-percentage partner)) u100))
        (current-time (get-block-info? time (- block-height u1)))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (> coalition-revenue u0) ERR_INVALID_PARAMS)
        
        (map-set revenue-sharing partner-id {
            partner-id: partner-id,
            period-start: period-start,
            period-end: period-end,
            total-transactions: (get total-points-issued partner),
            coalition-revenue: coalition-revenue,
            partner-share: partner-share,
            distribution-date: (default-to u0 current-time),
            distributed: true
        })
        
        (ok partner-share)
    )
)

;; Read-Only Functions

;; Get partner information
(define-read-only (get-partner (partner-id uint))
    (map-get? coalition-partners partner-id)
)

;; Get exchange rate
(define-read-only (get-exchange-rate (from-partner uint) (to-partner uint))
    (map-get? exchange-rates { from-partner: from-partner, to-partner: to-partner })
)

;; Get governance proposal
(define-read-only (get-proposal (proposal-id uint))
    (map-get? governance-proposals proposal-id)
)

;; Get partner vote
(define-read-only (get-partner-vote (proposal-id uint) (partner-id uint))
    (map-get? partner-votes { proposal-id: proposal-id, partner-id: partner-id })
)

;; Get revenue sharing info
(define-read-only (get-revenue-sharing (partner-id uint))
    (map-get? revenue-sharing partner-id)
)

;; Get total partner count
(define-read-only (get-partner-count)
    (var-get partner-counter)
)

;; Check if partner is active
(define-read-only (is-partner-active (partner-id uint))
    (match (map-get? coalition-partners partner-id)
        partner (is-eq (get status partner) STATUS_ACTIVE)
        false
    )
)

;; Get coalition fee rate
(define-read-only (get-coalition-fee-rate)
    (var-get coalition-fee-rate)
)

;; Calculate point conversion
(define-read-only (calculate-point-conversion (from-partner uint) (to-partner uint) (points uint))
    (match (map-get? exchange-rates { from-partner: from-partner, to-partner: to-partner })
        rate-data (some (/ (* points (get rate rate-data)) u10000))
        none
    )
)

;; Check coalition status
(define-read-only (is-coalition-locked)
    (var-get coalition-locked)
)

;; Private Functions

;; Calculate voting power based on partner tier and metrics
(define-private (calculate-voting-power (partner-id uint))
    (match (map-get? coalition-partners partner-id)
        partner (let (
            (base-power (if (get is-founding-member partner) u10 u5))
            (tier-multiplier (get-tier-multiplier (get partnership-tier partner)))
        )
            (* base-power tier-multiplier)
        )
        u0
    )
)

;; Get tier multiplier for voting power
(define-private (get-tier-multiplier (tier (string-ascii 20)))
    (if (is-eq tier TIER_PLATINUM)
        u4
        (if (is-eq tier TIER_GOLD)
            u3
            (if (is-eq tier TIER_SILVER)
                u2
                u1)))
)
