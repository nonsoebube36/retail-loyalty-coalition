;; Retail Loyalty Point Aggregator Contract
;; Aggregates loyalty points from multiple retail partners with unified balance tracking
;; Enables seamless point transfers and redemptions across coalition members

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u600))
(define-constant ERR_INSUFFICIENT_POINTS (err u601))
(define-constant ERR_INVALID_PARAMS (err u602))
(define-constant ERR_CUSTOMER_NOT_FOUND (err u603))
(define-constant ERR_PARTNER_NOT_FOUND (err u604))
(define-constant ERR_TRANSFER_FAILED (err u605))
(define-constant ERR_REDEMPTION_FAILED (err u606))
(define-constant ERR_INVALID_REWARD (err u607))
(define-constant ERR_REWARD_UNAVAILABLE (err u608))
(define-constant ERR_EXPIRED_POINTS (err u609))

;; Transaction Types
(define-constant TXN_EARN "earn")
(define-constant TXN_REDEEM "redeem")
(define-constant TXN_TRANSFER "transfer")
(define-constant TXN_CONVERSION "conversion")
(define-constant TXN_REFUND "refund")

;; Point Status
(define-constant STATUS_ACTIVE "active")
(define-constant STATUS_PENDING "pending")
(define-constant STATUS_EXPIRED "expired")
(define-constant STATUS_REDEEMED "redeemed")

;; Data Variables
(define-data-var customer-counter uint u0)
(define-data-var transaction-counter uint u0)
(define-data-var reward-counter uint u0)
(define-data-var next-customer-id uint u1)
(define-data-var next-transaction-id uint u1)
(define-data-var next-reward-id uint u1)
(define-data-var daily-transaction-limit uint u10000)

;; Customer Point Balances
(define-map customer-balances
    { customer-id: uint, partner-id: uint }
    {
        total-points: uint,
        earned-points: uint,
        redeemed-points: uint,
        pending-points: uint,
        last-activity: uint,
        tier-status: (string-ascii 20),
        expiry-date: uint,
        is-active: bool
    }
)

;; Unified Customer Accounts
(define-map customer-accounts
    uint
    {
        customer-hash: (string-ascii 64),
        email-hash: (string-ascii 64),
        registration-date: uint,
        total-coalition-points: uint,
        lifetime-earned: uint,
        lifetime-redeemed: uint,
        active-partners: (list 20 uint),
        preferred-currency: (string-ascii 10),
        account-status: (string-ascii 20),
        last-login: uint
    }
)

;; Point Transactions
(define-map point-transactions
    uint
    {
        customer-id: uint,
        partner-id: uint,
        transaction-type: (string-ascii 20),
        points-amount: uint,
        original-currency: (string-ascii 10),
        converted-amount: uint,
        target-currency: (string-ascii 10),
        transaction-date: uint,
        reference-id: (string-ascii 50),
        status: (string-ascii 20),
        expiry-date: uint,
        metadata: (string-ascii 200)
    }
)

;; Coalition Rewards Catalog
(define-map coalition-rewards
    uint
    {
        reward-name: (string-ascii 100),
        description: (string-ascii 300),
        point-cost: uint,
        partner-id: uint,
        category: (string-ascii 50),
        availability: uint,
        redemption-limit: uint,
        expiry-date: uint,
        is-active: bool,
        terms-conditions: (string-ascii 500)
    }
)

;; Point Aggregation Rules
(define-map aggregation-rules
    { source-partner: uint, target-partner: uint }
    {
        conversion-rate: uint,
        minimum-amount: uint,
        maximum-amount: uint,
        processing-fee: uint,
        processing-time: uint,
        is-enabled: bool
    }
)

;; Customer Reward Redemptions
(define-map reward-redemptions
    uint
    {
        customer-id: uint,
        reward-id: uint,
        points-used: uint,
        redemption-date: uint,
        fulfillment-status: (string-ascii 20),
        delivery-info: (string-ascii 200),
        expiry-date: uint,
        refund-eligible: bool
    }
)

;; Public Functions

;; Register new customer
(define-public (register-customer
    (customer-hash (string-ascii 64))
    (email-hash (string-ascii 64))
    (preferred-currency (string-ascii 10))
)
    (let (
        (customer-id (var-get next-customer-id))
        (current-time (get-block-info? time (- block-height u1)))
    )
        (asserts! (> (len customer-hash) u0) ERR_INVALID_PARAMS)
        (asserts! (> (len email-hash) u0) ERR_INVALID_PARAMS)
        
        (map-set customer-accounts customer-id {
            customer-hash: customer-hash,
            email-hash: email-hash,
            registration-date: (default-to u0 current-time),
            total-coalition-points: u0,
            lifetime-earned: u0,
            lifetime-redeemed: u0,
            active-partners: (list),
            preferred-currency: preferred-currency,
            account-status: STATUS_ACTIVE,
            last-login: (default-to u0 current-time)
        })
        
        (var-set next-customer-id (+ customer-id u1))
        (var-set customer-counter (+ (var-get customer-counter) u1))
        (ok customer-id)
    )
)

