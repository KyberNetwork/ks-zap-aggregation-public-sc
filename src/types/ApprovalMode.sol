// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {TokenHelper} from 'ks-common-sc/src/libraries/token/TokenHelper.sol';

/// @notice How a lending operation approves the token it sends to the protocol, encoded in 2 bits
/// of the first word of the lending context
enum ApprovalMode {
  /// Approves nothing. The operation uses the existing allowance.
  NONE,
  /// Approves the amount of the operation, or the token balance of this contract when the amount
  /// is `type(uint256).max`. Sets the allowance to 0 after the call.
  EXACT,
  /// Approves `type(uint256).max`. Keeps the allowance after the call.
  MAX
}

using ApprovalModeLibrary for ApprovalMode global;

/// @title ApprovalModeLibrary
/// @notice Approves and resets token allowances according to an {ApprovalMode}
library ApprovalModeLibrary {
  using TokenHelper for address;

  /// @dev Approves `spender` for `token` according to `self`. Does nothing for the mode `NONE`, a
  /// zero `amount` or a native `token`.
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

  /// @dev Sets the allowance of `spender` for `token` to 0. Does nothing unless `self` is `EXACT`,
  /// `amount` is not zero and `token` is not native.
  function resetApproval(ApprovalMode self, address token, address spender, uint256 amount)
    internal
  {
    if (self == ApprovalMode.EXACT && amount != 0 && !token.isNative()) {
      token.forceApprove(spender, 0);
    }
  }
}
