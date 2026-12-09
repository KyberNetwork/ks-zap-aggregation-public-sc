// SPDX-License-Identifier: MIT
pragma solidity 0.8.38;

import {ERC721Permit} from './base/ERC721Permit.sol';
import {IKSSafeAccountHub} from './interfaces/IKSSafeAccountHub.sol';

import {ISettlementContext} from 'ks-allowance-hub/src/interfaces/base/ISettlementContext.sol';

import {ISafe} from './vendors/safe-smart-account/ISafe.sol';
import {ISafeProxyFactory} from './vendors/safe-smart-account/ISafeProxyFactory.sol';

import {Common} from 'ks-common-sc/src/base/Common.sol';

import {ERC721Holder} from 'openzeppelin-contracts/contracts/token/ERC721/utils/ERC721Holder.sol';
import {
  ReentrancyGuardTransient
} from 'openzeppelin-contracts/contracts/utils/ReentrancyGuardTransient.sol';
import {TransientSlot} from 'openzeppelin-contracts/contracts/utils/TransientSlot.sol';

/// @title KSSafeAccountHub
/// @notice Creates Safe Accounts owned through an ERC721 token. While it holds the token of a Safe
/// Account, the flash loan adapter can make that Safe Account delegatecall one contract and then
/// transfer the token.
/// @dev While an order of the allowance hub is being settled, the token can only be transferred to
/// or from this contract.
contract KSSafeAccountHub is
  IKSSafeAccountHub,
  ERC721Permit,
  ERC721Holder,
  ReentrancyGuardTransient,
  Common
{
  using TransientSlot for *;

  /// @dev Base of the transient slots that mark the Safe Accounts executed in the transaction
  bytes32 private constant EXECUTED_SLOT = bytes32(erc7201('ks.safe-account-hub.executed'));

  /// @dev Factory of the Safe Account proxies
  ISafeProxyFactory internal immutable SAFE_PROXY_FACTORY;

  /// @dev Singleton of the Safe Account proxies
  address internal immutable SAFE_SINGLETON;

  /// @notice Marker of the start and the end of the owner list of a Safe Account
  address public constant SENTINEL_OWNERS = address(0x1);

  /// @dev Allowance hub whose settlement restricts the transfers of the token
  address internal immutable ALLOWANCE_HUB;

  /// @dev Flash loan adapter, the only account allowed to call {execute}
  address internal immutable FLASH_LOAN_ADAPTER;

  /// @inheritdoc IKSSafeAccountHub
  uint256 public nextTokenId = 1;

  /// @inheritdoc IKSSafeAccountHub
  mapping(address safe => uint256 tokenId) public safeToTokenId;

  /// @inheritdoc IKSSafeAccountHub
  mapping(uint256 tokenId => address safe) public tokenIdToSafe;

  /**
   * @param _allowanceHub Allowance hub whose settlement restricts the transfers of the token
   * @param _flashLoanAdapter Flash loan adapter, the only account allowed to call {execute}
   * @param _safeProxyFactory Factory of the Safe Account proxies
   * @param _safeSingleton Singleton of the Safe Account proxies
   * @param name Name of the ERC721 token
   * @param symbol Symbol of the ERC721 token
   */
  constructor(
    address _allowanceHub,
    address _flashLoanAdapter,
    address _safeProxyFactory,
    address _safeSingleton,
    string memory name,
    string memory symbol
  )
    ERC721Permit(name, symbol)
    checkAddress(_allowanceHub)
    checkAddress(_flashLoanAdapter)
    checkAddress(_safeProxyFactory)
    checkAddress(_safeSingleton)
  {
    ALLOWANCE_HUB = _allowanceHub;
    FLASH_LOAN_ADAPTER = _flashLoanAdapter;
    SAFE_PROXY_FACTORY = ISafeProxyFactory(_safeProxyFactory);
    SAFE_SINGLETON = _safeSingleton;
  }

  /// @inheritdoc IKSSafeAccountHub
  function createSafe(address owner, uint256 saltNonce) external returns (address safe) {
    // This contract is the only owner of the Safe Account and stays so. Its module transactions
    // act for the holder of the token.
    address[] memory owners = new address[](1);
    owners[0] = address(this);

    bytes memory initializer = abi.encodeCall(
      ISafe.setup, (owners, 1, address(0), '', address(0), address(0), 0, payable(address(0)))
    );

    // The salt is `uint256(keccak256(abi.encode(caller, saltNonce)))`. It holds the caller, so
    // another account cannot take the address of the Safe Account.
    uint256 salt = uint256(keccak256(abi.encode(msg.sender, saltNonce)));
    safe =
      ISafeProxyFactory(SAFE_PROXY_FACTORY).createProxyWithNonce(SAFE_SINGLETON, initializer, salt);

    _execTx(safe, abi.encodeCall(ISafe.enableModule, (address(this))));

    uint256 tokenId = nextTokenId++;
    // The owner receives the token, and a receiver hook is not required.
    // forge-lint: disable-next-line(unsafe-oz-erc721-mint)
    _mint(owner, tokenId);
    safeToTokenId[safe] = tokenId;
    tokenIdToSafe[tokenId] = safe;

    emit CreateSafe(safe, owner, tokenId);
  }

  /// @inheritdoc IKSSafeAccountHub
  function execute(address safe, address target, bytes calldata data, address owner)
    external
    nonReentrant
    returns (bytes memory returnData)
  {
    // Only the flash loan adapter may call this function
    require(msg.sender == FLASH_LOAN_ADAPTER, UnauthorizedCaller(msg.sender));

    // A Safe Account runs once per transaction
    bytes32 executedSlot = _executedSlot(safe);
    require(!executedSlot.asBoolean().tload(), SafeAlreadyExecuted(safe));
    executedSlot.asBoolean().tstore(true);

    // The token must be in the custody of this contract
    uint256 tokenId = safeToTokenId[safe];
    require(ownerOf(tokenId) == address(this), UnauthorizedSafe());

    // The Safe Account delegatecalls the target once, as a module transaction of this contract
    returnData = _delegateCallFromSafe(safe, target, data);

    _transfer(address(this), owner, tokenId);
  }

  /// @inheritdoc IKSSafeAccountHub
  function execTransaction(uint256 tokenId, address to, uint256 value, bytes calldata data)
    external
    nonReentrant
    returns (bytes memory returnData)
  {
    // The holder of the token acts for the Safe Account. While this contract holds the token, no
    // caller passes.
    require(msg.sender == ownerOf(tokenId), UnauthorizedCaller(msg.sender));
    address safe = tokenIdToSafe[tokenId];
    // A call from the Safe Account to itself could change its owners, modules, guard or fallback
    // handler, so only calls to other targets are made, and never a delegatecall
    require(to != safe, SafeSelfCall());

    bool success;
    (success, returnData) =
      ISafe(safe).execTransactionFromModuleReturnData(to, value, data, ISafe.Operation.Call);
    if (!success) revert SafeModuleExecutionFailed(returnData);
  }

  /// @dev Refuses the transfers of the token other than to or from this contract while an order of
  /// the allowance hub is being settled. A mint is not restricted.
  function _update(address to, uint256 tokenId, address auth)
    internal
    override
    returns (address from)
  {
    from = _ownerOf(tokenId);
    if (from != address(0) && ISettlementContext(ALLOWANCE_HUB).msgSender() != address(0)) {
      bool involvesHub = to == address(this) || from == address(this);
      require(involvesHub, TransferDuringSettlement(from, to));
    }
    return super._update(to, tokenId, auth);
  }

  /// @dev Returns the transient slot that marks `safe` as executed
  function _executedSlot(address safe) internal pure returns (bytes32) {
    return keccak256(abi.encode(EXECUTED_SLOT, safe));
  }

  /// @dev Executes `data` as a call of the Safe Account to itself, signed by this contract as its
  /// owner
  function _execTx(address safe, bytes memory data) internal {
    bytes memory signatures = bytes.concat(abi.encode(address(this), 0), bytes1(0x01));

    ISafe(safe)
      .execTransaction(
        safe, 0, data, ISafe.Operation.Call, 0, 0, 0, address(0), payable(address(0)), signatures
      );
  }

  /// @dev Makes the Safe Account delegatecall `target` with `data` and returns the return data
  function _delegateCallFromSafe(address safe, address target, bytes calldata data)
    internal
    returns (bytes memory returnData)
  {
    bool success;
    // The token stays owned by this contract until the final transfer of execute
    // forge-lint: disable-next-item(reentrancy-no-eth)
    (success, returnData) = ISafe(safe)
      .execTransactionFromModuleReturnData(target, 0, data, ISafe.Operation.DelegateCall);

    if (!success) {
      revert SafeModuleExecutionFailed(returnData);
    }
  }
}
