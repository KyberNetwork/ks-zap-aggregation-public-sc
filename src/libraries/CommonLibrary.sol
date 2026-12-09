// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IAllowanceTransfer} from 'ks-common-sc/src/interfaces/IAllowanceTransfer.sol';

import {IWETH} from 'ks-common-sc/src/interfaces/IWETH.sol';
import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title CommonLibrary
/// @notice Balance, arithmetic, approval and wrapping helpers shared by the adapters
library CommonLibrary {
  using TokenHelper for address;
  using CommonLibrary for *;

  /// @dev Returns the balance of this contract in `token` less 1, or zero when the balance is zero
  function selfBalanceMinusOne(address token) internal view returns (uint256) {
    return Math.saturatingSub(token.selfBalance(), 1);
  }

  /// @dev Adds `delta` to `value` without an overflow check
  function addDelta(uint256 value, int256 delta) internal pure returns (uint256 result) {
    assembly ('memory-safe') {
      result := add(value, delta)
    }
  }

  /// @dev Subtracts `delta` from `value` without an overflow check
  function subDelta(uint256 value, int256 delta) internal pure returns (uint256 result) {
    assembly ('memory-safe') {
      result := sub(value, delta)
    }
  }

  /// @dev Returns `value0 - value1` as a signed value, without an overflow check
  function sub(uint256 value0, uint256 value1) internal pure returns (int256 result) {
    assembly ('memory-safe') {
      result := sub(value0, value1)
    }
  }

  /// @dev Approves `spender` for the maximum amount of `token`
  function forceApproveInf(address token, address spender) internal {
    token.forceApprove(spender, type(uint256).max);
  }

  /// @dev Sets the allowance of `spender` for `token` to 0
  function resetApproval(address token, address spender) internal {
    token.forceApprove(spender, 0);
  }

  /// @dev Approves `permit2` for the maximum amount of `token`, and approves `spender` in `permit2`
  /// for the maximum amount and expiration
  function permit2ApproveInf(address token, address spender, IAllowanceTransfer permit2) internal {
    forceApproveInf(token, address(permit2));
    permit2.approve(token, spender, type(uint160).max, type(uint48).max);
  }

  /// @dev Wraps the native balance of this contract. A failed deposit is ignored.
  function wrapETH(IWETH WETH) internal {
    uint256 balance = address(this).balance;
    if (balance > 0) {
      try WETH.deposit{value: balance}() {} catch {}
    }
  }

  /// @dev Unwraps the WETH balance of this contract, less 1. A failed withdrawal is ignored.
  function unwrapWETH(IWETH WETH) internal {
    unchecked {
      uint256 balance = address(WETH).selfBalance();
      if (balance > 1) {
        try WETH.withdraw(balance - 1) {} catch {}
      }
    }
  }
}
