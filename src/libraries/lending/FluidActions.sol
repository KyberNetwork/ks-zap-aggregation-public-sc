// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {IFluidVaultResolver} from '../../vendors/fluid/IFluidVaultResolver.sol';
import {IFluidVaultT1} from '../../vendors/fluid/IFluidVaultT1.sol';

import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';

import {IERC721} from 'openzeppelin-contracts/contracts/token/ERC721/IERC721.sol';
import {
  IERC721Enumerable
} from 'openzeppelin-contracts/contracts/token/ERC721/extensions/IERC721Enumerable.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title FluidActions
/// @notice Lending operations of Fluid vaults on decoded parameters
library FluidActions {
  using TokenHelper for address;

  /// @notice Thrown when the resolver returns no liquidation price for the vault of a position
  error FluidOraclePriceUnavailable(address vault);

  /**
   * @dev Returns the normalized health factor of the position `nftId`. Returns the maximum when
   * the position has no debt.
   * @dev The NFT id 0 reads the newest NFT of the vault factory. Use it only directly after an
   * opening call, which minted that NFT.
   */
  function getNormalizedHF(address vault, address resolver, uint256 nftId)
    internal
    view
    returns (uint256 normalizedHF)
  {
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

  /// @dev Supplies and borrows in one vault operation, and transfers the position NFT to
  /// `onBehalfOf` when it is not this contract
  function supplyCollateralAndBorrow(
    address vault,
    ApprovalMode approvalMode,
    uint256 nftId,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    uint256 msgValue = 0;

    if (supplyAmount > 0 && collateralToken.isNative()) {
      msgValue = supplyAmount;
    }
    approvalMode.approve(collateralToken, vault, supplyAmount);

    (nftId,,) = IFluidVaultT1(vault).operate{value: msgValue}(
      nftId, int256(supplyAmount), int256(borrowAmount), address(0)
    );
    approvalMode.resetApproval(collateralToken, vault, supplyAmount);
    if (onBehalfOf != address(this)) {
      address vaultFactory = IFluidVaultT1(vault).VAULT_FACTORY();
      IERC721(vaultFactory).transferFrom(address(this), onBehalfOf, nftId);
    }
  }

  /// @dev Repays and withdraws in one vault operation, and transfers the position NFT to
  /// `onBehalfOf` when it is not this contract. `type(uint256).max` repays or withdraws all.
  function repayAndWithdrawCollateral(
    address vault,
    address resolver,
    ApprovalMode approvalMode,
    uint256 nftId,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    (IFluidVaultResolver.UserPosition memory userPosition,) =
      IFluidVaultResolver(resolver).positionByNftId(nftId);

    // A full repay keeps the maximum. The mode `EXACT` then approves the balance of this contract,
    // because the vault works out the debt to take.
    uint256 approvalAmount = repayAmount == type(uint256).max
      ? type(uint256).max
      : Math.min(repayAmount, userPosition.borrow);

    uint256 nativeValue;
    if (repayAmount == type(uint256).max) {
      // -type(int256).max repays all. For a native debt, the value is the balance of this
      // contract, because the vault works out the debt to take. The vault sends the remainder back.
      if (debtToken.isNative()) nativeValue = address(this).balance;
      repayAmount = 1 << 255;
    } else {
      repayAmount = Math.min(repayAmount, userPosition.borrow);
      if (debtToken.isNative()) nativeValue = repayAmount;
    }

    if (withdrawAmount == type(uint256).max) {
      // -type(int256).max
      withdrawAmount = 1 << 255;
    } else {
      withdrawAmount = Math.min(withdrawAmount, userPosition.supply);
    }

    approvalMode.approve(debtToken, vault, approvalAmount);
    unchecked {
      (nftId,,) = IFluidVaultT1(vault).operate{value: nativeValue}(
        nftId, -int256(withdrawAmount), -int256(repayAmount), address(0)
      );
    }
    approvalMode.resetApproval(debtToken, vault, approvalAmount);

    if (onBehalfOf != address(this)) {
      address vaultFactory = IFluidVaultT1(vault).VAULT_FACTORY();
      IERC721(vaultFactory).transferFrom(address(this), onBehalfOf, nftId);
    }
  }
}
