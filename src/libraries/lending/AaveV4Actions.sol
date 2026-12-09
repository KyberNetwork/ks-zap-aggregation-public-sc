// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {CommonLibrary} from '../CommonLibrary.sol';

import {IGiverPositionManager} from '../../vendors/aave-v4/IGiverPositionManager.sol';
import {ISpoke} from '../../vendors/aave-v4/ISpoke.sol';
import {ITakerPositionManager} from '../../vendors/aave-v4/ITakerPositionManager.sol';

/// @title AaveV4Actions
/// @notice Lending operations of Aave V4 on decoded parameters
library AaveV4Actions {
  using CommonLibrary for address;

  /// @dev Returns the normalized health factor of `user` in `spoke`
  function getNormalizedHF(address spoke, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    normalizedHF = ISpoke(spoke).getUserAccountData(user).healthFactor;
  }

  /// @dev Supplies collateral to `spoke`, through the giver position manager for another user
  function supplyCollateral(
    address spoke,
    address giverPositionManager,
    uint256 colReserveId,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      collateralToken.forceApproveInf(spoke);
      if (setupFlag) {
        ISpoke(spoke).setUsingAsCollateral(colReserveId, true, address(this));
      }
      ISpoke(spoke).supply(colReserveId, supplyAmount, address(this));
      collateralToken.resetApproval(spoke);
    } else {
      collateralToken.forceApproveInf(giverPositionManager);
      IGiverPositionManager(giverPositionManager)
        .supplyOnBehalfOf(spoke, colReserveId, supplyAmount, onBehalfOf);
      collateralToken.resetApproval(giverPositionManager);
    }
  }

  /// @dev Withdraws collateral from `spoke`, through the taker position manager for another user
  function withdrawCollateral(
    address spoke,
    address takerPositionManager,
    uint256 colReserveId,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      ISpoke(spoke).withdraw(colReserveId, withdrawAmount, address(this));
    } else {
      ITakerPositionManager(takerPositionManager)
        .withdrawOnBehalfOf(spoke, colReserveId, withdrawAmount, onBehalfOf);
    }
  }

  /// @dev Borrows from `spoke`, through the taker position manager for another user
  function borrow(
    address spoke,
    address takerPositionManager,
    uint256 debtReserveId,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      ISpoke(spoke).borrow(debtReserveId, borrowAmount, address(this));
    } else {
      ITakerPositionManager(takerPositionManager)
        .borrowOnBehalfOf(spoke, debtReserveId, borrowAmount, onBehalfOf);
    }
  }

  /// @dev Repays debt of `onBehalfOf`, where `type(uint256).max` repays all of it
  function repay(
    address spoke,
    address giverPositionManager,
    uint256 debtReserveId,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      debtToken.forceApproveInf(spoke);
      ISpoke(spoke).repay(debtReserveId, repayAmount, address(this));
      debtToken.resetApproval(spoke);
    } else {
      // The giver position manager refuses `type(uint256).max`. The library replaces the maximum
      // with the current total debt of `onBehalfOf`.
      if (repayAmount == type(uint256).max) {
        repayAmount = ISpoke(spoke).getUserTotalDebt(debtReserveId, onBehalfOf);
      }
      debtToken.forceApproveInf(giverPositionManager);
      IGiverPositionManager(giverPositionManager)
        .repayOnBehalfOf(spoke, debtReserveId, repayAmount, onBehalfOf);
      debtToken.resetApproval(giverPositionManager);
    }
  }

  /// @dev Supplies collateral, then borrows
  function supplyCollateralAndBorrow(
    address spoke,
    address giverPositionManager,
    address takerPositionManager,
    uint256 colReserveId,
    uint256 debtReserveId,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    supplyCollateral(
      spoke,
      giverPositionManager,
      colReserveId,
      setupFlag,
      collateralToken,
      supplyAmount,
      onBehalfOf
    );
    borrow(spoke, takerPositionManager, debtReserveId, borrowAmount, onBehalfOf);
  }

  /// @dev Repays debt, then withdraws collateral
  function repayAndWithdrawCollateral(
    address spoke,
    address giverPositionManager,
    address takerPositionManager,
    uint256 colReserveId,
    uint256 debtReserveId,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    repay(spoke, giverPositionManager, debtReserveId, debtToken, repayAmount, onBehalfOf);
    withdrawCollateral(spoke, takerPositionManager, colReserveId, withdrawAmount, onBehalfOf);
  }
}
