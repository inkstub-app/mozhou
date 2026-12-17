// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {World} from "./fixtures/World.sol";

/// @notice Test harness subclassing the real World.sol fixture only to seed resident bags
///         while keeping `gathered` balanced so conservation checks remain exact.
contract TestWorld is World {
    constructor(bytes32 s) World(s) {}

    function seedItems(address who, uint8 item, uint32 amount) external {
        bag[who][item] += amount;
        gathered[item] += amount;
    }

    function place(address who, int32 x, int32 y) external {
        people[who].x = x;
        people[who].y = y;
    }
}

abstract contract WorldTestBase is Test {
    // World v3 item IDs (also works with any uint8 item IDs)
    uint8 internal constant ITEM_WOOD = 0; // 木材
    uint8 internal constant ITEM_STONE = 1; // 石头
    uint8 internal constant ITEM_FISH = 2; // 鱼
    uint8 internal constant ITEM_BERRY = 3; // 浆果
    uint8 internal constant ITEM_PLANK = 10; // 木板
    uint8 internal constant ITEM_IRON = 14; // 铁锭
    uint8 internal constant ITEM_GOLD = 16; // 金锭
    uint8 internal constant ITEM_BREAD = 17; // 面包

    TestWorld internal world;
    address[] internal trackedModules;

    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");
    address internal founder = makeAddr("founder");

    function setUpWorld() internal {
        vm.warp(1_000_000);
        world = new TestWorld(keccak256("mozhou"));

        vm.prank(alice);
        world.join("alice");
        vm.prank(bob);
        world.join("bob");
        vm.prank(carol);
        world.join("carol");
        vm.prank(founder);
        world.join("founder");
    }

    function trackModule(address m) internal {
        trackedModules.push(m);
    }

    function bagOf(address who, uint8 item) internal view returns (uint32) {
        return world.itemsOf(who)[item];
    }

    function moduleHeld(address m, uint8 item) internal view returns (uint32) {
        return world.moduleItems(m)[item];
    }

    /// @notice Verify the constitutional conservation law across all 22 items:
    ///         `residents + modules + burned == gathered + crafted`.
    function assertConserved() internal view {
        assertConservedOn(world);
    }

    function assertConservedOn(World w) internal view {
        World.View[] memory rs = w.residentsPage(0, 1000);
        uint8 nItems = w.ITEMS();
        for (uint8 item = 0; item < nItems; item++) {
            uint256 sum;
            for (uint256 i = 0; i < rs.length; i++) {
                sum += rs[i].items[item];
            }
            for (uint256 i = 0; i < trackedModules.length; i++) {
                sum += w.moduleItems(trackedModules[i])[item];
            }
            sum += w.burned(item);
            assertEq(sum, w.gathered(item) + w.crafted(item), "world conservation violated");
        }
    }
}
