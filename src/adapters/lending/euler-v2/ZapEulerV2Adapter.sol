// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {EulerV2Actions} from '../../../libraries/lending/EulerV2Actions.sol';
import {ApprovalMode} from '../../../types/ApprovalMode.sol';

import {IEVault} from '../../../vendors/euler-v2/IEVault.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapEulerV2Adapter
/// @notice Lending action adapter of Euler V2 vaults
contract ZapEulerV2Adapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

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
    (, IEVault debtVault,,) = _decodeLendingContext(lendingContext);

    normalizedHF = EulerV2Actions.getNormalizedHF(debtVault, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (IEVault collateralVault, IEVault debtVault, ApprovalMode approvalMode, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    EulerV2Actions.supplyCollateralAndBorrow(
      collateralVault,
      debtVault,
      approvalMode,
      setupFlag,
      collateralToken,
      supplyAmount,
      0,
      onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (IEVault collateralVault, IEVault debtVault, ApprovalMode approvalMode,) =
      _decodeLendingContext(lendingContext);
    EulerV2Actions.repayAndWithdrawCollateral(
      collateralVault, debtVault, approvalMode, address(0), 0, withdrawAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (IEVault collateralVault, IEVault debtVault, ApprovalMode approvalMode, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    EulerV2Actions.supplyCollateralAndBorrow(
      collateralVault, debtVault, approvalMode, setupFlag, address(0), 0, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (IEVault collateralVault, IEVault debtVault, ApprovalMode approvalMode,) =
      _decodeLendingContext(lendingContext);
    EulerV2Actions.repayAndWithdrawCollateral(
      collateralVault, debtVault, approvalMode, debtToken, repayAmount, 0, onBehalfOf
    );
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
    (IEVault collateralVault, IEVault debtVault, ApprovalMode approvalMode, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    EulerV2Actions.supplyCollateralAndBorrow(
      collateralVault,
      debtVault,
      approvalMode,
      setupFlag,
      collateralToken,
      supplyAmount,
      borrowAmount,
      onBehalfOf
    );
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
    (IEVault collateralVault, IEVault debtVault, ApprovalMode approvalMode,) =
      _decodeLendingContext(lendingContext);
    EulerV2Actions.repayAndWithdrawCollateral(
      collateralVault, debtVault, approvalMode, debtToken, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context into the collateral vault, the debt vault, the approval mode
  /// and the setup flag
  // 0: [93 bits unused] [1 bit setupFlag] [2 bits approvalMode] [160 bits collateral vault address]
  // 1: [160 bits debt vault address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (IEVault collateralVault, IEVault debtVault, ApprovalMode approvalMode, bool setupFlag)
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      collateralVault := and(firstWord, MASK_160_BITS)
      approvalMode := and(shr(APPROVAL_MODE_OFFSET, firstWord), MASK_2_BITS)
      setupFlag := and(shr(SETUP_FLAG_OFFSET, firstWord), MASK_1_BIT)
    }
    debtVault = IEVault(lendingContext.decodeAddress(1));
  }
}
