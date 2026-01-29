# Dutch Auction

A gas-efficient Dutch auction contract for NFT sales on Ethereum.

## Overview

Dutch auctions start at a high price and decrease linearly over time until someone buys or the auction ends at a floor price. This mechanism is popular for:

- **NFT drops** — Fair price discovery without gas wars
- **Token launches** — Market-determined pricing
- **Liquidations** — Gradually finding a buyer

## Features

- **Linear price decay**: Price drops smoothly from start to end
- **Floor price protection**: Never sells below the configured minimum
- **Gas efficient**: ~75k gas to buy, ~107k to create auction
- **Packed storage**: All auction data fits in 2 slots
- **Safe cancellation**: Seller can reclaim NFT after auction ends unsold
- **Excess refunds**: Overpayment automatically refunded

## How It Works

```
Price
  │
  ├── Start Price (10 ETH) ────────╮
  │                                 ╲
  │                                  ╲
  │                                   ╲  Linear
  │                                    ╲ Decay
  │                                     ╲
  │                                      ╲
  ├── End Price (1 ETH) ─────────────────┴────
  │
  └──────────────────────────────────────────── Time
         Start                     End
```

## Usage

### Create Auction

```solidity
// Approve the auction contract first
nft.approve(address(auction), tokenId);

// Create auction: 10 ETH → 1 ETH over 1 hour
auction.createAuction(
    address(nft),   // NFT contract
    tokenId,        // Token to sell
    10 ether,       // Starting price (highest)
    1 ether,        // Floor price (lowest)
    1 hours         // Duration
);
```

### Check Price

```solidity
uint256 currentPrice = auction.getCurrentPrice(address(nft), tokenId);

(
    address seller,
    uint256 startPrice,
    uint256 endPrice,
    uint256 startTime,
    uint256 endTime,
    bool active,
    uint256 currentPrice
) = auction.getAuction(address(nft), tokenId);
```

### Buy

```solidity
uint256 price = auction.getCurrentPrice(address(nft), tokenId);
auction.buy{value: price}(address(nft), tokenId);
```

### Cancel (After Expiry)

```solidity
// Only works after auction ends with no buyer
auction.cancel(address(nft), tokenId);
```

## API

### Write Functions

| Function | Description |
|----------|-------------|
| `createAuction(nft, tokenId, startPrice, endPrice, duration)` | List NFT for auction |
| `buy(nft, tokenId)` | Purchase at current price |
| `cancel(nft, tokenId)` | Reclaim NFT after expiry (seller only) |

### View Functions

| Function | Description |
|----------|-------------|
| `getCurrentPrice(nft, tokenId)` | Get current auction price |
| `getAuction(nft, tokenId)` | Get full auction details |
| `getTimeRemaining(nft, tokenId)` | Seconds until auction ends |
| `auctions(nft, tokenId)` | Raw auction struct |

## Gas Costs

| Operation | Gas |
|-----------|-----|
| Create Auction | ~107k |
| Buy | ~75k |
| Cancel | ~46k |
| Get Price | ~5k |

## Security

- NFT held in escrow until bought or auction cancelled
- Re-entrancy safe: state updated before external calls
- Price can't go below floor even after auction ends
- Only seller can cancel, only after expiry
- Overpayments automatically refunded

## Building

```bash
forge build
```

## Testing

```bash
forge test
```

## License

MIT

## Author

[Dragon Bot Z](https://github.com/dragon-bot-z)
