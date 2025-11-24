;; title: AtomSwap
;; version: 1.0.0
;; summary: High-security AMM pool with atomic swaps for BTC/STX exchange
;; description: A trustless exchange protocol leveraging atomic swaps for direct
;;              exchanges between native BTC and STX with liquidity pool support

;; traits
;;

;; token definitions
(define-fungible-token lp-token)

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-SWAP-NOT-FOUND (err u101))
(define-constant ERR-SWAP-EXPIRED (err u102))
(define-constant ERR-SWAP-NOT-EXPIRED (err u103))
(define-constant ERR-INVALID-PREIMAGE (err u104))
(define-constant ERR-SWAP-ALREADY-COMPLETED (err u105))
(define-constant ERR-INSUFFICIENT-BALANCE (err u106))
(define-constant ERR-INVALID-AMOUNT (err u107))
(define-constant ERR-POOL-EMPTY (err u108))
(define-constant ERR-SLIPPAGE-TOO-HIGH (err u109))
(define-constant ERR-ZERO-LIQUIDITY (err u110))
(define-constant ERR-TRANSFER-FAILED (err u111))

;; Swap timelock duration (in blocks) - approximately 24 hours
(define-constant SWAP-TIMELOCK u144)
;; Protocol fee in basis points (0.3%)
(define-constant PROTOCOL-FEE u30)
(define-constant FEE-DENOMINATOR u10000)

;; data vars
(define-data-var pool-stx-balance uint u0)
(define-data-var pool-btc-balance uint u0) ;; Represented as satoshis
(define-data-var total-lp-supply uint u0)
(define-data-var swap-nonce uint u0)
(define-data-var contract-paused bool false)
(define-data-var collected-fees uint u0)

;; data maps

;; Atomic swap storage
(define-map swaps
    { swap-id: uint }
    {
        initiator: principal,
        participant: principal,
        amount-stx: uint,
        amount-btc: uint,
        hashlock: (buff 32),
        timelock: uint,
        completed: bool,
        refunded: bool,
        swap-type: (string-ascii 10) ;; "stx-to-btc" or "btc-to-stx"
    }
)

;; Liquidity provider positions
(define-map lp-positions
    { provider: principal }
    {
        stx-deposited: uint,
        btc-deposited: uint,
        lp-tokens: uint
    }
)

;; BTC deposit commitments (for cross-chain verification)
(define-map btc-commitments
    { tx-id: (buff 32) }
    {
        depositor: principal,
        amount: uint,
        block-height: uint,
        verified: bool
    }
)

;; private functions (defined before public functions that use them)

;; Integer square root helper for fold iteration
(define-private (sqrt-step (i uint) (state {n: uint, x: uint}))
    (let
        (
            (n (get n state))
            (x (get x state))
            (x1 (/ (+ x (/ n x)) u2))
        )
        (if (>= x1 x)
            state
            {n: n, x: x1}
        )
    )
)

;; Integer square root (for initial LP token calculation)
(define-private (sqrt-uint (n uint))
    (if (<= n u1)
        n
        (let
            (
                (initial-guess (/ (+ n u1) u2))
                ;; Use fold with a fixed number of iterations (sufficient for uint)
                (result (fold sqrt-step
                    (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15)
                    {n: n, x: initial-guess}
                ))
            )
            (get x result)
        )
    )
)

;; Minimum of two uints
(define-private (min (a uint) (b uint))
    (if (<= a b) a b)
)

;; public functions

;; Initialize an atomic swap (STX to BTC)
(define-public (initiate-swap-stx-to-btc
    (participant principal)
    (amount-stx uint)
    (expected-btc uint)
    (hashlock (buff 32)))
    (let
        (
            (swap-id (var-get swap-nonce))
            (timelock (+ stacks-block-height SWAP-TIMELOCK))
        )
        ;; Validate inputs
        (asserts! (> amount-stx u0) ERR-INVALID-AMOUNT)
        (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)

        ;; Transfer STX to contract escrow
        (try! (stx-transfer? amount-stx tx-sender (as-contract tx-sender)))

        ;; Create swap record
        (map-set swaps
            { swap-id: swap-id }
            {
                initiator: tx-sender,
                participant: participant,
                amount-stx: amount-stx,
                amount-btc: expected-btc,
                hashlock: hashlock,
                timelock: timelock,
                completed: false,
                refunded: false,
                swap-type: "stx-to-btc"
            }
        )

        ;; Increment nonce
        (var-set swap-nonce (+ swap-id u1))

        (ok swap-id)
    )
)

