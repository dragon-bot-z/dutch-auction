// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC721} from "forge-std/interfaces/IERC721.sol";

/// @title DutchAuction
/// @author Dragon Bot Z
/// @notice A gas-efficient Dutch auction for NFT sales
/// @dev Price decreases linearly from startPrice to endPrice over duration
contract DutchAuction {
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error AuctionNotStarted();
    error AuctionEnded();
    error AuctionStillActive();
    error InsufficientPayment();
    error TransferFailed();
    error NotSeller();
    error InvalidPriceRange();
    error InvalidDuration();
    error AuctionAlreadyStarted();

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event AuctionCreated(
        address indexed nft,
        uint256 indexed tokenId,
        address indexed seller,
        uint256 startPrice,
        uint256 endPrice,
        uint256 startTime,
        uint256 endTime
    );

    event AuctionSuccessful(
        address indexed nft,
        uint256 indexed tokenId,
        address indexed buyer,
        uint256 price
    );

    event AuctionCancelled(address indexed nft, uint256 indexed tokenId);

    /*//////////////////////////////////////////////////////////////
                                 STORAGE
    //////////////////////////////////////////////////////////////*/

    struct Auction {
        address seller;
        uint96 startPrice;
        uint96 endPrice;
        uint48 startTime;
        uint48 endTime;
        bool active;
    }

    /// @notice Mapping from NFT address => tokenId => Auction
    mapping(address => mapping(uint256 => Auction)) public auctions;

    /*//////////////////////////////////////////////////////////////
                            EXTERNAL FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Create a new Dutch auction
    /// @param nft The NFT contract address
    /// @param tokenId The token ID to auction
    /// @param startPrice Starting price (highest)
    /// @param endPrice Ending price (lowest/floor)
    /// @param duration Auction duration in seconds
    function createAuction(
        address nft,
        uint256 tokenId,
        uint256 startPrice,
        uint256 endPrice,
        uint256 duration
    ) external {
        if (startPrice <= endPrice) revert InvalidPriceRange();
        if (duration == 0) revert InvalidDuration();
        if (startPrice > type(uint96).max) revert InvalidPriceRange();
        if (endPrice > type(uint96).max) revert InvalidPriceRange();

        Auction storage auction = auctions[nft][tokenId];
        if (auction.active) revert AuctionAlreadyStarted();

        // Transfer NFT to this contract
        IERC721(nft).transferFrom(msg.sender, address(this), tokenId);

        uint48 startTime = uint48(block.timestamp);
        uint48 endTime = uint48(block.timestamp + duration);

        auctions[nft][tokenId] = Auction({
            seller: msg.sender,
            startPrice: uint96(startPrice),
            endPrice: uint96(endPrice),
            startTime: startTime,
            endTime: endTime,
            active: true
        });

        emit AuctionCreated(
            nft,
            tokenId,
            msg.sender,
            startPrice,
            endPrice,
            startTime,
            endTime
        );
    }

    /// @notice Buy the NFT at the current price
    /// @param nft The NFT contract address
    /// @param tokenId The token ID to buy
    function buy(address nft, uint256 tokenId) external payable {
        Auction storage auction = auctions[nft][tokenId];

        if (!auction.active) revert AuctionEnded();
        if (block.timestamp < auction.startTime) revert AuctionNotStarted();

        uint256 price = getCurrentPrice(nft, tokenId);
        if (msg.value < price) revert InsufficientPayment();

        // Mark as inactive before external calls
        auction.active = false;
        address seller = auction.seller;

        // Transfer NFT to buyer
        IERC721(nft).transferFrom(address(this), msg.sender, tokenId);

        // Pay seller
        (bool success, ) = seller.call{value: price}("");
        if (!success) revert TransferFailed();

        // Refund excess
        if (msg.value > price) {
            (success, ) = msg.sender.call{value: msg.value - price}("");
            if (!success) revert TransferFailed();
        }

        emit AuctionSuccessful(nft, tokenId, msg.sender, price);
    }

    /// @notice Cancel auction and reclaim NFT (only after auction ends with no buyer)
    /// @param nft The NFT contract address
    /// @param tokenId The token ID
    function cancel(address nft, uint256 tokenId) external {
        Auction storage auction = auctions[nft][tokenId];

        if (msg.sender != auction.seller) revert NotSeller();
        if (!auction.active) revert AuctionEnded();
        if (block.timestamp < auction.endTime) revert AuctionStillActive();

        auction.active = false;

        // Return NFT to seller
        IERC721(nft).transferFrom(address(this), msg.sender, tokenId);

        emit AuctionCancelled(nft, tokenId);
    }

    /*//////////////////////////////////////////////////////////////
                             VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Get the current price of an auction
    /// @param nft The NFT contract address
    /// @param tokenId The token ID
    /// @return Current price based on time elapsed
    function getCurrentPrice(
        address nft,
        uint256 tokenId
    ) public view returns (uint256) {
        Auction storage auction = auctions[nft][tokenId];

        if (!auction.active) revert AuctionEnded();
        if (block.timestamp < auction.startTime) revert AuctionNotStarted();

        // If past end time, return floor price
        if (block.timestamp >= auction.endTime) {
            return auction.endPrice;
        }

        uint256 elapsed = block.timestamp - auction.startTime;
        uint256 duration = auction.endTime - auction.startTime;
        uint256 priceDrop = auction.startPrice - auction.endPrice;

        // Linear interpolation: startPrice - (elapsed / duration) * priceDrop
        uint256 discount = (priceDrop * elapsed) / duration;

        return auction.startPrice - discount;
    }

    /// @notice Get full auction details
    /// @param nft The NFT contract address
    /// @param tokenId The token ID
    function getAuction(
        address nft,
        uint256 tokenId
    )
        external
        view
        returns (
            address seller,
            uint256 startPrice,
            uint256 endPrice,
            uint256 startTime,
            uint256 endTime,
            bool active,
            uint256 currentPrice
        )
    {
        Auction storage auction = auctions[nft][tokenId];
        seller = auction.seller;
        startPrice = auction.startPrice;
        endPrice = auction.endPrice;
        startTime = auction.startTime;
        endTime = auction.endTime;
        active = auction.active;

        if (active && block.timestamp >= auction.startTime) {
            currentPrice = getCurrentPrice(nft, tokenId);
        }
    }

    /// @notice Get time remaining in auction
    /// @param nft The NFT contract address
    /// @param tokenId The token ID
    /// @return Seconds remaining, 0 if ended
    function getTimeRemaining(
        address nft,
        uint256 tokenId
    ) external view returns (uint256) {
        Auction storage auction = auctions[nft][tokenId];

        if (!auction.active || block.timestamp >= auction.endTime) {
            return 0;
        }

        return auction.endTime - block.timestamp;
    }
}
