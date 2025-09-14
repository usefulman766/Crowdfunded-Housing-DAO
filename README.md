# 🏠 Crowdfunded Housing DAO

A decentralized autonomous organization (DAO) smart contract built on Stacks blockchain that enables collective real estate investment through crowdfunding.

## 🌟 Features

- 🤝 **Member Management**: Join the DAO by contributing STX tokens
- 💡 **Property Proposals**: Members can propose real estate investments
- 🗳️ **Democratic Voting**: Vote on property acquisition proposals
- 💰 **Fund Pooling**: Collective treasury management for real estate purchases
- 🏘️ **Property Ownership**: Track shared ownership of acquired properties
- 📈 **Rental Income**: Record and distribute rental income to members
- 💸 **Withdrawals**: Members can withdraw their proportional share

## 🚀 Getting Started

### Prerequisites

- [Clarinet](https://docs.hiro.so/stacks/clarinet-js-sdk) installed
- Node.js and npm for testing

### Installation

1. Clone the repository
2. Run `clarinet check` to verify contract compilation
3. Run `npm install` for dependencies
4. Run `npm test` to execute tests

## 📋 Contract Functions

### Public Functions

#### 🚪 `join-dao()`
Join the DAO by transferring your STX balance as contribution.
- Minimum contribution required
- Voting power based on contribution amount
- One-time joining process

#### 💰 `contribute-more(amount)`
Add additional funds to increase your voting power.
- `amount`: STX amount to contribute

#### 📝 `create-proposal(title, description, funding-required, property-address)`
Create a new property investment proposal.
- `title`: Short proposal title (max 100 chars)
- `description`: Detailed description (max 500 chars)  
- `funding-required`: STX amount needed
- `property-address`: Property location (max 200 chars)

#### 🗳️ `vote-on-proposal(proposal-id, vote-for)`
Cast your vote on a proposal.
- `proposal-id`: Unique proposal identifier
- `vote-for`: true for yes, false for no

#### ✅ `execute-proposal(proposal-id)`
Execute a passed proposal to acquire property.
- `proposal-id`: Proposal to execute
- Requires majority approval and voting period completion

#### 🏠 `distribute-property-shares(property-id)`
Distribute property ownership shares to members (owner only).
- `property-id`: Property to distribute shares for

#### 📊 `record-rental-income(property-id, income)`
Record rental income from a property (owner only).
- `property-id`: Property generating income
- `income`: STX amount received

#### 📈 `update-property-value(property-id, new-value)`
Update the current market value of a property (owner only).
- `property-id`: Property to update
- `new-value`: New market value in STX

#### 💸 `withdraw-member-share(amount)`
Withdraw your proportional share from the DAO treasury.
- `amount`: STX amount to withdraw

### Read-Only Functions

#### 👤 `get-member(member)`
Get member information including contribution and voting power.

#### 📋 `get-proposal(proposal-id)`
Get detailed proposal information.

#### 🗳️ `get-member-vote(proposal-id, member)`
Check how a member voted on a specific proposal.

#### 🏠 `get-property(property-id)`
Get property ownership and financial details.

#### 📊 `get-dao-stats()`
Get overall DAO statistics including member count and treasury balance.

## 💡 Usage Example

```clarity
;; Join the DAO
(contract-call? .crowdfunded-housing-dao join-dao)

;; Create a property proposal  
(contract-call? .crowdfunded-housing-dao create-proposal 
    "Downtown Apartment" 
    "2BR/2BA apartment in prime location with good rental potential"
    u50000000  ;; 50 STX
    "123 Main St, Downtown")

;; Vote on proposal #1
(contract-call? .crowdfunded-housing-dao vote-on-proposal u1 true)

;; Execute approved proposal
(contract-call? .crowdfunded-housing-dao execute-proposal u1)
```

## 🔧 Configuration

### Owner Functions
- `set-minimum-contribution(new-minimum)`: Update minimum STX required to join
- `set-voting-period(new-period)`: Update voting period duration in blocks

### Default Settings
- **Minimum Contribution**: 1 STX (1,000,000 microSTX)
- **Voting Period**: 1,440 blocks (~10 days)
- **Voting Power**: 1 power per 1 STX contributed

## 🛡️ Security Features

- Owner-only administrative functions
- Minimum contribution requirements
- Voting period enforcement
- Member-only proposal creation
- Duplicate vote prevention
- Balance validation on withdrawals

## 📈 Investment Flow

1. **💰 Fund Pool**: Members contribute STX to join
2. **📝 Propose**: Submit property investment opportunities  
3. **🗳️ Vote**: Democratic decision-making process
4. **🏠 Execute**: Purchase approved properties
5. **📊 Manage**: Track ownership and rental income
6. **💸 Distribute**: Share profits among members


## 📄 License

MIT License - see LICENSE file for details

---

Built with ❤️ on Stacks blockchain
