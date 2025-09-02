;; Stacktoshi - The Lazy Bitcoiner's Best Friend
;; Automated accumulation vault for disciplined Bitcoin/STX positions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-vault-not-found (err u301))
(define-constant err-vault-exists (err u302))
(define-constant err-insufficient-balance (err u303))
(define-constant err-invalid-amount (err u304))
(define-constant err-invalid-frequency (err u305))
(define-constant err-vault-locked (err u306))
(define-constant err-vault-paused (err u307))
(define-constant err-not-vault-owner (err u308))
(define-constant err-execution-too-soon (err u309))
(define-constant err-target-reached (err u310))
(define-constant err-invalid-parameters (err u311))
(define-constant err-emergency-only (err u312))
(define-constant err-achievement-exists (err u313))
(define-constant err-achievement-not-earned (err u314))
(define-constant err-strategy-not-found (err u315))
(define-constant err-diamond-hands-active (err u316))

;; Vault parameters
(define-constant min-deposit u1000000) ;; 1 STX minimum
(define-constant max-vaults-per-user u10)
(define-constant min-frequency-blocks u144) ;; ~1 day minimum
(define-constant max-frequency-blocks u40320) ;; ~28 days maximum
(define-constant protocol-fee-basis u50) ;; 0.5% fee
(define-constant emergency-withdrawal-penalty u500) ;; 5% penalty
(define-constant blocks-per-day u144)
(define-constant achievement-bonus-basis u100) ;; 1% bonus for achievements

;; Data Variables
(define-data-var next-vault-id uint u0)
(define-data-var total-vaults-created uint u0)
(define-data-var total-stx-accumulated uint u0)
(define-data-var total-executions uint u0)
(define-data-var protocol-fees-collected uint u0)
(define-data-var emergency-mode bool false)
(define-data-var global-pause bool false)

;; Data Maps
(define-map vaults
    uint
    {
        owner: principal,
        name: (string-ascii 50),
        target-amount: uint,
        frequency-blocks: uint,
        amount-per-execution: uint,
        total-deposited: uint,
        total-accumulated: uint,
        executions-count: uint,
        last-execution-block: uint,
        next-execution-block: uint,
        created-block: uint,
        status: (string-ascii 20),
        strategy: (string-ascii 20),
        diamond-hands-until: (optional uint),
        panic-used: bool,
        achievement-points: uint,
    }
)

(define-map user-vaults
    principal
    (list 10 uint)
)

(define-map vault-deposits
    {
        vault-id: uint,
        deposit-id: uint,
    }
    {
        amount: uint,
        block-height: uint,
        executed: bool,
    }
)

(define-map dca-strategies
    (string-ascii 20)
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        min-amount: uint,
        execution-fee: uint,
        bonus-rate: uint,
    }
)

(define-map user-achievements
    principal
    {
        first-vault: bool,
        consistent-saver: bool,
        whale-accumulated: bool,
        diamond-hands: bool,
        year-streak: bool,
        panic-survivor: bool,
        strategy-master: bool,
        total-points: uint,
        badges: (list 20 (string-ascii 30)),
    }
)

(define-map achievement-definitions
    (string-ascii 30)
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        points-reward: uint,
        stx-bonus: uint,
        requirement-type: (string-ascii 30),
        requirement-value: uint,
    }
)

(define-map vault-milestones
    {
        vault-id: uint,
        milestone-type: (string-ascii 30),
    }
    {
        reached: bool,
        reached-at-block: uint,
        amount-at-milestone: uint,
        bonus-earned: uint,
    }
)

(define-map user-statistics
    principal
    {
        total-vaults-created: uint,
        total-deposited: uint,
        total-accumulated: uint,
        total-withdrawn: uint,
        longest-streak-blocks: uint,
        current-streak-blocks: uint,
        favorite-strategy: (string-ascii 20),
        achievement-bonuses-earned: uint,
        panic-withdrawals: uint,
        diamond-hands-activations: uint,
    }
)

;; Read-only functions

(define-read-only (get-vault-details (vault-id uint))
    (map-get? vaults vault-id)
)

(define-read-only (get-user-vaults (user principal))
    (default-to (list) (map-get? user-vaults user))
)

(define-read-only (get-user-statistics (user principal))
    (default-to {
        total-vaults-created: u0,
        total-deposited: u0,
        total-accumulated: u0,
        total-withdrawn: u0,
        longest-streak-blocks: u0,
        current-streak-blocks: u0,
        favorite-strategy: "basic",
        achievement-bonuses-earned: u0,
        panic-withdrawals: u0,
        diamond-hands-activations: u0,
    }
        (map-get? user-statistics user)
    )
)

