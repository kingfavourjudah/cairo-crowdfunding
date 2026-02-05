# Havilah Crowdfunding Platform

A decentralized crowdfunding platform built on Starknet using Cairo. This smart contract enables creators to launch fundraising campaigns with built-in pledge management, automatic refunds, and platform fee collection.

## Features

- **Campaign Management**: Create campaigns with customizable goals, start/end times, and descriptions
- **Pledge System**: Users can pledge tokens to campaigns they support
- **Unpledge Protection**: Pledgers can withdraw funds until the campaign goal is reached
- **Automatic Refunds**: Full refund capability when campaigns are canceled or fail
- **Platform Fees**: Configurable platform fee (default 2.5%, max 10%) collected on successful campaigns
- **Verification Badge**: Admin can mark campaigns as "Havilah Verified"
- **Upgradeable**: Contract supports upgrades with automatic pledge refunds
- **Campaign Status Tracking**: Real-time status (Pending, Active, Successful, Failed, Canceled, Claimed)

## Project Structure

```
cairo-crowdfunding/
├── Scarb.toml                    # Project configuration
├── Scarb.lock                    # Dependency lock file
└── src/
    ├── lib.cairo                 # Main library module
    ├── campaign.cairo            # HavilahCampaign contract
    ├── components.cairo          # Components module
    ├── components/
    │   ├── ownable.cairo         # Ownership management component
    │   └── pledgeable.cairo      # Iterable pledge tracking component
    └── tests/
        ├── mock_erc20.cairo      # Mock ERC20 token for testing
        ├── test_campaign.cairo   # Campaign contract tests
        └── test_pledgeable.cairo # Pledgeable component tests
```

## Prerequisites

- [Scarb](https://docs.swmansion.com/scarb/) (Cairo package manager) - v2.9.2 or higher
- [Starknet Foundry](https://foundry-rs.github.io/starknet-foundry/) (Testing framework) - v0.56.0 or higher

### Installation

```bash
# Install Scarb
curl --proto '=https' --tlsv1.2 -sSf https://docs.swmansion.com/scarb/install.sh | sh

# Install Starknet Foundry
curl -L https://raw.githubusercontent.com/foundry-rs/starknet-foundry/master/scripts/install.sh | sh
snfoundryup
```

## Building

```bash
scarb build
```

## Testing

```bash
snforge test
```

Expected output:
```
Collected 33 test(s) from havilah_crowdfunding package
Running 33 test(s) from src/
...
Tests: 33 passed, 0 failed, 0 ignored, 0 filtered out
```

## Contract Interface

### IHavilahCampaign

```cairo
trait IHavilahCampaign<TContractState> {
    // Core functions
    fn pledge(ref self: TContractState, amount: u256);
    fn unpledge(ref self: TContractState, reason: ByteArray);
    fn claim(ref self: TContractState);
    fn cancel(ref self: TContractState, reason: ByteArray);
    fn refund(ref self: TContractState, pledger: ContractAddress, reason: ByteArray);
    fn upgrade(ref self: TContractState, impl_hash: ClassHash, new_end_time: Option<u64>);

    // View functions
    fn get_details(self: @TContractState) -> Details;
    fn get_status(self: @TContractState) -> CampaignStatus;
    fn get_pledge(self: @TContractState, pledger: ContractAddress) -> u256;
    fn get_pledgers(self: @TContractState) -> Array<ContractAddress>;

    // Havilah-specific functions
    fn set_havilah_verified(ref self: TContractState, verified: bool);
    fn get_projected_platform_fee(self: @TContractState) -> u256;
    fn get_havilah_treasury(self: @TContractState) -> ContractAddress;
}
```

### Campaign Status

```cairo
enum CampaignStatus {
    Pending,    // Campaign hasn't started yet
    Active,     // Campaign is accepting pledges
    Successful, // Campaign ended and reached goal
    Failed,     // Campaign ended without reaching goal
    Canceled,   // Campaign was canceled by creator
    Claimed,    // Funds have been claimed by creator
}
```

## Deployment

### Constructor Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `creator` | `ContractAddress` | Address of the campaign creator |
| `title` | `ByteArray` | Campaign title |
| `description` | `ByteArray` | Campaign description |
| `goal` | `u256` | Funding goal in token units |
| `start_time` | `u64` | Unix timestamp when campaign starts |
| `end_time` | `u64` | Unix timestamp when campaign ends (max 90 days from now) |
| `token_address` | `ContractAddress` | ERC20 token address for pledges |
| `havilah_treasury` | `ContractAddress` | Address to receive platform fees |
| `platform_fee_bps` | `Option<u16>` | Platform fee in basis points (default: 250 = 2.5%) |

## Usage Flow

1. **Admin deploys campaign** for a creator with specified parameters
2. **Users pledge** tokens during the active period
3. **Users can unpledge** as long as the goal hasn't been reached
4. **Creator can refund** individual pledgers at any time
5. **If goal is reached**: Pledges are locked, creator can claim after end time
6. **If goal not reached**: Pledgers can retrieve their funds after end time
7. **Creator can cancel** at any time, automatically refunding all pledgers

## Platform Fee

- Default: 2.5% (250 basis points)
- Maximum: 10% (1000 basis points)
- Fee is deducted from the total amount when the creator claims successful campaign funds
- Fee is sent to the Havilah treasury address

## Security Considerations

- Only the creator can cancel campaigns and refund individual pledgers
- Only the contract owner (admin) can upgrade the contract and set verification status
- Pledges are locked once the campaign goal is reached to prevent rug pulls
- Campaign end time cannot exceed 90 days from deployment
- All token transfers are validated for success

## License

MIT

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.
