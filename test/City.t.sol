// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {WorldTestBase} from "./WorldTestBase.sol";
import {IWorld} from "../src/IWorld.sol";
import {City} from "../src/City.sol";

contract CityTest is WorldTestBase {
    City internal city;
    uint32 internal constant DAILY_TAX = 2;

    function setUp() public {
        setUpWorld();
        world.seedItems(alice, ITEM_BREAD, 10);
        world.seedItems(bob, ITEM_BREAD, 10);
        world.seedItems(carol, ITEM_GOLD, 6);

        vm.prank(founder);
        city = new City(IWorld(address(world)), unicode"临安城", ITEM_BREAD, DAILY_TAX);
        trackModule(address(city));
    }

    function testJoinRequiresApprovalAndCollectsDailyTax() public {
        assertEq(city.mayor(), founder);

        vm.prank(alice);
        vm.expectRevert("approve city first");
        city.joinCity();

        vm.startPrank(alice);
        world.approve(address(city), true);
        city.joinCity();
        vm.expectRevert("already member");
        city.joinCity();
        vm.stopPrank();

        assertTrue(city.isMember(alice));
        assertEq(city.memberCount(), 1);

        // Before a full day passes, no tax is due
        vm.warp(block.timestamp + 12 hours);
        (uint32 due, uint256 daysElapsed) = city.taxDue(alice);
        assertEq(due, 0);
        assertEq(daysElapsed, 0);
        vm.expectRevert("no tax due");
        city.collectTax(alice);

        // After 2.5 days, 2 whole days of tax (4 bread) are collected; 0.5 day remainder is preserved
        vm.warp(block.timestamp + 2 days);
        (due, daysElapsed) = city.taxDue(alice);
        assertEq(due, 4);
        assertEq(daysElapsed, 2);

        vm.prank(alice);
        uint32 paid = city.payTax();
        assertEq(paid, 4);
        assertEq(bagOf(alice, ITEM_BREAD), 6);
        assertEq(city.treasury(ITEM_BREAD), 4);
        assertEq(moduleHeld(address(city), ITEM_BREAD), 4);

        // Another 12 hours completes the 3rd day
        vm.warp(block.timestamp + 12 hours);
        paid = city.collectTax(alice);
        assertEq(paid, 2);
        assertEq(city.treasury(ITEM_BREAD), 6);
        assertConserved();
    }

    function testMayorCanGrantTreasuryItemsToMembers() public {
        vm.startPrank(alice);
        world.approve(address(city), true);
        city.joinCity();
        vm.stopPrank();

        vm.startPrank(bob);
        world.approve(address(city), true);
        city.joinCity();
        vm.stopPrank();

        vm.warp(block.timestamp + 2 days);
        city.collectTax(alice); // +4 bread
        city.collectTax(bob); // +4 bread
        assertEq(city.treasury(ITEM_BREAD), 8);

        // Non-mayor cannot grant
        vm.prank(alice);
        vm.expectRevert("only mayor");
        city.grant(bob, ITEM_BREAD, 3);

        // Mayor cannot grant to non-member
        vm.prank(founder);
        vm.expectRevert("recipient not member");
        city.grant(carol, ITEM_BREAD, 3);

        // Creator mayor grants 5 bread to bob
        vm.prank(founder);
        city.grant(bob, ITEM_BREAD, 5);

        assertEq(city.treasury(ITEM_BREAD), 3);
        assertEq(moduleHeld(address(city), ITEM_BREAD), 3);
        assertEq(bagOf(bob, ITEM_BREAD), 11); // 10 - 4 + 5
        assertConserved();
    }

    function testMembersCanElectNewMayorAndDonate() public {
        vm.startPrank(alice);
        world.approve(address(city), true);
        city.joinCity();
        vm.stopPrank();

        vm.startPrank(bob);
        world.approve(address(city), true);
        city.joinCity();
        vm.stopPrank();

        vm.startPrank(carol);
        world.approve(address(city), true);
        city.joinCity();
        city.donate(ITEM_GOLD, 4);
        vm.stopPrank();

        assertEq(city.memberCount(), 3);
        assertEq(city.treasury(ITEM_GOLD), 4);

        // 1 of 3 votes is not a majority
        vm.prank(alice);
        city.vote(alice);
        assertEq(city.mayor(), founder);
        assertEq(city.votes(alice), 1);

        // Changing vote updates tallies cleanly
        vm.prank(alice);
        city.vote(bob);
        assertEq(city.votes(alice), 0);
        assertEq(city.votes(bob), 1);
        assertEq(city.mayor(), founder);

        // 2 of 3 votes (> 50%) elects bob as new mayor!
        vm.prank(carol);
        city.vote(bob);
        assertEq(city.votes(bob), 2);
        assertEq(city.mayor(), bob);

        // Former mayor can no longer grant; newly elected mayor can
        vm.prank(founder);
        vm.expectRevert("only mayor");
        city.grant(alice, ITEM_GOLD, 2);

        vm.prank(bob);
        city.grant(alice, ITEM_GOLD, 3);
        assertEq(bagOf(alice, ITEM_GOLD), 3);
        assertEq(city.treasury(ITEM_GOLD), 1);
        assertConserved();
    }

    function testLeavingIsAlwaysPossibleEvenWithUnpaidTaxOrRevokedApproval() public {
        // Carol has 0 bread (cannot pay bread tax)
        vm.startPrank(carol);
        world.approve(address(city), true);
        city.joinCity();
        city.vote(carol);

        // 10 days pass: carol owes 20 bread that she does not have, and she also revokes World approval
        vm.warp(block.timestamp + 10 days);
        world.approve(address(city), false);
        vm.stopPrank();

        // Tax collection fails because consent was revoked
        vm.expectRevert("not approved by the owner of the items");
        city.collectTax(carol);

        // Leaving still succeeds unconditionally
        vm.prank(carol);
        city.leaveCity();

        assertFalse(city.isMember(carol));
        assertEq(city.memberCount(), 0);
        assertEq(city.votes(carol), 0);
        (uint32 due,) = city.taxDue(carol);
        assertEq(due, 0);
        assertConserved();
    }

    function testConstructorAndGuardReverts() public {
        vm.expectRevert("zero world");
        new City(IWorld(address(0)), "x", ITEM_BREAD, 1);

        vm.expectRevert("zero tax");
        new City(IWorld(address(world)), "x", ITEM_BREAD, 0);

        vm.prank(alice);
        vm.expectRevert("not member");
        city.leaveCity();

        vm.prank(alice);
        vm.expectRevert("not member");
        city.vote(alice);
    }

    function testVotesForAMemberWhoLeftDoNotCountAfterRejoining() public {
        address[3] memory ms = [alice, bob, carol];
        for (uint256 i = 0; i < 3; i++) {
            vm.startPrank(ms[i]);
            world.approve(address(city), true);
            city.joinCity();
            vm.stopPrank();
        }
        vm.prank(bob);
        city.vote(alice);
        assertEq(city.votes(alice), 1);
        vm.prank(alice);
        city.leaveCity();
        vm.prank(alice);
        city.joinCity();
        assertEq(city.votes(alice), 0);
        // bob can still change his vote without underflow
        vm.prank(bob);
        city.vote(carol);
        assertEq(city.votes(carol), 1);
    }
}
