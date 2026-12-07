// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {MASK_160_BITS} from '../libraries/BitMask.sol';

/**
 * @notice A boolean and an address packed into a 256-bit value
 * @dev Layout: 1 bit boolean value | 160 bits address value
 */
type BoolAddress is uint256;

using BoolAddressLibrary for BoolAddress global;

/**
 * @notice Packs a boolean and an address into a {BoolAddress}
 * @param boolValue The boolean value
 * @param addressValue The address value
 * @return result The packed value
 */
function toBoolAddress(bool boolValue, address addressValue) pure returns (BoolAddress result) {
  assembly ('memory-safe') {
    result := or(shl(160, boolValue), addressValue)
  }
}

/// @title BoolAddressLibrary
/// @notice Reads the values of a {BoolAddress}
library BoolAddressLibrary {
  /// @dev Bit offset of the boolean value
  uint256 internal constant BOOL_VALUE_OFFSET = 160;

  /// @dev Returns the boolean value
  function boolValue(BoolAddress self) internal pure returns (bool _boolValue) {
    assembly ('memory-safe') {
      _boolValue := shr(BOOL_VALUE_OFFSET, self)
    }
  }

  /// @dev Returns the address value
  function addressValue(BoolAddress self) internal pure returns (address _addressValue) {
    assembly ('memory-safe') {
      _addressValue := and(self, MASK_160_BITS)
    }
  }

  /// @dev Returns the boolean value and the address value
  function unpack(BoolAddress self) internal pure returns (bool _boolValue, address _addressValue) {
    assembly ('memory-safe') {
      _boolValue := shr(BOOL_VALUE_OFFSET, self)
      _addressValue := and(self, MASK_160_BITS)
    }
  }
}
