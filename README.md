## Overview

This platform enables renewable energy producers to create tokenized PPAs, allowing buyers to commit to long-term energy purchases. The smart contract automates payment settlements, tracks energy delivery, and manages agreement lifecycles transparently on the blockchain.

## Core Features

### For Energy Producers
- Register as verified renewable energy producers
- Create PPA agreements with customizable terms (rate, duration, capacity)
- Record energy deliveries on-chain
- Receive automated payments based on delivered energy
- Track total earnings and active agreements

### For Energy Buyers
- Browse and purchase available PPA tokens
- Lock funds for long-term energy commitments
- Verify energy delivery records
- Automatic payment release upon delivery confirmation
- Portfolio management of multiple agreements

### Agreement Management
- Lifecycle tracking (pending, active, completed, cancelled)
- Minimum 6-month to maximum 25-year terms
- Energy delivery verification system
- Automated payment calculations
- Dispute handling and cancellation mechanisms

## Technical Details

### Data Structures

**Producer Registry**
- Verified status
- Total capacity (in kWh)
- Active agreement count
- Cumulative earnings

**PPA Agreements**
- Unique agreement IDs
- Producer and buyer identities
- Energy rate (micro-STX per kWh)
- Agreement term and capacity
- Status tracking
- Locked payment funds

**Energy Deliveries**
- Linked to specific agreements
- Timestamped records
- Quantity verification
- Cumulative tracking

### Payment Mechanics

Payments are calculated using: `energy-delivered * rate-per-kwh`

Funds are locked when buyers enter agreements and released automatically when producers record verified deliveries.

## Security Features

- Owner-only administrative functions
- Producer verification requirements
- Payment escrow system
- Delivery verification
- Agreement validation checks
- Error handling for all operations

## Constants

- Minimum term: 6 months (4,320 blocks)
- Maximum term: 25 years (1,314,000 blocks)
- Maximum energy rate: 1,000 micro-STX per kWh
- Platform commission: 2.5%

## Getting Started

### Prerequisites
- Clarinet CLI installed
- Basic understanding of Clarity smart contracts

### Installation

```bash
clarinet check
clarinet test
```

### Contract Deployment

Deploy the contract to your preferred Stacks network using Clarinet deployment tools.

## Usage Example

1. **Producer Registration**: Admin verifies energy producers
2. **Create PPA**: Producer creates agreement with terms
3. **Buyer Purchase**: Buyer commits funds to PPA token
4. **Energy Delivery**: Producer records delivered energy
5. **Payment Release**: Contract automatically releases payment to producer

## License

MIT
