// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import '../../../libraries/BitMask.sol';
import {MorphoActions} from '../../../libraries/lending/MorphoActions.sol';

import {MarketParams} from '../../../vendors/morpho/IMorpho.sol';

/// @title ZapMorphoAdapter
/// @notice Lending action adapter of Morpho Blue markets
contract ZapMorphoAdapter is ILendingActionAdapter {
  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (address morpho, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    normalizedHF = MorphoActions.getNormalizedHF(morpho, marketParams, user);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (address morpho, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.supplyCollateral(morpho, marketParams, supplyAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (address morpho, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.withdrawCollateral(morpho, marketParams, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(bytes calldata lendingContext, address, uint256 borrowAmount, address onBehalfOf)
    external
    payable
  {
    (address morpho, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.borrow(morpho, marketParams, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(bytes calldata lendingContext, address, uint256 repayAmount, address onBehalfOf)
    external
    payable
  {
    (address morpho, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.repay(morpho, marketParams, repayAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 supplyAmount,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (address morpho, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.supplyCollateralAndBorrow(
      morpho, marketParams, supplyAmount, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 repayAmount,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (address morpho, MarketParams calldata marketParams) = _decodeLendingContext(lendingContext);
    MorphoActions.repayAndWithdrawCollateral(
      morpho, marketParams, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Decodes the lending context
  // 0: [96 bits unused] [160 bits morpho address]
  // 1-5: [5 words of 256 bits] market params
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (address morpho, MarketParams calldata marketParams)
  {
    assembly ('memory-safe') {
      let firstWord := calldataload(lendingContext.offset)
      morpho := and(firstWord, MASK_160_BITS)
      marketParams := add(lendingContext.offset, 0x20)
    }
  }
}
