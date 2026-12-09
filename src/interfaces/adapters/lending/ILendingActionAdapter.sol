// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

/// @title ILendingActionAdapter
/// @notice Interface of the lending action adapters
interface ILendingActionAdapter {
  /// @notice Thrown when the adapter does not support supplying collateral on behalf of a user
  error SupplyCollateralOnBehalfOfNotSupported();

  /// @notice Thrown when the adapter does not support withdrawing collateral on behalf of a user
  error WithdrawCollateralOnBehalfOfNotSupported();

  /// @notice Thrown when the adapter does not support borrowing on behalf of a user
  error BorrowOnBehalfOfNotSupported();

  /// @notice Thrown when the adapter does not support repaying on behalf of a user
  error RepayOnBehalfOfNotSupported();

  /**
   * @notice Returns the health factor of a position, normalized across lending protocols
   * @dev The value is the liquidation-weighted collateral value divided by the debt value, in WAD.
   * The position can be liquidated when it is below 1e18. The maximum uint256 means no debt.
   * @param lendingContext The encoded lending info
   * @param user The owner of the position
   * @return normalizedHF The normalized health factor
   */
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF);

  /**
   * @notice Supply collateral to the lending pool
   * @param lendingContext The encoded lending info
   * @param collateralToken The collateral token
   * @param supplyAmount The amount of collateral to supply
   * @param onBehalfOf The address to act on behalf of
   */
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable;

  /**
   * @notice Withdraw collateral from the lending pool
   * @param lendingContext The encoded lending info
   * @param collateralToken The collateral token
   * @param withdrawAmount The amount of collateral to withdraw
   * @param onBehalfOf The address to act on behalf of
   */
  function withdrawCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable;

  /**
   * @notice Borrow debt from the lending pool
   * @param lendingContext The encoded lending info
   * @param debtToken The debt token
   * @param borrowAmount The amount of debt to borrow
   * @param onBehalfOf The address to act on behalf of
   */
  function borrow(
    bytes calldata lendingContext,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable;

  /**
   * @notice Repay debt to the lending pool
   * @param lendingContext The encoded lending info
   * @param debtToken The debt token
   * @param repayAmount The amount of debt to repay
   * @param onBehalfOf The address to act on behalf of
   */
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable;

  /**
   * @notice Supply collateral and borrow debt from the lending pool
   * @param lendingContext The encoded lending info
   * @param collateralToken The collateral token
   * @param supplyAmount The amount of collateral to supply
   * @param debtToken The debt token
   * @param borrowAmount The amount of debt to borrow
   * @param onBehalfOf The address to act on behalf of
   */
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address debtToken,
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable;

  /**
   * @notice Repay debt and withdraw collateral from the lending pool
   * @param lendingContext The encoded lending info
   * @param debtToken The debt token
   * @param repayAmount The amount of debt to repay
   * @param collateralToken The collateral token
   * @param withdrawAmount The amount of collateral to withdraw
   * @param onBehalfOf The address to act on behalf of
   */
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address collateralToken,
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable;
}
