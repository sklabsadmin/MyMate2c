// The Your Coins sheet (2026-12-19): the buy button is always there, the
// earn list ticks what is had, only the cheapest gift out of reach says what
// it would take, and the balance counts only from what was last seen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mythos_live/src/core/services/auth_service.dart';
import 'package:mythos_live/src/features/wallet/coin_wallet.dart';
import 'package:mythos_live/src/features/wallet/presentation/coins_sheet.dart';
import 'package:mythos_live/src/features/wallet/sign_in_bonus.dart';
import 'package:shared_preferences/shared_preferences.dart';

CoinWalletState _wallet({
  int balance = 100,
  Set<String>? collected,
  String? lastDailyOn,
}) =>
    CoinWalletState(
      enabled: true,
      balance: balance,
      tributePrices: const {
        'roses': 50,
        'ambrosia': 150,
        'pendant': 500,
        'laurel': 1500,
      },
      grantValues: const {'daily': 20, 'reply': 8, 'link': 100, 'profile': 200},
      replyGrantCap: 20,
      collected: collected,
      lastDailyOn: lastDailyOn,
    );

class _FixedWallet extends CoinWalletNotifier {
  _FixedWallet(this.wallet);
  final CoinWalletState wallet;
  @override
  Future<CoinWalletState?> build() async => wallet;
}

class _SignedOut extends AuthNotifier {
  @override
  Future<AuthState> build() async => AuthState.signedOut;
}

String _today() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
}

/// Opens the sheet over a bare page and lets the opening animations finish.
Future<void> _open(
  WidgetTester tester,
  CoinWalletState wallet, {
  bool inChat = true,
  List<String>? storeReasons,
}) async {
  tester.view.physicalSize = const Size(390, 1600) * 3.0;
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        coinWalletProvider.overrideWith(() => _FixedWallet(wallet)),
        authProvider.overrideWith(_SignedOut.new),
      ],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showCoinsSheet(
                  context,
                  ref: ref,
                  characterName: inChat ? 'Yuki' : null,
                  characterId: inChat ? 'yuki' : null,
                  onTribute: inChat ? (_, _) {} : null,
                  onGetCoins: (reason) => storeReasons?.add(reason ?? ''),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

String _shownBalance(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('coins_sheet_balance'))).data!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Buy More Coins sits under the balance', (tester) async {
    await _open(tester, _wallet(), inChat: false);
    expect(find.text('Buy More Coins'), findsOneWidget);
  });

  testWidgets('only the cheapest gift out of reach says what it needs',
      (tester) async {
    final reasons = <String>[];
    await _open(tester, _wallet(balance: 100), storeReasons: reasons);
    expect(find.textContaining('Needs 50 more coins'), findsOneWidget);
    expect(find.textContaining('Needs 400'), findsNothing);
    expect(find.textContaining('Needs 1400'), findsNothing);
    // The quiet ones still lead to the store.
    await tester.tap(find.text('Designer Bag'));
    await tester.pumpAndSettle();
    expect(reasons.single, contains('500 coins'));
  });

  testWidgets('the earn list ticks today\'s daily and bonuses already had',
      (tester) async {
    await _open(
      tester,
      _wallet(collected: {'profile'}, lastDailyOn: _today()),
      inChat: false,
    );
    Icon iconIn(String key) => tester.widget<Icon>(find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Icon),
        ).first);
    expect(iconIn('earn_daily').icon, Icons.check_circle);
    expect(iconIn('earn_profile').icon, Icons.check_circle);
    expect(iconIn('earn_reply').icon, isNot(Icons.check_circle));
  });

  testWidgets('the balance counts only from what was last seen',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'coins_sheet_seen_balance': 100});
    await _open(tester, _wallet(balance: 128), inChat: false);
    expect(_shownBalance(tester), '128');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('coins_sheet_seen_balance'), 128);
  });

  testWidgets('the sign-in bonus is a card of its own while it is open',
      (tester) async {
    debugSignInAvailable = true;
    addTearDown(() => debugSignInAvailable = null);
    await _open(tester, _wallet(), inChat: false);
    expect(find.text('Sign in for +100 coins'), findsOneWidget);
    // Not listed twice.
    expect(find.byKey(const ValueKey('earn_link')), findsNothing);
  });

  testWidgets('once the bonus is had, it is a ticked row, not a card',
      (tester) async {
    debugSignInAvailable = true;
    addTearDown(() => debugSignInAvailable = null);
    await _open(tester, _wallet(collected: {'link'}), inChat: false);
    expect(find.byKey(const ValueKey('coins_sheet_sign_in_bonus')),
        findsNothing);
    expect(find.byKey(const ValueKey('earn_link')), findsOneWidget);
  });

  testWidgets('a first look starts from 0 and lands on the balance',
      (tester) async {
    await _open(tester, _wallet(balance: 240), inChat: false);
    expect(_shownBalance(tester), '240');
  });
}
