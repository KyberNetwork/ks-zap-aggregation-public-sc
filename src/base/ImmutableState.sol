// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {IWETH} from 'ks-common-sc/src/interfaces/IWETH.sol';

import {
  IERC20Metadata
} from 'openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Metadata.sol';

import {Common} from 'ks-common-sc/src/base/Common.sol';

/// @title ImmutableState
/// @notice Immutable state of the adapters: the address of the deployment, the wrapped native token
/// and whether the chain is Arc-like
contract ImmutableState is Common {
  /// @dev Address of the deployment, which differs from `address(this)` in a delegatecall
  address internal immutable original;

  /// @dev Wrapped native token
  IWETH internal immutable WETH;

  /// @dev Whether the wrapped native token has 6 decimals
  bool internal immutable IS_ARC_CHAIN_LIKE;

  /// @param _WETH The wrapped native token
  constructor(address _WETH) {
    original = address(this);
    WETH = IWETH(_WETH);

    IS_ARC_CHAIN_LIKE = IERC20Metadata(_WETH).decimals() == 6;
  }
}
