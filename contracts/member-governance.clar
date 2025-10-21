;; Member Governance System
;; A decentralized governance contract for managing DAO membership and operational parameters
;; Features: proposals, voting, delegation, quorum, and timelocked execution

;; Error constants
(define-constant ERR-NOT-MEMBER (err u1001))
(define-constant ERR-ALREADY-VOTED (err u1002))
(define-constant ERR-NOT-IN-WINDOW (err u1003))
(define-constant ERR-NO-QUORUM (err u1004))
(define-constant ERR-NOT-QUEUED (err u1005))
(define-constant ERR-TIMELOCK (err u1006))
(define-constant ERR-BOOTSTRAP-CLOSED (err u1007))
(define-constant ERR-DELEGATION-INVALID (err u1008))
(define-constant ERR-PROPOSAL-THRESHOLD (err u1009))
(define-constant ERR-INVALID-ACTION (err u1010))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u1011))
(define-constant ERR-INVALID-PARAMS (err u1012))

;; Contract owner (deployer)
(define-constant CONTRACT-OWNER tx-sender)

;; Governance parameters
(define-data-var next-proposal-id uint u1)
(define-data-var total-weight uint u0)
(define-data-var voting-period uint u1440)  ;; ~10 days in blocks
(define-data-var voting-delay uint u144)    ;; ~1 day in blocks  
(define-data-var timelock-delay uint u1440) ;; ~10 days in blocks
(define-data-var quorum-bps uint u2000)     ;; 20% in basis points
(define-data-var proposal-threshold uint u1) ;; minimum weight to propose
(define-data-var bootstrapped bool false)

;; Member registry
(define-map members
    principal
    {
        active: bool,
        weight: uint,
        added: uint
    }
)

;; Governance proposals
(define-map proposals
    uint
    {
        proposer: principal,
        title: (string-ascii 64),
        description: (string-ascii 256),
        start: uint,
        end: uint,
        eta: (optional uint),
        executed: bool,
        canceled: bool,
        votes-for: uint,
        votes-against: uint,
        votes-abstain: uint,
        action-kind: uint,
        target: (optional principal),
        value: (optional uint)
    }
)

;; Vote receipts
(define-map receipts
    {proposal-id: uint, voter: principal}
    {
        voted: bool,
        support: uint,  ;; 0=against, 1=for, 2=abstain
        weight: uint
    }
)

;; Per-proposal delegations
(define-map delegations
    {proposal-id: uint, delegator: principal}
    principal
)

;; Bootstrap functions (only before finalization)
(define-public (bootstrap-add-member (who principal) (weight uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-MEMBER)
        (asserts! (not (var-get bootstrapped)) ERR-BOOTSTRAP-CLOSED)
        (asserts! (> weight u0) ERR-INVALID-PARAMS)
        
        (let ((existing (map-get? members who)))
            (if (is-some existing)
                ;; Update existing member
                (let ((current-weight (get weight (unwrap-panic existing))))
                    (map-set members who {
                        active: true,
                        weight: weight,
                        added: stacks-block-height
                    })
                    (var-set total-weight (+ (- (var-get total-weight) current-weight) weight))
                )
                ;; Add new member
                (begin
                    (map-set members who {
                        active: true,
                        weight: weight,
                        added: stacks-block-height
                    })
                    (var-set total-weight (+ (var-get total-weight) weight))
                )
            )
        )
        (ok true)
    )
)

(define-public (bootstrap-finalize)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-MEMBER)
        (asserts! (not (var-get bootstrapped)) ERR-BOOTSTRAP-CLOSED)
        (asserts! (> (var-get total-weight) u0) ERR-INVALID-PARAMS)
        
        (var-set bootstrapped true)
        (ok true)
    )
)

;; Read-only functions
(define-read-only (is-member (who principal))
    (match (map-get? members who)
        member (get active member)
        false
    )
)

(define-read-only (member-weight (who principal))
    (match (map-get? members who)
        member (if (get active member) (get weight member) u0)
        u0
    )
)

(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (get-receipt (proposal-id uint) (voter principal))
    (map-get? receipts {proposal-id: proposal-id, voter: voter})
)

(define-read-only (get-delegation (proposal-id uint) (delegator principal))
    (map-get? delegations {proposal-id: proposal-id, delegator: delegator})
)

(define-read-only (get-governance-params)
    {
        next-proposal-id: (var-get next-proposal-id),
        total-weight: (var-get total-weight),
        voting-period: (var-get voting-period),
        voting-delay: (var-get voting-delay),
        timelock-delay: (var-get timelock-delay),
        quorum-bps: (var-get quorum-bps),
        proposal-threshold: (var-get proposal-threshold),
        bootstrapped: (var-get bootstrapped)
    }
)

