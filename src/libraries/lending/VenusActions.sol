// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {CommonLibrary} from '../CommonLibrary.sol';

import {IComptroller} from '../../vendors/venus/IComptroller.sol';
import {IPriceOracle} from '../../vendors/venus/IPriceOracle.sol';
import {IVAIController} from '../../vendors/venus/IVAIController.sol';
import {IVToken} from '../../vendors/venus/IVToken.sol';

import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title VenusActions
/// @notice Lending operations of Venus markets on decoded parameters
library VenusActions {
  using CommonLibrary for address;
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
  function getNormalizedHF(address vDebtToken, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    IComptroller comptroller = IComptroller(IVToken(vDebtToken).comptroller());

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
    address vCollateralToken,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    if (setupFlag) {
      _enterMarket(vCollateralToken, onBehalfOf);
    }

    if (collateralToken.isNative()) {
      IVToken(vCollateralToken).mint{value: supplyAmount}();
    } else {
      collateralToken.forceApproveInf(vCollateralToken);
      _checkErrorCode(IVToken(vCollateralToken).mintBehalf(onBehalfOf, supplyAmount));
      collateralToken.resetApproval(vCollateralToken);
    }
  }

  /// @dev Withdraws collateral of `onBehalfOf`, where an amount of at least the collateral balance
  /// redeems all vTokens of `onBehalfOf`
  function withdrawCollateral(address vCollateralToken, uint256 withdrawAmount, address onBehalfOf)
    internal
  {
    uint256 underlyingBalance = IVToken(vCollateralToken).balanceOfUnderlying(onBehalfOf);
    // `redeemUnderlying` rounds the vTokens down and would leave 1 vToken after a full withdrawal
    bool redeemAll = withdrawAmount >= underlyingBalance;

    if (onBehalfOf == address(this)) {
      if (redeemAll) {
        _checkErrorCode(
          IVToken(vCollateralToken).redeem(IVToken(vCollateralToken).balanceOf(address(this)))
        );
      } else {
        _checkErrorCode(IVToken(vCollateralToken).redeemUnderlying(withdrawAmount));
      }
    } else {
      if (redeemAll) {
        _checkErrorCode(
          IVToken(vCollateralToken)
            .redeemBehalf(onBehalfOf, IVToken(vCollateralToken).balanceOf(onBehalfOf))
        );
      } else {
        _checkErrorCode(
          IVToken(vCollateralToken).redeemUnderlyingBehalf(onBehalfOf, withdrawAmount)
        );
      }
    }
  }

  /// @dev Borrows from `vDebtToken` for `onBehalfOf`, and enters the market when `setupFlag` is set
  function borrow(address vDebtToken, bool setupFlag, uint256 borrowAmount, address onBehalfOf)
    internal
  {
    if (setupFlag) {
      _enterMarket(vDebtToken, onBehalfOf);
    }

    if (onBehalfOf == address(this)) {
      _checkErrorCode(IVToken(vDebtToken).borrow(borrowAmount));
    } else {
      _checkErrorCode(IVToken(vDebtToken).borrowBehalf(onBehalfOf, borrowAmount));
    }
  }

  /// @dev Repays the debt of `onBehalfOf` up to its current borrow balance
  function repay(address vDebtToken, address debtToken, uint256 repayAmount, address onBehalfOf)
    internal
  {
    repayAmount = Math.min(repayAmount, IVToken(vDebtToken).borrowBalanceCurrent(onBehalfOf));
    if (debtToken.isNative()) {
      IVToken(vDebtToken).repayBorrowBehalf{value: repayAmount}(onBehalfOf);
    } else {
      debtToken.forceApproveInf(vDebtToken);
      _checkErrorCode(IVToken(vDebtToken).repayBorrowBehalf(onBehalfOf, repayAmount));
      debtToken.resetApproval(vDebtToken);
    }
  }

  /// @dev Supplies collateral, then borrows
  function supplyCollateralAndBorrow(
    address vCollateralToken,
    address vDebtToken,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    supplyCollateral(vCollateralToken, setupFlag, collateralToken, supplyAmount, onBehalfOf);
    borrow(vDebtToken, setupFlag, borrowAmount, onBehalfOf);
  }

  /// @dev Repays debt, then withdraws collateral
  function repayAndWithdrawCollateral(
    address vCollateralToken,
    address vDebtToken,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    repay(vDebtToken, debtToken, repayAmount, onBehalfOf);
    withdrawCollateral(vCollateralToken, withdrawAmount, onBehalfOf);
  }

  /// @dev Enters the market of `vToken` for `onBehalfOf`
  function _enterMarket(address vToken, address onBehalfOf) private {
    IComptroller comptroller = IComptroller(IVToken(vToken).comptroller());

    if (onBehalfOf == address(this)) {
      address[] memory vTokens = new address[](1);
      vTokens[0] = vToken;
      _checkErrorCode(comptroller.enterMarkets(vTokens)[0]);
    } else {
      _checkErrorCode(comptroller.enterMarketBehalf(onBehalfOf, vToken));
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
