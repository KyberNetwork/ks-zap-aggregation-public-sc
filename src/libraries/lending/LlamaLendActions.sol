// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {CommonLibrary} from '../CommonLibrary.sol';

import {IController} from '../../vendors/llama-lend/IController.sol';

/// @title LlamaLendActions
/// @notice Lending operations of Llama Lend controllers on decoded parameters
library LlamaLendActions {
  using CommonLibrary for address;

  /// @dev Returns the normalized health factor of `user` as 1e18 plus the full health of `user`.
  /// Returns the maximum when `user` has no loan.
  function getNormalizedHF(address controller, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    if (!IController(controller).loan_exists(user)) {
      return type(uint256).max;
    }

    // Liquidation uses the full health. crvUSD liquidates at a health below 0. The soft
    // liquidation in the AMM starts earlier.
    int256 health = IController(controller).health(user, true);
    if (health <= -1e18) {
      return 0;
    }
    normalizedHF = uint256(1e18 + health);
  }

  /// @dev Adds collateral to the loan of `onBehalfOf`
  function supplyCollateral(
    address controller,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) internal {
    collateralToken.forceApproveInf(controller);
    IController(controller).add_collateral(supplyAmount, onBehalfOf);
    collateralToken.resetApproval(controller);
  }

  /// @dev Removes collateral from the loan of this contract
  function withdrawCollateral(address controller, bool mintFlag, uint256 withdrawAmount) internal {
    if (IController(controller).debt(address(this)) > 0) {
      if (mintFlag) {
        IController(controller).remove_collateral(withdrawAmount, false);
      } else {
        IController(controller).remove_collateral(withdrawAmount);
      }
    }
  }

  /// @dev Repays debt of `onBehalfOf` in `controller`
  function repay(
    address controller,
    bool mintFlag,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    debtToken.forceApproveInf(controller);

    if (mintFlag) {
      IController(controller).repay(repayAmount, onBehalfOf, 2 ** 255 - 1, false);
    } else {
      IController(controller).repay(repayAmount, onBehalfOf);
    }
    debtToken.resetApproval(controller);
  }

  /// @dev Repays the debt of this contract and removes collateral
  function repayAndWithdrawCollateral(
    address controller,
    bool mintFlag,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount
  ) internal {
    repay(controller, mintFlag, debtToken, repayAmount, address(this));
    withdrawCollateral(controller, mintFlag, withdrawAmount);
  }

  /// @dev Adds collateral and borrows for this contract, creating the loan when `nBands` is not
  /// zero and adding to it otherwise
  function supplyCollateralAndBorrow(
    address controller,
    uint256 nBands,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount
  ) internal {
    // The borrow-only operation passes no collateral
    if (supplyAmount != 0) collateralToken.forceApproveInf(controller);

    // nBands != 0 means new loan
    if (nBands != 0) {
      IController(controller).create_loan(supplyAmount, borrowAmount, nBands);
    } else {
      IController(controller).borrow_more(supplyAmount, borrowAmount);
    }
    if (supplyAmount != 0) collateralToken.resetApproval(controller);
  }
}
