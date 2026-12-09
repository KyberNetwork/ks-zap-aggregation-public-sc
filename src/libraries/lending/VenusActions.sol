// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {IComptroller} from '../../vendors/venus/IComptroller.sol';
import {IPriceOracle} from '../../vendors/venus/IPriceOracle.sol';
import {IVAIController} from '../../vendors/venus/IVAIController.sol';
import {IVToken} from '../../vendors/venus/IVToken.sol';

import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title VenusActions
/// @notice Lending operations of Venus markets on decoded parameters
library VenusActions {
  using TokenHelper for address;

  /// @notice Thrown when a Venus call returns a nonzero error code
  error VenusError(uint256 errorCode);

  /// @notice Thrown when the account snapshot of a vToken returns a nonzero error code
  error VenusAccountSnapshotFailed(address vToken);

  /// @notice Thrown when the oracle returns no price for a vToken
  error VenusPriceUnavailable(address vToken);

  /// @dev The `WeightFunction` of the Comptroller that weights collateral by the liquidation
  /// threshold
  uint8 internal constant USE_LIQUIDATION_THRESHOLD = 1;

  /// @dev Returns the normalized health factor of `user` in 1e18, across all markets of the
  /// Comptroller of `vDebtToken`. Returns the maximum when `user` has no debt.
  function getNormalizedHF(IVToken vDebtToken, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    IComptroller comptroller = IComptroller(vDebtToken.comptroller());

    // Mirrors ComptrollerLens with the liquidation threshold weighting and the spot oracle
    IPriceOracle oracle = IPriceOracle(comptroller.oracle());
    address[] memory assets = comptroller.getAssetsIn(user);

    uint256 sumCollateral;
    uint256 sumBorrowPlusEffects;
    for (uint256 i; i < assets.length; ++i) {
      (uint256 vTokenBalance, uint256 borrowBalance, uint256 exchangeRate) =
        _getAccountSnapshot(assets[i], user);
      if (vTokenBalance == 0 && borrowBalance == 0) {
        continue;
      }

      // The Comptroller treats a zero price as an error rather than as a worthless asset
      uint256 oraclePrice = oracle.getUnderlyingPrice(assets[i]);
      if (oraclePrice == 0) {
        revert VenusPriceUnavailable(assets[i]);
      }
      uint256 weightedFactor =
        comptroller.getEffectiveLtvFactor(user, assets[i], USE_LIQUIDATION_THRESHOLD);

      uint256 tokensToDenom = weightedFactor * exchangeRate / 1e18 * oraclePrice / 1e18;
      sumCollateral += tokensToDenom * vTokenBalance / 1e18;
      sumBorrowPlusEffects += oraclePrice * borrowBalance / 1e18;
    }

    // VAI is priced at 1e18
    address vaiController = comptroller.vaiController();
    if (vaiController != address(0)) {
      sumBorrowPlusEffects += IVAIController(vaiController).getVAIRepayAmount(user);
    }

    if (sumBorrowPlusEffects == 0) {
      return type(uint256).max;
    }
    normalizedHF = Math.mulDiv(sumCollateral, 1e18, sumBorrowPlusEffects);
  }

  /// @dev Mints vTokens of the collateral for `onBehalfOf`, and enters the market when
  /// `setupFlag` is set. A native collateral mints for this contract only.
  function supplyCollateral(
    IVToken vCollateralToken,
    ApprovalMode approvalMode,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    approvalMode.approve(collateralToken, address(vCollateralToken), supplyAmount);
    if (setupFlag) {
      _enterMarket(vCollateralToken, onBehalfOf);
    }

    if (collateralToken.isNative()) {
      vCollateralToken.mint{value: supplyAmount}();
    } else {
      _checkErrorCode(vCollateralToken.mintBehalf(onBehalfOf, supplyAmount));
    }
    approvalMode.resetApproval(collateralToken, address(vCollateralToken), supplyAmount);
  }

  /// @dev Withdraws collateral of `onBehalfOf`, where an amount of at least the collateral balance
  /// redeems all vTokens of `onBehalfOf`
  function withdrawCollateral(IVToken vCollateralToken, uint256 withdrawAmount, address onBehalfOf)
    internal
  {
    uint256 underlyingBalance = vCollateralToken.balanceOfUnderlying(onBehalfOf);
    // `redeemUnderlying` rounds the vTokens down and would leave 1 vToken after a full withdrawal
    bool redeemAll = withdrawAmount >= underlyingBalance;

    if (onBehalfOf == address(this)) {
      if (redeemAll) {
        _checkErrorCode(vCollateralToken.redeem(vCollateralToken.balanceOf(address(this))));
      } else {
        _checkErrorCode(vCollateralToken.redeemUnderlying(withdrawAmount));
      }
    } else {
      if (redeemAll) {
        _checkErrorCode(
          vCollateralToken.redeemBehalf(onBehalfOf, vCollateralToken.balanceOf(onBehalfOf))
        );
      } else {
        _checkErrorCode(vCollateralToken.redeemUnderlyingBehalf(onBehalfOf, withdrawAmount));
      }
    }
  }

  /// @dev Borrows from `vDebtToken` for `onBehalfOf`, and enters the market when `setupFlag` is set
  function borrow(IVToken vDebtToken, bool setupFlag, uint256 borrowAmount, address onBehalfOf)
    internal
  {
    if (setupFlag) {
      _enterMarket(vDebtToken, onBehalfOf);
    }

    if (onBehalfOf == address(this)) {
      _checkErrorCode(vDebtToken.borrow(borrowAmount));
    } else {
      _checkErrorCode(vDebtToken.borrowBehalf(onBehalfOf, borrowAmount));
    }
  }

  /// @dev Repays the debt of `onBehalfOf` up to its current borrow balance
  function repay(
    IVToken vDebtToken,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    repayAmount = Math.min(repayAmount, vDebtToken.borrowBalanceCurrent(onBehalfOf));
    approvalMode.approve(debtToken, address(vDebtToken), repayAmount);
    if (debtToken.isNative()) {
      vDebtToken.repayBorrowBehalf{value: repayAmount}(onBehalfOf);
    } else {
      _checkErrorCode(vDebtToken.repayBorrowBehalf(onBehalfOf, repayAmount));
    }
    approvalMode.resetApproval(debtToken, address(vDebtToken), repayAmount);
  }

  /// @dev Supplies collateral, then borrows
  function supplyCollateralAndBorrow(
    IVToken vCollateralToken,
    IVToken vDebtToken,
    ApprovalMode approvalMode,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    supplyCollateral(
      vCollateralToken, approvalMode, setupFlag, collateralToken, supplyAmount, onBehalfOf
    );
    borrow(vDebtToken, setupFlag, borrowAmount, onBehalfOf);
  }

  /// @dev Repays debt, then withdraws collateral
  function repayAndWithdrawCollateral(
    IVToken vCollateralToken,
    IVToken vDebtToken,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    repay(vDebtToken, approvalMode, debtToken, repayAmount, onBehalfOf);
    withdrawCollateral(vCollateralToken, withdrawAmount, onBehalfOf);
  }

  /// @dev Enters the market of `vToken` for `onBehalfOf`
  function _enterMarket(IVToken vToken, address onBehalfOf) private {
    IComptroller comptroller = IComptroller(vToken.comptroller());

    if (onBehalfOf == address(this)) {
      address[] memory vTokens = new address[](1);
      vTokens[0] = address(vToken);
      _checkErrorCode(comptroller.enterMarkets(vTokens)[0]);
    } else {
      _checkErrorCode(comptroller.enterMarketBehalf(onBehalfOf, address(vToken)));
    }
  }

  /// @dev Reverts with `VenusError` when `errorCode` is not zero
  function _checkErrorCode(uint256 errorCode) private pure {
    if (errorCode != 0) revert VenusError(errorCode);
  }

  /// @dev Returns the vToken balance, the borrow balance and the exchange rate of `user` in
  /// `vToken`, and reverts when Venus reports an error
  function _getAccountSnapshot(address vToken, address user)
    private
    view
    returns (uint256 vTokenBalance, uint256 borrowBalance, uint256 exchangeRate)
  {
    uint256 errorCode;
    (errorCode, vTokenBalance, borrowBalance, exchangeRate) =
      IVToken(vToken).getAccountSnapshot(user);
    if (errorCode != 0) {
      revert VenusAccountSnapshotFailed(vToken);
    }
  }
}
