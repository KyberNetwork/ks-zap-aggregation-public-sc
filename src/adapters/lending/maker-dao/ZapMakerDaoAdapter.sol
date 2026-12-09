// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {MakerDaoActions} from '../../../libraries/lending/MakerDaoActions.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapMakerDaoAdapter
/// @notice Lending action adapter of MakerDAO vaults
contract ZapMakerDaoAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

  /// @dev Bit offset of the setup flag in the first word of the lending context
  uint256 internal constant SETUP_FLAG_OFFSET = 160;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (address gemJoin,, address jug,) = _decodeLendingContext(lendingContext);
    normalizedHF = MakerDaoActions.getNormalizedHF(gemJoin, jug, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (address gemJoin, address daiJoin, address jug, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    MakerDaoActions.supplyCollateralAndBorrow(
      gemJoin, daiJoin, jug, setupFlag, collateralToken, supplyAmount, 0, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (address gemJoin, address daiJoin,,) = _decodeLendingContext(lendingContext);
    MakerDaoActions.repayAndWithdrawCollateral(
      gemJoin, daiJoin, address(0), 0, withdrawAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (address gemJoin, address daiJoin, address jug, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    MakerDaoActions.supplyCollateralAndBorrow(
      gemJoin, daiJoin, jug, setupFlag, address(0), 0, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (address gemJoin, address daiJoin,,) = _decodeLendingContext(lendingContext);
    MakerDaoActions.repayAndWithdrawCollateral(
      gemJoin, daiJoin, debtToken, repayAmount, 0, onBehalfOf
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
    (address gemJoin, address daiJoin, address jug, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    MakerDaoActions.supplyCollateralAndBorrow(
      gemJoin, daiJoin, jug, setupFlag, collateralToken, supplyAmount, borrowAmount, onBehalfOf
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
    (address gemJoin, address daiJoin,,) = _decodeLendingContext(lendingContext);
    MakerDaoActions.repayAndWithdrawCollateral(
      gemJoin, daiJoin, debtToken, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context
  // 0: [95 bits unused] [1 bit setupFlag] [160 bits gem join address]
  // 1: [160 bits DAI join address]
  // 2: [160 bits jug address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (address gemJoin, address daiJoin, address jug, bool setupFlag)
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      gemJoin := and(firstWord, MASK_160_BITS)
      setupFlag := and(shr(SETUP_FLAG_OFFSET, firstWord), MASK_1_BIT)
    }
    daiJoin = lendingContext.decodeAddress(1);
    jug = lendingContext.decodeAddress(2);
  }
}
