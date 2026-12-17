// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IWorld} from "./IWorld.sol";

/// @title 船坞 (Shipyard) — Crafting module-local goods ("船") by burning World resources.
/// @notice Pulls configurable plank (木板) and iron ingot (铁锭) items from an approving caller,
///         burns them permanently in World, and mints a module-local `ships` balance.
///         Demonstrates introducing new goods on top of 墨洲 without violating World conservation.
contract Shipyard {
    IWorld public immutable world;
    uint8 public immutable plankItem;
    uint32 public immutable planksPerShip;
    uint8 public immutable ironItem;
    uint32 public immutable ironPerShip;

    mapping(address => uint256) public ships;
    uint256 public totalShips;

    event ShipBuilt(address indexed builder, uint32 count, uint32 planksBurned, uint32 ironBurned);
    event ShipTransferred(address indexed from, address indexed to, uint256 count);

    constructor(
        IWorld world_,
        uint8 plankItem_,
        uint32 planksPerShip_,
        uint8 ironItem_,
        uint32 ironPerShip_
    ) {
        require(address(world_) != address(0), "zero world");
        require(planksPerShip_ > 0 && ironPerShip_ > 0, "zero cost");
        require(plankItem_ != ironItem_, "same item");

        world = world_;
        plankItem = plankItem_;
        planksPerShip = planksPerShip_;
        ironItem = ironItem_;
        ironPerShip = ironPerShip_;
        world_.note(unicode"船坞开工：用木板和铁锭造船，船是船坞自己的新物品，原料会被销毁。");
    }

    /// @notice Craft `count` ships by pulling and burning `planksPerShip * count` of `plankItem`
    ///         and `ironPerShip * count` of `ironItem` from `msg.sender`.
    function buildShip(uint32 count) external {
        require(count > 0, "zero count");

        uint256 p = uint256(planksPerShip) * count;
        uint256 ir = uint256(ironPerShip) * count;
        require(p <= type(uint32).max && ir <= type(uint32).max, "cost overflow");

        uint32 plankCost = uint32(p);
        uint32 ironCost = uint32(ir);

        world.moveItems(msg.sender, address(this), plankItem, plankCost);
        world.burnItems(plankItem, plankCost);

        world.moveItems(msg.sender, address(this), ironItem, ironCost);
        world.burnItems(ironItem, ironCost);

        ships[msg.sender] += count;
        totalShips += count;

        emit ShipBuilt(msg.sender, count, plankCost, ironCost);
        world.note(unicode"船坞：新船下水");
    }

    /// @notice Transfer module-local ships to another address.
    function transferShip(address to, uint256 count) external {
        require(to != address(0) && to != msg.sender, "bad recipient");
        require(count > 0, "zero count");
        require(ships[msg.sender] >= count, "not enough ships");

        ships[msg.sender] -= count;
        ships[to] += count;

        emit ShipTransferred(msg.sender, to, count);
    }
}