(define-read-only (get-user-achievements (user principal))
    (default-to {
        first-vault: false,
        consistent-saver: false,
        whale-accumulated: false,
        diamond-hands: false,
        year-streak: false,
        panic-survivor: false,
        strategy-master: false,
        total-points: u0,
        badges: (list),
    }
        (map-get? user-achievements user)
    )
)

(define-read-only (calculate-next-execution (vault-id uint))
    (match (map-get? vaults vault-id)
        vault (ok (get next-execution-block vault))
        (err err-vault-not-found)
    )
)

(define-read-only (is-execution-ready (vault-id uint))
    (match (map-get? vaults vault-id)
        vault (and
            (>= stacks-block-height (get next-execution-block vault))
            (is-eq (get status vault) "active")
        )
        false
    )
)

(define-read-only (calculate-accumulated-value (vault-id uint))
    (match (map-get? vaults vault-id)
        vault (let (
                (base-amount (get total-accumulated vault))
                (achievement-bonus (/ (* base-amount (get achievement-points vault)) u10000))
            )
            (ok (+ base-amount achievement-bonus))
        )
        (err err-vault-not-found)
    )
)

(define-read-only (get-strategy-info (strategy-name (string-ascii 20)))
    (map-get? dca-strategies strategy-name)
)

(define-read-only (calculate-withdrawal-amount (vault-id uint))
    (match (map-get? vaults vault-id)
        vault (let (
                (base-amount (get total-accumulated vault))
                (is-emergency (var-get emergency-mode))
                (penalty (if is-emergency
                    (/ (* base-amount emergency-withdrawal-penalty) u10000)
                    u0
                ))
            )
            (ok {
                gross-amount: base-amount,
                penalty: penalty,
                net-amount: (- base-amount penalty),
            })
        )
        (err err-vault-not-found)
    )
)

(define-read-only (get-achievement-info (achievement-id (string-ascii 30)))
    (map-get? achievement-definitions achievement-id)
)

(define-read-only (check-milestone-reached
        (vault-id uint)
        (milestone-type (string-ascii 30))
    )
    (map-get? vault-milestones {
        vault-id: vault-id,
        milestone-type: milestone-type,
    })
)

;; Public functions

(define-public (create-vault
        (name (string-ascii 50))
        (target-amount uint)
        (frequency-blocks uint)
        (amount-per-execution uint)
        (strategy (string-ascii 20))
    )
    (let (
            (vault-id (var-get next-vault-id))
            (owner tx-sender)
            (user-vault-list (get-user-vaults owner))
        )
        ;; Validations
        (asserts! (not (var-get global-pause)) err-invalid-parameters)
        (asserts! (< (len user-vault-list) max-vaults-per-user)
            err-invalid-parameters
        )
        (asserts! (>= amount-per-execution min-deposit) err-invalid-amount)
        (asserts!
            (and
                (>= frequency-blocks min-frequency-blocks)
                (<= frequency-blocks max-frequency-blocks)
            )
            err-invalid-frequency
        )
        (asserts! (is-some (map-get? dca-strategies strategy))
            err-strategy-not-found
        )

        ;; Create vault
        (map-set vaults vault-id {
            owner: owner,
            name: name,
            target-amount: target-amount,
            frequency-blocks: frequency-blocks,
            amount-per-execution: amount-per-execution,
            total-deposited: u0,
            total-accumulated: u0,
            executions-count: u0,
            last-execution-block: stacks-block-height,
            next-execution-block: (+ stacks-block-height frequency-blocks),
            created-block: stacks-block-height,
            status: "active",
            strategy: strategy,
            diamond-hands-until: none,
            panic-used: false,
            achievement-points: u0,
        })

        ;; Add to user's vault list
        (add-vault-to-user owner vault-id)

        ;; Update statistics
        (update-user-vault-created owner)

        ;; Check for first vault achievement
        (if (is-eq (len user-vault-list) u0)
            (award-achievement owner "first-vault")
            false
        )

        ;; Update global variables
        (var-set next-vault-id (+ vault-id u1))
        (var-set total-vaults-created (+ (var-get total-vaults-created) u1))

        (ok vault-id)
    )
)

