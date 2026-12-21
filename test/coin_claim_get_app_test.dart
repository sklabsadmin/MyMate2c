// The claim screen's one button, "More coins in the app": drawn only when
// the caller passes onGetApp (the website, not an Android browser), and a tap
// on it both opens the App Store and lets the conversation begin.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mythos_live/src/features/wallet/coin_wallet.dart';
import 'package:mythos_live/src/features/wallet/presentation/coin_claim_screen.dart';

void main() {

  Future<void> mount(
    WidgetTester tester, {
    VoidCallback? onGetApp,
    required VoidCallback onCollect,
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 3.0;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          CoinClaimScreen(
            grants: const [CoinGrant('welcome', 50)],
            balance: 50,
            onGetApp: onGetApp,
            onCollect: onCollect,
          ),
        ]),
      ),
    ));
    await tester.pump();
  }

  testWidgets('no button without onGetApp, and the usual short hold',
      (tester) async {
    var collected = 0;
    await mount(tester, onCollect: () => collected++);
    expect(find.byKey(const ValueKey('coin_claim_get_app')), findsNothing);
    await tester.pump(CoinClaimScreen.fill + CoinClaimScreen.hold);
    expect(collected, 1);
  });

  testWidgets('the button opens the store and begins the conversation once',
      (tester) async {
    var opened = 0;
    var collected = 0;
    await mount(tester,
        onGetApp: () => opened++, onCollect: () => collected++);
    expect(find.text('More coins in the app'), findsOneWidget);
    expect(find.text('Get Mythos Live on the App Store'), findsOneWidget);

    // Still up after the usual hold: there is time to read it.
    await tester.pump(CoinClaimScreen.fill + CoinClaimScreen.hold);
    expect(collected, 0);

    await tester.tap(find.byKey(const ValueKey('coin_claim_get_app')));
    await tester.pump();
    expect(opened, 1);
    expect(collected, 1);

    // The timer does not collect a second time.
    await tester.pump(CoinClaimScreen.holdWithAppOffer);
    expect(collected, 1);
  });

  testWidgets('with the offer showing it still clears itself', (tester) async {
    var collected = 0;
    await mount(tester, onGetApp: () {}, onCollect: () => collected++);
    await tester.pump(CoinClaimScreen.fill + CoinClaimScreen.holdWithAppOffer);
    expect(collected, 1);
  });
}
