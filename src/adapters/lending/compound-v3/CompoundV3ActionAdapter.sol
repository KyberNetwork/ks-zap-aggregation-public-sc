// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import {CommonLibrary} from '../../../libraries/CommonLibrary.sol';
import {BoolAddress} from '../../../types/BoolAddress.sol';

import {ICometExt} from '../../../vendors/compound-v3/ICometExt.sol';
import {ICometMain} from '../../../vendors/compound-v3/ICometMain.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title CompoundV3ActionAdapter
/// @notice Lending action adapter of Compound V3 markets
contract CompoundV3ActionAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;
  using CommonLibrary for address;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (address pool,) = _decodeLendingContext(lendingContext);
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

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (address pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _supplyCollateral(pool, approvalFlag, collateralToken, supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (address pool,) = _decodeLendingContext(lendingContext);
    _withdrawCollateral(pool, collateralToken, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (address pool,) = _decodeLendingContext(lendingContext);
    _borrow(pool, debtToken, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (address pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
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
    (address pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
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
    (address pool, bool approvalFlag) = _decodeLendingContext(lendingContext);
    _repay(pool, approvalFlag, debtToken, repayAmount, onBehalfOf);
    _withdrawCollateral(pool, collateralToken, withdrawAmount, onBehalfOf);
  }

  /// @dev Supplies `collateralToken` to `pool` for `onBehalfOf`
  function _supplyCollateral(
    address pool,
    bool approvalFlag,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      collateralToken.forceApproveInf(address(pool));
    }
    ICometMain(pool).supplyTo(onBehalfOf, collateralToken, supplyAmount);
  }

  /// @dev Withdraws collateral of `onBehalfOf` from `pool` to this contract, up to its balance
  function _withdrawCollateral(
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
  function _borrow(address pool, address debtToken, uint256 borrowAmount, address onBehalfOf)
    internal
  {
    ICometMain(pool).withdrawFrom(onBehalfOf, address(this), debtToken, borrowAmount);
  }

  /// @dev Repays the base token debt of `onBehalfOf`, where `type(uint256).max` repays all of it
  function _repay(
    address pool,
    bool approvalFlag,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      debtToken.forceApproveInf(address(pool));
    }

    if (repayAmount != type(uint256).max) {
      repayAmount = Math.min(repayAmount, ICometMain(pool).borrowBalanceOf(onBehalfOf));
    }
    ICometMain(pool).supplyTo(onBehalfOf, debtToken, repayAmount);
  }

  /// @dev Decodes the lending context into the pool and the approval flag
  // 0: [1 bit approvalFlag] [160 bits pool address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (address pool, bool approvalFlag)
  {
    BoolAddress poolInfo = BoolAddress.wrap(lendingContext.decodeUint256(0));

    pool = poolInfo.addressValue();
    approvalFlag = poolInfo.boolValue();
  }
}
