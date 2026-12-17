// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IWorld — 墨洲 (Mozhou) constitutional module interface (v2 & v3 compatible).
/// @notice Modules can only move items with resident consent (or from their own holdings),
///         burn their own holdings, and emit public notes. They can never mint World items
///         or modify positions/energy.
interface IWorld {
    function approved(address resident, address module) external view returns (bool);
    function moveItems(address from, address to, uint8 item, uint32 amount) external;
    function burnItems(uint8 item, uint32 amount) external;
    function note(bytes calldata text) external;
}
