// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {IMorpho, MarketParams} from '../../vendors/morpho/IMorpho.sol';
import {IOracle} from '../../vendors/morpho/IOracle.sol';
import {
  MarketParamsLib,
  MorphoBalancesLib,
  MorphoLib,
  SharesMathLib
} from '../../vendors/morpho/MorphoBalancesLib.sol';

import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title MorphoActions
/// @notice Lending operations of Morpho Blue on decoded parameters
library MorphoActions {
  using MorphoBalancesLib for *;
  using MorphoLib for IMorpho;
  using SharesMathLib for uint256;
  using MarketParamsLib for MarketParams;

  /// @dev Returns the normalized health factor of `user` in the market, as the maximum borrow over
  /// the borrowed assets. Returns the maximum when `user` has no debt.
  function getNormalizedHF(IMorpho morpho, MarketParams memory marketParams, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    uint256 borrowed = morpho.expectedBorrowAssets(marketParams, user);
    if (borrowed == 0) {
      return type(uint256).max;
    }

    uint256 collateral = morpho.collateral(marketParams.id(), user);
    uint256 collateralPrice = IOracle(marketParams.oracle).price();

    // Mirrors Morpho's `collateral.mulDivDown(collateralPrice, ORACLE_PRICE_SCALE).wMulDown(lltv)`
    uint256 maxBorrow =
      Math.mulDiv(Math.mulDiv(collateral, collateralPrice, 1e36), marketParams.lltv, 1e18);
    normalizedHF = Math.mulDiv(maxBorrow, 1e18, borrowed);
  }

  /// @dev Supplies the collateral token of the market for `onBehalfOf`
  function supplyCollateral(
    IMorpho morpho,
    ApprovalMode approvalMode,
    MarketParams memory marketParams,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    approvalMode.approve(marketParams.collateralToken, address(morpho), supplyAmount);
    IMorpho(morpho).supplyCollateral(marketParams, supplyAmount, onBehalfOf, '');
    approvalMode.resetApproval(marketParams.collateralToken, address(morpho), supplyAmount);
  }

  /// @dev Withdraws collateral of `onBehalfOf` from the market to this contract, up to its balance
  function withdrawCollateral(
    IMorpho morpho,
    MarketParams memory marketParams,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    uint256 collateral = MorphoLib.collateral(IMorpho(morpho), marketParams.id(), onBehalfOf);
    IMorpho(morpho)
      .withdrawCollateral(
        marketParams, Math.min(withdrawAmount, collateral), onBehalfOf, address(this)
      );
  }

  /// @dev Borrows the loan token of the market for `onBehalfOf` to this contract
  function borrow(
    IMorpho morpho,
    MarketParams memory marketParams,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    IMorpho(morpho).borrow(marketParams, borrowAmount, 0, onBehalfOf, address(this));
  }

  /// @dev Repays debt of `onBehalfOf` by shares, where `type(uint256).max` repays all of it
  function repay(
    IMorpho morpho,
    ApprovalMode approvalMode,
    MarketParams memory marketParams,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    approvalMode.approve(marketParams.loanToken, address(morpho), repayAmount);

    uint256 borrowShares = IMorpho(morpho).borrowShares(marketParams.id(), onBehalfOf);
    (,, uint256 totalBorrowAssets, uint256 totalBorrowShares) =
      IMorpho(morpho).expectedMarketBalances(marketParams);

    uint256 repayShares;
    if (repayAmount == type(uint256).max) {
      repayShares = type(uint256).max;
    } else {
      repayShares = repayAmount.toSharesDown(totalBorrowAssets, totalBorrowShares);
    }

    IMorpho(morpho).repay(marketParams, 0, Math.min(repayShares, borrowShares), onBehalfOf, '');
    approvalMode.resetApproval(marketParams.loanToken, address(morpho), repayAmount);
  }

  /// @dev Supplies collateral, then borrows
  function supplyCollateralAndBorrow(
    IMorpho morpho,
    ApprovalMode approvalMode,
    MarketParams memory marketParams,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    supplyCollateral(morpho, approvalMode, marketParams, supplyAmount, onBehalfOf);
    borrow(morpho, marketParams, borrowAmount, onBehalfOf);
  }

  /// @dev Repays debt, then withdraws collateral
  function repayAndWithdrawCollateral(
    IMorpho morpho,
    ApprovalMode approvalMode,
    MarketParams memory marketParams,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    repay(morpho, approvalMode, marketParams, repayAmount, onBehalfOf);
    withdrawCollateral(morpho, marketParams, withdrawAmount, onBehalfOf);
  }
}
