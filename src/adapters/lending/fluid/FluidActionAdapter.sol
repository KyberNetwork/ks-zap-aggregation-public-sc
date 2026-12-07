// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import {CommonLibrary} from '../../../libraries/CommonLibrary.sol';
import {BoolAddress} from '../../../types/BoolAddress.sol';

import {IFluidVaultResolver} from '../../../vendors/fluid/IFluidVaultResolver.sol';
import {IFluidVaultT1} from '../../../vendors/fluid/IFluidVaultT1.sol';

import '../../../libraries/BitMask.sol';
import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';
import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';

import {IERC721} from 'openzeppelin-contracts/contracts/token/ERC721/IERC721.sol';
import {
  IERC721Enumerable
} from 'openzeppelin-contracts/contracts/token/ERC721/extensions/IERC721Enumerable.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title FluidActionAdapter
/// @notice Lending action adapter of Fluid vaults
contract FluidActionAdapter is ILendingActionAdapter {
  using CommonLibrary for address;
  using CalldataDecoder for bytes;
  using TokenHelper for address;

  /// @notice Thrown when the resolver returns no liquidation price for the vault of a position
  error FluidOraclePriceUnavailable(address vault);

  receive() external payable {}

  /**
   * @inheritdoc ILendingActionAdapter
   * @dev The NFT id 0 of the lending context, which opens a position, reads the newest NFT of the
   * vault factory. Use it only directly after an opening call, which minted that NFT.
   */
  function getNormalizedHF(bytes calldata lendingContext, address)
    external
    view
    returns (uint256 normalizedHF)
  {
    (address vault, address resolver,, uint256 nftId) = _decodeLendingContext(lendingContext);

    if (nftId == 0) {
      // The vault factory mints the NFT id `totalSupply` after it increments it
      nftId = IERC721Enumerable(IFluidVaultT1(vault).VAULT_FACTORY()).totalSupply();
    }

    (
      IFluidVaultResolver.UserPosition memory userPosition,
      IFluidVaultResolver.VaultEntireData memory vaultData
    ) = IFluidVaultResolver(resolver).positionByNftId(nftId);

    if (userPosition.borrow == 0) {
      return type(uint256).max;
    }

    // The resolver returns a zero price when the vault has no oracle or every oracle call reverts,
    // and the vault cannot liquidate at a zero price
    if (vaultData.configs.oraclePriceLiquidate == 0) {
      revert FluidOraclePriceUnavailable(vaultData.vault);
    }

    // `oraclePriceLiquidate` is the debt per collateral in 1e27 and `liquidationThreshold` is in
    // 4 decimals (9000 = 90%)
    uint256 collateralValue =
      Math.mulDiv(userPosition.supply, vaultData.configs.oraclePriceLiquidate, 1e27);
    uint256 liquidationLimit =
      Math.mulDiv(collateralValue, vaultData.configs.liquidationThreshold, 1e4);
    // The resolver subtracts the dust debt from `borrow`, while the tick that liquidation reads
    // includes it
    normalizedHF =
      Math.mulDiv(liquidationLimit, 1e18, userPosition.borrow + userPosition.dustBorrow);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    (address vault,, bool approvalFlag, uint256 nftId) = _decodeLendingContext(lendingContext);
    _supplyCollateralAndBorrow(
      vault, approvalFlag, nftId, collateralToken, supplyAmount, 0, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    (address vault, address resolver,, uint256 nftId) = _decodeLendingContext(lendingContext);
    _repayAndWithdrawCollateral(
      vault, resolver, false, nftId, address(0), 0, withdrawAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    (address vault,,, uint256 nftId) = _decodeLendingContext(lendingContext);
    _supplyCollateralAndBorrow(vault, false, nftId, address(0), 0, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    (address vault, address resolver, bool approvalFlag, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    _repayAndWithdrawCollateral(
      vault, resolver, approvalFlag, nftId, debtToken, repayAmount, 0, onBehalfOf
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
    (address vault,, bool approvalFlag, uint256 nftId) = _decodeLendingContext(lendingContext);
    _supplyCollateralAndBorrow(
      vault, approvalFlag, nftId, collateralToken, supplyAmount, borrowAmount, onBehalfOf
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
    (address vault, address resolver, bool approvalFlag, uint256 nftId) =
      _decodeLendingContext(lendingContext);
    _repayAndWithdrawCollateral(
      vault, resolver, approvalFlag, nftId, debtToken, repayAmount, withdrawAmount, onBehalfOf
    );
  }

  /// @dev Supplies and borrows in one vault operation, and transfers the position NFT to
  /// `onBehalfOf` when it is not this contract
  function _supplyCollateralAndBorrow(
    address vault,
    bool approvalFlag,
    uint256 nftId,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    uint256 msgValue = 0;

    if (supplyAmount > 0) {
      if (collateralToken.isNative()) {
        msgValue = supplyAmount;
      } else if (approvalFlag) {
        collateralToken.forceApproveInf(vault);
      }
    }

    (nftId,,) = IFluidVaultT1(vault).operate{value: msgValue}(
      nftId, int256(supplyAmount), int256(borrowAmount), address(0)
    );
    if (onBehalfOf != address(this)) {
      address vaultFactory = IFluidVaultT1(vault).VAULT_FACTORY();
      IERC721(vaultFactory).transferFrom(address(this), onBehalfOf, nftId);
    }
  }

  /// @dev Repays and withdraws in one vault operation, and transfers the position NFT to
  /// `onBehalfOf` when it is not this contract. `type(uint256).max` repays or withdraws all.
  function _repayAndWithdrawCollateral(
    address vault,
    address resolver,
    bool approvalFlag,
    uint256 nftId,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    (IFluidVaultResolver.UserPosition memory userPosition,) =
      IFluidVaultResolver(resolver).positionByNftId(nftId);

    if (repayAmount == type(uint256).max && !debtToken.isNative()) {
      // -type(int256).max
      repayAmount = 1 << 255;
    } else {
      repayAmount = Math.min(repayAmount, userPosition.borrow);
    }

    if (withdrawAmount == type(uint256).max) {
      // -type(int256).max
      withdrawAmount = 1 << 255;
    } else {
      withdrawAmount = Math.min(withdrawAmount, userPosition.supply);
    }

    unchecked {
      if (repayAmount > 0 && !debtToken.isNative() && approvalFlag) {
        debtToken.forceApproveInf(vault);
      }
      (nftId,,) = IFluidVaultT1(vault).operate{value: debtToken.isNative() ? repayAmount : 0}(
        nftId, -int256(withdrawAmount), -int256(repayAmount), address(0)
      );
    }

    if (onBehalfOf != address(this)) {
      address vaultFactory = IFluidVaultT1(vault).VAULT_FACTORY();
      IERC721(vaultFactory).transferFrom(address(this), onBehalfOf, nftId);
    }
  }

  /// @dev Decodes the lending context into the vault, the resolver, the approval flag and the NFT
  /// id
  // 0: [1 bit approvalFlag] [160 bits vault or resolver address]
  // 1: [256 bits NFT ID]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (address vault, address resolver, bool approvalFlag, uint256 nftId)
  {
    BoolAddress first = BoolAddress.wrap(lendingContext.decodeUint256());
    vault = first.addressValue();
    resolver = lendingContext.decodeAddress(1);
    approvalFlag = first.boolValue();
    nftId = lendingContext.decodeUint256(2);
  }
}