(define-public (deposit-to-vault
        (vault-id uint)
        (amount uint)
    )
    (let (
            (vault (unwrap! (map-get? vaults vault-id) err-vault-not-found))
            (depositor tx-sender)
        )
        ;; Validations
        (asserts! (is-eq depositor (get owner vault)) err-not-vault-owner)
        (asserts! (is-eq (get status vault) "active") err-vault-paused)
        (asserts! (>= amount min-deposit) err-invalid-amount)

        ;; Transfer STX to contract
        (try! (stx-transfer? amount depositor (as-contract tx-sender)))

        ;; Update vault
        (map-set vaults vault-id
            (merge vault { total-deposited: (+ (get total-deposited vault) amount) })
        )

        ;; Record deposit
        (map-set vault-deposits {
            vault-id: vault-id,
            deposit-id: (get executions-count vault),
        } {
            amount: amount,
            block-height: stacks-block-height,
            executed: false,
        })

        ;; Update user statistics
        (update-user-deposit-stats depositor amount)

        ;; Check for whale achievement
        (if (>= (+ (get total-deposited vault) amount) u100000000000) ;; 100k STX
            (award-achievement depositor "whale")
            false
        )

        (ok true)
    )
)

(define-public (execute-dca (vault-id uint))
    (let ((vault (unwrap! (map-get? vaults vault-id) err-vault-not-found)))
        ;; Validations
        (asserts! (is-eq (get status vault) "active") err-vault-paused)
        (asserts! (>= stacks-block-height (get next-execution-block vault))
            err-execution-too-soon
        )
        (asserts! (< (get total-accumulated vault) (get target-amount vault))
            err-target-reached
        )

        ;; Check vault has sufficient balance
        (let (
                (execution-amount (get amount-per-execution vault))
                (available-balance (- (get total-deposited vault) (get total-accumulated vault)))
            )
            (asserts! (>= available-balance execution-amount)
                err-insufficient-balance
            )

            ;; Calculate fees
            (let (
                    (protocol-fee (/ (* execution-amount protocol-fee-basis) u10000))
                    (net-amount (- execution-amount protocol-fee))
                )
                ;; Update vault
                (map-set vaults vault-id
                    (merge vault {
                        total-accumulated: (+ (get total-accumulated vault) net-amount),
                        executions-count: (+ (get executions-count vault) u1),
                        last-execution-block: stacks-block-height,
                        next-execution-block: (+ stacks-block-height (get frequency-blocks vault)),
                    })
                )

                ;; Collect protocol fee
                (var-set protocol-fees-collected
                    (+ (var-get protocol-fees-collected) protocol-fee)
                )

                ;; Update global stats
                (var-set total-stx-accumulated
                    (+ (var-get total-stx-accumulated) net-amount)
                )
                (var-set total-executions (+ (var-get total-executions) u1))

                ;; Update user statistics
                (update-user-execution-stats (get owner vault) net-amount)

                ;; Check for milestones
                (check-and-award-milestones vault-id)

                ;; Check if target reached
                (if (>= (+ (get total-accumulated vault) net-amount)
                        (get target-amount vault)
                    )
                    (begin
                        (complete-vault vault-id)
                        (ok true)
                    )
                    (ok true)
                )
            )
        )
    )
)

(define-public (withdraw-from-vault
        (vault-id uint)
        (amount uint)
    )
    (let (
            (vault (unwrap! (map-get? vaults vault-id) err-vault-not-found))
            (owner tx-sender)
        )
        ;; Validations
        (asserts! (is-eq owner (get owner vault)) err-not-vault-owner)
        (asserts! (<= amount (get total-accumulated vault))
            err-insufficient-balance
        )

        ;; Check diamond hands lock
        (match (get diamond-hands-until vault)
            lock-until (asserts! (> stacks-block-height lock-until) err-diamond-hands-active)
            true
        )

        ;; Transfer STX to owner
        (try! (as-contract (stx-transfer? amount tx-sender owner)))

        ;; Update vault
        (map-set vaults vault-id
            (merge vault { total-accumulated: (- (get total-accumulated vault) amount) })
        )

        ;; Update user statistics
        (update-user-withdrawal-stats owner amount)

        (ok true)
    )
)

(define-public (activate-diamond-hands
        (vault-id uint)
        (lock-blocks uint)
    )
    (let (
            (vault (unwrap! (map-get? vaults vault-id) err-vault-not-found))
            (owner tx-sender)
        )
        ;; Validations
        (asserts! (is-eq owner (get owner vault)) err-not-vault-owner)
        (asserts! (is-none (get diamond-hands-until vault))
            err-diamond-hands-active
        )
        (asserts! (>= lock-blocks (* blocks-per-day u30)) err-invalid-parameters)
        ;; Min 30 days

        ;; Activate diamond hands
        (map-set vaults vault-id
            (merge vault {
                diamond-hands-until: (some (+ stacks-block-height lock-blocks)),
                achievement-points: (+ (get achievement-points vault) u500), ;; Bonus points
            })
        )

        ;; Award achievement
        (award-achievement owner "diamond-hands")

        ;; Update statistics
        (let ((stats (get-user-statistics owner)))
            (map-set user-statistics owner
                (merge stats { diamond-hands-activations: (+ (get diamond-hands-activations stats) u1) })
            )
        )

        (ok true)
    )
)

