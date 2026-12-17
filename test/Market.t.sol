// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {WorldTestBase} from "./WorldTestBase.sol";
import {IWorld} from "../src/IWorld.sol";
import {Market} from "../src/Market.sol";

contract MarketTest is WorldTestBase {
    Market internal market;

    function setUp() public {
        setUpWorld();
        market = new Market(IWorld(address(world)));
        trackModule(address(market));

        world.seedItems(alice, ITEM_PLANK, 10);
        world.seedItems(bob, ITEM_IRON, 8);
        world.seedItems(carol, ITEM_BREAD, 5);
    }

    function testPostEscrowsItemsInModule() public {
        vm.startPrank(alice);
        world.approve(address(market), true);
        uint256 id = market.post(ITEM_PLANK, 6, ITEM_IRON, 4);
        vm.stopPrank();

        assertEq(id, 0);
        assertEq(market.ordersCount(), 1);
        assertEq(bagOf(alice, ITEM_PLANK), 4);
        assertEq(moduleHeld(address(market), ITEM_PLANK), 6);

        (address seller, uint8 sellItem, uint32 sellAmt, uint8 priceItem, uint32 priceAmt, bool open) =
            market.orders(0);
        assertEq(seller, alice);
        assertEq(sellItem, ITEM_PLANK);
        assertEq(sellAmt, 6);
        assertEq(priceItem, ITEM_IRON);
        assertEq(priceAmt, 4);
        assertTrue(open);
        assertConserved();
    }

    function testFillOrderSwapsEscrowForPrice() public {
        vm.startPrank(alice);
        world.approve(address(market), true);
        uint256 id = market.post(ITEM_PLANK, 6, ITEM_IRON, 4);
        vm.stopPrank();

        // Even if seller revokes approval after escrowing, buyer can still fill!
        vm.prank(alice);
        world.approve(address(market), false);

        vm.startPrank(bob);
        world.approve(address(market), true);
        market.fill(id);
        vm.stopPrank();

        assertEq(bagOf(alice, ITEM_PLANK), 4);
        assertEq(bagOf(alice, ITEM_IRON), 4);
        assertEq(bagOf(bob, ITEM_PLANK), 6);
        assertEq(bagOf(bob, ITEM_IRON), 4);
        assertEq(moduleHeld(address(market), ITEM_PLANK), 0);

        (,,,,, bool open) = market.orders(id);
        assertFalse(open);
        assertConserved();
    }

    function testCancelReturnsEscrowToSeller() public {
        vm.startPrank(alice);
        world.approve(address(market), true);
        uint256 id = market.post(ITEM_PLANK, 5, ITEM_BREAD, 2);
        assertEq(bagOf(alice, ITEM_PLANK), 5);
        assertEq(moduleHeld(address(market), ITEM_PLANK), 5);

        market.cancel(id);
        vm.stopPrank();

        assertEq(bagOf(alice, ITEM_PLANK), 10);
        assertEq(moduleHeld(address(market), ITEM_PLANK), 0);
        (,,,,, bool open) = market.orders(id);
        assertFalse(open);
        assertConserved();
    }

    function testRevertsWithoutApprovalOrBalance() public {
        vm.prank(alice);
        vm.expectRevert("not approved by the owner of the items");
        market.post(ITEM_PLANK, 3, ITEM_IRON, 2);

        vm.startPrank(alice);
        world.approve(address(market), true);
        vm.expectRevert("zero amount");
        market.post(ITEM_PLANK, 0, ITEM_IRON, 2);
        vm.expectRevert("zero amount");
        market.post(ITEM_PLANK, 2, ITEM_IRON, 0);
        vm.expectRevert("not enough");
        market.post(ITEM_PLANK, 11, ITEM_IRON, 2);

        uint256 id = market.post(ITEM_PLANK, 6, ITEM_IRON, 4);
        vm.stopPrank();

        // Buyer without approval cannot fill
        vm.prank(bob);
        vm.expectRevert("not approved by the owner of the items");
        market.fill(id);

        // Buyer without enough price item cannot fill
        vm.startPrank(carol);
        world.approve(address(market), true);
        vm.expectRevert("not enough");
        market.fill(id);
        vm.stopPrank();

        assertConserved();
    }

    function testOrderLifecycleGuards() public {
        vm.expectRevert("zero world");
        new Market(IWorld(address(0)));

        vm.startPrank(alice);
        world.approve(address(market), true);
        uint256 id = market.post(ITEM_PLANK, 4, ITEM_IRON, 3);

        vm.expectRevert("own order");
        market.fill(id);
        vm.stopPrank();

        vm.prank(bob);
        vm.expectRevert("not seller");
        market.cancel(id);

        vm.prank(bob);
        vm.expectRevert("bad order");
        market.fill(99);

        vm.prank(bob);
        vm.expectRevert("bad order");
        market.cancel(99);

        vm.prank(alice);
        market.cancel(id);

        vm.prank(alice);
        vm.expectRevert("order closed");
        market.cancel(id);

        vm.startPrank(bob);
        world.approve(address(market), true);
        vm.expectRevert("order closed");
        market.fill(id);
        vm.stopPrank();

        assertConserved();
    }
}
