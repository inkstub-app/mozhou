// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {World} from "./fixtures/World.sol";
import {IWorld} from "../src/IWorld.sol";
import {Market} from "../src/Market.sol";
import {City} from "../src/City.sol";
import {Shipyard} from "../src/Shipyard.sol";

/// @notice End-to-end integration test against an unmodified `new World(...)` instance:
///         residents walk across the terrain, gather raw resources, craft planks, trade via Market,
///         pay tax & receive grants via City, and build a ship via Shipyard while World's
///         conservation books stay strictly balanced.
contract IntegrationTest is Test {
    uint8 constant WOOD = 0;
    uint8 constant STONE = 1;
    uint8 constant PLANK = 10;

    World internal rawWorld;
    Market internal market;
    City internal city;
    Shipyard internal shipyard;

    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    function _matchesTarget(uint256 idx, uint8 item) internal view returns (bool) {
        uint8 tr = rawWorld.terrainAt(int32(uint32(idx % 48)), int32(uint32(idx / 48)));
        if (item == WOOD) return tr == 6 || tr == 7; // FOREST or DENSE
        return tr == 8 || tr == 9; // HILLS or MOUNTAIN
    }

    function _stepIdx(uint256 idx, uint8 d) internal view returns (bool valid, uint256 nextIdx) {
        int32 nx = int32(uint32(idx % 48)) + (d == 1 ? int32(1) : d == 3 ? int32(-1) : int32(0));
        int32 ny = int32(uint32(idx / 48)) + (d == 2 ? int32(1) : d == 0 ? int32(-1) : int32(0));
        if (nx < 0 || nx >= 48 || ny < 0 || ny >= 48) return (false, 0);
        if (rawWorld.terrainAt(nx, ny) <= 1) return (false, 0); // water
        return (true, uint256(uint32(ny)) * 48 + uint256(uint32(nx)));
    }

    function _findPath(uint256 startIdx, uint8 item)
        internal
        view
        returns (uint8[] memory rev, uint256 steps)
    {
        bool[] memory visited = new bool[](2304);
        uint256[] memory parent = new uint256[](2304);
        uint8[] memory moveDir = new uint8[](2304);
        uint256[] memory queue = new uint256[](2304);

        visited[startIdx] = true;
        queue[0] = startIdx;
        uint256 head = 0;
        uint256 tail = 1;
        uint256 goalIdx = type(uint256).max;

        while (head < tail) {
            uint256 cur = queue[head++];
            if (_matchesTarget(cur, item)) {
                goalIdx = cur;
                break;
            }
            for (uint8 d = 0; d < 4; d++) {
                (bool ok, uint256 nIdx) = _stepIdx(cur, d);
                if (!ok || visited[nIdx]) continue;
                visited[nIdx] = true;
                parent[nIdx] = cur;
                moveDir[nIdx] = d;
                queue[tail++] = nIdx;
            }
        }
        require(goalIdx != type(uint256).max, "resource unreachable");

        rev = new uint8[](2304);
        for (uint256 cur = goalIdx; cur != startIdx; cur = parent[cur]) {
            rev[steps++] = moveDir[cur];
        }
    }

    function _walkAndGather(address who, uint8 item, uint32 count) internal {
        World.View memory r = rawWorld.resident(who);
        uint256 startIdx = uint256(uint32(r.y)) * 48 + uint256(uint32(r.x));
        (uint8[] memory rev, uint256 steps) = _findPath(startIdx, item);

        vm.startPrank(who);
        for (uint256 i = steps; i > 0; i--) {
            if (rawWorld.resident(who).energy < 5) {
                vm.warp(block.timestamp + 3000);
            }
            rawWorld.move(rev[i - 1]);
        }
        for (uint32 k = 0; k < count; k++) {
            vm.warp(block.timestamp + 300);
            rawWorld.gather();
        }
        vm.stopPrank();
    }

    function testEndToEndOnUnmodifiedWorld() public {
        vm.warp(1_000_000);
        rawWorld = new World(keccak256("mozhou"));

        vm.prank(alice);
        rawWorld.join("alice");
        vm.prank(bob);
        rawWorld.join("bob");

        market = new Market(IWorld(address(rawWorld)));
        vm.prank(alice);
        city = new City(IWorld(address(rawWorld)), unicode"墨城", PLANK, 2);
        shipyard = new Shipyard(IWorld(address(rawWorld)), PLANK, 4, STONE, 2);

        // Alice gathers wood & crafts planks (recipe 0: 1 WOOD -> 2 PLANK)
        _walkAndGather(alice, WOOD, 5);
        vm.prank(alice);
        rawWorld.craft(0, 5); // 10 PLANK

        // Bob gathers stone
        _walkAndGather(bob, STONE, 5);

        // 1. Trade on Market: Alice sells 4 PLANK for 3 STONE; Bob fills
        vm.startPrank(alice);
        rawWorld.approve(address(market), true);
        uint256 orderId = market.post(PLANK, 4, STONE, 3);
        vm.stopPrank();

        vm.startPrank(bob);
        rawWorld.approve(address(market), true);
        market.fill(orderId);
        vm.stopPrank();

        // 2. City: Alice & Bob join, Bob pays 1 day tax (2 PLANK), Mayor Alice grants 2 PLANK to herself
        vm.startPrank(alice);
        rawWorld.approve(address(city), true);
        city.joinCity();
        vm.stopPrank();

        vm.startPrank(bob);
        rawWorld.approve(address(city), true);
        city.joinCity();
        vm.stopPrank();

        vm.warp(block.timestamp + 1 days);
        city.collectTax(bob); // Bob: 4 -> 2 PLANK; Treasury: 2 PLANK
        vm.prank(alice);
        city.grant(alice, PLANK, 2); // Alice: 6 -> 8 PLANK

        // 3. Shipyard: Alice burns 4 PLANK + 2 STONE to build 1 ship
        vm.startPrank(alice);
        rawWorld.approve(address(shipyard), true);
        shipyard.buildShip(1);
        vm.stopPrank();

        assertEq(shipyard.ships(alice), 1);
        assertEq(rawWorld.itemsOf(alice)[PLANK], 4);
        assertEq(rawWorld.itemsOf(alice)[STONE], 1);

        // Verify global World conservation across all 22 items
        World.View[] memory rs = rawWorld.residentsPage(0, 100);
        for (uint8 item = 0; item < rawWorld.ITEMS(); item++) {
            uint256 sum;
            for (uint256 i = 0; i < rs.length; i++) sum += rs[i].items[item];
            sum += rawWorld.moduleItems(address(market))[item];
            sum += rawWorld.moduleItems(address(city))[item];
            sum += rawWorld.moduleItems(address(shipyard))[item];
            sum += rawWorld.burned(item);
            assertEq(sum, rawWorld.gathered(item) + rawWorld.crafted(item));
        }
    }
}
