(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-proposal-not-found (err u104))
(define-constant err-already-voted (err u105))
(define-constant err-proposal-expired (err u106))
(define-constant err-proposal-not-passed (err u107))
(define-constant err-invalid-amount (err u108))
(define-constant err-proposal-active (err u109))
(define-constant err-no-dividends (err u110))
(define-constant err-dividend-already-claimed (err u111))
(define-constant err-insufficient-reputation (err u112))

(define-data-var next-proposal-id uint u1)
(define-data-var total-members uint u0)
(define-data-var dao-treasury uint u0)
(define-data-var minimum-contribution uint u1000000)
(define-data-var voting-period uint u1440)
(define-data-var dividend-pool uint u0)
(define-data-var dividend-round uint u0)
(define-data-var reputation-multiplier uint u10)

(define-map members
    principal
    {
        contribution: uint,
        voting-power: uint,
        joined-at: uint,
        votes-cast: uint,
        proposals-created: uint,
        reputation-score: uint,
        last-activity: uint,
    }
)

(define-map proposals
    uint
    {
        proposer: principal,
        title: (string-ascii 100),
        description: (string-ascii 500),
        funding-required: uint,
        votes-for: uint,
        votes-against: uint,
        created-at: uint,
        expires-at: uint,
        executed: bool,
        property-address: (string-ascii 200),
    }
)

(define-map proposal-votes
    {
        proposal-id: uint,
        voter: principal,
    }
    {
        vote: bool,
        voting-power: uint,
    }
)

(define-map property-ownership
    uint
    {
        total-shares: uint,
        purchase-price: uint,
        current-value: uint,
        rental-income: uint,
        property-address: (string-ascii 200),
        acquired-at: uint,
    }
)

(define-map member-property-shares
    {
        member: principal,
        property-id: uint,
    }
    uint
)

(define-map dividend-claims
    {
        member: principal,
        round: uint,
    }
    bool
)

(define-public (join-dao)
    (let (
            (caller tx-sender)
            (contribution (stx-get-balance tx-sender))
        )
        (asserts! (>= contribution (var-get minimum-contribution))
            err-insufficient-funds
        )
        (asserts! (is-none (map-get? members caller)) err-already-member)

        (try! (stx-transfer? contribution caller (as-contract tx-sender)))

        (map-set members caller {
            contribution: contribution,
            voting-power: (/ contribution u1000000),
            joined-at: stacks-block-height,
            votes-cast: u0,
            proposals-created: u0,
            reputation-score: u100,
            last-activity: stacks-block-height,
        })

        (var-set total-members (+ (var-get total-members) u1))
        (var-set dao-treasury (+ (var-get dao-treasury) contribution))

        (ok true)
    )
)

(define-public (contribute-more (amount uint))
    (let (
            (caller tx-sender)
            (existing-member (unwrap! (map-get? members caller) err-not-member))
        )
        (asserts! (> amount u0) err-invalid-amount)

        (try! (stx-transfer? amount caller (as-contract tx-sender)))

        (map-set members caller {
            contribution: (+ (get contribution existing-member) amount),
            voting-power: (+ (get voting-power existing-member) (/ amount u1000000)),
            joined-at: (get joined-at existing-member),
            votes-cast: (get votes-cast existing-member),
            proposals-created: (get proposals-created existing-member),
            reputation-score: (+ (get reputation-score existing-member) u5),
            last-activity: stacks-block-height,
        })

        (var-set dao-treasury (+ (var-get dao-treasury) amount))

        (ok true)
    )
)

(define-public (create-proposal
        (title (string-ascii 100))
        (description (string-ascii 500))
        (funding-required uint)
        (property-address (string-ascii 200))
    )
    (let (
            (caller tx-sender)
            (proposal-id (var-get next-proposal-id))
            (member-data (unwrap! (map-get? members caller) err-not-member))
        )
        (asserts! (>= (get reputation-score member-data) u50)
            err-insufficient-reputation
        )
        (asserts! (> funding-required u0) err-invalid-amount)
        (asserts! (<= funding-required (var-get dao-treasury))
            err-insufficient-funds
        )

        (map-set proposals proposal-id {
            proposer: caller,
            title: title,
            description: description,
            funding-required: funding-required,
            votes-for: u0,
            votes-against: u0,
            created-at: stacks-block-height,
            expires-at: (+ stacks-block-height (var-get voting-period)),
            executed: false,
            property-address: property-address,
        })

        (var-set next-proposal-id (+ proposal-id u1))

        (map-set members caller
            (merge member-data {
                proposals-created: (+ (get proposals-created member-data) u1),
                reputation-score: (+ (get reputation-score member-data) u20),
                last-activity: stacks-block-height,
            })
        )

        (ok proposal-id)
    )
)