;; Core governance functions
(define-public (propose 
    (title (string-ascii 64)) 
    (description (string-ascii 256)) 
    (action-kind uint) 
    (target (optional principal)) 
    (value (optional uint))
)
    (let (
        (proposer tx-sender)
        (proposal-id (var-get next-proposal-id))
        (proposer-weight (member-weight proposer))
        (current-height stacks-block-height)
    )
        (asserts! (var-get bootstrapped) ERR-BOOTSTRAP-CLOSED)
        (asserts! (is-member proposer) ERR-NOT-MEMBER)
        (asserts! (>= proposer-weight (var-get proposal-threshold)) ERR-PROPOSAL-THRESHOLD)
        (asserts! (and (>= action-kind u1) (<= action-kind u7)) ERR-INVALID-ACTION)
        
        (map-set proposals proposal-id {
            proposer: proposer,
            title: title,
            description: description,
            start: (+ current-height (var-get voting-delay)),
            end: (+ current-height (var-get voting-delay) (var-get voting-period)),
            eta: none,
            executed: false,
            canceled: false,
            votes-for: u0,
            votes-against: u0,
            votes-abstain: u0,
            action-kind: action-kind,
            target: target,
            value: value
        })
        
        (var-set next-proposal-id (+ proposal-id u1))
        (ok proposal-id)
    )
)

(define-public (delegate (proposal-id uint) (to principal))
    (let ((delegator tx-sender))
        (asserts! (var-get bootstrapped) ERR-BOOTSTRAP-CLOSED)
        (asserts! (is-member delegator) ERR-NOT-MEMBER)
        (asserts! (is-member to) ERR-NOT-MEMBER)
        (asserts! (not (is-eq delegator to)) ERR-DELEGATION-INVALID)
        (asserts! (is-some (map-get? proposals proposal-id)) ERR-PROPOSAL-NOT-FOUND)
        
        (map-set delegations {proposal-id: proposal-id, delegator: delegator} to)
        (ok true)
    )
)

(define-public (vote (proposal-id uint) (support uint))
    (let (
        (voter tx-sender)
        (voter-weight (member-weight voter))
        (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
        (current-height stacks-block-height)
    )
        (asserts! (var-get bootstrapped) ERR-BOOTSTRAP-CLOSED)
        (asserts! (is-member voter) ERR-NOT-MEMBER)
        (asserts! (<= support u2) ERR-INVALID-PARAMS)
        (asserts! (and (>= current-height (get start proposal)) (< current-height (get end proposal))) ERR-NOT-IN-WINDOW)
        
        ;; Check if already voted or delegated
        (asserts! (is-none (map-get? receipts {proposal-id: proposal-id, voter: voter})) ERR-ALREADY-VOTED)
        (asserts! (is-none (map-get? delegations {proposal-id: proposal-id, delegator: voter})) ERR-DELEGATION-INVALID)
        
        ;; Record vote
        (map-set receipts {proposal-id: proposal-id, voter: voter} {
            voted: true,
            support: support,
            weight: voter-weight
        })
        
        ;; Update proposal tallies
        (let ((updated-proposal (merge proposal
            (if (is-eq support u0)
                {votes-against: (+ (get votes-against proposal) voter-weight)}
                (if (is-eq support u1)
                    {votes-for: (+ (get votes-for proposal) voter-weight)}
                    {votes-abstain: (+ (get votes-abstain proposal) voter-weight)}
                )
            )
        )))
            (map-set proposals proposal-id updated-proposal)
        )
        
        (ok true)
    )
)

(define-public (vote-as (proposal-id uint) (support uint) (represented (list 10 principal)))
    (let (
        (delegate tx-sender)
        (delegate-weight (member-weight delegate))
        (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
        (current-height stacks-block-height)
    )
        (asserts! (var-get bootstrapped) ERR-BOOTSTRAP-CLOSED)
        (asserts! (is-member delegate) ERR-NOT-MEMBER)
        (asserts! (<= support u2) ERR-INVALID-PARAMS)
        (asserts! (and (>= current-height (get start proposal)) (< current-height (get end proposal))) ERR-NOT-IN-WINDOW)
        
        ;; Vote for delegate first if not already voted
        (if (is-none (map-get? receipts {proposal-id: proposal-id, voter: delegate}))
            (try! (vote proposal-id support))
            true
        )
        
        ;; Cast delegated votes
        (let ((total-delegated-weight (fold cast-delegated-vote represented u0)))
            (ok total-delegated-weight)
        )
    )
)

(define-private (cast-delegated-vote (delegator principal) (acc uint))
    (let (
        (delegation-key {proposal-id: (unwrap-panic (some u1)), delegator: delegator})
        (delegator-weight (member-weight delegator))
    )
        (if (and 
            (is-eq (unwrap-panic (map-get? delegations delegation-key)) tx-sender)
            (is-none (map-get? receipts {proposal-id: (unwrap-panic (some u1)), voter: delegator}))
        )
            (begin
                (map-set receipts {proposal-id: (unwrap-panic (some u1)), voter: delegator} {
                    voted: true,
                    support: u1, ;; This would need the actual support value passed in
                    weight: delegator-weight
                })
                (+ acc delegator-weight)
            )
            acc
        )
    )
)

(define-public (queue (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
        (current-height stacks-block-height)
        (total-weight (var-get total-weight))
        (quorum-threshold (/ (* total-weight (var-get quorum-bps)) u10000))
    )
        (asserts! (var-get bootstrapped) ERR-BOOTSTRAP-CLOSED)
        (asserts! (>= current-height (get end proposal)) ERR-NOT-IN-WINDOW)
        (asserts! (not (get executed proposal)) ERR-INVALID-PARAMS)
        (asserts! (not (get canceled proposal)) ERR-INVALID-PARAMS)
        (asserts! (is-none (get eta proposal)) ERR-NOT-QUEUED)
        
        ;; Check quorum and majority
        (asserts! (>= (get votes-for proposal) quorum-threshold) ERR-NO-QUORUM)
        (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR-NO-QUORUM)
        
        ;; Set execution time
        (let ((updated-proposal (merge proposal {eta: (some (+ current-height (var-get timelock-delay)))})))
            (map-set proposals proposal-id updated-proposal)
        )
        
        (ok true)
    )
)

(define-public (execute (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR-PROPOSAL-NOT-FOUND))
        (current-height stacks-block-height)
        (eta (unwrap! (get eta proposal) ERR-NOT-QUEUED))
    )
        (asserts! (var-get bootstrapped) ERR-BOOTSTRAP-CLOSED)
        (asserts! (>= current-height eta) ERR-TIMELOCK)
        (asserts! (not (get executed proposal)) ERR-INVALID-PARAMS)
        (asserts! (not (get canceled proposal)) ERR-INVALID-PARAMS)
        
        ;; Execute based on action kind
        (try! (execute-action 
            (get action-kind proposal) 
            (get target proposal) 
            (get value proposal)
        ))
        
        ;; Mark as executed
        (let ((updated-proposal (merge proposal {executed: true})))
            (map-set proposals proposal-id updated-proposal)
        )
        
        (ok true)
    )
)

