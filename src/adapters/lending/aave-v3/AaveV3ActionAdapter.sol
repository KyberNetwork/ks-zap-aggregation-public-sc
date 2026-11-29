// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import {CommonLibrary} from '../../../libraries/CommonLibrary.sol';
import {BoolAddress} from '../../../types/BoolAddress.sol';

import {DataTypes} from '../../../vendors/aave-v3/DataTypes.sol';
import {IPool} from '../../../vendors/aave-v3/IPool.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';
import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title AaveV3ActionAdapter
/// @notice Lending action adapter of Aave V3 pools
contract AaveV3ActionAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;
  using CommonLibrary for address;
  using TokenHelper for address;

  /// @inheritdoc ILendingActionAdapter
  function getPosition(
    bytes calldata lendingContext,
    address collateralToken,
    address debtToken,
    address user
  ) external view returns (uint256 collateralAmount, uint256 debtAmount) {
    (IPool pool,) = _decodeLendingContext(lendingContext);
    DataTypes.ReserveDataLegacy memory reserveData = IPool(pool).getReserveData(collateralToken);
    collateralAmount = reserveData.aTokenAddress.balanceOf(user);

    reserveData = IPool(pool).getReserveData(debtToken);
    debtAmount = reserveData.variableDebtTokenAddress.balanceOf(user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _supplyCollateral(pool, approvalFlag, collateralToken, supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool,) = _decodeLendingContext(lendingContext);
    _withdrawCollateral(pool, collateralToken, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool,) = _decodeLendingContext(lendingContext);
    _borrow(pool, debtToken, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (IPool pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _repay(pool, approvalFlag, debtToken, repayAmount, onBehalfOf);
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
    (IPool pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _supplyCollateral(pool, approvalFlag, collateralToken, supplyAmount, onBehalfOf);
    _borrow(pool, debtToken, borrowAmount, onBehalfOf);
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
    (IPool pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _repay(pool, approvalFlag, debtToken, repayAmount, onBehalfOf);
    _withdrawCollateral(pool, collateralToken, withdrawAmount, onBehalfOf);
  }

  function _supplyCollateral(
    IPool pool,
    bool approvalFlag,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      collateralToken.forceApproveInf(address(pool));
    }
    IPool(pool).supply(collateralToken, supplyAmount, onBehalfOf, 0);
  }

  function _withdrawCollateral(
    IPool pool,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf != address(this)) {
      address aToken = IPool(pool).getReserveAToken(collateralToken);
      withdrawAmount = Math.min(withdrawAmount, aToken.balanceOf(onBehalfOf) - 1);
      /// The tokens withdrawn belong to onBehalfOf, which is chosen by the caller of ksExecute.
      // forge-lint: disable-next-line(arbitrary-send-erc20)
      aToken.safeTransferFrom(onBehalfOf, address(this), withdrawAmount + 1);
    }
    IPool(pool).withdraw(collateralToken, withdrawAmount, address(this));
  }

  function _borrow(IPool pool, address debtToken, uint256 borrowAmount, address onBehalfOf)
    internal
  {
    IPool(pool).borrow(debtToken, borrowAmount, 2, 0, onBehalfOf);
  }

  /// @notice Repays variable debt of `onBehalfOf`, where `type(uint256).max` repays all of it
  function _repay(
    IPool pool,
    bool approvalFlag,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      debtToken.forceApproveInf(address(pool));
    }
    // The pool accepts `type(uint256).max` only from the borrower itself. For another borrower,
    // the adapter replaces the maximum with the current variable debt of that borrower.
    if (repayAmount == type(uint256).max && onBehalfOf != address(this)) {
      repayAmount = IPool(pool).getReserveVariableDebtToken(debtToken).balanceOf(onBehalfOf);
    }
    IPool(pool).repay(debtToken, repayAmount, 2, onBehalfOf);
  }

  // 0: [1 bit approvalFlag] [160 bits pool address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (IPool pool, bool approvalFlag)
  {
    BoolAddress poolInfo = BoolAddress.wrap(lendingContext.decodeUint256());

    pool = IPool(poolInfo.addressValue());
    approvalFlag = poolInfo.boolValue();
  }
}