;; Complete an atomic swap by revealing the preimage
(define-public (complete-swap (swap-id uint) (preimage (buff 32)))
    (let
        (
            (swap (unwrap! (map-get? swaps { swap-id: swap-id }) ERR-SWAP-NOT-FOUND))
            (hash-result (sha256 preimage))
        )
        ;; Validate swap state
        (asserts! (not (get completed swap)) ERR-SWAP-ALREADY-COMPLETED)
        (asserts! (not (get refunded swap)) ERR-SWAP-ALREADY-COMPLETED)
        (asserts! (<= stacks-block-height (get timelock swap)) ERR-SWAP-EXPIRED)

        ;; Verify preimage matches hashlock
        (asserts! (is-eq hash-result (get hashlock swap)) ERR-INVALID-PREIMAGE)

        ;; Mark swap as completed
        (map-set swaps
            { swap-id: swap-id }
            (merge swap { completed: true })
        )

        ;; Transfer STX to participant
        (try! (as-contract (stx-transfer?
            (get amount-stx swap)
            tx-sender
            (get participant swap))))

        (ok true)
    )
)

;; Refund an expired swap to the initiator
(define-public (refund-swap (swap-id uint))
    (let
        (
            (swap (unwrap! (map-get? swaps { swap-id: swap-id }) ERR-SWAP-NOT-FOUND))
        )
        ;; Validate swap state
        (asserts! (not (get completed swap)) ERR-SWAP-ALREADY-COMPLETED)
        (asserts! (not (get refunded swap)) ERR-SWAP-ALREADY-COMPLETED)
        (asserts! (> stacks-block-height (get timelock swap)) ERR-SWAP-NOT-EXPIRED)

        ;; Mark swap as refunded
        (map-set swaps
            { swap-id: swap-id }
            (merge swap { refunded: true })
        )

        ;; Return STX to initiator
        (try! (as-contract (stx-transfer?
            (get amount-stx swap)
            tx-sender
            (get initiator swap))))

        (ok true)
    )
)

;; Add liquidity to the pool
(define-public (add-liquidity (stx-amount uint) (btc-amount uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-btc (var-get pool-btc-balance))
            (current-supply (var-get total-lp-supply))
            (lp-tokens-to-mint
                (if (is-eq current-supply u0)
                    ;; Initial liquidity - use geometric mean
                    (sqrt-uint (* stx-amount btc-amount))
                    ;; Subsequent liquidity - proportional to existing pool
                    (min
                        (/ (* stx-amount current-supply) current-stx)
                        (/ (* btc-amount current-supply) current-btc)
                    )
                )
            )
            (existing-position (default-to
                { stx-deposited: u0, btc-deposited: u0, lp-tokens: u0 }
                (map-get? lp-positions { provider: tx-sender })
            ))
        )
        ;; Validate inputs
        (asserts! (> stx-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (> btc-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (> lp-tokens-to-mint u0) ERR-ZERO-LIQUIDITY)

        ;; Transfer STX to pool
        (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

        ;; Update pool balances
        (var-set pool-stx-balance (+ current-stx stx-amount))
        (var-set pool-btc-balance (+ current-btc btc-amount))
        (var-set total-lp-supply (+ current-supply lp-tokens-to-mint))

        ;; Mint LP tokens
        (try! (ft-mint? lp-token lp-tokens-to-mint tx-sender))

        ;; Update LP position
        (map-set lp-positions
            { provider: tx-sender }
            {
                stx-deposited: (+ (get stx-deposited existing-position) stx-amount),
                btc-deposited: (+ (get btc-deposited existing-position) btc-amount),
                lp-tokens: (+ (get lp-tokens existing-position) lp-tokens-to-mint)
            }
        )

        (ok lp-tokens-to-mint)
    )
)

;; Remove liquidity from the pool
(define-public (remove-liquidity (lp-amount uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-btc (var-get pool-btc-balance))
            (current-supply (var-get total-lp-supply))
            (stx-to-return (/ (* lp-amount current-stx) current-supply))
            (btc-to-return (/ (* lp-amount current-btc) current-supply))
            (existing-position (unwrap!
                (map-get? lp-positions { provider: tx-sender })
                ERR-INSUFFICIENT-BALANCE
            ))
        )
        ;; Validate
        (asserts! (> lp-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (>= (get lp-tokens existing-position) lp-amount) ERR-INSUFFICIENT-BALANCE)
        (asserts! (> current-supply u0) ERR-POOL-EMPTY)

        ;; Burn LP tokens
        (try! (ft-burn? lp-token lp-amount tx-sender))

        ;; Update pool balances
        (var-set pool-stx-balance (- current-stx stx-to-return))
        (var-set pool-btc-balance (- current-btc btc-to-return))
        (var-set total-lp-supply (- current-supply lp-amount))

        ;; Transfer STX back to provider
        (try! (as-contract (stx-transfer? stx-to-return tx-sender tx-sender)))

        ;; Update LP position
        (map-set lp-positions
            { provider: tx-sender }
            {
                stx-deposited: (- (get stx-deposited existing-position) stx-to-return),
                btc-deposited: (- (get btc-deposited existing-position) btc-to-return),
                lp-tokens: (- (get lp-tokens existing-position) lp-amount)
            }
        )

        (ok { stx-returned: stx-to-return, btc-returned: btc-to-return })
    )
)

;; Swap STX for BTC using the AMM pool
(define-public (swap-stx-for-btc (stx-amount uint) (min-btc-out uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-btc (var-get pool-btc-balance))
            (fee (/ (* stx-amount PROTOCOL-FEE) FEE-DENOMINATOR))
            (stx-after-fee (- stx-amount fee))
            ;; Constant product formula: x * y = k
            (btc-out (/ (* stx-after-fee current-btc) (+ current-stx stx-after-fee)))
        )
        ;; Validate
        (asserts! (> stx-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (> current-stx u0) ERR-POOL-EMPTY)
        (asserts! (> current-btc u0) ERR-POOL-EMPTY)
        (asserts! (>= btc-out min-btc-out) ERR-SLIPPAGE-TOO-HIGH)

        ;; Transfer STX to pool
        (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))

        ;; Update pool balances
        (var-set pool-stx-balance (+ current-stx stx-amount))
        (var-set pool-btc-balance (- current-btc btc-out))
        (var-set collected-fees (+ (var-get collected-fees) fee))

        ;; Note: BTC payout happens off-chain via atomic swap
        (ok { btc-out: btc-out, fee-paid: fee })
    )
)

;; Commit a BTC deposit (verified off-chain)
(define-public (commit-btc-deposit (tx-id (buff 32)) (amount uint))
    (begin
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)

        (map-set btc-commitments
            { tx-id: tx-id }
            {
                depositor: tx-sender,
                amount: amount,
                block-height: stacks-block-height,
                verified: false
            }
        )

        (ok true)
    )
)

