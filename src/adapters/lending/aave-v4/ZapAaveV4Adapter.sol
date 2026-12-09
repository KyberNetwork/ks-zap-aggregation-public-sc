// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {AaveV4Actions} from '../../../libraries/lending/AaveV4Actions.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';

/// @title ZapAaveV4Adapter
/// @notice Lending action adapter of Aave V4 spokes
contract ZapAaveV4Adapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;

  /// @dev Bit offset of the setup flag in the first word of the lending context
  uint256 internal constant SETUP_FLAG_OFFSET = 160;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (address spoke,,,,,) = _decodeLendingContext(lendingContext);
    normalizedHF = AaveV4Actions.getNormalizedHF(spoke, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (address spoke, address giverPositionManager,, uint256 colReserveId,, bool setupFlag) =
      _decodeLendingContext(lendingContext);
    AaveV4Actions.supplyCollateral(
      spoke,
      giverPositionManager,
      colReserveId,
      setupFlag,
      collateralToken,
      supplyAmount,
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
    (address spoke,, address takerPositionManager, uint256 colReserveId,,) =
      _decodeLendingContext(lendingContext);
    AaveV4Actions.withdrawCollateral(
      spoke, takerPositionManager, colReserveId, withdrawAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (address spoke,, address takerPositionManager,, uint256 debtReserveId,) =
      _decodeLendingContext(lendingContext);
    AaveV4Actions.borrow(spoke, takerPositionManager, debtReserveId, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (address spoke, address giverPositionManager,,, uint256 debtReserveId,) =
      _decodeLendingContext(lendingContext);
    AaveV4Actions.repay(
      spoke, giverPositionManager, debtReserveId, debtToken, repayAmount, onBehalfOf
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
      address spoke,
      address giverPositionManager,
      address takerPositionManager,
      uint256 colReserveId,
      uint256 debtReserveId,
      bool setupFlag
    ) = _decodeLendingContext(lendingContext);

    AaveV4Actions.supplyCollateralAndBorrow(
      spoke,
      giverPositionManager,
      takerPositionManager,
      colReserveId,
      debtReserveId,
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
    (
      address spoke,
      address giverPositionManager,
      address takerPositionManager,
      uint256 colReserveId,
      uint256 debtReserveId,
    ) = _decodeLendingContext(lendingContext);
    AaveV4Actions.repayAndWithdrawCollateral(
      spoke,
      giverPositionManager,
      takerPositionManager,
      colReserveId,
      debtReserveId,
      debtToken,
      repayAmount,
      withdrawAmount,
      onBehalfOf
    );
  }

  /// @dev Decodes the lending context
  // 0: [95 bits unused] [1 bit setupFlag] [160 bits spoke address]
  // 1: [160 bits giver position manager address]
  // 2: [160 bits taker position manager address]
  // 3: [256 bits collateral reserve id]
  // 4: [256 bits debt reserve id]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (
      address spoke,
      address giverPositionManager,
      address takerPositionManager,
      uint256 colReserveId,
      uint256 debtReserveId,
      bool setupFlag
    )
  {
    uint256 firstWord = lendingContext.decodeUint256();
    assembly ('memory-safe') {
      spoke := and(firstWord, MASK_160_BITS)
      setupFlag := and(shr(SETUP_FLAG_OFFSET, firstWord), MASK_1_BIT)
    }

    giverPositionManager = lendingContext.decodeAddress(1);
    takerPositionManager = lendingContext.decodeAddress(2);
    colReserveId = lendingContext.decodeUint256(3);
    debtReserveId = lendingContext.decodeUint256(4);
  }
}