;; Award points to customer
(define-public (award-points
    (customer-id uint)
    (partner-id uint)
    (points-amount uint)
    (reference-id (string-ascii 50))
    (expiry-days uint)
)
    (let (
        (customer (unwrap! (map-get? customer-accounts customer-id) ERR_CUSTOMER_NOT_FOUND))
        (current-time (get-block-info? time (- block-height u1)))
        (expiry-date (+ (default-to u0 current-time) (* expiry-days u86400)))
        (transaction-id (var-get next-transaction-id))
        (balance-key { customer-id: customer-id, partner-id: partner-id })
    )
        (asserts! (> points-amount u0) ERR_INVALID_PARAMS)
        (asserts! (> expiry-days u0) ERR_INVALID_PARAMS)
        
        ;; Update or create customer balance for this partner
        (match (map-get? customer-balances balance-key)
            existing-balance (map-set customer-balances balance-key (merge existing-balance {
                total-points: (+ (get total-points existing-balance) points-amount),
                earned-points: (+ (get earned-points existing-balance) points-amount),
                last-activity: (default-to u0 current-time)
            }))
            (map-set customer-balances balance-key {
                total-points: points-amount,
                earned-points: points-amount,
                redeemed-points: u0,
                pending-points: u0,
                last-activity: (default-to u0 current-time),
                tier-status: "standard",
                expiry-date: expiry-date,
                is-active: true
            })
        )
        
        ;; Record transaction
        (map-set point-transactions transaction-id {
            customer-id: customer-id,
            partner-id: partner-id,
            transaction-type: TXN_EARN,
            points-amount: points-amount,
            original-currency: "points",
            converted-amount: points-amount,
            target-currency: "points",
            transaction-date: (default-to u0 current-time),
            reference-id: reference-id,
            status: STATUS_ACTIVE,
            expiry-date: expiry-date,
            metadata: "Points awarded"
        })
        
        ;; Update customer totals
        (map-set customer-accounts customer-id (merge customer {
            total-coalition-points: (+ (get total-coalition-points customer) points-amount),
            lifetime-earned: (+ (get lifetime-earned customer) points-amount),
            last-login: (default-to u0 current-time)
        }))
        
        (var-set next-transaction-id (+ transaction-id u1))
        (var-set transaction-counter (+ (var-get transaction-counter) u1))
        (ok transaction-id)
    )
)

;; Transfer points between partners
(define-public (transfer-points
    (customer-id uint)
    (from-partner uint)
    (to-partner uint)
    (points-amount uint)
)
    (let (
        (from-balance-key { customer-id: customer-id, partner-id: from-partner })
        (to-balance-key { customer-id: customer-id, partner-id: to-partner })
        (from-balance (unwrap! (map-get? customer-balances from-balance-key) ERR_INSUFFICIENT_POINTS))
        (current-time (get-block-info? time (- block-height u1)))
        (transaction-id (var-get next-transaction-id))
    )
        (asserts! (>= (get total-points from-balance) points-amount) ERR_INSUFFICIENT_POINTS)
        (asserts! (> points-amount u0) ERR_INVALID_PARAMS)
        
        ;; Deduct from source partner balance
        (map-set customer-balances from-balance-key (merge from-balance {
            total-points: (- (get total-points from-balance) points-amount),
            last-activity: (default-to u0 current-time)
        }))
        
        ;; Add to target partner balance
        (match (map-get? customer-balances to-balance-key)
            existing-balance (map-set customer-balances to-balance-key (merge existing-balance {
                total-points: (+ (get total-points existing-balance) points-amount),
                last-activity: (default-to u0 current-time)
            }))
            (map-set customer-balances to-balance-key {
                total-points: points-amount,
                earned-points: u0,
                redeemed-points: u0,
                pending-points: u0,
                last-activity: (default-to u0 current-time),
                tier-status: "standard",
                expiry-date: (+ (default-to u0 current-time) u31536000),
                is-active: true
            })
        )
        
        ;; Record transfer transaction
        (map-set point-transactions transaction-id {
            customer-id: customer-id,
            partner-id: from-partner,
            transaction-type: TXN_TRANSFER,
            points-amount: points-amount,
            original-currency: "points",
            converted-amount: points-amount,
            target-currency: "points",
            transaction-date: (default-to u0 current-time),
            reference-id: "",
            status: STATUS_ACTIVE,
            expiry-date: (+ (default-to u0 current-time) u31536000),
            metadata: "Points transferred between partners"
        })
        
        (var-set next-transaction-id (+ transaction-id u1))
        (ok transaction-id)
    )
)

