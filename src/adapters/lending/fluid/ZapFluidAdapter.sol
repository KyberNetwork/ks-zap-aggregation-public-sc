// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {FluidActions} from '../../../libraries/lending/FluidActions.sol';
import {ApprovalMode} from '../../../types/ApprovalMode.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapFluidAdapter
/// @notice Lending action adapter of Fluid vaults
contract ZapFluidAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

  /// @dev Bit offset of the approval mode in the first word of the lending context
  uint256 internal constant APPROVAL_MODE_OFFSET = 160;

  receive() external payable {}

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev The NFT id 0 of the lending context, which opens a position, reads the newest NFT of the
   * vault factory. Use it only directly after an opening call, which minted that NFT.
   */
  function getNormalizedHF(bytes calldata lendingContext, address)
    external
    view
    returns (uint256 normalizedHF)
  {
    (address vault, address resolver,, uint256 nftId) = _decodeLendingContext(lendingContext);
    normalizedHF = FluidActions.getNormalizedHF(vault, resolver, nftId);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (address vault,, ApprovalMode approvalMode, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    FluidActions.supplyCollateralAndBorrow(
      vault, approvalMode, nftId, collateralToken, supplyAmount, 0, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (address vault, address resolver, ApprovalMode approvalMode, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    FluidActions.repayAndWithdrawCollateral(
      vault, resolver, approvalMode, nftId, address(0), 0, withdrawAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (address vault,, ApprovalMode approvalMode, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    FluidActions.supplyCollateralAndBorrow(
      vault, approvalMode, nftId, address(0), 0, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (address vault, address resolver, ApprovalMode approvalMode, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    FluidActions.repayAndWithdrawCollateral(
      vault, resolver, approvalMode, nftId, debtToken, repayAmount, 0, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (address vault,, ApprovalMode approvalMode, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    FluidActions.supplyCollateralAndBorrow(
      vault, approvalMode, nftId, collateralToken, supplyAmount, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (address vault, address resolver, ApprovalMode approvalMode, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    FluidActions.repayAndWithdrawCollateral(
      vault, resolver, approvalMode, nftId, debtToken, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context into the vault, the resolver, the approval mode and the NFT
  /// id
  // 0: [94 bits unused] [2 bits approvalMode] [160 bits vault address]
  // 1: [160 bits resolver address]
  // 2: [256 bits NFT ID]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (address vault, address resolver, ApprovalMode approvalMode, uint256 nftId)
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      vault := and(firstWord, MASK_160_BITS)
      approvalMode := and(shr(APPROVAL_MODE_OFFSET, firstWord), MASK_2_BITS)
    }
    resolver = lendingContext.decodeAddress(1);
    nftId = lendingContext.decodeUint256(2);
  }
}
