// SPDX-License-Identifier: BSD-3-Clause
pragma solidity ^0.8.0;

/// @title IVAIController
/// @notice Subset of the Venus VAI controller
interface IVAIController {
  /// @notice Returns the VAI debt of `borrower`, including the accrued interest
  function getVAIRepayAmount(address borrower) external view returns (uint256);
}