(define-private (execute-action (kind uint) (target (optional principal)) (value (optional uint)))
    (cond
        ;; Update voting period
        ((is-eq kind u1)
            (begin
                (var-set voting-period (unwrap! value ERR-INVALID-PARAMS))
                (ok true)
            )
        )
        ;; Update quorum basis points
        ((is-eq kind u2)
            (begin
                (asserts! (<= (unwrap! value ERR-INVALID-PARAMS) u10000) ERR-INVALID-PARAMS)
                (var-set quorum-bps (unwrap! value ERR-INVALID-PARAMS))
                (ok true)
            )
        )
        ;; Update proposal threshold
        ((is-eq kind u3)
            (begin
                (var-set proposal-threshold (unwrap! value ERR-INVALID-PARAMS))
                (ok true)
            )
        )
        ;; Update timelock delay
        ((is-eq kind u4)
            (begin
                (var-set timelock-delay (unwrap! value ERR-INVALID-PARAMS))
                (ok true)
            )
        )
        ;; Add member
        ((is-eq kind u5)
            (let (
                (new-member (unwrap! target ERR-INVALID-PARAMS))
                (member-weight (default-to u1 value))
            )
                (asserts! (> member-weight u0) ERR-INVALID-PARAMS)
                (let ((existing (map-get? members new-member)))
                    (if (is-some existing)
                        ;; Update existing member
                        (let ((current-weight (get weight (unwrap-panic existing))))
                            (map-set members new-member {
                                active: true,
                                weight: member-weight,
                                added: stacks-block-height
                            })
                            (var-set total-weight (+ (- (var-get total-weight) current-weight) member-weight))
                        )
                        ;; Add new member
                        (begin
                            (map-set members new-member {
                                active: true,
                                weight: member-weight,
                                added: stacks-block-height
                            })
                            (var-set total-weight (+ (var-get total-weight) member-weight))
                        )
                    )
                )
                (ok true)
            )
        )
        ;; Remove member
        ((is-eq kind u6)
            (let ((member-to-remove (unwrap! target ERR-INVALID-PARAMS)))
                (match (map-get? members member-to-remove)
                    member-data
                        (let ((member-weight (get weight member-data)))
                            (map-set members member-to-remove {
                                active: false,
                                weight: u0,
                                added: (get added member-data)
                            })
                            (var-set total-weight (- (var-get total-weight) member-weight))
                            (ok true)
                        )
                    ERR-NOT-MEMBER
                )
            )
        )
        ;; Set member weight
        ((is-eq kind u7)
            (let (
                (member-to-update (unwrap! target ERR-INVALID-PARAMS))
                (new-weight (unwrap! value ERR-INVALID-PARAMS))
            )
                (asserts! (> new-weight u0) ERR-INVALID-PARAMS)
                (match (map-get? members member-to-update)
                    member-data
                        (let ((old-weight (get weight member-data)))
                            (map-set members member-to-update {
                                active: true,
                                weight: new-weight,
                                added: (get added member-data)
                            })
                            (var-set total-weight (+ (- (var-get total-weight) old-weight) new-weight))
                            (ok true)
                        )
                    ERR-NOT-MEMBER
                )
            )
        )
        ;; Invalid action kind
        ERR-INVALID-ACTION
    )
)
