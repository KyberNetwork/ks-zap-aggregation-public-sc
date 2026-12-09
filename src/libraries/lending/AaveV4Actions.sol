// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {IGiverPositionManager} from '../../vendors/aave-v4/IGiverPositionManager.sol';
import {ISpoke} from '../../vendors/aave-v4/ISpoke.sol';
import {ITakerPositionManager} from '../../vendors/aave-v4/ITakerPositionManager.sol';

/// @title AaveV4Actions
/// @notice Lending operations of Aave V4 on decoded parameters
library AaveV4Actions {
  /// @dev Returns the normalized health factor of `user` in `spoke`
  function getNormalizedHF(ISpoke spoke, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    normalizedHF = spoke.getUserAccountData(user).healthFactor;
  }

  /// @dev Supplies collateral to `spoke`, through the giver position manager for another user
  function supplyCollateral(
    ISpoke spoke,
    IGiverPositionManager giverPositionManager,
    uint256 colReserveId,
    ApprovalMode approvalMode,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      approvalMode.approve(collateralToken, address(spoke), supplyAmount);
      if (setupFlag) {
        spoke.setUsingAsCollateral(colReserveId, true, address(this));
      }
      spoke.supply(colReserveId, supplyAmount, address(this));
      approvalMode.resetApproval(collateralToken, address(spoke), supplyAmount);
    } else {
      approvalMode.approve(collateralToken, address(giverPositionManager), supplyAmount);
      giverPositionManager.supplyOnBehalfOf(address(spoke), colReserveId, supplyAmount, onBehalfOf);
      approvalMode.resetApproval(collateralToken, address(giverPositionManager), supplyAmount);
    }
  }

  /// @dev Withdraws collateral from `spoke`, through the taker position manager for another user
  function withdrawCollateral(
    ISpoke spoke,
    ITakerPositionManager takerPositionManager,
    uint256 colReserveId,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      spoke.withdraw(colReserveId, withdrawAmount, address(this));
    } else {
      takerPositionManager.withdrawOnBehalfOf(
        address(spoke), colReserveId, withdrawAmount, onBehalfOf
      );
    }
  }

  /// @dev Borrows from `spoke`, through the taker position manager for another user
  function borrow(
    ISpoke spoke,
    ITakerPositionManager takerPositionManager,
    uint256 debtReserveId,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      spoke.borrow(debtReserveId, borrowAmount, address(this));
    } else {
      takerPositionManager.borrowOnBehalfOf(address(spoke), debtReserveId, borrowAmount, onBehalfOf);
    }
  }

  /// @dev Repays debt of `onBehalfOf`, where `type(uint256).max` repays all of it
  function repay(
    ISpoke spoke,
    IGiverPositionManager giverPositionManager,
    uint256 debtReserveId,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    if (onBehalfOf == address(this)) {
      approvalMode.approve(debtToken, address(spoke), repayAmount);
      spoke.repay(debtReserveId, repayAmount, address(this));
      approvalMode.resetApproval(debtToken, address(spoke), repayAmount);
    } else {
      // The giver position manager refuses `type(uint256).max`. The library replaces the maximum
      // with the current total debt of `onBehalfOf`.
      if (repayAmount == type(uint256).max) {
        repayAmount = spoke.getUserTotalDebt(debtReserveId, onBehalfOf);
      }
      approvalMode.approve(debtToken, address(giverPositionManager), repayAmount);
      giverPositionManager.repayOnBehalfOf(address(spoke), debtReserveId, repayAmount, onBehalfOf);
      approvalMode.resetApproval(debtToken, address(giverPositionManager), repayAmount);
    }
  }

  /// @dev Supplies collateral, then borrows
  function supplyCollateralAndBorrow(
    ISpoke spoke,
    IGiverPositionManager giverPositionManager,
    ITakerPositionManager takerPositionManager,
    uint256 colReserveId,
    uint256 debtReserveId,
    ApprovalMode approvalMode,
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
      approvalMode,
      setupFlag,
      collateralToken,
      supplyAmount,
      onBehalfOf
    );
    borrow(spoke, takerPositionManager, debtReserveId, borrowAmount, onBehalfOf);
  }

  /// @dev Repays debt, then withdraws collateral
  function repayAndWithdrawCollateral(
    ISpoke spoke,
    IGiverPositionManager giverPositionManager,
    ITakerPositionManager takerPositionManager,
    uint256 colReserveId,
    uint256 debtReserveId,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    repay(
      spoke, giverPositionManager, debtReserveId, approvalMode, debtToken, repayAmount, onBehalfOf
    );
    withdrawCollateral(spoke, takerPositionManager, colReserveId, withdrawAmount, onBehalfOf);
  }
}