;; Redeem points for rewards
(define-public (redeem-reward
    (customer-id uint)
    (reward-id uint)
    (partner-id uint)
)
    (let (
        (customer (unwrap! (map-get? customer-accounts customer-id) ERR_CUSTOMER_NOT_FOUND))
        (reward (unwrap! (map-get? coalition-rewards reward-id) ERR_INVALID_REWARD))
        (balance-key { customer-id: customer-id, partner-id: partner-id })
        (balance (unwrap! (map-get? customer-balances balance-key) ERR_INSUFFICIENT_POINTS))
        (current-time (get-block-info? time (- block-height u1)))
        (redemption-id (var-get next-reward-id))
    )
        (asserts! (get is-active reward) ERR_REWARD_UNAVAILABLE)
        (asserts! (>= (get total-points balance) (get point-cost reward)) ERR_INSUFFICIENT_POINTS)
        (asserts! (> (get availability reward) u0) ERR_REWARD_UNAVAILABLE)
        
        ;; Deduct points from customer balance
        (map-set customer-balances balance-key (merge balance {
            total-points: (- (get total-points balance) (get point-cost reward)),
            redeemed-points: (+ (get redeemed-points balance) (get point-cost reward)),
            last-activity: (default-to u0 current-time)
        }))
        
        ;; Update reward availability
        (map-set coalition-rewards reward-id (merge reward {
            availability: (- (get availability reward) u1)
        }))
        
        ;; Record redemption
        (map-set reward-redemptions redemption-id {
            customer-id: customer-id,
            reward-id: reward-id,
            points-used: (get point-cost reward),
            redemption-date: (default-to u0 current-time),
            fulfillment-status: "pending",
            delivery-info: "",
            expiry-date: (+ (default-to u0 current-time) u2592000), ;; 30 days
            refund-eligible: true
        })
        
        ;; Update customer totals
        (map-set customer-accounts customer-id (merge customer {
            total-coalition-points: (- (get total-coalition-points customer) (get point-cost reward)),
            lifetime-redeemed: (+ (get lifetime-redeemed customer) (get point-cost reward))
        }))
        
        (var-set next-reward-id (+ redemption-id u1))
        (ok redemption-id)
    )
)

;; Add reward to coalition catalog
(define-public (add-coalition-reward
    (reward-name (string-ascii 100))
    (description (string-ascii 300))
    (point-cost uint)
    (partner-id uint)
    (category (string-ascii 50))
    (availability uint)
    (redemption-limit uint)
    (validity-days uint)
)
    (let (
        (reward-id (var-get next-reward-id))
        (current-time (get-block-info? time (- block-height u1)))
        (expiry-date (+ (default-to u0 current-time) (* validity-days u86400)))
    )
        (asserts! (> (len reward-name) u0) ERR_INVALID_PARAMS)
        (asserts! (> point-cost u0) ERR_INVALID_PARAMS)
        (asserts! (> availability u0) ERR_INVALID_PARAMS)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        
        (map-set coalition-rewards reward-id {
            reward-name: reward-name,
            description: description,
            point-cost: point-cost,
            partner-id: partner-id,
            category: category,
            availability: availability,
            redemption-limit: redemption-limit,
            expiry-date: expiry-date,
            is-active: true,
            terms-conditions: "Standard coalition reward terms apply"
        })
        
        (var-set next-reward-id (+ reward-id u1))
        (var-set reward-counter (+ (var-get reward-counter) u1))
        (ok reward-id)
    )
)

;; Update customer tier status
(define-public (update-customer-tier
    (customer-id uint)
    (partner-id uint)
    (new-tier (string-ascii 20))
)
    (let (
        (balance-key { customer-id: customer-id, partner-id: partner-id })
        (balance (unwrap! (map-get? customer-balances balance-key) ERR_CUSTOMER_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        
        (map-set customer-balances balance-key (merge balance {
            tier-status: new-tier
        }))
        
        (ok true)
    )
)

;; Read-Only Functions

;; Get customer account
(define-read-only (get-customer-account (customer-id uint))
    (map-get? customer-accounts customer-id)
)

;; Get customer balance for specific partner
(define-read-only (get-customer-balance (customer-id uint) (partner-id uint))
    (map-get? customer-balances { customer-id: customer-id, partner-id: partner-id })
)

;; Get transaction details
(define-read-only (get-transaction (transaction-id uint))
    (map-get? point-transactions transaction-id)
)

;; Get coalition reward
(define-read-only (get-coalition-reward (reward-id uint))
    (map-get? coalition-rewards reward-id)
)

;; Get reward redemption
(define-read-only (get-reward-redemption (redemption-id uint))
    (map-get? reward-redemptions redemption-id)
)

;; Get total customer count
(define-read-only (get-customer-count)
    (var-get customer-counter)
)

;; Get total transaction count
(define-read-only (get-transaction-count)
    (var-get transaction-counter)
)

;; Get total reward count
(define-read-only (get-reward-count)
    (var-get reward-counter)
)

;; Calculate total points across all partners
(define-read-only (get-total-coalition-points (customer-id uint))
    (match (map-get? customer-accounts customer-id)
        customer (some (get total-coalition-points customer))
        none
    )
)

;; Check if customer has sufficient points
(define-read-only (has-sufficient-points (customer-id uint) (partner-id uint) (required-points uint))
    (match (map-get? customer-balances { customer-id: customer-id, partner-id: partner-id })
        balance (>= (get total-points balance) required-points)
        false
    )
)

;; Get customer tier status
(define-read-only (get-customer-tier (customer-id uint) (partner-id uint))
    (match (map-get? customer-balances { customer-id: customer-id, partner-id: partner-id })
        balance (some (get tier-status balance))
        none
    )
)
