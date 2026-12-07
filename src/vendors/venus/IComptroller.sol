// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

interface IComptroller {
  function enterMarketBehalf(address onBehalf, address vToken) external returns (uint256);

  function enterMarkets(address[] calldata vTokens) external returns (uint256[] memory);

  function exitMarket(address vToken) external returns (uint256);

  function updateDelegate(address delegate, bool allowBorrows) external;

  function getAssetsIn(address account) external view returns (address[] memory);

  function oracle() external view returns (address);

  function getEffectiveLtvFactor(address account, address vToken, uint8 weightingStrategy)
    external
    view
    returns (uint256);

  function vaiController() external view returns (address);
}
