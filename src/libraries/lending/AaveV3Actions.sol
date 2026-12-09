// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {IPool} from '../../vendors/aave-v3/IPool.sol';

import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title AaveV3Actions
/// @notice Lending operations of Aave V3 on decoded parameters
library AaveV3Actions {
  using TokenHelper for address;

  /// @dev Returns the normalized health factor of `user` in `pool`
  function getNormalizedHF(IPool pool, address user) internal view returns (uint256 normalizedHF) {
    (,,,,, normalizedHF) = pool.getUserAccountData(user);
  }

  /// @dev Supplies `collateralToken` to `pool` for `onBehalfOf`
  function supplyCollateral(
    IPool pool,
    ApprovalMode approvalMode,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    approvalMode.approve(collateralToken, address(pool), supplyAmount);
    IPool(pool).supply(collateralToken, supplyAmount, onBehalfOf, 0);
    approvalMode.resetApproval(collateralToken, address(pool), supplyAmount);
  }

  /// @dev Withdraws collateral of `onBehalfOf` from `pool` to this contract
  function withdrawCollateral(
    IPool pool,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf != address(this)) {
      address aToken = IPool(pool).getReserveAToken(collateralToken);
      withdrawAmount = Math.min(withdrawAmount, aToken.balanceOf(onBehalfOf) - 1);
      // The tokens withdrawn belong to onBehalfOf, which is chosen by the caller of ksExecute.
      // forge-lint: disable-next-line(arbitrary-send-erc20)
      aToken.safeTransferFrom(onBehalfOf, address(this), withdrawAmount + 1);
    }
    IPool(pool).withdraw(collateralToken, withdrawAmount, address(this));
  }

  /// @dev Borrows variable rate debt of `onBehalfOf` from `pool`
  function borrow(IPool pool, address debtToken, uint256 borrowAmount, address onBehalfOf)
    internal
  {
    IPool(pool).borrow(debtToken, borrowAmount, 2, 0, onBehalfOf);
  }

  /// @dev Repays variable debt of `onBehalfOf`, where `type(uint256).max` repays all of it
  function repay(
    IPool pool,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    // The pool accepts `type(uint256).max` only from the borrower itself. For another borrower,
    // the library replaces the maximum with the current variable debt of that borrower.
    if (repayAmount == type(uint256).max && onBehalfOf != address(this)) {
      repayAmount = IPool(pool).getReserveVariableDebtToken(debtToken).balanceOf(onBehalfOf);
    }
    approvalMode.approve(debtToken, address(pool), repayAmount);
    IPool(pool).repay(debtToken, repayAmount, 2, onBehalfOf);
    approvalMode.resetApproval(debtToken, address(pool), repayAmount);
  }

  /// @dev Supplies collateral, then borrows
  function supplyCollateralAndBorrow(
    IPool pool,
    ApprovalMode approvalMode,
    address collateralToken,
    uint256 supplyAmount,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    supplyCollateral(pool, approvalMode, collateralToken, supplyAmount, onBehalfOf);
    borrow(pool, debtToken, borrowAmount, onBehalfOf);
  }

  /// @dev Repays debt, then withdraws collateral
  function repayAndWithdrawCollateral(
    IPool pool,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    repay(pool, approvalMode, debtToken, repayAmount, onBehalfOf);
    withdrawCollateral(pool, collateralToken, withdrawAmount, onBehalfOf);
  }
}
