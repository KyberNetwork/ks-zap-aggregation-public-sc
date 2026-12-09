// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {CommonLibrary} from '../CommonLibrary.sol';

import {DaiJoinLike} from '../../vendors/maker-dao/DaiJoinLike.sol';
import {GemJoinLike} from '../../vendors/maker-dao/GemJoinLike.sol';
import {JugLike} from '../../vendors/maker-dao/JugLike.sol';
import {VatLike} from '../../vendors/maker-dao/VatLike.sol';

import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title MakerDaoActions
/// @notice Lending operations of MakerDAO vaults on decoded parameters
library MakerDaoActions {
  using CommonLibrary for address;
  /// @dev Fixed point unit of 27 decimals
  uint256 internal constant RAY = 1e27;

  /// @dev Returns the normalized health factor of the vault of `user` in 1e18. Returns the maximum
  /// when the vault has no debt.
  function getNormalizedHF(address gemJoin, address jug, address user)
    internal
    view
    returns (uint256 normalizedHF)
  {
    VatLike vat = GemJoinLike(gemJoin).vat();
    bytes32 ilk = GemJoinLike(gemJoin).ilk();

    (uint256 ink, uint256 art) = vat.urns(ilk, user);
    if (art == 0) {
      return type(uint256).max;
    }

    // `spot` is the delayed OSM price already divided by the liquidation ratio `mat`, and Dog
    // liquidates when `ink * spot < art * rate`. The rate is projected with the pending drip
    (,, uint256 spot,,) = vat.ilks(ilk);
    uint256 rate = _getRate(jug, address(vat), ilk);

    normalizedHF = Math.mulDiv(ink * spot, 1e18, art * rate);
  }

  /// @dev Joins `supplyAmount` of collateral and draws `borrowAmount` of DAI for `onBehalfOf` in
  /// the vat. The setup flag lets the DAI join move the vat DAI of this contract.
  function supplyCollateralAndBorrow(
    address gemJoin,
    address daiJoin,
    address jug,
    bool setupFlag,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    VatLike vat = GemJoinLike(gemJoin).vat();
    bytes32 ilk = GemJoinLike(gemJoin).ilk();

    if (supplyAmount > 0) {
      collateralToken.forceApproveInf(gemJoin);
      GemJoinLike(gemJoin).join(onBehalfOf, supplyAmount);
      collateralToken.resetApproval(gemJoin);
    }

    vat.frob(
      ilk,
      onBehalfOf,
      onBehalfOf,
      address(this),
      int256(_convertTo18(supplyAmount, GemJoinLike(gemJoin).dec())),
      int256(Math.ceilDiv(borrowAmount * RAY, JugLike(jug).drip(ilk)))
    );

    if (borrowAmount > 0) {
      if (setupFlag) {
        vat.hope(daiJoin);
      }
      DaiJoinLike(daiJoin).exit(address(this), borrowAmount);
    }
  }

  /// @dev Repays DAI debt and withdraws collateral of `onBehalfOf` in the vat. `type(uint256).max`
  /// repays or withdraws all.
  function repayAndWithdrawCollateral(
    address gemJoin,
    address daiJoin,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    VatLike vat = GemJoinLike(gemJoin).vat();
    bytes32 ilk = GemJoinLike(gemJoin).ilk();

    (uint256 ink, uint256 art) = vat.urns(ilk, onBehalfOf);
    (, uint256 rate,,,) = vat.ilks(ilk);

    uint256 dink;
    if (withdrawAmount == type(uint256).max) {
      dink = ink;
    } else {
      dink = Math.min(ink, _convertTo18(withdrawAmount, GemJoinLike(gemJoin).dec()));
    }

    uint256 dart;
    if (repayAmount == type(uint256).max) {
      dart = art;
    } else {
      dart = Math.min(art, repayAmount * RAY / rate);
    }

    if (dart > 0) {
      uint256 repayDai = Math.ceilDiv(dart * rate, RAY);
      debtToken.forceApproveInf(daiJoin);
      DaiJoinLike(daiJoin).join(address(this), repayDai);
      debtToken.resetApproval(daiJoin);
    }

    vat.frob(ilk, onBehalfOf, onBehalfOf, address(this), -int256(dink), -int256(dart));

    if (dink > 0) {
      if (onBehalfOf != address(this)) {
        vat.flux(ilk, onBehalfOf, address(this), dink);
      }
      GemJoinLike(gemJoin).exit(address(this), _convertFrom18(dink, GemJoinLike(gemJoin).dec()));
    }
  }

  /// @dev Scales `amount` from `decimals` to 18 decimals
  function _convertTo18(uint256 amount, uint256 decimals) private pure returns (uint256) {
    unchecked {
      return amount * 10 ** (18 - decimals);
    }
  }

  /// @dev Scales `amount` from 18 decimals to `decimals`
  function _convertFrom18(uint256 amount, uint256 decimals) private pure returns (uint256) {
    unchecked {
      return amount / 10 ** (18 - decimals);
    }
  }

  /// @dev Returns the stability fee rate of `ilk` as of the current timestamp
  function _getRate(address jug, address vat, bytes32 ilk) private view returns (uint256 rate) {
    (, uint256 prev,,,) = VatLike(vat).ilks(ilk);
    (uint256 duty, uint256 rho) = JugLike(jug).ilks(ilk);

    rate = _rpow(JugLike(jug).base() + duty, block.timestamp - rho, RAY) * prev / RAY;
  }

  /// @dev Returns `x` to the power `n` in fixed point with base `b`
  function _rpow(uint256 x, uint256 n, uint256 b) private pure returns (uint256 z) {
    assembly {
      switch x
      case 0 {
        switch n
        case 0 { z := b }
        default { z := 0 }
      }
      default {
        switch mod(n, 2)
        case 0 { z := b }
        default { z := x }
        let half := div(b, 2) // for rounding.
        for { n := div(n, 2) } n { n := div(n, 2) } {
          let xx := mul(x, x)
          if iszero(eq(div(xx, x), x)) { revert(0, 0) }
          let xxRound := add(xx, half)
          if lt(xxRound, xx) { revert(0, 0) }
          x := div(xxRound, b)
          if mod(n, 2) {
            let zx := mul(z, x)
            if and(iszero(iszero(x)), iszero(eq(div(zx, x), z))) { revert(0, 0) }
            let zxRound := add(zx, half)
            if lt(zxRound, zx) { revert(0, 0) }
            z := div(zxRound, b)
          }
        }
      }
    }
  }
}