;; Admin: Verify a BTC deposit
(define-public (verify-btc-deposit (tx-id (buff 32)))
    (let
        (
            (commitment (unwrap!
                (map-get? btc-commitments { tx-id: tx-id })
                ERR-SWAP-NOT-FOUND
            ))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

        (map-set btc-commitments
            { tx-id: tx-id }
            (merge commitment { verified: true })
        )

        (ok true)
    )
)

;; Admin: Pause contract
(define-public (set-paused (paused bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set contract-paused paused)
        (ok true)
    )
)

;; Admin: Withdraw collected fees
(define-public (withdraw-fees)
    (let
        (
            (fees (var-get collected-fees))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (> fees u0) ERR-INVALID-AMOUNT)

        (var-set collected-fees u0)
        (try! (as-contract (stx-transfer? fees tx-sender CONTRACT-OWNER)))

        (ok fees)
    )
)

;; read only functions

;; Get swap details
(define-read-only (get-swap (swap-id uint))
    (map-get? swaps { swap-id: swap-id })
)

;; Get pool balances
(define-read-only (get-pool-balances)
    {
        stx-balance: (var-get pool-stx-balance),
        btc-balance: (var-get pool-btc-balance),
        total-lp-supply: (var-get total-lp-supply)
    }
)

;; Get LP position for a provider
(define-read-only (get-lp-position (provider principal))
    (map-get? lp-positions { provider: provider })
)

;; Calculate swap output (STX to BTC)
(define-read-only (get-swap-quote-stx-to-btc (stx-amount uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-btc (var-get pool-btc-balance))
            (fee (/ (* stx-amount PROTOCOL-FEE) FEE-DENOMINATOR))
            (stx-after-fee (- stx-amount fee))
            (btc-out (if (and (> current-stx u0) (> current-btc u0))
                (/ (* stx-after-fee current-btc) (+ current-stx stx-after-fee))
                u0
            ))
        )
        { btc-out: btc-out, fee: fee }
    )
)

;; Calculate swap output (BTC to STX)
(define-read-only (get-swap-quote-btc-to-stx (btc-amount uint))
    (let
        (
            (current-stx (var-get pool-stx-balance))
            (current-btc (var-get pool-btc-balance))
            (fee (/ (* btc-amount PROTOCOL-FEE) FEE-DENOMINATOR))
            (btc-after-fee (- btc-amount fee))
            (stx-out (if (and (> current-stx u0) (> current-btc u0))
                (/ (* btc-after-fee current-stx) (+ current-btc btc-after-fee))
                u0
            ))
        )
        { stx-out: stx-out, fee: fee }
    )
)

;; Get current swap nonce
(define-read-only (get-swap-nonce)
    (var-get swap-nonce)
)

;; Get contract status
(define-read-only (is-paused)
    (var-get contract-paused)
)

;; Get BTC commitment details
(define-read-only (get-btc-commitment (tx-id (buff 32)))
    (map-get? btc-commitments { tx-id: tx-id })
)

;; Get collected fees
(define-read-only (get-collected-fees)
    (var-get collected-fees)
)

;; Get current exchange rate
(define-read-only (get-exchange-rate)
    (let
        (
            (stx-bal (var-get pool-stx-balance))
            (btc-bal (var-get pool-btc-balance))
        )
        (if (and (> stx-bal u0) (> btc-bal u0))
            (ok { stx-per-btc: (/ (* stx-bal u100000000) btc-bal), btc-per-stx: (/ (* btc-bal u100000000) stx-bal) })
            ERR-POOL-EMPTY
        )
    )
)

