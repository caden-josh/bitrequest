# BitRequest - Decentralized Bitcoin Payment Request Protocol

A trustless, decentralized protocol for creating and managing Bitcoin payment requests on Stacks Layer 2, leveraging sBTC for secure, programmable Bitcoin transactions.

## Table of Contents

- [Overview](#overview)
- [Key Features](#key-features)
- [System Architecture](#system-architecture)
- [Contract Architecture](#contract-architecture)
- [Data Flow](#data-flow)
- [API Reference](#api-reference)
- [Usage Examples](#usage-examples)
- [Security Features](#security-features)
- [Development](#development)

## Overview

BitRequest enables seamless Bitcoin payment requests through a smart contract deployed on Stacks Layer 2. The protocol provides a comprehensive solution for creating time-bound payment requests with automatic state management, preventing double-spending, and ensuring payment integrity through automated transitions.

### Core Functionality

- **Payment Request Creation**: Users can create payment requests specifying recipient, amount, expiration, and optional memo
- **Trustless Fulfillment**: Payments are executed through sBTC transfers with automatic state updates
- **Automatic Expiration**: Time-bound requests with configurable expiration periods
- **State Management**: Comprehensive tracking of request lifecycle (pending → paid/expired/canceled)

## Key Features

- ✅ **Trustless Operations**: No intermediaries required for payment processing
- ⏰ **Time-bound Requests**: Automatic expiration handling with configurable timeouts
- 🔍 **Efficient Indexing**: Optimized querying for both creators and recipients
- 🛡️ **Anti-spam Protection**: Minimum payment thresholds and request limits
- 📊 **Analytics Ready**: Event-driven architecture for external integrations
- 🚨 **Emergency Controls**: Pause functionality for contract security
- 💰 **sBTC Integration**: Secure Bitcoin-backed transactions

## System Architecture

```
┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐
│   Web Client    │    │   Mobile App    │    │  Third Party    │
│   (Frontend)    │    │   (Frontend)    │    │  Integration    │
└─────────┬───────┘    └─────────┬───────┘    └─────────┬───────┘
          │                      │                      │
          └──────────────────────┼──────────────────────┘
                                 │
                    ┌─────────────▼──────────────┐
                    │      Stacks Layer 2        │
                    │                            │
                    │  ┌─────────────────────┐  │
                    │  │  BitRequest Smart   │  │
                    │  │     Contract        │  │
                    │  └─────────┬───────────┘  │
                    │            │              │
                    │  ┌─────────▼───────────┐  │
                    │  │   sBTC Contract     │  │
                    │  │  (Token Transfer)   │  │
                    │  └─────────────────────┘  │
                    └────────────────────────────┘
                                 │
                    ┌─────────────▼──────────────┐
                    │     Bitcoin Network        │
                    │   (Underlying Asset)       │
                    └────────────────────────────┘
```

## Contract Architecture

### Core Components

#### 1. Data Storage Layer

- **Payment Requests Map**: Core storage for all payment request data
- **Creator Index**: Efficient lookup of user-created requests
- **Recipient Index**: Efficient lookup of incoming payment requests
- **Contract Statistics**: Analytics and usage metrics

#### 2. State Management

- **Request States**: `pending`, `paid`, `expired`, `canceled`
- **Automatic Transitions**: State changes based on user actions and time
- **Validation Layer**: Comprehensive input and state validation

#### 3. Security Layer

- **Access Controls**: Function-level authorization checks
- **Input Validation**: Sanitization and bounds checking
- **Emergency Controls**: Contract pause functionality
- **Anti-spam Measures**: Minimum amounts and request limits

### Data Structures

```clarity
;; Core Payment Request Structure
{
  creator: principal,           // Request creator
  recipient: principal,         // Payment recipient
  amount: uint,                // Payment amount in satoshis
  created-at: uint,            // Creation block height
  expires-at: uint,            // Expiration block height
  memo: (optional string),     // Optional payment memo
  state: string,               // Current request state
  payment-tx: (optional buff), // Payment transaction hash
  payment-block: (optional uint) // Payment block height
}

;; Index Structures for Efficient Querying
{
  request-ids: (list 100 uint), // List of request IDs
  count: uint                    // Total count for pagination
}
```

## Data Flow

### 1. Payment Request Creation Flow

```
User Request → Input Validation → State Creation → Index Updates → Event Emission
     │              │                   │              │              │
     │              ├─ Amount Check     │              │              │
     │              ├─ Expiration Check │              │              │
     │              └─ Memo Validation  │              │              │
     │                                  │              │              │
     ├─ Generate ID ────────────────────┘              │              │
     │                                                 │              │
     ├─ Update Creator Index ──────────────────────────┘              │
     │                                                                │
     ├─ Update Recipient Index ──────────────────────────────────────┘
     │
     └─ Emit Creation Event
```

### 2. Payment Fulfillment Flow

```
Payment Request → Validation → sBTC Transfer → State Update → Event Emission
       │             │             │             │             │
       │             ├─ State Check │             │             │
       │             ├─ Expiry Check│             │             │
       │             └─ Auth Check  │             │             │
       │                            │             │             │
       ├─ Execute Transfer ─────────┘             │             │
       │                                         │             │
       ├─ Update to 'paid' ───────────────────────┘             │
       │                                                       │
       └─ Emit Fulfillment Event ─────────────────────────────┘
```

### 3. State Transition Diagram

```
    ┌─────────┐
    │  CREATE │
    └─────┬───┘
          │
          ▼
    ┌─────────┐     fulfill     ┌──────┐
    │ PENDING ├─────────────────►│ PAID │
    └─────┬───┘                 └──────┘
          │
          ├─────── cancel ─────────► ┌──────────┐
          │                         │ CANCELED │
          │                         └──────────┘
          │
          └───── expire ──────────► ┌─────────┐
                                    │ EXPIRED │
                                    └─────────┘
```

## API Reference

### Public Functions

#### `create-payment-request`

Creates a new payment request with specified parameters.

**Parameters:**

- `recipient` (principal): Payment recipient address
- `amount` (uint): Payment amount in satoshis (minimum 1,000)
- `expires-in-blocks` (uint): Expiration time in blocks (maximum 4,320)
- `memo` (optional string): Payment description (max 256 characters)

**Returns:** `(response uint uint)` - Request ID on success

#### `fulfill-payment-request`

Fulfills a payment request by transferring sBTC to the recipient.

**Parameters:**

- `request-id` (uint): ID of the request to fulfill

**Returns:** `(response uint uint)` - Request ID on success

#### `cancel-payment-request`

Cancels a pending payment request (creator only).

**Parameters:**

- `request-id` (uint): ID of the request to cancel

**Returns:** `(response uint uint)` - Request ID on success

#### `expire-payment-request`

Marks an expired request (callable by anyone for cleanup).

**Parameters:**

- `request-id` (uint): ID of the expired request

**Returns:** `(response uint uint)` - Request ID on success

### Read-Only Functions

#### `get-payment-request`

Retrieves payment request details by ID.

#### `get-creator-requests`

Gets all requests created by a specific user.

#### `get-recipient-requests`

Gets all requests where user is the recipient.

#### `get-contract-stats`

Retrieves contract analytics and statistics.

## Usage Examples

### Creating a Payment Request

```clarity
;; Create a payment request for 0.001 sBTC (100,000 satoshis)
;; Expires in 1 day (144 blocks)
(contract-call? .bitrequest create-payment-request
  'SP2EXAMPLE... ;; recipient
  u100000       ;; amount (0.001 sBTC)
  u144          ;; expires in 144 blocks (~1 day)
  (some "Invoice #12345") ;; memo
)
```

### Fulfilling a Payment Request

```clarity
;; Fulfill payment request with ID 1
(contract-call? .bitrequest fulfill-payment-request u1)
```

### Querying Requests

```clarity
;; Get all requests created by current user
(contract-call? .bitrequest get-creator-requests tx-sender)

;; Get specific request details
(contract-call? .bitrequest get-payment-request u1)
```

## Security Features

- **Input Validation**: Comprehensive bounds checking and sanitization
- **State Validation**: Prevents invalid state transitions
- **Access Controls**: Function-level authorization
- **Anti-spam Protection**: Minimum payment amounts and request limits
- **Emergency Pause**: Contract-wide pause functionality
- **Time-based Security**: Automatic expiration prevents indefinite obligations

## Development

### Prerequisites

- Stacks CLI
- Clarinet (for testing)
- Node.js (for frontend integration)

### Testing

```bash
# Run contract tests
clarinet test

# Check contract syntax
clarinet check
```

### Deployment

```bash
# Deploy to testnet
clarinet deploy --testnet

# Deploy to mainnet
clarinet deploy --mainnet
```

## Constants and Limits

- **Minimum Payment**: 1,000 satoshis (0.00001 sBTC)
- **Maximum Expiration**: 4,320 blocks (~30 days)
- **Maximum Requests per User**: 100
- **Maximum Memo Length**: 256 characters
- **Batch Query Limit**: 20 requests

## Events

The contract emits events for all major operations:

- `payment-request-created`
- `payment-request-fulfilled`
- `payment-request-canceled`
- `payment-request-expired`
- `contract-pause-toggled`