(define-public (vote-on-proposal
        (proposal-id uint)
        (vote-for bool)
    )
    (let (
            (caller tx-sender)
            (member-data (unwrap! (map-get? members caller) err-not-member))
            (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
            (voting-power (get voting-power member-data))
        )
        (asserts! (< stacks-block-height (get expires-at proposal))
            err-proposal-expired
        )
        (asserts!
            (is-none (map-get? proposal-votes {
                proposal-id: proposal-id,
                voter: caller,
            }))
            err-already-voted
        )

        (map-set proposal-votes {
            proposal-id: proposal-id,
            voter: caller,
        } {
            vote: vote-for,
            voting-power: voting-power,
        })

        (if vote-for
            (map-set proposals proposal-id
                (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) })
            )
            (map-set proposals proposal-id
                (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) })
            )
        )

        (map-set members caller
            (merge member-data {
                votes-cast: (+ (get votes-cast member-data) u1),
                reputation-score: (+ (get reputation-score member-data) u10),
                last-activity: stacks-block-height,
            })
        )

        (ok true)
    )
)

(define-public (execute-proposal (proposal-id uint))
    (let (
            (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
            (total-voting-power (get-total-voting-power))
        )
        (asserts! (>= stacks-block-height (get expires-at proposal))
            err-proposal-active
        )
        (asserts! (not (get executed proposal)) err-proposal-not-passed)
        (asserts! (> (get votes-for proposal) (get votes-against proposal))
            err-proposal-not-passed
        )
        (asserts! (>= (get votes-for proposal) (/ total-voting-power u2))
            err-proposal-not-passed
        )

        (try! (as-contract (stx-transfer? (get funding-required proposal) tx-sender
            (get proposer proposal)
        )))

        (map-set proposals proposal-id (merge proposal { executed: true }))

        (var-set dao-treasury
            (- (var-get dao-treasury) (get funding-required proposal))
        )

        (map-set property-ownership proposal-id {
            total-shares: total-voting-power,
            purchase-price: (get funding-required proposal),
            current-value: (get funding-required proposal),
            rental-income: u0,
            property-address: (get property-address proposal),
            acquired-at: stacks-block-height,
        })

        (ok true)
    )
)

(define-public (distribute-property-shares (property-id uint))
    (let (
            (property (unwrap! (map-get? property-ownership property-id)
                err-proposal-not-found
            ))
            (total-shares (get total-shares property))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)

        (ok (distribute-shares-to-members property-id total-shares))
    )
)

(define-private (distribute-shares-to-members
        (property-id uint)
        (total-shares uint)
    )
    (let ((members-list (get-all-members)))
        (fold distribute-individual-shares members-list true)
    )
)

(define-private (distribute-individual-shares
        (member principal)
        (acc bool)
    )
    (let (
            (member-data (default-to {
                contribution: u0,
                voting-power: u0,
                joined-at: u0,
                votes-cast: u0,
                proposals-created: u0,
                reputation-score: u0,
                last-activity: u0,
            }
                (map-get? members member)
            ))
            (voting-power (get voting-power member-data))
            (property-id u1)
        )
        (map-set member-property-shares {
            member: member,
            property-id: property-id,
        }
            voting-power
        )
        acc
    )
)

(define-public (record-rental-income
        (property-id uint)
        (income uint)
    )
    (let ((property (unwrap! (map-get? property-ownership property-id) err-proposal-not-found)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)

        (map-set property-ownership property-id
            (merge property { rental-income: (+ (get rental-income property) income) })
        )

        (var-set dividend-pool (+ (var-get dividend-pool) income))

        (ok true)
    )
)

(define-public (update-property-value
        (property-id uint)
        (new-value uint)
    )
    (let ((property (unwrap! (map-get? property-ownership property-id) err-proposal-not-found)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> new-value u0) err-invalid-amount)

        (map-set property-ownership property-id
            (merge property { current-value: new-value })
        )

        (ok true)
    )
)

(define-public (withdraw-member-share (amount uint))
    (let (
            (caller tx-sender)
            (member-data (unwrap! (map-get? members caller) err-not-member))
            (max-withdrawal (calculate-member-max-withdrawal caller))
        )
        (asserts! (<= amount max-withdrawal) err-insufficient-funds)
        (asserts! (> amount u0) err-invalid-amount)

        (try! (as-contract (stx-transfer? amount tx-sender caller)))

        (map-set members caller
            (merge member-data {
                contribution: (- (get contribution member-data) amount),
                voting-power: (/ (- (get contribution member-data) amount) u1000000),
                last-activity: stacks-block-height,
            })
        )

        (var-set dao-treasury (- (var-get dao-treasury) amount))

        (ok true)
    )
)

(define-read-only (get-member (member principal))
    (map-get? members member)
)

(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (get-member-vote
        (proposal-id uint)
        (member principal)
    )
    (map-get? proposal-votes {
        proposal-id: proposal-id,
        voter: member,
    })
)

(define-read-only (get-property (property-id uint))
    (map-get? property-ownership property-id)
)

(define-read-only (get-member-property-shares
        (member principal)
        (property-id uint)
    )
    (default-to u0
        (map-get? member-property-shares {
            member: member,
            property-id: property-id,
        })
    )
)

(define-read-only (get-dao-stats)
    {
        total-members: (var-get total-members),
        dao-treasury: (var-get dao-treasury),
        minimum-contribution: (var-get minimum-contribution),
        voting-period: (var-get voting-period),
        next-proposal-id: (var-get next-proposal-id),
    }
)

(define-read-only (get-total-voting-power)
    (fold + (map get-member-voting-power (get-all-members)) u0)
)

(define-read-only (get-member-voting-power (member principal))
    (let ((member-data (map-get? members member)))
        (if (is-some member-data)
            (get voting-power (unwrap-panic member-data))
            u0
        )
    )
)

(define-read-only (get-all-members)
    (list tx-sender)
)

(define-read-only (calculate-member-max-withdrawal (member principal))
    (let (
            (member-data-opt (map-get? members member))
            (total-treasury (var-get dao-treasury))
            (total-contributions (get-total-contributions))
        )
        (if (is-some member-data-opt)
            (let (
                    (member-data (unwrap-panic member-data-opt))
                    (member-contribution (get contribution member-data))
                )
                (if (> total-contributions u0)
                    (/ (* total-treasury member-contribution) total-contributions)
                    u0
                )
            )
            u0
        )
    )
)

(define-read-only (get-total-contributions)
    (fold + (map get-member-contribution (get-all-members)) u0)
)

(define-read-only (get-member-contribution (member principal))
    (let ((member-data (map-get? members member)))
        (if (is-some member-data)
            (get contribution (unwrap-panic member-data))
            u0
        )
    )
)

(define-public (set-minimum-contribution (new-minimum uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set minimum-contribution new-minimum)
        (ok true)
    )
)

(define-public (set-voting-period (new-period uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set voting-period new-period)
        (ok true)
    )
)

(define-public (distribute-dividends)
    (let (
            (pool-amount (var-get dividend-pool))
            (total-voting-power (get-total-voting-power))
            (current-round (var-get dividend-round))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> pool-amount u0) err-no-dividends)
        (asserts! (> total-voting-power u0) err-insufficient-funds)

        (var-set dividend-round (+ current-round u1))
        (var-set dividend-pool u0)

        (ok current-round)
    )
)

(define-public (claim-dividend)
    (let (
            (caller tx-sender)
            (member-data (unwrap! (map-get? members caller) err-not-member))
            (current-round (var-get dividend-round))
            (member-voting-power (get voting-power member-data))
            (total-voting-power (get-total-voting-power))
            (last-dividend-pool (get-last-dividend-amount))
        )
        (asserts! (> current-round u0) err-no-dividends)
        (asserts! (> member-voting-power u0) err-insufficient-funds)
        (asserts!
            (is-none (map-get? dividend-claims {
                member: caller,
                round: (- current-round u1),
            }))
            err-dividend-already-claimed
        )

        (let ((dividend-amount (/ (* last-dividend-pool member-voting-power) total-voting-power)))
            (asserts! (> dividend-amount u0) err-no-dividends)

            (map-set dividend-claims {
                member: caller,
                round: (- current-round u1),
            }
                true
            )

            (try! (as-contract (stx-transfer? dividend-amount tx-sender caller)))

            (ok dividend-amount)
        )
    )
)

(define-read-only (get-dividend-info)
    {
        dividend-pool: (var-get dividend-pool),
        dividend-round: (var-get dividend-round),
        total-voting-power: (get-total-voting-power),
    }
)

(define-read-only (get-member-dividend-amount (member principal))
    (let (
            (member-data (map-get? members member))
            (pool-amount (var-get dividend-pool))
            (total-voting-power (get-total-voting-power))
        )
        (if (and (is-some member-data) (> total-voting-power u0))
            (let ((member-voting-power (get voting-power (unwrap-panic member-data))))
                (/ (* pool-amount member-voting-power) total-voting-power)
            )
            u0
        )
    )
)

(define-read-only (has-claimed-dividend
        (member principal)
        (round uint)
    )
    (default-to false
        (map-get? dividend-claims {
            member: member,
            round: round,
        })
    )
)

(define-read-only (get-last-dividend-amount)
    (let ((total-properties (- (var-get next-proposal-id) u1)))
        (if (> total-properties u0)
            (fold + (map get-property-rental-income (list u1 u2 u3 u4 u5)) u0)
            u0
        )
    )
)

(define-read-only (get-property-rental-income (property-id uint))
    (let ((property (map-get? property-ownership property-id)))
        (if (is-some property)
            (get rental-income (unwrap-panic property))
            u0
        )
    )
)

(define-read-only (get-member-reputation (member principal))
    (let ((member-data (map-get? members member)))
        (if (is-some member-data)
            (get reputation-score (unwrap-panic member-data))
            u0
        )
    )
)

(define-read-only (calculate-reputation-score (member principal))
    (let ((member-data (map-get? members member)))
        (if (is-some member-data)
            (let (
                    (data (unwrap-panic member-data))
                    (base-score (get reputation-score data))
                    (activity-days (/ (- stacks-block-height (get last-activity data)) u144))
                    (decay-penalty (if (> activity-days u30)
                        (* activity-days u2)
                        u0
                    ))
                )
                (if (> base-score decay-penalty)
                    (- base-score decay-penalty)
                    u0
                )
            )
            u0
        )
    )
)

(define-read-only (get-reputation-leaderboard)
    {
        top-contributors: (get-top-members-by-reputation),
        average-reputation: (get-average-reputation),
        total-active-members: (get-active-members-count),
    }
)

(define-read-only (get-top-members-by-reputation)
    (map get-member-reputation-summary (get-all-members))
)

(define-read-only (get-member-reputation-summary (member principal))
    (let ((member-data (map-get? members member)))
        (if (is-some member-data)
            (let ((data (unwrap-panic member-data)))
                {
                    member: member,
                    reputation: (get reputation-score data),
                    votes-cast: (get votes-cast data),
                    proposals-created: (get proposals-created data),
                    contribution: (get contribution data),
                    activity-level: (calculate-activity-level member),
                }
            )
            {
                member: member,
                reputation: u0,
                votes-cast: u0,
                proposals-created: u0,
                contribution: u0,
                activity-level: "inactive",
            }
        )
    )
)

(define-read-only (calculate-activity-level (member principal))
    (let ((member-data (map-get? members member)))
        (if (is-some member-data)
            (let (
                    (data (unwrap-panic member-data))
                    (days-since-activity (/ (- stacks-block-height (get last-activity data)) u144))
                )
                (if (<= days-since-activity u7)
                    "highly-active"
                    (if (<= days-since-activity u30)
                        "active"
                        "inactive"
                    )
                )
            )
            "inactive"
        )
    )
)

(define-read-only (get-average-reputation)
    (let ((all-members (get-all-members)))
        (if (> (len all-members) u0)
            (/ (fold + (map get-member-reputation all-members) u0)
                (len all-members)
            )
            u0
        )
    )
)

(define-read-only (get-active-members-count)
    (len (filter is-member-active (get-all-members)))
)

(define-read-only (is-member-active (member principal))
    (let ((member-data (map-get? members member)))
        (if (is-some member-data)
            (let (
                    (data (unwrap-panic member-data))
                    (days-inactive (/ (- stacks-block-height (get last-activity data)) u144))
                )
                (<= days-inactive u30)
            )
            false
        )
    )
)

(define-public (reward-exceptional-contribution
        (member principal)
        (bonus-points uint)
    )
    (let ((member-data (unwrap! (map-get? members member) err-not-member)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= bonus-points u100) err-invalid-amount)

        (map-set members member
            (merge member-data {
                reputation-score: (+ (get reputation-score member-data) bonus-points),
                last-activity: stacks-block-height,
            })
        )

        (ok true)
    )
)
