// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {MorphoActions} from '../../../libraries/lending/MorphoActions.sol';
import {ApprovalMode} from '../../../types/ApprovalMode.sol';

import {IMorpho, MarketParams} from '../../../vendors/morpho/IMorpho.sol';

/// @title ZapMorphoAdapter
/// @notice Lending action adapter of Morpho Blue markets
contract ZapMorphoAdapter is ILendingActionAdapter {
  /// @dev Bit offset of the approval mode in the first word of the lending context
  uint256 internal constant APPROVAL_MODE_OFFSET = 160;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (IMorpho morpho,, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    normalizedHF = MorphoActions.getNormalizedHF(morpho, marketParams, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (IMorpho morpho, ApprovalMode approvalMode, MarketParams calldata marketParams) =
      _decodeLendingContext(lendingContext);
    MorphoActions.supplyCollateral(morpho, approvalMode, marketParams, supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (IMorpho morpho,, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.withdrawCollateral(morpho, marketParams, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(bytes calldata lendingContext, address, uint256 borrowAmount, address onBehalfOf)
    external
    payable
  {
    (IMorpho morpho,, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.borrow(morpho, marketParams, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(bytes calldata lendingContext, address, uint256 repayAmount, address onBehalfOf)
    external
    payable
  {
    (IMorpho morpho, ApprovalMode approvalMode, MarketParams calldata marketParams) =
      _decodeLendingContext(lendingContext);
    MorphoActions.repay(morpho, approvalMode, marketParams, repayAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 supplyAmount,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (IMorpho morpho, ApprovalMode approvalMode, MarketParams calldata marketParams) =
      _decodeLendingContext(lendingContext);
    MorphoActions.supplyCollateralAndBorrow(
      morpho, approvalMode, marketParams, supplyAmount, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 repayAmount,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (IMorpho morpho, ApprovalMode approvalMode, MarketParams calldata marketParams) =
      _decodeLendingContext(lendingContext);
    MorphoActions.repayAndWithdrawCollateral(
      morpho, approvalMode, marketParams, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context into Morpho, the approval mode and the market parameters
  // 0: [94 bits unused] [2 bits approvalMode] [160 bits morpho address]
  // 1 - 5: [5 * 256 bits market params]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (IMorpho morpho, ApprovalMode approvalMode, MarketParams calldata marketParams)
  {
    assembly ('memory-safe') {
      let firstWord := calldataload(lendingContext.offset)
      morpho := and(firstWord, MASK_160_BITS)
      approvalMode := and(shr(APPROVAL_MODE_OFFSET, firstWord), MASK_2_BITS)
      marketParams := add(lendingContext.offset, 0x20)
    }
  }
}