(define-public (panic-withdraw (vault-id uint))
    (let (
            (vault (unwrap! (map-get? vaults vault-id) err-vault-not-found))
            (owner tx-sender)
        )
        ;; Validations
        (asserts! (is-eq owner (get owner vault)) err-not-vault-owner)
        (asserts! (not (get panic-used vault)) err-emergency-only)

        ;; Calculate withdrawal with penalty
        (let (
                (total-balance (+ (get total-accumulated vault)
                    (- (get total-deposited vault) (get total-accumulated vault))
                ))
                (penalty (/ (* total-balance emergency-withdrawal-penalty) u10000))
                (withdraw-amount (- total-balance penalty))
            )
            ;; Transfer funds
            (try! (as-contract (stx-transfer? withdraw-amount tx-sender owner)))

            ;; Collect penalty as protocol fee
            (var-set protocol-fees-collected
                (+ (var-get protocol-fees-collected) penalty)
            )

            ;; Update vault
            (map-set vaults vault-id
                (merge vault {
                    status: "closed",
                    panic-used: true,
                    total-accumulated: u0,
                    total-deposited: u0,
                })
            )

            ;; Update statistics
            (let ((stats (get-user-statistics owner)))
                (map-set user-statistics owner
                    (merge stats { panic-withdrawals: (+ (get panic-withdrawals stats) u1) })
                )
            )

            ;; Award survivor achievement if they create another vault later
            (award-achievement owner "panic-survivor")

            (ok withdraw-amount)
        )
    )
)

(define-public (pause-vault (vault-id uint))
    (let (
            (vault (unwrap! (map-get? vaults vault-id) err-vault-not-found))
            (owner tx-sender)
        )
        ;; Validations
        (asserts! (is-eq owner (get owner vault)) err-not-vault-owner)
        (asserts! (is-eq (get status vault) "active") err-invalid-parameters)

        ;; Pause vault
        (map-set vaults vault-id (merge vault { status: "paused" }))

        (ok true)
    )
)

(define-public (resume-vault (vault-id uint))
    (let (
            (vault (unwrap! (map-get? vaults vault-id) err-vault-not-found))
            (owner tx-sender)
        )
        ;; Validations
        (asserts! (is-eq owner (get owner vault)) err-not-vault-owner)
        (asserts! (is-eq (get status vault) "paused") err-invalid-parameters)

        ;; Resume vault
        (map-set vaults vault-id
            (merge vault {
                status: "active",
                next-execution-block: (+ stacks-block-height (get frequency-blocks vault)),
            })
        )

        (ok true)
    )
)

;; Private helper functions

(define-private (add-vault-to-user
        (user principal)
        (vault-id uint)
    )
    (let ((current-vaults (get-user-vaults user)))
        (match (as-max-len? (append current-vaults vault-id) u10)
            updated (map-set user-vaults user updated)
            false
        )
    )
)

(define-private (complete-vault (vault-id uint))
    (match (map-get? vaults vault-id)
        vault (begin
            (map-set vaults vault-id (merge vault { status: "completed" }))

            ;; Award completion achievement
            (award-achievement (get owner vault) "target-reached")

            true
        )
        false
    )
)

(define-private (award-achievement
        (user principal)
        (achievement-id (string-ascii 30))
    )
    (let ((current-achievements (get-user-achievements user)))
        ;; Simple achievement tracking
        (if (is-eq achievement-id "first-vault")
            (begin
                (map-set user-achievements user
                    (merge current-achievements {
                        first-vault: true,
                        total-points: (+ (get total-points current-achievements) u100),
                    })
                )
                true
            )
            (if (is-eq achievement-id "diamond-hands")
                (begin
                    (map-set user-achievements user
                        (merge current-achievements {
                            diamond-hands: true,
                            total-points: (+ (get total-points current-achievements) u500),
                        })
                    )
                    true
                )
                (if (is-eq achievement-id "whale")
                    (begin
                        (map-set user-achievements user
                            (merge current-achievements {
                                whale-accumulated: true,
                                total-points: (+ (get total-points current-achievements) u1000),
                            })
                        )
                        true
                    )
                    ;; Default: no-op
                    true
                )
            )
        )
    )
)

