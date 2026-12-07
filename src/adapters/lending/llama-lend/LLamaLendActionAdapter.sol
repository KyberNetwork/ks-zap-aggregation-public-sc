// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {CommonLibrary} from '../../../libraries/CommonLibrary.sol';
import {BoolAddress} from '../../../types/BoolAddress.sol';

import {IController} from '../../../vendors/llama-lend/IController.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';
import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';

/// @title LLamaLendActionAdapter
/// @notice Lending action adapter of Llama Lend controllers
contract LLamaLendActionAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;
  using CommonLibrary for *;

  /// @dev Bit offset of the approval flag in the first word of the lending context
  uint256 internal constant APPROVAL_FLAG_OFFSET = 160;
  /// @dev Bit offset of the mint flag in the first word of the lending context
  uint256 internal constant MINT_FLAG_OFFSET = 161;
  /// @dev Bit offset of the number of bands in the first word of the lending context
  uint256 internal constant N_BANDS_OFFSET = 162;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (IController controller,,,) = _decodeLendingContext(lendingContext);

    if (!controller.loan_exists(user)) {
      return type(uint256).max;
    }

    // The full health is what liquidation uses. crvUSD liquidates at health below 0, while the
    // soft liquidation in the AMM starts earlier
    int256 health = controller.health(user, true);
    if (health <= -1e18) {
      return 0;
    }
    normalizedHF = uint256(1e18 + health);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (IController controller, bool approvalFlag,,) = _decodeLendingContext(lendingContext);

    if (approvalFlag) {
      collateralToken.forceApproveInf(address(controller));
    }
    controller.add_collateral(supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) {
      revert WithdrawCollateralOnBehalfOfNotSupported();
    }

    (IController controller,, bool mintFlag,) = _decodeLendingContext(lendingContext);
    _withdrawCollateral(controller, mintFlag, withdrawAmount);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) {
      revert BorrowOnBehalfOfNotSupported();
    }

    _supplyCollateralAndBorrow(lendingContext, address(0), 0, borrowAmount);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (IController controller, bool approvalFlag, bool mintFlag,) =
      _decodeLendingContext(lendingContext);
    _repay(controller, approvalFlag, mintFlag, debtToken, repayAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) {
      revert BorrowOnBehalfOfNotSupported();
    }

    _supplyCollateralAndBorrow(lendingContext, collateralToken, supplyAmount, borrowAmount);
  }

  /// @inheritdoc ILendingActionAdapter
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) {
      revert WithdrawCollateralOnBehalfOfNotSupported();
    }

    (IController controller, bool approvalFlag, bool mintFlag,) =
      _decodeLendingContext(lendingContext);
    _repay(controller, approvalFlag, mintFlag, debtToken, repayAmount, address(this));
    _withdrawCollateral(controller, mintFlag, withdrawAmount);
  }

  /// @dev Creates a loan when `nBands` of the lending context is not zero, and borrows more
  /// otherwise
  function _supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount
  ) internal {
    (IController controller, bool approvalFlag,, uint256 nBands) =
      _decodeLendingContext(lendingContext);

    if (approvalFlag) {
      collateralToken.forceApproveInf(address(controller));
    }

    // nBands != 0 means new loan
    if (nBands != 0) {
      controller.create_loan(supplyAmount, borrowAmount, nBands);
    } else {
      controller.borrow_more(supplyAmount, borrowAmount);
    }
  }

  /// @dev Repays debt of `onBehalfOf` to `controller`
  function _repay(
    IController controller,
    bool approvalFlag,
    bool mintFlag,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) internal {
    if (approvalFlag) {
      debtToken.forceApproveInf(address(controller));
    }

    if (mintFlag) {
      controller.repay(repayAmount, onBehalfOf, 2 ** 255 - 1, false);
    } else {
      controller.repay(repayAmount, onBehalfOf);
    }
  }

  /// @dev Removes collateral from `controller` when this contract has debt
  function _withdrawCollateral(IController controller, bool mintFlag, uint256 withdrawAmount)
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

  /// @dev Decodes the lending context into the controller, the approval flag, the mint flag and the
  /// number of bands
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (IController controller, bool approvalFlag, bool mintFlag, uint256 nBands)
  {
    uint256 poolData = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      controller := and(poolData, MASK_160_BITS)
      approvalFlag := and(shr(APPROVAL_FLAG_OFFSET, poolData), MASK_1_BIT)
      mintFlag := and(shr(MINT_FLAG_OFFSET, poolData), MASK_1_BIT)
      nBands := shr(N_BANDS_OFFSET, poolData)
    }
  }
}
