// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {AaveV3Actions} from '../../../libraries/lending/AaveV3Actions.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapAaveV3Adapter
/// @notice Lending action adapter of Aave V3 pools
contract ZapAaveV3Adapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    address pool = _decodeLendingContext(lendingContext);
    normalizedHF = AaveV3Actions.getNormalizedHF(pool, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    address pool = _decodeLendingContext(lendingContext);
    AaveV3Actions.supplyCollateral(pool, collateralToken, supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    address pool = _decodeLendingContext(lendingContext);
    AaveV3Actions.withdrawCollateral(pool, collateralToken, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    address pool = _decodeLendingContext(lendingContext);
    AaveV3Actions.borrow(pool, debtToken, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    address pool = _decodeLendingContext(lendingContext);
    AaveV3Actions.repay(pool, debtToken, repayAmount, onBehalfOf);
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
    address pool = _decodeLendingContext(lendingContext);
    AaveV3Actions.supplyCollateralAndBorrow(
      pool, collateralToken, supplyAmount, debtToken, borrowAmount, onBehalfOf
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
    address pool = _decodeLendingContext(lendingContext);
    AaveV3Actions.repayAndWithdrawCollateral(
      pool, debtToken, repayAmount, collateralToken, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context
  // 0: [96 bits unused] [160 bits pool address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (address pool)
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      pool := and(firstWord, MASK_160_BITS)
    }
  }
}
