// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {
  ILendingActionAdapter
} from '../../../interfaces/adapters/lending/ILendingActionAdapter.sol';
import {CommonLibrary} from '../../../libraries/CommonLibrary.sol';
import {BoolAddress} from '../../../types/BoolAddress.sol';

import {DaiJoinLike} from '../../../vendors/maker-dao/DaiJoinLike.sol';
import {GemJoinLike} from '../../../vendors/maker-dao/GemJoinLike.sol';
import {JugLike} from '../../../vendors/maker-dao/JugLike.sol';
import {VatLike} from '../../../vendors/maker-dao/VatLike.sol';

import {CalldataDecoder} from 'ks-common-sc/src/libraries/calldata/CalldataDecoder.sol';
import {Math} from 'openzeppelin-contracts/contracts/utils/math/Math.sol';

/// @title MakerDaoActionAdapter
/// @notice Lending action adapter of MakerDAO vaults
contract MakerDaoActionAdapter is ILendingActionAdapter {
  using CalldataDecoder for bytes;
  using CommonLibrary for address;

  /// @dev Fixed point unit of 27 decimals
  uint256 internal constant RAY = 1e27;

  /// @inheritdoc ILendingActionAdapter
  function getNormalizedHF(bytes calldata lendingContext, address user)
    external
    view
    returns (uint256 normalizedHF)
  {
    (GemJoinLike gemJoin,, JugLike jug,) = _decodeLendingContext(lendingContext);

    VatLike vat = gemJoin.vat();
    bytes32 ilk = gemJoin.ilk();

    (uint256 ink, uint256 art) = vat.urns(ilk, user);
    if (art == 0) {
      return type(uint256).max;
    }

    // `spot` is the delayed OSM price already divided by the liquidation ratio `mat`, and Dog
    // liquidates when `ink * spot < art * rate`. The rate is projected with the pending drip
    (,, uint256 spot,,) = vat.ilks(ilk);
    uint256 rate = _getRate(jug, vat, ilk);

    normalizedHF = Math.mulDiv(ink * spot, 1e18, art * rate);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateral(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address onBehalfOf
  ) external payable {
    _supplyCollateralAndBorrow(lendingContext, collateralToken, supplyAmount, 0, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function withdrawCollateral(
    bytes calldata lendingContext,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    _repayAndWithdrawCollateral(lendingContext, address(0), 0, withdrawAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function borrow(
    bytes calldata lendingContext,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    _supplyCollateralAndBorrow(lendingContext, address(0), 0, borrowAmount, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function repay(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address onBehalfOf
  ) external payable {
    _repayAndWithdrawCollateral(lendingContext, debtToken, repayAmount, 0, onBehalfOf);
  }

  /// @inheritdoc ILendingActionAdapter
  function supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    address, // debtToken
    uint256 borrowAmount,
    address onBehalfOf
  ) external payable {
    _supplyCollateralAndBorrow(
      lendingContext, collateralToken, supplyAmount, borrowAmount, onBehalfOf
    );
  }

  /// @inheritdoc ILendingActionAdapter
  function repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    address, // collateralToken
    uint256 withdrawAmount,
    address onBehalfOf
  ) external payable {
    _repayAndWithdrawCollateral(lendingContext, debtToken, repayAmount, withdrawAmount, onBehalfOf);
  }

  /// @dev Joins `supplyAmount` of collateral and draws `borrowAmount` of DAI for `onBehalfOf` in
  /// the vat
  function _supplyCollateralAndBorrow(
    bytes calldata lendingContext,
    address collateralToken,
    uint256 supplyAmount,
    uint256 borrowAmount,
    address onBehalfOf
  ) internal {
    (GemJoinLike gemJoin, DaiJoinLike daiJoin, JugLike jug, bool approvalFlag) =
      _decodeLendingContext(lendingContext);

    VatLike vat = gemJoin.vat();
    bytes32 ilk = gemJoin.ilk();

    if (supplyAmount > 0) {
      if (approvalFlag) {
        collateralToken.forceApproveInf(address(gemJoin));
      }
      gemJoin.join(onBehalfOf, supplyAmount);
    }

    vat.frob(
      ilk,
      onBehalfOf,
      onBehalfOf,
      address(this),
      int256(_convertTo18(supplyAmount, gemJoin.dec())),
      int256(Math.ceilDiv(borrowAmount * RAY, jug.drip(ilk)))
    );

    if (borrowAmount > 0) {
      if (approvalFlag) {
        vat.hope(address(daiJoin));
      }
      daiJoin.exit(address(this), borrowAmount);
    }
  }

  /// @dev Repays DAI debt and withdraws collateral of `onBehalfOf` in the vat. `type(uint256).max`
  /// repays or withdraws all.
  function _repayAndWithdrawCollateral(
    bytes calldata lendingContext,
    address debtToken,
    uint256 repayAmount,
    uint256 withdrawAmount,
    address onBehalfOf
  ) internal {
    (GemJoinLike gemJoin, DaiJoinLike daiJoin,, bool approvalFlag) =
      _decodeLendingContext(lendingContext);

    VatLike vat = gemJoin.vat();
    bytes32 ilk = gemJoin.ilk();

    (uint256 ink, uint256 art) = vat.urns(ilk, onBehalfOf);
    (, uint256 rate,,,) = vat.ilks(ilk);

    uint256 dink;
    if (withdrawAmount == type(uint256).max) {
      dink = ink;
    } else {
      dink = Math.min(ink, _convertTo18(withdrawAmount, gemJoin.dec()));
    }

    uint256 dart;
    if (repayAmount == type(uint256).max) {
      dart = art;
    } else {
      dart = Math.min(art, repayAmount * RAY / rate);
    }

    if (dart > 0) {
      if (approvalFlag) {
        debtToken.forceApproveInf(address(daiJoin));
      }
      daiJoin.join(address(this), Math.ceilDiv(dart * rate, RAY));
    }

    vat.frob(ilk, onBehalfOf, onBehalfOf, address(this), -int256(dink), -int256(dart));

    if (dink > 0) {
      if (onBehalfOf != address(this)) {
        vat.flux(ilk, onBehalfOf, address(this), dink);
      }
      gemJoin.exit(address(this), _convertFrom18(dink, gemJoin.dec()));
    }
  }

  /// @dev Decodes the lending context into the gem join, the DAI join, the jug and the approval
  /// flag
  // 0: [1 bit approvalFlag] [160 bits gem join address]
  // 1: [160 bits dai join address]
  // 2: [160 bits jug address]
  function _decodeLendingContext(bytes calldata lendingContext)
    internal
    pure
    returns (GemJoinLike gemJoin, DaiJoinLike daiJoin, JugLike jug, bool approvalFlag)
  {
    BoolAddress first = BoolAddress.wrap(lendingContext.decodeUint256());
    gemJoin = GemJoinLike(first.addressValue());
    approvalFlag = first.boolValue();
    daiJoin = DaiJoinLike(lendingContext.decodeAddress(1));
    jug = JugLike(lendingContext.decodeAddress(2));
  }

  /// @dev Scales `amount` from `decimals` to 18 decimals
  function _convertTo18(uint256 amount, uint256 decimals) internal pure returns (uint256) {
    unchecked {
      return amount * 10 ** (18 - decimals);
    }
  }

  /// @dev Scales `amount` from 18 decimals to `decimals`
  function _convertFrom18(uint256 amount, uint256 decimals) internal pure returns (uint256) {
    unchecked {
      return amount / 10 ** (18 - decimals);
    }
  }

  /// @dev Returns the stability fee rate of `ilk` as of the current timestamp
  function _getRate(JugLike jug, VatLike vat, bytes32 ilk) internal view returns (uint256 rate) {
    (, uint256 prev,,,) = vat.ilks(ilk);
    (uint256 duty, uint256 rho) = jug.ilks(ilk);

    rate = _rpow(jug.base() + duty, block.timestamp - rho, RAY) * prev / RAY;
  }

  /// @dev Returns `x` to the power `n` in fixed point with base `b`
  function _rpow(uint256 x, uint256 n, uint256 b) internal pure returns (uint256 z) {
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
