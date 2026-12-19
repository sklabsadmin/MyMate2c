// The sign-in bonus, told early (2026-12-19): the claim screen line, the
// Your Coins card and the DM nudge all ask openSignInBonus, so it must never
// offer coins that would not be paid.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mythos_live/src/features/wallet/coin_wallet.dart';
import 'package:mythos_live/src/features/wallet/presentation/coin_claim_screen.dart';
import 'package:mythos_live/src/features/wallet/sign_in_bonus.dart';

CoinWalletState _wallet({Set<String>? collected, int? link = 100}) =>
    CoinWalletState(
      enabled: true,
      balance: 100,
      grantValues: {'link': ?link},
      collected: collected,
    );

void main() {
  setUp(() => debugSignInAvailable = true);
  tearDown(() => debugSignInAvailable = null);

  group('openSignInBonus', () {
    test('a signed-out visitor who never had it is offered the server amount',
        () {
      expect(openSignInBonus(_wallet(), authed: false, linkedBefore: false),
          100);
    });

    test('nothing once signed in, or signed in before on this device', () {
      expect(openSignInBonus(_wallet(), authed: true, linkedBefore: false),
          isNull);
      expect(openSignInBonus(_wallet(), authed: false, linkedBefore: true),
          isNull);
    });

    test('nothing once the bonus is in the wallet', () {
      expect(
          openSignInBonus(_wallet(collected: {'link'}),
              authed: false, linkedBefore: false),
          isNull);
    });

    test('nothing without a wallet, a price, or a way to sign in', () {
      expect(openSignInBonus(null, authed: false, linkedBefore: false),
          isNull);
      expect(
          openSignInBonus(const CoinWalletState(enabled: false),
              authed: false, linkedBefore: false),
          isNull);
      expect(
          openSignInBonus(_wallet(link: null),
              authed: false, linkedBefore: false),
          isNull);
      debugSignInAvailable = false;
      expect(openSignInBonus(_wallet(), authed: false, linkedBefore: false),
          isNull);
    });
  });

  group('claim screen', () {
    Future<void> pumpClaim(WidgetTester tester, int? bonus) async {
      await tester.pumpWidget(MaterialApp(
        home: Stack(children: [
          CoinClaimScreen(
            grants: const [CoinGrant('welcome', 80), CoinGrant('daily', 20)],
            balance: 100,
            signInBonus: bonus,
            onCollect: () {},
          ),
        ]),
      ));
      // Long enough for the rows to fade in, short of clearing itself.
      await tester.pump(const Duration(milliseconds: 2000));
    }

    testWidgets('says what signing in adds, when there is a bonus',
        (tester) async {
      await pumpClaim(tester, 100);
      expect(find.text('+100 more when you sign in'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('says nothing about signing in when there is none',
        (tester) async {
      await pumpClaim(tester, null);
      expect(find.byKey(const ValueKey('claim_sign_in_bonus')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
