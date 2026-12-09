// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {IController} from '../../vendors/llama-lend/IController.sol';

/// @title LlamaLendActions
/// @notice Lending operations of Llama Lend controllers on decoded parameters
library LlamaLendActions {
  /// @dev Returns the normalized health factor of `user` as 1e18 plus the full health of `user`.
  /// Returns the maximum when `user` has no loan.
  function getNormalizedHF(IController controller, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    if (!controller.loan_exists(user)) {
      return type(uint256).max;
    }

    // Liquidation uses the full health. crvUSD liquidates at a health below 0. The soft
    // liquidation in the AMM starts earlier.
    int256 health = controller.health(user, true);
    if (health <= -1e18) {
      return 0;
    }
    normalizedHF = uint256(1e18 + health);
  }

  /// @dev Adds collateral to the loan of `onBehalfOf`
  function supplyCollateral(
    IController controller,
    ApprovalMode approvalMode,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    approvalMode.approve(collateralToken, address(controller), supplyAmount);
    controller.add_collateral(supplyAmount, onBehalfOf);
    approvalMode.resetApproval(collateralToken, address(controller), supplyAmount);
  }

  /// @dev Removes collateral from the loan of this contract
  function withdrawCollateral(IController controller, bool mintFlag, uint256 withdrawAmount)
    internal
  {
    if (controller.debt(address(this)) > 0) {
      if (mintFlag) {
        controller.remove_collateral(withdrawAmount, false);
      } else {
        controller.remove_collateral(withdrawAmount);
      }
    }
  }

  /// @dev Repays debt of `onBehalfOf` in `controller`
  function repay(
    IController controller,
    ApprovalMode approvalMode,
    bool mintFlag,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    approvalMode.approve(debtToken, address(controller), repayAmount);

    if (mintFlag) {
      controller.repay(repayAmount, onBehalfOf, 2 ** 255 - 1, false);
    } else {
      controller.repay(repayAmount, onBehalfOf);
    }
    approvalMode.resetApproval(debtToken, address(controller), repayAmount);
  }

  /// @dev Repays the debt of this contract and removes collateral
  function repayAndWithdrawCollateral(
    IController controller,
    ApprovalMode approvalMode,
    bool mintFlag,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount
  ) internal {
    repay(controller, approvalMode, mintFlag, debtToken, repayAmount, address(this));
    withdrawCollateral(controller, mintFlag, withdrawAmount);
  }

  /// @dev Adds collateral and borrows for this contract, creating the loan when `nBands` is not
  /// zero and adding to it otherwise
  function supplyCollateralAndBorrow(
    IController controller,
    ApprovalMode approvalMode,
    uint256 nBands,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount
  ) internal {
    approvalMode.approve(collateralToken, address(controller), supplyAmount);

    // nBands != 0 means new loan
    if (nBands != 0) {
      controller.create_loan(supplyAmount, borrowAmount, nBands);
    } else {
      controller.borrow_more(supplyAmount, borrowAmount);
    }
    approvalMode.resetApproval(collateralToken, address(controller), supplyAmount);
  }
}
