import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/services/auth_service.dart';
import 'coin_wallet.dart';

/// The sign-in bonus, told early (Adam, 2026-12-19): a line on the claim
/// screen, a card on the Your Coins sheet, and a one-time nudge in a DM.
/// All three ask [openSignInBonus] whether there is still a bonus to offer,
/// so none of them promises coins that would not be paid.

/// Whether this device has ever been signed in. The link bonus is paid once
/// per account, so someone who signed in before and then out would be
/// promised coins they already had. Re-read whenever the sign-in changes.
final everLinkedProvider = FutureProvider<bool>((ref) async {
  ref.watch(authProvider);
  return AuthNotifier.hasEverLinked();
});

/// Stands in for the platform check in tests, which run as no platform that
/// offers sign-in.
@visibleForTesting
bool? debugSignInAvailable;

/// Whether this platform offers sign-in at all ([AuthNotifier.signInAvailable],
/// or the test's stand-in).
bool get signInOnThisPlatform =>
    debugSignInAvailable ?? AuthNotifier.signInAvailable;

/// The coins signing in would still pay this visitor, or null when there is
/// nothing to offer: coins off, no sign-in on this platform, already signed
/// in or signed in before, the bonus already had, or the wallet not read yet
/// (the amount comes from the server and is never assumed).
int? openSignInBonus(
  CoinWalletState? wallet, {
  required bool authed,
  required bool linkedBefore,
}) {
  if (!AppConfig.coinsUiEnabled) return null;
  if (!signInOnThisPlatform) return null;
  if (wallet == null || !wallet.enabled) return null;
  if (authed || linkedBefore) return null;
  if (wallet.collected?.contains('link') ?? false) return null;
  final amount = wallet.grantValues['link'] ?? 0;
  return amount > 0 ? amount : null;
}

/// [openSignInBonus] from the providers, for a widget that has a ref. While
/// "signed in before" is still being read it says null: better a moment
/// without the offer than an offer to someone it does not apply to.
int? watchSignInBonus(WidgetRef ref) => openSignInBonus(
      ref.watch(coinWalletProvider).value,
      authed: ref.watch(authProvider).value?.authenticated ?? false,
      linkedBefore: ref.watch(everLinkedProvider).value ?? true,
    );
