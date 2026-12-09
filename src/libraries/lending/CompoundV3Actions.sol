// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {ICometExt} from '../../vendors/compound-v3/ICometExt.sol';
import {ICometMain} from '../../vendors/compound-v3/ICometMain.sol';

import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title CompoundV3Actions
/// @notice Lending operations of Compound V3 on decoded parameters
library CompoundV3Actions {
  /// @dev Returns the normalized health factor of `user` in the market `pool`, as the liquidation
  /// collateral value over the debt value. Returns the maximum when `user` has no debt.
  function getNormalizedHF(address pool, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    ICometMain comet = ICometMain(pool);

    uint256 debt = comet.borrowBalanceOf(user);
    if (debt == 0) {
      return type(uint256).max;
    }
    uint256 debtValue =
      Math.mulDiv(debt, comet.getPrice(comet.baseTokenPriceFeed()), comet.baseScale());

    uint256 collateralValue;
    uint256 numAssets = comet.numAssets();
    for (uint256 i; i < numAssets; ++i) {
      ICometMain.AssetInfo memory asset = comet.getAssetInfo(uint8(i));
      uint256 balance = ICometExt(pool).collateralBalanceOf(user, asset.asset);
      if (balance == 0) {
        continue;
      }
      uint256 newAmount = Math.mulDiv(balance, comet.getPrice(asset.priceFeed), asset.scale);
      collateralValue += Math.mulDiv(newAmount, asset.liquidateCollateralFactor, 1e18);
    }

    normalizedHF = Math.mulDiv(collateralValue, 1e18, debtValue);
  }

  /// @dev Supplies `collateralToken` to `pool` for `onBehalfOf`
  function supplyCollateral(
    address pool,
    ApprovalMode approvalMode,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    approvalMode.approve(collateralToken, pool, supplyAmount);
    ICometMain(pool).supplyTo(onBehalfOf, collateralToken, supplyAmount);
    approvalMode.resetApproval(collateralToken, pool, supplyAmount);
  }

  /// @dev Withdraws collateral of `onBehalfOf` from `pool` to this contract, up to its balance
  function withdrawCollateral(
    address pool,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    withdrawAmount = Math.min(
      withdrawAmount, ICometExt(pool).collateralBalanceOf(onBehalfOf, collateralToken)
    );
    ICometMain(pool).withdrawFrom(onBehalfOf, address(this), collateralToken, withdrawAmount);
  }

  /// @dev Borrows the base token of `pool` for `onBehalfOf` to this contract
  function borrow(address pool, address debtToken, uint256 borrowAmount, address onBehalfOf)
    internal
  {
    ICometMain(pool).withdrawFrom(onBehalfOf, address(this), debtToken, borrowAmount);
  }

  /// @dev Repays the base token debt of `onBehalfOf`, where `type(uint256).max` repays all of it
  function repay(
    address pool,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    if (repayAmount != type(uint256).max) {
      repayAmount = Math.min(repayAmount, ICometMain(pool).borrowBalanceOf(onBehalfOf));
    }
    approvalMode.approve(debtToken, pool, repayAmount);
    ICometMain(pool).supplyTo(onBehalfOf, debtToken, repayAmount);
    approvalMode.resetApproval(debtToken, pool, repayAmount);
  }

  /// @dev Supplies collateral, then borrows
  function supplyCollateralAndBorrow(
    address pool,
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
    address pool,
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
