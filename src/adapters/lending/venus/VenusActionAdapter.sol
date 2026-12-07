// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import {CommonLibrary} from '../../../libraries/CommonLibrary.sol';
import {BoolAddress} from '../../../types/BoolAddress.sol';

import {IComptroller} from '../../../vendors/venus/IComptroller.sol';
import {IPriceOracle} from '../../../vendors/venus/IPriceOracle.sol';
import {IVAIController} from '../../../vendors/venus/IVAIController.sol';
import {IVToken} from '../../../vendors/venus/IVToken.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';
import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title VenusActionAdapter
/// @notice Lending action adapter of Venus markets
contract VenusActionAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;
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

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (, IVToken vDebtToken,) = _decodeLendingContext(lendingContext);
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

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (IVToken vCollateralToken,, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _supplyCollateral(vCollateralToken, approvalFlag, collateralToken, supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (IVToken vCollateralToken,,) = _decodeLendingContext(lendingContext);
    _withdrawCollateral(vCollateralToken, collateralToken, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (, IVToken vDebtToken, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _borrow(vDebtToken, approvalFlag, debtToken, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (, IVToken vDebtToken, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _repay(vDebtToken, approvalFlag, debtToken, repayAmount, onBehalfOf);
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
    (IVToken vCollateralToken, IVToken vDebtToken, bool approvalFlag) =
      _decodeLendingContext(lendingContext);
    _supplyCollateral(vCollateralToken, approvalFlag, collateralToken, supplyAmount, onBehalfOf);
    _borrow(vDebtToken, approvalFlag, debtToken, borrowAmount, onBehalfOf);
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
    (IVToken vCollateralToken, IVToken vDebtToken, bool approvalFlag) =
      _decodeLendingContext(lendingContext);
    _repay(vDebtToken, approvalFlag, debtToken, repayAmount, onBehalfOf);
    _withdrawCollateral(vCollateralToken, collateralToken, withdrawAmount, onBehalfOf);
  }

  /// @dev Mints vTokens of the collateral for `onBehalfOf`, and enters the market when
  /// `approvalFlag` is set
  function _supplyCollateral(
    IVToken vCollateralToken,
    bool approvalFlag,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      collateralToken.forceApproveInf(address(vCollateralToken));
      _enterMarket(vCollateralToken, onBehalfOf);
    }

    if (collateralToken.isNative()) {
      if (onBehalfOf != address(this)) {
        revert SupplyCollateralOnBehalfOfNotSupported();
      }
      vCollateralToken.mint{value: supplyAmount}();
    } else {
      _checkErrorCode(vCollateralToken.mintBehalf(onBehalfOf, supplyAmount));
    }
  }

  /// @notice Withdraws collateral of `onBehalfOf`, where an amount of at least the collateral
  /// balance redeems all vTokens of `onBehalfOf`
  function _withdrawCollateral(
    IVToken vCollateralToken,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    uint256 underlyingBalance = vCollateralToken.balanceOfUnderlying(onBehalfOf);
    // `redeemUnderlying` rounds the vTokens down and would leave 1 vToken after a full withdrawal.
    bool redeemAll = withdrawAmount >= underlyingBalance;

    if (onBehalfOf == address(this)) {
      if (redeemAll) {
        _checkErrorCode(vCollateralToken.redeem(vCollateralToken.balanceOf(address(this))));
      } else {
        _checkErrorCode(vCollateralToken.redeemUnderlying(withdrawAmount));
      }
    } else {
      if (collateralToken.isNative()) {
        revert WithdrawCollateralOnBehalfOfNotSupported();
      }

      if (redeemAll) {
        _checkErrorCode(
          vCollateralToken.redeemBehalf(onBehalfOf, vCollateralToken.balanceOf(onBehalfOf))
        );
      } else {
        _checkErrorCode(vCollateralToken.redeemUnderlyingBehalf(onBehalfOf, withdrawAmount));
      }
    }
  }

  /// @dev Borrows from `vDebtToken` for `onBehalfOf`, and enters the market when `approvalFlag` is
  /// set
  function _borrow(
    IVToken vDebtToken,
    bool approvalFlag,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      _enterMarket(vDebtToken, onBehalfOf);
    }

    if (onBehalfOf == address(this)) {
      _checkErrorCode(vDebtToken.borrow(borrowAmount));
    } else {
      if (debtToken.isNative()) {
        revert BorrowOnBehalfOfNotSupported();
      }

      _checkErrorCode(vDebtToken.borrowBehalf(onBehalfOf, borrowAmount));
    }
  }

  /// @dev Repays the debt of `onBehalfOf` up to its current borrow balance
  function _repay(
    IVToken vDebtToken,
    bool approvalFlag,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      debtToken.forceApproveInf(address(vDebtToken));
    }

    repayAmount = Math.min(repayAmount, vDebtToken.borrowBalanceCurrent(onBehalfOf));
    if (debtToken.isNative()) {
      vDebtToken.repayBorrowBehalf{value: repayAmount}(onBehalfOf);
    } else {
      _checkErrorCode(vDebtToken.repayBorrowBehalf(onBehalfOf, repayAmount));
    }
  }

  /// @dev Enters the market of `vToken` for `onBehalfOf`
  function _enterMarket(IVToken vToken, address onBehalfOf) internal {
    IComptroller comptroller = IComptroller(vToken.comptroller());

    if (onBehalfOf == address(this)) {
      address[] memory vTokens = new address[](1);
      vTokens[0] = address(vToken);
      _checkErrorCode(comptroller.enterMarkets(vTokens)[0]);
    } else {
      _checkErrorCode(comptroller.enterMarketBehalf(onBehalfOf, address(vToken)));
    }
  }

  /// @notice Reverts with `VenusError` when `errorCode` is not zero
  function _checkErrorCode(uint256 errorCode) internal pure {
    if (errorCode != 0) revert VenusError(errorCode);
  }

  /// @dev Returns the vToken balance, the borrow balance and the exchange rate of `user` in
  /// `vToken`, and reverts when Venus reports an error
  function _getAccountSnapshot(address vToken, address user)
    internal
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

  /// @dev Decodes the lending context into the collateral vToken, the debt vToken and the approval
  /// flag
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (IVToken vCollateralToken, IVToken vDebtToken, bool approvalFlag)
  {
    BoolAddress first = BoolAddress.wrap(lendingContext.decodeUint256(0));
    vCollateralToken = IVToken(first.addressValue());
    approvalFlag = first.boolValue();
    vDebtToken = IVToken(lendingContext.decodeAddress(1));
  }
}
