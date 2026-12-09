// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {ApprovalMode} from '../../types/ApprovalMode.sol';

import {IEVC} from '../../vendors/euler-v2/IEVC.sol';
import {IEVault} from '../../vendors/euler-v2/IEVault.sol';

import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';
import {EfficientHashLib} from 'solady/utils/EfficientHashLib.sol';

/// @title EulerV2Actions
/// @notice Lending operations of Euler V2 on decoded parameters
library EulerV2Actions {
  /// @dev Returns the normalized health factor of `user`, as the collateral value over the
  /// liability value in `debtVault`
  function getNormalizedHF(IEVault debtVault, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    // `accountLiquidity` can revert when the vault is not the controller of the account
    if (debtVault.debtOf(user) == 0) {
      return type(uint256).max;
    }

    (uint256 collateralValue, uint256 liabilityValue) = debtVault.accountLiquidity(user, true);
    if (liabilityValue == 0) {
      return type(uint256).max;
    }

    // Euler liquidates when the collateral value is less than or equal to the liability value, so
    // equality must stay below 1e18 to remain liquidatable
    if (collateralValue == liabilityValue) {
      return 1e18 - 1;
    }
    normalizedHF = Math.mulDiv(collateralValue, 1e18, liabilityValue);
  }

  /// @dev Deposits `supplyAmount` and borrows `borrowAmount` for `onBehalfOf` in one EVC batch. A
  /// zero amount skips its step. The setup flag adds the batch items that enable the collateral and
  /// the controller, and the approval mode applies to the collateral token.
  function supplyCollateralAndBorrow(
    IEVault collateralVault,
    IEVault debtVault,
    ApprovalMode approvalMode,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    IEVC evc = IEVC(collateralVault.EVC());

    // At most the enable collateral, deposit, enable controller and borrow items
    IEVC.BatchItem[] memory items = _mallocBatchItems(4);
    uint256 batchIndex = 0;

    if (supplyAmount > 0) {
      approvalMode.approve(collateralToken, address(collateralVault), supplyAmount);

      if (setupFlag) {
        items[batchIndex++] = IEVC.BatchItem({
          targetContract: address(evc),
          onBehalfOfAccount: address(0),
          value: 0,
          data: abi.encodeCall(evc.enableCollateral, (onBehalfOf, address(collateralVault)))
        });
      }

      items[batchIndex++] = IEVC.BatchItem({
        targetContract: address(collateralVault),
        onBehalfOfAccount: address(this),
        value: 0,
        data: abi.encodeCall(collateralVault.deposit, (supplyAmount, onBehalfOf))
      });
    }

    if (borrowAmount > 0) {
      if (setupFlag) {
        items[batchIndex++] = IEVC.BatchItem({
          targetContract: address(evc),
          onBehalfOfAccount: address(0),
          value: 0,
          data: abi.encodeCall(evc.enableController, (onBehalfOf, address(debtVault)))
        });
      }

      items[batchIndex++] = IEVC.BatchItem({
        targetContract: address(debtVault),
        onBehalfOfAccount: onBehalfOf,
        value: 0,
        data: abi.encodeCall(debtVault.borrow, (borrowAmount, address(this)))
      });
    }

    _resizeBatchItems(items, batchIndex);
    evc.batch(items);

    approvalMode.resetApproval(collateralToken, address(collateralVault), supplyAmount);
  }

  /// @dev Repays debt and redeems collateral of `onBehalfOf` in one EVC batch. A zero amount skips
  /// its step, and `type(uint256).max` repays or withdraws all.
  function repayAndWithdrawCollateral(
    IEVault collateralVault,
    IEVault debtVault,
    ApprovalMode approvalMode,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    IEVC evc = IEVC(collateralVault.EVC());

    // At most the repay and redeem items
    IEVC.BatchItem[] memory items = _mallocBatchItems(2);
    uint256 batchIndex = 0;

    if (repayAmount > 0) {
      if (repayAmount != type(uint256).max) {
        repayAmount = Math.min(debtVault.debtOf(onBehalfOf), repayAmount);
      }
      approvalMode.approve(debtToken, address(debtVault), repayAmount);
      items[batchIndex++] = IEVC.BatchItem({
        targetContract: address(debtVault),
        onBehalfOfAccount: address(this),
        value: 0,
        data: abi.encodeCall(debtVault.repay, (repayAmount, onBehalfOf))
      });
    }

    if (withdrawAmount > 0) {
      uint256 withdrawShares;
      if (withdrawAmount == type(uint256).max) {
        withdrawShares = type(uint256).max;
      } else {
        withdrawShares = Math.min(
          collateralVault.balanceOf(onBehalfOf), // user's supply shares
          collateralVault.convertToShares(withdrawAmount) + 1 // required shares to withdraw
        );
      }

      // If this contract is authorized, it can act on behalf of the user
      bool isAuthorized = evc.isAccountOperatorAuthorized(onBehalfOf, address(this));

      items[batchIndex++] = IEVC.BatchItem({
        targetContract: address(collateralVault),
        onBehalfOfAccount: isAuthorized ? onBehalfOf : address(this),
        value: 0,
        data: abi.encodeCall(collateralVault.redeem, (withdrawShares, address(this), onBehalfOf))
      });
    }

    _resizeBatchItems(items, batchIndex);
    evc.batch(items);

    approvalMode.resetApproval(debtToken, address(debtVault), repayAmount);
  }

  /// @dev Allocates a batch of `capacity` items without zeroing them. The caller must write each
  /// item it keeps, then shrink the batch with {_resizeBatchItems}.
  function _mallocBatchItems(uint256 capacity)
    private
    pure
    returns (IEVC.BatchItem[] memory items)
  {
    bytes32[] memory buffer = EfficientHashLib.malloc(capacity);
    assembly ('memory-safe') {
      items := buffer
    }
  }

  /// @dev Shrinks `items` to its first `length` items, which must not exceed its current length
  function _resizeBatchItems(IEVC.BatchItem[] memory items, uint256 length) private pure {
    assembly ('memory-safe') {
      mstore(items, length)
    }
  }
}
