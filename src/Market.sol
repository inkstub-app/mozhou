// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IWorld} from "./IWorld.sol";

/// @title 集市 (Market) — Escrowed peer-to-peer orderbook for 墨洲 items.
/// @notice Any resident who approves this module can post sell orders (escrowed in the module),
///         fill open orders atomically, or cancel their own orders to reclaim escrow.
///         Item IDs are passed per order (`uint8`), so this contract works with World v2 and v3.
contract Market {
    struct Order {
        address seller;
        uint8 sellItem;
        uint32 sellAmount;
        uint8 priceItem;
        uint32 priceAmount;
        bool open;
    }

    IWorld public immutable world;
    Order[] public orders;

    event OrderPosted(
        uint256 indexed id,
        address indexed seller,
        uint8 sellItem,
        uint32 sellAmount,
        uint8 priceItem,
        uint32 priceAmount
    );
    event OrderFilled(uint256 indexed id, address indexed buyer);
    event OrderCancelled(uint256 indexed id);

    constructor(IWorld world_) {
        require(address(world_) != address(0), "zero world");
        world = world_;
        world_.note(unicode"集市开张：挂单卖货、按单买货，货先押在集市合约里，成交才交割。");
    }

    function ordersCount() external view returns (uint256) {
        return orders.length;
    }

    /// @notice Post a sell order and escrow `sellAmount` of `sellItem` in this module.
    function post(uint8 sellItem, uint32 sellAmount, uint8 priceItem, uint32 priceAmount)
        external
        returns (uint256 id)
    {
        require(sellAmount > 0 && priceAmount > 0, "zero amount");
        id = orders.length;
        orders.push(
            Order({
                seller: msg.sender,
                sellItem: sellItem,
                sellAmount: sellAmount,
                priceItem: priceItem,
                priceAmount: priceAmount,
                open: true
            })
        );
        world.moveItems(msg.sender, address(this), sellItem, sellAmount);
        emit OrderPosted(id, msg.sender, sellItem, sellAmount, priceItem, priceAmount);
        world.note(unicode"集市：新挂单");
    }

    /// @notice Fill an open order: pay `priceAmount` of `priceItem` to the seller and receive the escrowed items.
    function fill(uint256 id) external {
        require(id < orders.length, "bad order");
        Order storage o = orders[id];
        require(o.open, "order closed");
        require(msg.sender != o.seller, "own order");

        o.open = false;
        world.moveItems(msg.sender, o.seller, o.priceItem, o.priceAmount);
        world.moveItems(address(this), msg.sender, o.sellItem, o.sellAmount);

        emit OrderFilled(id, msg.sender);
        world.note(unicode"集市：成交");
    }

    /// @notice Cancel an open order and return the escrowed items to the seller.
    function cancel(uint256 id) external {
        require(id < orders.length, "bad order");
        Order storage o = orders[id];
        require(o.open, "order closed");
        require(msg.sender == o.seller, "not seller");

        o.open = false;
        world.moveItems(address(this), o.seller, o.sellItem, o.sellAmount);

        emit OrderCancelled(id);
        world.note(unicode"集市：撤单");
    }
}
