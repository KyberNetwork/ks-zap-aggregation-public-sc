// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {LlamaLendActions} from '../../../libraries/lending/LlamaLendActions.sol';
import {ApprovalMode} from '../../../types/ApprovalMode.sol';

import {IController} from '../../../vendors/llama-lend/IController.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapLlamaLendAdapter
/// @notice Lending action adapter of Llama Lend controllers
contract ZapLlamaLendAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

  /// @dev Bit offset of the approval mode in the first word of the lending context
  uint256 internal constant APPROVAL_MODE_OFFSET = 160;
  /// @dev Bit offset of the mint flag in the first word of the lending context
  uint256 internal constant MINT_FLAG_OFFSET = 162;
  /// @dev Bit offset of nBands in the first word of the lending context
  uint256 internal constant N_BANDS_OFFSET = 163;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (IController controller,,,) = _decodeLendingContext(lendingContext);
    normalizedHF = LlamaLendActions.getNormalizedHF(controller, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (IController controller, ApprovalMode approvalMode,,) = _decodeLendingContext(lendingContext);
    LlamaLendActions.supplyCollateral(
      controller, approvalMode, collateralToken, supplyAmount, onBehalfOf
    );
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if onBehalfOf is not this adapter.
   */
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) revert WithdrawCollateralOnBehalfOfNotSupported();

    (IController controller,, bool mintFlag,) = _decodeLendingContext(lendingContext);
    LlamaLendActions.withdrawCollateral(controller, mintFlag, withdrawAmount);
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if onBehalfOf is not this adapter.
   */
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) revert BorrowOnBehalfOfNotSupported();

    (IController controller, ApprovalMode approvalMode,, uint256 nBands) =
      _decodeLendingContext(lendingContext);
    LlamaLendActions.supplyCollateralAndBorrow(
      controller, approvalMode, nBands, address(0), 0, borrowAmount
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (IController controller, ApprovalMode approvalMode, bool mintFlag,) =
      _decodeLendingContext(lendingContext);
    LlamaLendActions.repay(controller, approvalMode, mintFlag, debtToken, repayAmount, onBehalfOf);
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if onBehalfOf is not this adapter.
   */
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) revert BorrowOnBehalfOfNotSupported();

    (IController controller, ApprovalMode approvalMode,, uint256 nBands) =
      _decodeLendingContext(lendingContext);
    LlamaLendActions.supplyCollateralAndBorrow(
      controller, approvalMode, nBands, collateralToken, supplyAmount, borrowAmount
    );
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if onBehalfOf is not this adapter.
   */
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    if (onBehalfOf != address(this)) revert WithdrawCollateralOnBehalfOfNotSupported();

    (IController controller, ApprovalMode approvalMode, bool mintFlag,) =
      _decodeLendingContext(lendingContext);
    LlamaLendActions.repayAndWithdrawCollateral(
      controller, approvalMode, mintFlag, debtToken, repayAmount, withdrawAmount
    );
  }

  /// @dev Decodes the lending context
  // 0: [93 bits nBands] [1 bit mintFlag] [2 bits approvalMode] [160 bits controller address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (IController controller, ApprovalMode approvalMode, bool mintFlag, uint256 nBands)
  {
    uint256 poolData = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      controller := and(poolData, MASK_160_BITS)
      approvalMode := and(shr(APPROVAL_MODE_OFFSET, poolData), MASK_2_BITS)
      mintFlag := and(shr(MINT_FLAG_OFFSET, poolData), MASK_1_BIT)
      nBands := shr(N_BANDS_OFFSET, poolData)
    }
  }
}
