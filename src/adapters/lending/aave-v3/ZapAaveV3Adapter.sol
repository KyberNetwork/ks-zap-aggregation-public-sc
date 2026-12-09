// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {AaveV3Actions} from '../../../libraries/lending/AaveV3Actions.sol';
import {ApprovalMode} from '../../../types/ApprovalMode.sol';

import {IPool} from '../../../vendors/aave-v3/IPool.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapAaveV3Adapter
/// @notice Lending action adapter of Aave V3 pools
contract ZapAaveV3Adapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

  /// @dev Bit offset of the approval mode in the first word of the lending context
  uint256 internal constant APPROVAL_MODE_OFFSET = 160;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (IPool pool,) = _decodeLendingContext(lendingContext);
    normalizedHF = AaveV3Actions.getNormalizedHF(pool, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool, ApprovalMode approvalMode) = _decodeLendingContext(lendingContext);
    AaveV3Actions.supplyCollateral(pool, approvalMode, collateralToken, supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool,) = _decodeLendingContext(lendingContext);
    AaveV3Actions.withdrawCollateral(pool, collateralToken, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool,) = _decodeLendingContext(lendingContext);
    AaveV3Actions.borrow(pool, debtToken, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool, ApprovalMode approvalMode) = _decodeLendingContext(lendingContext);
    AaveV3Actions.repay(pool, approvalMode, debtToken, repayAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool, ApprovalMode approvalMode) = _decodeLendingContext(lendingContext);
    AaveV3Actions.supplyCollateralAndBorrow(
      pool, approvalMode, collateralToken, supplyAmount, debtToken, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool, ApprovalMode approvalMode) = _decodeLendingContext(lendingContext);
    AaveV3Actions.repayAndWithdrawCollateral(
      pool, approvalMode, debtToken, repayAmount, collateralToken, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context into the pool and the approval mode
  // 0: [94 bits unused] [2 bits approvalMode] [160 bits pool address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (IPool pool, ApprovalMode approvalMode)
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      pool := and(firstWord, MASK_160_BITS)
      approvalMode := and(shr(APPROVAL_MODE_OFFSET, firstWord), MASK_2_BITS)
    }
  }
}
