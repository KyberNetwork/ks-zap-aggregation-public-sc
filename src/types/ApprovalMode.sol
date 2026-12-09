// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';

/// @notice How a lending operation approves the token it sends to the protocol, encoded in 2 bits
/// of the first word of the lending context
enum ApprovalMode {
  /// Approves nothing and uses the existing allowance
  NONE,
  /// Approves the amount of the operation, and resets the allowance to 0 after the call
  EXACT,
  /// Approves `type(uint256).max`
  MAX
}

using ApprovalModeLibrary for ApprovalMode global;

/// @title ApprovalModeLibrary
/// @notice Approves and resets token allowances according to an {ApprovalMode}
library ApprovalModeLibrary {
  using TokenHelper for address;

  /// @dev Approves `spender` for `amount` of `token` according to `self`. It does nothing for the
  /// mode `NONE`, a zero amount or a native token. For the mode `EXACT`, an `amount` of
  /// `type(uint256).max` approves the balance of this contract, since the protocol works out the
  /// amount to repay.
  function approve(ApprovalMode self, address token, address spender, uint256 amount) internal {
    if (self == ApprovalMode.NONE || amount == 0 || token.isNative()) {
      return;
    }

    if (self == ApprovalMode.MAX) {
      token.forceApprove(spender, type(uint256).max);
    } else {
      if (amount == type(uint256).max) {
        amount = token.selfBalance();
      }
      token.forceApprove(spender, amount);
    }
  }

  /// @dev Resets the allowance of `spender` to 0 after an operation that approved `amount` of
  /// `token`. It does nothing unless `self` is `EXACT`, `amount` is not zero and `token` is not
  /// native.
  function resetApproval(ApprovalMode self, address token, address spender, uint256 amount)
    internal
  {
    if (self == ApprovalMode.EXACT && amount != 0 && !token.isNative()) {
      token.forceApprove(spender, 0);
    }
  }
}
