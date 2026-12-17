// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {WorldTestBase} from "./WorldTestBase.sol";
import {IWorld} from "../src/IWorld.sol";
import {Shipyard} from "../src/Shipyard.sol";

contract ShipyardTest is WorldTestBase {
    Shipyard internal shipyard;

    // Constructor-configured item IDs: using World v3 木板 (10) & 铁锭 (14); works equally with v2 IDs (e.g. 0 & 1)
    uint8 internal constant PLANK_ID = ITEM_PLANK;
    uint8 internal constant IRON_ID = ITEM_IRON;
    uint32 internal constant PLANKS_PER_SHIP = 6;
    uint32 internal constant IRON_PER_SHIP = 2;

    function setUp() public {
        setUpWorld();
        shipyard = new Shipyard(
            IWorld(address(world)), PLANK_ID, PLANKS_PER_SHIP, IRON_ID, IRON_PER_SHIP
        );
        trackModule(address(shipyard));

        world.seedItems(alice, PLANK_ID, 15);
        world.seedItems(alice, IRON_ID, 6);
    }

    function testBuildShipBurnsInputsAndMintsLocalShipsPreservingConservation() public {
        uint256 burnedPlanksBefore = world.burned(PLANK_ID);
        uint256 burnedIronBefore = world.burned(IRON_ID);

        vm.startPrank(alice);
        world.approve(address(shipyard), true);
        shipyard.buildShip(2);
        vm.stopPrank();

        // 2 ships cost 12 planks + 4 iron
        assertEq(bagOf(alice, PLANK_ID), 3);
        assertEq(bagOf(alice, IRON_ID), 2);
        assertEq(moduleHeld(address(shipyard), PLANK_ID), 0);
        assertEq(moduleHeld(address(shipyard), IRON_ID), 0);

        // Burned in World's global books
        assertEq(world.burned(PLANK_ID), burnedPlanksBefore + 12);
        assertEq(world.burned(IRON_ID), burnedIronBefore + 4);

        // Minted in module-local ledger
        assertEq(shipyard.ships(alice), 2);
        assertEq(shipyard.totalShips(), 2);

        // World conservation (`residents + modules + burned == gathered + crafted`) holds strictly
        assertConserved();
    }

    function testTransferShipMovesModuleLocalBalance() public {
        vm.startPrank(alice);
        world.approve(address(shipyard), true);
        shipyard.buildShip(2);
        shipyard.transferShip(bob, 1);
        vm.stopPrank();

        assertEq(shipyard.ships(alice), 1);
        assertEq(shipyard.ships(bob), 1);
        assertEq(shipyard.totalShips(), 2);
        assertConserved();
    }

    function testRevertsWithoutApprovalOrMaterials() public {
        vm.prank(alice);
        vm.expectRevert("not approved by the owner of the items");
        shipyard.buildShip(1);

        vm.startPrank(alice);
        world.approve(address(shipyard), true);
        vm.expectRevert("zero count");
        shipyard.buildShip(0);

        // 3 ships need 18 planks, alice only has 15
        vm.expectRevert("not enough");
        shipyard.buildShip(3);
        vm.stopPrank();

        // Bob has planks (6) and only 1 iron (needs 2)
        world.seedItems(bob, PLANK_ID, 6);
        world.seedItems(bob, IRON_ID, 1);
        vm.startPrank(bob);
        world.approve(address(shipyard), true);
        vm.expectRevert("not enough");
        shipyard.buildShip(1);
        vm.stopPrank();

        assertEq(shipyard.totalShips(), 0);
        assertConserved();
    }

    function testConstructorAndTransferGuards() public {
        vm.expectRevert("zero world");
        new Shipyard(IWorld(address(0)), 10, 6, 14, 2);

        vm.expectRevert("zero cost");
        new Shipyard(IWorld(address(world)), 10, 0, 14, 2);

        vm.expectRevert("zero cost");
        new Shipyard(IWorld(address(world)), 10, 6, 14, 0);

        vm.expectRevert("same item");
        new Shipyard(IWorld(address(world)), 10, 6, 10, 2);

        vm.startPrank(alice);
        world.approve(address(shipyard), true);
        shipyard.buildShip(1);

        vm.expectRevert("bad recipient");
        shipyard.transferShip(address(0), 1);

        vm.expectRevert("bad recipient");
        shipyard.transferShip(alice, 1);

        vm.expectRevert("zero count");
        shipyard.transferShip(bob, 0);

        vm.expectRevert("not enough ships");
        shipyard.transferShip(bob, 2);
        vm.stopPrank();

        assertConserved();
    }
}