(define-private (check-and-award-milestones (vault-id uint))
    (match (map-get? vaults vault-id)
        vault (let ((accumulated (get total-accumulated vault)))
            ;; Check various milestones
            (if (and
                    (>= accumulated u10000000) ;; 10 STX
                    (is-none (map-get? vault-milestones {
                        vault-id: vault-id,
                        milestone-type: "10-stx",
                    }))
                )
                (begin
                    (map-set vault-milestones {
                        vault-id: vault-id,
                        milestone-type: "10-stx",
                    } {
                        reached: true,
                        reached-at-block: stacks-block-height,
                        amount-at-milestone: accumulated,
                        bonus-earned: u100000, ;; 0.1 STX bonus
                    })
                    true
                )
                false
            )

            (if (and
                    (>= accumulated u100000000) ;; 100 STX
                    (is-none (map-get? vault-milestones {
                        vault-id: vault-id,
                        milestone-type: "100-stx",
                    }))
                )
                (begin
                    (map-set vault-milestones {
                        vault-id: vault-id,
                        milestone-type: "100-stx",
                    } {
                        reached: true,
                        reached-at-block: stacks-block-height,
                        amount-at-milestone: accumulated,
                        bonus-earned: u1000000, ;; 1 STX bonus
                    })
                    true
                )
                false
            )

            true
        )
        false
    )
)

(define-private (update-user-vault-created (user principal))
    (let ((stats (get-user-statistics user)))
        (map-set user-statistics user
            (merge stats { total-vaults-created: (+ (get total-vaults-created stats) u1) })
        )
    )
)

(define-private (update-user-deposit-stats
        (user principal)
        (amount uint)
    )
    (let ((stats (get-user-statistics user)))
        (map-set user-statistics user
            (merge stats { total-deposited: (+ (get total-deposited stats) amount) })
        )
    )
)

(define-private (update-user-execution-stats
        (user principal)
        (amount uint)
    )
    (let ((stats (get-user-statistics user)))
        (map-set user-statistics user
            (merge stats {
                total-accumulated: (+ (get total-accumulated stats) amount),
                current-streak-blocks: (+ (get current-streak-blocks stats) u1),
            })
        )
    )
)

(define-private (update-user-withdrawal-stats
        (user principal)
        (amount uint)
    )
    (let ((stats (get-user-statistics user)))
        (map-set user-statistics user
            (merge stats { total-withdrawn: (+ (get total-withdrawn stats) amount) })
        )
    )
)

;; Admin functions

(define-public (initialize-strategies)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)

        ;; Initialize default strategies
        (map-set dca-strategies "basic" {
            name: "Basic DCA",
            description: "Simple dollar-cost averaging",
            min-amount: u1000000,
            execution-fee: u10000,
            bonus-rate: u0,
        })

        (map-set dca-strategies "aggressive" {
            name: "Aggressive Accumulation",
            description: "Higher frequency, larger amounts",
            min-amount: u10000000,
            execution-fee: u50000,
            bonus-rate: u100,
        })

        (map-set dca-strategies "conservative" {
            name: "Conservative Saver",
            description: "Slow and steady accumulation",
            min-amount: u500000,
            execution-fee: u5000,
            bonus-rate: u50,
        })

        (ok true)
    )
)

(define-public (add-strategy
        (strategy-id (string-ascii 20))
        (name (string-ascii 50))
        (description (string-ascii 200))
        (min-amount uint)
        (execution-fee uint)
        (bonus-rate uint)
    )
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)

        (map-set dca-strategies strategy-id {
            name: name,
            description: description,
            min-amount: min-amount,
            execution-fee: execution-fee,
            bonus-rate: bonus-rate,
        })

        (ok true)
    )
)

(define-public (toggle-global-pause)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set global-pause (not (var-get global-pause)))
        (ok (var-get global-pause))
    )
)

(define-public (toggle-emergency-mode)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set emergency-mode (not (var-get emergency-mode)))
        (ok (var-get emergency-mode))
    )
)

(define-public (withdraw-protocol-fees (amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= amount (var-get protocol-fees-collected))
            err-insufficient-balance
        )

        (try! (as-contract (stx-transfer? amount tx-sender contract-owner)))
        (var-set protocol-fees-collected
            (- (var-get protocol-fees-collected) amount)
        )
        (ok true)
    )
)

;; Initialize contract
(begin
    (var-set next-vault-id u1)
    (unwrap-panic (initialize-strategies))
)
