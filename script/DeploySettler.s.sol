// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import 'script/Base.s.sol';
import 'src/KSZapSettlerV3.sol';

contract DeployKSZapSettlerV3Script is BaseZapAggScript {
  string salt = '261209';

  /**
   * @dev Deploys KSZapSettlerV3 contract to specified chains
   *
   * Usage:
   * # Deploy to multiple chains using chain ids or aliases
   * forge script DeployKSZapSettlerV3Script \
   *   --sig "run(string[])" \
   *   "[1,137,8453]" \
   *   --broadcast
   */
  function run(string[] memory chainIds) public multiChain(chainIds) {
    if (bytes(salt).length == 0) {
      revert('salt is required');
    }
    string memory contractSalt = string.concat('KSZapSettlerV3_', salt);

    bytes memory creationCode = abi.encodePacked(
      vm.getCode('KSZapSettlerV3'),
      abi.encode(
        adminOf[vm.getChainId()],
        guardiansOf[vm.getChainId()],
        rescuersOf[vm.getChainId()],
        calldataSignersOf[vm.getChainId()]
      )
    );

    (address deployed,) = _createXDeploy(keccak256(bytes(contractSalt)), creationCode);
    if (vm.isContext(VmSafe.ForgeContext.ScriptBroadcast)) {
      _writeAddress('settler', deployed);
    }
  }
}
