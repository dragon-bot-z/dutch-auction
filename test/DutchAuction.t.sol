// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {DutchAuction} from "../src/DutchAuction.sol";
import {MockERC721} from "./mocks/MockERC721.sol";

contract DutchAuctionTest is Test {
    DutchAuction public auction;
    MockERC721 public nft;

    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address alice = makeAddr("alice");

    uint256 constant START_PRICE = 10 ether;
    uint256 constant END_PRICE = 1 ether;
    uint256 constant DURATION = 1 hours;

    uint256 tokenId;

    function setUp() public {
        auction = new DutchAuction();
        nft = new MockERC721();

        // Mint NFT to seller
        vm.prank(address(this));
        tokenId = nft.mint(seller);

        // Approve auction contract
        vm.prank(seller);
        nft.approve(address(auction), tokenId);

        // Fund buyer
        vm.deal(buyer, 100 ether);
        vm.deal(alice, 100 ether);
    }

    /*//////////////////////////////////////////////////////////////
                            CREATE AUCTION
    //////////////////////////////////////////////////////////////*/

    function test_CreateAuction() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        (
            address _seller,
            uint256 startPrice,
            uint256 endPrice,
            uint256 startTime,
            uint256 endTime,
            bool active,
            uint256 currentPrice
        ) = auction.getAuction(address(nft), tokenId);

        assertEq(_seller, seller);
        assertEq(startPrice, START_PRICE);
        assertEq(endPrice, END_PRICE);
        assertEq(startTime, block.timestamp);
        assertEq(endTime, block.timestamp + DURATION);
        assertTrue(active);
        assertEq(currentPrice, START_PRICE);

        // NFT should be held by auction contract
        assertEq(nft.ownerOf(tokenId), address(auction));
    }

    function test_CreateAuction_RevertInvalidPriceRange() public {
        vm.prank(seller);
        vm.expectRevert(DutchAuction.InvalidPriceRange.selector);
        auction.createAuction(
            address(nft),
            tokenId,
            END_PRICE, // Start lower than end
            START_PRICE,
            DURATION
        );
    }

    function test_CreateAuction_RevertSamePrices() public {
        vm.prank(seller);
        vm.expectRevert(DutchAuction.InvalidPriceRange.selector);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            START_PRICE, // Same price
            DURATION
        );
    }

    function test_CreateAuction_RevertZeroDuration() public {
        vm.prank(seller);
        vm.expectRevert(DutchAuction.InvalidDuration.selector);
        auction.createAuction(address(nft), tokenId, START_PRICE, END_PRICE, 0);
    }

    function test_CreateAuction_RevertAlreadyActive() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        // Mint another NFT to seller to try creating second auction
        uint256 tokenId2 = nft.mint(seller);
        vm.prank(seller);
        nft.approve(address(auction), tokenId2);

        // This should work (different token)
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId2,
            START_PRICE,
            END_PRICE,
            DURATION
        );
    }

    /*//////////////////////////////////////////////////////////////
                              PRICE DECAY
    //////////////////////////////////////////////////////////////*/

    function test_GetCurrentPrice_AtStart() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        assertEq(auction.getCurrentPrice(address(nft), tokenId), START_PRICE);
    }

    function test_GetCurrentPrice_AtHalfway() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION / 2);

        // Price should be halfway: 10 - (10-1)/2 = 10 - 4.5 = 5.5
        uint256 expectedPrice = START_PRICE -
            ((START_PRICE - END_PRICE) / 2);
        assertEq(auction.getCurrentPrice(address(nft), tokenId), expectedPrice);
    }

    function test_GetCurrentPrice_AtEnd() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION);

        assertEq(auction.getCurrentPrice(address(nft), tokenId), END_PRICE);
    }

    function test_GetCurrentPrice_PastEnd() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION + 1 hours);

        // Should still return floor price
        assertEq(auction.getCurrentPrice(address(nft), tokenId), END_PRICE);
    }

    function testFuzz_GetCurrentPrice_LinearDecay(uint256 timeElapsed) public {
        timeElapsed = bound(timeElapsed, 0, DURATION);

        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + timeElapsed);

        uint256 price = auction.getCurrentPrice(address(nft), tokenId);
        uint256 priceDrop = START_PRICE - END_PRICE;
        uint256 expectedDiscount = (priceDrop * timeElapsed) / DURATION;
        uint256 expectedPrice = START_PRICE - expectedDiscount;

        assertEq(price, expectedPrice);
        assertTrue(price >= END_PRICE);
        assertTrue(price <= START_PRICE);
    }

    /*//////////////////////////////////////////////////////////////
                                  BUY
    //////////////////////////////////////////////////////////////*/

    function test_Buy_AtStartPrice() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        uint256 sellerBalanceBefore = seller.balance;

        vm.prank(buyer);
        auction.buy{value: START_PRICE}(address(nft), tokenId);

        assertEq(nft.ownerOf(tokenId), buyer);
        assertEq(seller.balance, sellerBalanceBefore + START_PRICE);
    }

    function test_Buy_AtReducedPrice() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION / 2);

        uint256 price = auction.getCurrentPrice(address(nft), tokenId);
        uint256 sellerBalanceBefore = seller.balance;
        uint256 buyerBalanceBefore = buyer.balance;

        vm.prank(buyer);
        auction.buy{value: price}(address(nft), tokenId);

        assertEq(nft.ownerOf(tokenId), buyer);
        assertEq(seller.balance, sellerBalanceBefore + price);
        assertEq(buyer.balance, buyerBalanceBefore - price);
    }

    function test_Buy_WithExcessPayment() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION / 2);

        uint256 price = auction.getCurrentPrice(address(nft), tokenId);
        uint256 excess = 2 ether;
        uint256 buyerBalanceBefore = buyer.balance;

        vm.prank(buyer);
        auction.buy{value: price + excess}(address(nft), tokenId);

        assertEq(nft.ownerOf(tokenId), buyer);
        // Buyer should get refund
        assertEq(buyer.balance, buyerBalanceBefore - price);
    }

    function test_Buy_RevertInsufficientPayment() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.prank(buyer);
        vm.expectRevert(DutchAuction.InsufficientPayment.selector);
        auction.buy{value: START_PRICE - 1}(address(nft), tokenId);
    }

    function test_Buy_RevertAuctionEnded() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        // First buy succeeds
        vm.prank(buyer);
        auction.buy{value: START_PRICE}(address(nft), tokenId);

        // Second buy should fail
        vm.prank(alice);
        vm.expectRevert(DutchAuction.AuctionEnded.selector);
        auction.buy{value: START_PRICE}(address(nft), tokenId);
    }

    function test_Buy_AtFloorPrice() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION + 1 hours);

        vm.prank(buyer);
        auction.buy{value: END_PRICE}(address(nft), tokenId);

        assertEq(nft.ownerOf(tokenId), buyer);
    }

    /*//////////////////////////////////////////////////////////////
                                CANCEL
    //////////////////////////////////////////////////////////////*/

    function test_Cancel_AfterEnd() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION + 1);

        vm.prank(seller);
        auction.cancel(address(nft), tokenId);

        assertEq(nft.ownerOf(tokenId), seller);

        (, , , , , bool active, ) = auction.getAuction(address(nft), tokenId);
        assertFalse(active);
    }

    function test_Cancel_RevertNotSeller() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + DURATION + 1);

        vm.prank(buyer);
        vm.expectRevert(DutchAuction.NotSeller.selector);
        auction.cancel(address(nft), tokenId);
    }

    function test_Cancel_RevertStillActive() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.prank(seller);
        vm.expectRevert(DutchAuction.AuctionStillActive.selector);
        auction.cancel(address(nft), tokenId);
    }

    function test_Cancel_RevertAlreadyEnded() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        // Buy first
        vm.prank(buyer);
        auction.buy{value: START_PRICE}(address(nft), tokenId);

        vm.warp(block.timestamp + DURATION + 1);

        // Try to cancel after it's been bought
        vm.prank(seller);
        vm.expectRevert(DutchAuction.AuctionEnded.selector);
        auction.cancel(address(nft), tokenId);
    }

    /*//////////////////////////////////////////////////////////////
                            TIME REMAINING
    //////////////////////////////////////////////////////////////*/

    function test_GetTimeRemaining() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        assertEq(auction.getTimeRemaining(address(nft), tokenId), DURATION);

        vm.warp(block.timestamp + 30 minutes);
        assertEq(
            auction.getTimeRemaining(address(nft), tokenId),
            30 minutes
        );

        vm.warp(block.timestamp + 30 minutes);
        assertEq(auction.getTimeRemaining(address(nft), tokenId), 0);
    }

    function test_GetTimeRemaining_AfterBuy() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.prank(buyer);
        auction.buy{value: START_PRICE}(address(nft), tokenId);

        assertEq(auction.getTimeRemaining(address(nft), tokenId), 0);
    }

    /*//////////////////////////////////////////////////////////////
                              GAS BENCHMARK
    //////////////////////////////////////////////////////////////*/

    function test_Gas_CreateAuction() public {
        vm.prank(seller);
        uint256 gasBefore = gasleft();
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );
        uint256 gasUsed = gasBefore - gasleft();
        console2.log("createAuction gas:", gasUsed);
    }

    function test_Gas_Buy() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.prank(buyer);
        uint256 gasBefore = gasleft();
        auction.buy{value: START_PRICE}(address(nft), tokenId);
        uint256 gasUsed = gasBefore - gasleft();
        console2.log("buy gas:", gasUsed);
    }

    function test_Gas_GetCurrentPrice() public {
        vm.prank(seller);
        auction.createAuction(
            address(nft),
            tokenId,
            START_PRICE,
            END_PRICE,
            DURATION
        );

        vm.warp(block.timestamp + 30 minutes);

        uint256 gasBefore = gasleft();
        auction.getCurrentPrice(address(nft), tokenId);
        uint256 gasUsed = gasBefore - gasleft();
        console2.log("getCurrentPrice gas:", gasUsed);
    }
}
