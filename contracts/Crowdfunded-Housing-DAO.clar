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

(define-data-var next-proposal-id uint u1)
(define-data-var total-members uint u0)
(define-data-var dao-treasury uint u0)
(define-data-var minimum-contribution uint u1000000)
(define-data-var voting-period uint u1440)

(define-map members
    principal
    {
        contribution: uint,
        voting-power: uint,
        joined-at: uint,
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
        )
        (asserts! (is-some (map-get? members caller)) err-not-member)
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

        (var-set dao-treasury (+ (var-get dao-treasury) income))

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
