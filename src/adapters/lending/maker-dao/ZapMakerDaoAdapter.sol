// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {MakerDaoActions} from '../../../libraries/lending/MakerDaoActions.sol';
import {ApprovalMode} from '../../../types/ApprovalMode.sol';

import {DaiJoinLike} from '../../../vendors/maker-dao/DaiJoinLike.sol';
import {GemJoinLike} from '../../../vendors/maker-dao/GemJoinLike.sol';
import {JugLike} from '../../../vendors/maker-dao/JugLike.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapMakerDaoAdapter
/// @notice Lending action adapter of MakerDAO vaults
contract ZapMakerDaoAdapter is ILendingActionAdapter {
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
    (GemJoinLike gemJoin,, JugLike jug,,) = _decodeLendingContext(lendingContext);
    normalizedHF = MakerDaoActions.getNormalizedHF(gemJoin, jug, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (
      GemJoinLike gemJoin,
      DaiJoinLike daiJoin,
      JugLike jug,
      ApprovalMode approvalMode,
      bool setupFlag
    ) = _decodeLendingContext(lendingContext);
    MakerDaoActions.supplyCollateralAndBorrow(
      gemJoin, daiJoin, jug, approvalMode, setupFlag, collateralToken, supplyAmount, 0, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (GemJoinLike gemJoin, DaiJoinLike daiJoin,, ApprovalMode approvalMode,) =
      _decodeLendingContext(lendingContext);
    MakerDaoActions.repayAndWithdrawCollateral(
      gemJoin, daiJoin, approvalMode, address(0), 0, withdrawAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (
      GemJoinLike gemJoin,
      DaiJoinLike daiJoin,
      JugLike jug,
      ApprovalMode approvalMode,
      bool setupFlag
    ) = _decodeLendingContext(lendingContext);
    MakerDaoActions.supplyCollateralAndBorrow(
      gemJoin, daiJoin, jug, approvalMode, setupFlag, address(0), 0, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (GemJoinLike gemJoin, DaiJoinLike daiJoin,, ApprovalMode approvalMode,) =
      _decodeLendingContext(lendingContext);
    MakerDaoActions.repayAndWithdrawCollateral(
      gemJoin, daiJoin, approvalMode, debtToken, repayAmount, 0, onBehalfOf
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
    (
      GemJoinLike gemJoin,
      DaiJoinLike daiJoin,
      JugLike jug,
      ApprovalMode approvalMode,
      bool setupFlag
    ) = _decodeLendingContext(lendingContext);
    MakerDaoActions.supplyCollateralAndBorrow(
      gemJoin,
      daiJoin,
      jug,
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
    (GemJoinLike gemJoin, DaiJoinLike daiJoin,, ApprovalMode approvalMode,) =
      _decodeLendingContext(lendingContext);
    MakerDaoActions.repayAndWithdrawCollateral(
      gemJoin, daiJoin, approvalMode, debtToken, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context into the gem join, the DAI join, the jug, the approval mode
  /// and the setup flag
  // 0: [93 bits unused] [1 bit setupFlag] [2 bits approvalMode] [160 bits gem join address]
  // 1: [160 bits dai join address]
  // 2: [160 bits jug address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (
      GemJoinLike gemJoin,
      DaiJoinLike daiJoin,
      JugLike jug,
      ApprovalMode approvalMode,
      bool setupFlag
    )
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      gemJoin := and(firstWord, MASK_160_BITS)
      approvalMode := and(shr(APPROVAL_MODE_OFFSET, firstWord), MASK_2_BITS)
      setupFlag := and(shr(SETUP_FLAG_OFFSET, firstWord), MASK_1_BIT)
    }
    daiJoin = DaiJoinLike(lendingContext.decodeAddress(1));
    jug = JugLike(lendingContext.decodeAddress(2));
  }
}
