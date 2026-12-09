// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {VenusActions} from '../../../libraries/lending/VenusActions.sol';
import {ApprovalMode} from '../../../types/ApprovalMode.sol';

import {IVToken} from '../../../vendors/venus/IVToken.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';
import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';

/// @title ZapVenusAdapter
/// @notice Lending action adapter of Venus markets
contract ZapVenusAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;
  using TokenHelper for address;

  /// @dev Bit offset of the approval mode in the first word of the lending context
  uint256 internal constant APPROVAL_MODE_OFFSET = 160;
  /// @dev Bit offset of the setup flag in the first word of the lending context
  uint256 internal constant SETUP_FLAG_OFFSET = 162;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (, IVToken vDebtToken,,) = _decodeLendingContext(lendingContext);
    normalizedHF = VenusActions.getNormalizedHF(vDebtToken, user);
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if the collateral is native and onBehalfOf is not this adapter.
   */
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    _checkSupplyCollateralOnBehalfOf(collateralToken, onBehalfOf);

    (IVToken vCollateralToken,, ApprovalMode approvalMode, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    VenusActions.supplyCollateral(
      vCollateralToken, approvalMode, setupFlag, collateralToken, supplyAmount, onBehalfOf
    );
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if the collateral is native and onBehalfOf is not this adapter.
   */
  function withdrawCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    _checkWithdrawCollateralOnBehalfOf(collateralToken, onBehalfOf);

    (IVToken vCollateralToken,,,) = _decodeLendingContext(lendingContext);
    VenusActions.withdrawCollateral(vCollateralToken, withdrawAmount, onBehalfOf);
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if the debt token is native and onBehalfOf is not this adapter.
   */
  function borrow(
    bytes calldata lendingContext,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    _checkBorrowOnBehalfOf(debtToken, onBehalfOf);

    (, IVToken vDebtToken,, bool setupFlag) = _decodeLendingContext(lendingContext);
    VenusActions.borrow(vDebtToken, setupFlag, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (, IVToken vDebtToken, ApprovalMode approvalMode,) = _decodeLendingContext(lendingContext);
    VenusActions.repay(vDebtToken, approvalMode, debtToken, repayAmount, onBehalfOf);
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if the collateral or the debt token is native and onBehalfOf is not this adapter.
   */
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    _checkSupplyCollateralOnBehalfOf(collateralToken, onBehalfOf);
    _checkBorrowOnBehalfOf(debtToken, onBehalfOf);

    (IVToken vCollateralToken, IVToken vDebtToken, ApprovalMode approvalMode, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    VenusActions.supplyCollateralAndBorrow(
      vCollateralToken,
      vDebtToken,
      approvalMode,
      setupFlag,
      collateralToken,
      supplyAmount,
      borrowAmount,
      onBehalfOf
    );
  }

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev Reverts if the collateral is native and onBehalfOf is not this adapter.
   */
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    _checkWithdrawCollateralOnBehalfOf(collateralToken, onBehalfOf);

    (IVToken vCollateralToken, IVToken vDebtToken, ApprovalMode approvalMode,) =
      _decodeLendingContext(lendingContext);
    VenusActions.repayAndWithdrawCollateral(
      vCollateralToken, vDebtToken, approvalMode, debtToken, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Reverts if the collateral is native and onBehalfOf is not this adapter
  function _checkSupplyCollateralOnBehalfOf(address collateralToken, address onBehalfOf)
    internal
    view
  {
    if (onBehalfOf != address(this) && collateralToken.isNative()) {
      revert SupplyCollateralOnBehalfOfNotSupported();
    }
  }

  /// @dev Reverts if the collateral is native and onBehalfOf is not this adapter
  function _checkWithdrawCollateralOnBehalfOf(address collateralToken, address onBehalfOf)
    internal
    view
  {
    if (onBehalfOf != address(this) && collateralToken.isNative()) {
      revert WithdrawCollateralOnBehalfOfNotSupported();
    }
  }

  /// @dev Reverts if the debt token is native and onBehalfOf is not this adapter
  function _checkBorrowOnBehalfOf(address debtToken, address onBehalfOf) internal view {
    if (onBehalfOf != address(this) && debtToken.isNative()) {
      revert BorrowOnBehalfOfNotSupported();
    }
  }

  /// @dev Decodes the lending context
  // 0: [93 bits unused] [1 bit setupFlag] [2 bits approvalMode] [160 bits vCollateralToken address]
  // 1: [160 bits vDebtToken address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (
      IVToken vCollateralToken,
      IVToken vDebtToken,
      ApprovalMode approvalMode,
      bool setupFlag
    )
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      vCollateralToken := and(firstWord, MASK_160_BITS)
      approvalMode := and(shr(APPROVAL_MODE_OFFSET, firstWord), MASK_2_BITS)
      setupFlag := and(shr(SETUP_FLAG_OFFSET, firstWord), MASK_1_BIT)
    }
    vDebtToken = IVToken(lendingContext.decodeAddress(1));
  }
}
