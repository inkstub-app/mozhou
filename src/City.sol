// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IWorld} from "./IWorld.sol";

/// @title 城邦 (City) — Consent-based law, daily taxation, and public treasury for 墨洲.
/// @notice Residents opt into the city's law by calling `world.approve(city, true)` and `joinCity()`.
///         Each elapsed day accrues `dailyTax` of `taxItem`, payable into the module's treasury.
///         The creator starts as mayor, and active members can elect a new mayor by simple majority (>50%).
///         The mayor can grant treasury items to members. Leaving is unconditionally possible at any time.
contract City {
    IWorld public immutable world;
    uint8 public immutable taxItem;
    uint32 public immutable dailyTax;

    string public name;
    address public mayor;
    uint256 public memberCount;

    mapping(address => bool) public isMember;
    mapping(address => uint256) public lastTaxedAt;
    mapping(uint8 => uint32) public treasury;

    mapping(address => address) public voteOf;
    mapping(address => uint256) internal voteEpoch; // candidate's membership epoch the vote was cast in
    mapping(address => uint256) public epoch; // bumps each time someone joins, so votes for a past membership stop counting
    mapping(address => mapping(uint256 => uint256)) internal tallies;

    event MemberJoined(address indexed member);
    event MemberLeft(address indexed member);
    event TaxPaid(address indexed member, uint8 indexed item, uint32 amount, uint256 daysPaid);
    event Donated(address indexed member, uint8 indexed item, uint32 amount);
    event Granted(address indexed mayor, address indexed to, uint8 indexed item, uint32 amount);
    event Voted(address indexed voter, address indexed candidate);
    event MayorElected(address indexed newMayor);

    constructor(IWorld world_, string memory name_, uint8 taxItem_, uint32 dailyTax_) {
        require(address(world_) != address(0), "zero world");
        require(dailyTax_ > 0, "zero tax");
        world = world_;
        name = name_;
        taxItem = taxItem_;
        dailyTax = dailyTax_;
        mayor = msg.sender;
        world_.note(bytes.concat(bytes(name_), unicode" 建城：自愿入城，每天交税入国库，执政官由成员过半数选出，随时可以离开。"));
    }

    /// @notice Join the city. Caller must have approved this module in World first.
    function joinCity() external {
        require(!isMember[msg.sender], "already member");
        require(world.approved(msg.sender, address(this)), "approve city first");

        isMember[msg.sender] = true;
        epoch[msg.sender] += 1;
        lastTaxedAt[msg.sender] = block.timestamp;
        memberCount += 1;

        emit MemberJoined(msg.sender);
        world.note(unicode"城邦：新居民入城");
    }

    /// @notice Leave the city at any time. Never reverts due to unpaid tax or revoked World approval.
    function leaveCity() external {
        require(isMember[msg.sender], "not member");

        isMember[msg.sender] = false;
        lastTaxedAt[msg.sender] = 0;
        memberCount -= 1;

        _clearVote(msg.sender);

        emit MemberLeft(msg.sender);
        world.note(unicode"城邦：居民退城");
    }

    /// @notice View accrued daily tax for `member`.
    function taxDue(address member) public view returns (uint32 amount, uint256 daysElapsed) {
        if (!isMember[member]) return (0, 0);
        daysElapsed = (block.timestamp - lastTaxedAt[member]) / 1 days;
        uint256 total = daysElapsed * uint256(dailyTax);
        require(total <= type(uint32).max, "tax overflow");
        amount = uint32(total);
    }

    /// @notice Collect accrued whole-day tax from `member` into the city's treasury.
    function collectTax(address member) public returns (uint32 amount) {
        require(isMember[member], "not member");
        uint256 daysElapsed;
        (amount, daysElapsed) = taxDue(member);
        require(daysElapsed > 0, "no tax due");

        lastTaxedAt[member] += daysElapsed * 1 days;
        treasury[taxItem] += amount;
        world.moveItems(member, address(this), taxItem, amount);

        emit TaxPaid(member, taxItem, amount, daysElapsed);
        world.note(unicode"城邦：缴税入库");
    }

    /// @notice Convenience wrapper for a member to pay their own accrued daily tax.
    function payTax() external returns (uint32 amount) {
        return collectTax(msg.sender);
    }

    /// @notice Voluntary contribution of any item into the city treasury by a member.
    function donate(uint8 item, uint32 amount) external {
        require(isMember[msg.sender], "not member");
        require(amount > 0, "zero amount");

        treasury[item] += amount;
        world.moveItems(msg.sender, address(this), item, amount);

        emit Donated(msg.sender, item, amount);
    }

    /// @notice Cast or clear (`address(0)`) a vote for mayor. Strict majority (>50% of members) elects a new mayor.
    function vote(address candidate) external {
        require(isMember[msg.sender], "not member");
        require(candidate == address(0) || isMember[candidate], "candidate not member");

        _clearVote(msg.sender);
        emit Voted(msg.sender, candidate);

        if (candidate != address(0)) {
            uint256 e = epoch[candidate];
            voteOf[msg.sender] = candidate;
            voteEpoch[msg.sender] = e;
            uint256 tally = tallies[candidate][e] + 1;
            tallies[candidate][e] = tally;
            if (tally * 2 > memberCount && mayor != candidate) {
                mayor = candidate;
                emit MayorElected(candidate);
                world.note(unicode"城邦：选出新执政官");
            }
        }
    }

    /// @notice Grant items from the city's treasury to an active member. Callable only by the mayor.
    function grant(address to, uint8 item, uint32 amount) external {
        require(msg.sender == mayor, "only mayor");
        require(isMember[to], "recipient not member");
        require(amount > 0, "zero amount");
        require(treasury[item] >= amount, "insufficient treasury");

        treasury[item] -= amount;
        world.moveItems(address(this), to, item, amount);

        emit Granted(msg.sender, to, item, amount);
        world.note(unicode"城邦：国库拨款");
    }

    /// @notice Current votes for `candidate` (only votes cast during their current membership count).
    function votes(address candidate) public view returns (uint256) {
        return tallies[candidate][epoch[candidate]];
    }

    function _clearVote(address voter) internal {
        address prev = voteOf[voter];
        if (prev != address(0)) {
            tallies[prev][voteEpoch[voter]] -= 1;
            delete voteOf[voter];
        }
    }
}
