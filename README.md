# AtomSwap

A high-security Automated Market Maker (AMM) pool leveraging atomic swaps for direct, trustless exchanges between native BTC and STX on the Stacks blockchain.

## Overview

AtomSwap is a decentralized exchange protocol that combines the liquidity benefits of AMM pools with the security guarantees of hash time-locked contracts (HTLCs). This enables trustless cross-chain swaps between Bitcoin and STX without requiring centralized intermediaries or wrapped tokens.

## Features

### Core Functionality
- **Atomic Swaps**: Hash time-locked contracts (HTLCs) ensure trustless exchanges with cryptographic security
- **AMM Liquidity Pool**: Constant product market maker (x * y = k) for continuous liquidity
- **LP Token System**: Fungible LP tokens represent liquidity provider positions
- **Cross-Chain Support**: Native BTC to STX exchanges via atomic swap mechanism

### Security Features
- **Timelock Protection**: 144-block (~24 hour) timelock for swap expiration and refunds
- **Hash-Locked Escrow**: SHA-256 preimage verification for swap completion
- **Contract Pause Mechanism**: Emergency pause capability for contract owner
- **Slippage Protection**: Minimum output enforcement to prevent sandwich attacks

### Economic Model
- **Protocol Fee**: 0.3% fee on all swaps (30 basis points)
- **Fair LP Distribution**: Geometric mean for initial liquidity, proportional thereafter
- **Fee Collection**: Accumulated fees withdrawable by contract owner

## Technical Specifications

| Parameter | Value |
|-----------|-------|
| Blockchain | Stacks |
| Language | Clarity 3 |
| Swap Timelock | 144 blocks (~24 hours) |
| Protocol Fee | 0.3% (30 basis points) |
| Fee Denominator | 10,000 |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller lacks required permissions |
| u101 | ERR-SWAP-NOT-FOUND | Swap ID does not exist |
| u102 | ERR-SWAP-EXPIRED | Swap timelock has passed |
| u103 | ERR-SWAP-NOT-EXPIRED | Swap timelock has not yet passed |
| u104 | ERR-INVALID-PREIMAGE | Preimage hash does not match hashlock |
| u105 | ERR-SWAP-ALREADY-COMPLETED | Swap already completed or refunded |
| u106 | ERR-INSUFFICIENT-BALANCE | Insufficient balance for operation |
| u107 | ERR-INVALID-AMOUNT | Invalid amount (zero or negative) |
| u108 | ERR-POOL-EMPTY | Liquidity pool is empty |
| u109 | ERR-SLIPPAGE-TOO-HIGH | Output below minimum specified |
| u110 | ERR-ZERO-LIQUIDITY | Would mint zero LP tokens |
| u111 | ERR-TRANSFER-FAILED | Token transfer failed |

