// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {LlamaLendActions} from '../../../libraries/lending/LlamaLendActions.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapLlamaLendAdapter
/// @notice Lending action adapter of Llama Lend controllers
contract ZapLlamaLendAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

  /// @dev Bit offset of the mint flag in the first word of the lending context
  uint256 internal constant MINT_FLAG_OFFSET = 160;
  /// @dev Bit offset of nBands in the first word of the lending context
  uint256 internal constant N_BANDS_OFFSET = 161;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (address controller,,) = _decodeLendingContext(lendingContext);
    normalizedHF = LlamaLendActions.getNormalizedHF(controller, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (address controller,,) = _decodeLendingContext(lendingContext);
    LlamaLendActions.supplyCollateral(controller, collateralToken, supplyAmount, onBehalfOf);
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

    (address controller, bool mintFlag,) = _decodeLendingContext(lendingContext);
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

    (address controller,, uint256 nBands) = _decodeLendingContext(lendingContext);
    LlamaLendActions.supplyCollateralAndBorrow(controller, nBands, address(0), 0, borrowAmount);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (address controller, bool mintFlag,) = _decodeLendingContext(lendingContext);
    LlamaLendActions.repay(controller, mintFlag, debtToken, repayAmount, onBehalfOf);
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

    (address controller,, uint256 nBands) = _decodeLendingContext(lendingContext);
    LlamaLendActions.supplyCollateralAndBorrow(
      controller, nBands, collateralToken, supplyAmount, borrowAmount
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

    (address controller, bool mintFlag,) = _decodeLendingContext(lendingContext);
    LlamaLendActions.repayAndWithdrawCollateral(
      controller, mintFlag, debtToken, repayAmount, withdrawAmount
    );
  }

  /// @dev Decodes the lending context
  // 0: [95 bits nBands] [1 bit mintFlag] [160 bits controller address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (address controller, bool mintFlag, uint256 nBands)
  {
    uint256 poolData = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      controller := and(poolData, MASK_160_BITS)
      mintFlag := and(shr(MINT_FLAG_OFFSET, poolData), MASK_1_BIT)
      nBands := shr(N_BANDS_OFFSET, poolData)
    }
  }
}