## Installation

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or higher
- [Stacks CLI](https://docs.stacks.co/docs/cli/) (for deployment)
- Node.js 16+ (for testing)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-org/atomswap.git
cd atomswap/AtomSwap_contract
```

2. Install dependencies:
```bash
clarinet integrate
```

3. Run tests:
```bash
clarinet test
```

4. Start local devnet:
```bash
clarinet devnet start
```

## Usage Examples

### Initiating an Atomic Swap (STX to BTC)

```clarity
;; Generate a secret preimage and compute its hash
;; preimage: 0x... (32 bytes, keep secret)
;; hashlock: (sha256 preimage)

(contract-call? .AtomSwap initiate-swap-stx-to-btc
    'SP2RECIPIENT...           ;; participant address
    u1000000                   ;; amount in microSTX (1 STX)
    u10000                     ;; expected BTC in satoshis
    0x1234567890abcdef...)     ;; hashlock (32 bytes)
```

### Completing an Atomic Swap

```clarity
;; Participant reveals preimage to claim funds
(contract-call? .AtomSwap complete-swap
    u0                         ;; swap-id
    0xsecretpreimage...)       ;; preimage (32 bytes)
```

### Refunding an Expired Swap

```clarity
;; After timelock expires, initiator can reclaim funds
(contract-call? .AtomSwap refund-swap u0)
```

### Adding Liquidity

```clarity
;; Add liquidity to the pool
(contract-call? .AtomSwap add-liquidity
    u10000000                  ;; STX amount (10 STX)
    u100000)                   ;; BTC amount in satoshis
```

### Removing Liquidity

```clarity
;; Remove liquidity by burning LP tokens
(contract-call? .AtomSwap remove-liquidity
    u5000)                     ;; LP tokens to burn
```

### Swapping STX for BTC (AMM)

```clarity
;; Swap using the AMM pool
(contract-call? .AtomSwap swap-stx-for-btc
    u1000000                   ;; STX amount (1 STX)
    u9000)                     ;; minimum BTC out (slippage protection)
```

### Getting Swap Quotes

```clarity
;; Get quote for STX to BTC swap
(contract-call? .AtomSwap get-swap-quote-stx-to-btc u1000000)

;; Get quote for BTC to STX swap
(contract-call? .AtomSwap get-swap-quote-btc-to-stx u10000)
```

## Contract Functions

### Public Functions

#### Atomic Swap Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `initiate-swap-stx-to-btc` | participant, amount-stx, expected-btc, hashlock | (response uint) | Create a new atomic swap with STX locked in escrow |
| `complete-swap` | swap-id, preimage | (response bool) | Complete swap by revealing the preimage |
| `refund-swap` | swap-id | (response bool) | Refund expired swap to initiator |

#### Liquidity Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `add-liquidity` | stx-amount, btc-amount | (response uint) | Add liquidity and receive LP tokens |
| `remove-liquidity` | lp-amount | (response {stx-returned, btc-returned}) | Burn LP tokens and withdraw liquidity |
| `swap-stx-for-btc` | stx-amount, min-btc-out | (response {btc-out, fee-paid}) | Swap STX for BTC using AMM |

#### BTC Commitment Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `commit-btc-deposit` | tx-id, amount | (response bool) | Record a BTC deposit commitment |
| `verify-btc-deposit` | tx-id | (response bool) | Admin: Verify a BTC deposit |

#### Admin Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `set-paused` | paused | (response bool) | Pause/unpause the contract |
| `withdraw-fees` | none | (response uint) | Withdraw collected protocol fees |

### Read-Only Functions

| Function | Parameters | Returns | Description |
|----------|------------|---------|-------------|
| `get-swap` | swap-id | (optional swap-data) | Get swap details |
| `get-pool-balances` | none | {stx-balance, btc-balance, total-lp-supply} | Get current pool state |
| `get-lp-position` | provider | (optional position-data) | Get LP position for address |
| `get-swap-quote-stx-to-btc` | stx-amount | {btc-out, fee} | Calculate swap output |
| `get-swap-quote-btc-to-stx` | btc-amount | {stx-out, fee} | Calculate swap output |
| `get-swap-nonce` | none | uint | Get current swap nonce |
| `is-paused` | none | bool | Check if contract is paused |
| `get-btc-commitment` | tx-id | (optional commitment-data) | Get BTC commitment details |
| `get-collected-fees` | none | uint | Get total collected fees |
| `get-exchange-rate` | none | (response rate-data) | Get current exchange rate |

## Deployment Guide

### Testnet Deployment

1. Configure your Stacks wallet in `settings/Devnet.toml`

2. Deploy to testnet:
```bash
clarinet deployments apply -p deployments/testnet-plan.yaml
```

### Mainnet Deployment

1. Ensure thorough testing on testnet

2. Configure mainnet deployment plan:
```yaml
# deployments/mainnet-plan.yaml
network: mainnet
plan:
  - contract-publish:
      contract-name: AtomSwap
      expected-sender: $DEPLOYER
      cost: 1000000
      path: contracts/AtomSwap.clar
```

3. Deploy to mainnet:
```bash
clarinet deployments apply -p deployments/mainnet-plan.yaml
```

### Post-Deployment

1. Verify contract on explorer
2. Initialize liquidity pool with initial funds
3. Set up monitoring for swap events
4. Configure off-chain BTC verification service

## Architecture

### Data Structures

#### Swaps Map
```clarity
{
    initiator: principal,
    participant: principal,
    amount-stx: uint,
    amount-btc: uint,
    hashlock: (buff 32),
    timelock: uint,
    completed: bool,
    refunded: bool,
    swap-type: (string-ascii 10)
}
```

#### LP Positions Map
```clarity
{
    stx-deposited: uint,
    btc-deposited: uint,
    lp-tokens: uint
}
```

#### BTC Commitments Map
```clarity
{
    depositor: principal,
    amount: uint,
    block-height: uint,
    verified: bool
}
```

### State Variables

- `pool-stx-balance`: Total STX in liquidity pool
- `pool-btc-balance`: Total BTC in pool (satoshis)
- `total-lp-supply`: Total LP tokens minted
- `swap-nonce`: Counter for swap IDs
- `contract-paused`: Emergency pause state
- `collected-fees`: Accumulated protocol fees

## Security Considerations

### Atomic Swap Security
- **Preimage Secrecy**: Never reveal the preimage until ready to complete the swap
- **Timelock Awareness**: Monitor timelock expiration to avoid losing funds
- **Hash Verification**: Always verify hashlock before participating in swaps

### AMM Security
- **Slippage Protection**: Always set reasonable `min-btc-out` to prevent front-running
- **Price Impact**: Check quotes before executing large swaps
- **Impermanent Loss**: Understand IL risks before providing liquidity

### Administrative Security
- **Contract Owner**: Only the deployer can pause contract and withdraw fees
- **BTC Verification**: Ensure robust off-chain verification for BTC deposits
- **Pause Mechanism**: Use emergency pause only when necessary

### Best Practices
1. Test all integrations thoroughly on testnet
2. Monitor swap events and pool balances
3. Implement proper error handling for all contract calls
4. Use hardware wallets for large transactions
5. Keep preimages secure and generate them with cryptographic randomness

## Testing

### Run All Tests
```bash
clarinet test
```

### Run Specific Test Suite
```bash
clarinet test tests/atomswap_test.ts
```

### Test Coverage
```bash
clarinet test --coverage
```

### Console Testing
```bash
clarinet console
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Write tests for new functionality
4. Ensure all tests pass
5. Submit a pull request

## License

MIT License - see LICENSE file for details.

## Resources

- [Stacks Documentation](https://docs.stacks.co/)
- [Clarity Language Reference](https://docs.stacks.co/docs/clarity/)
- [Clarinet Documentation](https://docs.hiro.so/clarinet/)
- [Atomic Swaps Explained](https://en.bitcoin.it/wiki/Atomic_swap)

## Support

For questions and support:
- Open an issue on GitHub
- Join the Stacks Discord community
- Contact the development team
