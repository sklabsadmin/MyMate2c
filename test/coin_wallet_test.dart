// The client half of Mythos Coins: what the wallet parser is allowed to
// believe. Every test is named for the mistake it catches — the classic ones
// here are treating "switched off" as "broke", treating "no wallet" as
// "empty wallet", and letting the client invent a price.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:mythos_live/src/core/config/app_config.dart';
import 'package:mythos_live/src/features/wallet/coin_wallet.dart';
import 'package:mythos_live/src/features/wallet/presentation/coins_sheet.dart';

void main() {
  test('enabled:false parses as a disabled wallet, never as a zero balance', () {
    final state = CoinWalletState.fromResponse({'enabled': false});
    expect(state, isNotNull);
    expect(state!.enabled, isFalse);
    // A disabled wallet must not look like a poor one.
    expect(state.balance, 0);
    expect(state.tributePrices, isEmpty);
  });

  test('wallet:null (an unrecognised id) parses as no wallet at all', () {
    final state = CoinWalletState.fromResponse({'enabled': true, 'wallet': null});
    expect(state, isNull);
  });

  test('a full response carries balance, prices and grants through intact', () {
    final state = CoinWalletState.fromResponse({
      'enabled': true,
      'granted': [
        {'reason': 'welcome', 'delta': 80},
        {'reason': 'daily', 'delta': 20},
      ],
      'wallet': {
        'balance': 100,
        'lifetime_earned': 100,
        'lifetime_spent': 0,
        'today': {'reply_grants': 3, 'reply_grant_cap': 20},
        'prices': {
          'gift': {'small': 5, 'medium': 15, 'large': 50},
        },
        'recent': [
          {'id': 'grant:welcome:u', 'delta': 80, 'kind': 'grant', 'reason': 'welcome'},
        ],
      },
    });
    expect(state, isNotNull);
    expect(state!.enabled, isTrue);
    expect(state.balance, 100);
    expect(state.replyGrantsToday, 3);
    expect(state.tributePrices, {'small': 5, 'medium': 15, 'large': 50});
    expect(state.lastGranted.map((g) => g.reason), ['welcome', 'daily']);
    expect(state.recent, hasLength(1));
  });

  test('grant labels survive a reason the client has never heard of', () {
    // A new server-side faucet must show up as itself in a toast, not crash it.
    const grant = CoinGrant('prophecy', 7);
    expect(grant.label, 'prophecy');
    expect(const CoinGrant('daily', 25).label, 'Dawn offering');
  });

  test('every gift in the catalogue has a ♥ value, and nothing else does', () {
    // Two lists that must agree and live in different files: the catalogue the
    // sheet draws, and the ♥ mapping the chat screen scores with. A gift added
    // to one and not the other silently scores zero — this is the test that
    // fails instead.
    expect(
      AppConfig.tributeHeartScore.keys.toSet(),
      kTributeOptions.map((o) => o.item).toSet(),
    );
    expect(AppConfig.tributeHeartScore['roses'], 1);
    expect(AppConfig.tributeHeartScore['ambrosia'], 3);
    expect(AppConfig.tributeHeartScore['pendant'], 10);
  });

  test('every gift in the catalogue has artwork on disk, at a shippable size', () {
    // A renamed or missing asset is a grey box in production and a green test
    // suite everywhere else — Flutter resolves assets at runtime, so nothing
    // else in this project would notice. The size ceiling is here because
    // assets/images is globbed into every deploy: the source art for these
    // three was 4.8MB, and unprepared it would have gone out with the app.
    for (final option in kTributeOptions) {
      final file = File(option.asset);
      expect(file.existsSync(), isTrue,
          reason: '${option.item} points at ${option.asset}, which is not there');
      expect(file.lengthSync(), lessThan(60 * 1024),
          reason: '${option.asset} is too heavy to glob into every deploy');
      // The name has to be derivable from the item key, or the next gift gets
      // wired to the wrong picture.
      expect(option.asset, 'assets/images/gift_${option.item}.png');
    }
  });

  test('the earn list quotes the server, and hardcodes no faucet amount', () {
    // The bug this catches actually shipped: replyGrant went from 1 to 8 on
    // the worker and the sheet went on telling everyone "+1", because the
    // number was written into the widget. Amounts and prices both belong to
    // the server; the sheet is only allowed to render what it was handed.
    final source = File('lib/src/features/wallet/presentation/coins_sheet.dart')
        .readAsStringSync();
    final earnRows = RegExp(r"_EarnRow\([^)]*\)", dotAll: true)
        .allMatches(source)
        .map((m) => m.group(0)!)
        .where((row) => !row.contains('this.icon'));
    expect(earnRows, isNotEmpty, reason: 'the earn list moved — update this test');
    for (final row in earnRows) {
      expect(row, isNot(matches(RegExp(r"'\+\d"))),
          reason: 'a faucet amount is written into the widget: $row');
    }
  });

  test('a gift reward is a real file, and belongs to the character who sends it', () {
    // Two mistakes this catches. A missing file is a grey box in the chat,
    // invisible to every other test. And an entry filed under the wrong
    // character means Hercules flexes at someone who gave roses to Penelope,
    // which is the kind of bug you can see from space.
    for (final entry in kGiftRewards.entries) {
      final character = entry.key;
      for (final reward in entry.value.entries) {
        expect(kTributeOptions.map((o) => o.item), contains(reward.key),
            reason: '${reward.key} is not a gift this app sells');
        final file = File(reward.value);
        expect(file.existsSync(), isTrue,
            reason: '$character rewards ${reward.key} with ${reward.value}, '
                'which is not on disk');
        expect(file.lengthSync(), lessThan(400 * 1024),
            reason: '${reward.value} is too heavy to glob into every deploy');
        expect(reward.value, contains(character),
            reason: 'a reward filed under $character should be a picture of '
                'them — ${reward.value} looks like someone else');
      }
    }
    // Nothing is sent for a character with no entry; that is the normal case
    // and must stay silent rather than falling back to a stranger's photo.
    // Since the 1.0.6 App Review cleanup that is every character.
    expect(giftRewardAsset('penelope', 'roses'), isNull);
    expect(giftRewardAsset(null, 'roses'), isNull);
    expect(giftRewardAsset('hercules', 'roses'), isNull);
  });

  test('the pendant and the laurel are the gifts given once, and the sheet knows it', () {
    // once:true is what makes the row read "Worn"/"Given" instead of a price,
    // and it must match the server's COINS.gifts — where a keepsake's ledger
    // id is derived from (user, character) so it cannot be bought twice.
    final once = kTributeOptions.where((o) => o.once).map((o) => o.item);
    expect(once, ['pendant', 'laurel']);
    // Ascending price, so the 1500 laurel sits at the bottom of the sheet.
    expect(kTributeOptions.map((o) => o.item),
        ['roses', 'ambrosia', 'pendant', 'laurel']);
    expect(AppConfig.tributeHeartScore['laurel'], greaterThan(
        AppConfig.tributeHeartScore['pendant']!));
  });

  test('keepsakes come back off the wire with who holds them and when', () {
    final state = CoinWalletState.fromResponse({
      'enabled': true,
      'wallet': {
        'balance': 400,
        'pendants': ['odysseus'],
        'keepsakes': [
          {'item': 'pendant', 'ref': 'odysseus', 'at': '2026-10-01 08:00:00'},
          {'item': 'laurel', 'ref': 'penelope', 'at': '2026-10-05 12:34:56'},
        ],
      },
    })!;
    expect(state.holds('laurel', 'penelope'), isTrue);
    // A laurel given to Penelope is nobody else's, and is not a pendant.
    expect(state.holds('laurel', 'odysseus'), isFalse);
    expect(state.holds('pendant', 'penelope'), isFalse);
    final laurel = state.keepsakesFor('penelope').single;
    // Ledger time is UTC; the profile shows it in local time.
    expect(laurel.givenAt, DateTime.utc(2026, 10, 5, 12, 34, 56));
  });

  test('a pendant known only from the old pendants list still counts as held', () {
    // A server without `keepsakes` (or a test that only sets pendants) must
    // not suddenly offer a worn pendant for sale again.
    const state = CoinWalletState(enabled: true, pendants: ['odysseus']);
    expect(state.holds('pendant', 'odysseus'), isTrue);
    expect(state.keepsakesFor('odysseus').single.givenAt, isNull);
    expect(state.keepsakesFor(null), isEmpty);
  });

  test('gifts are named in the history, never as a bare "gift"', () {
    expect(tributeHistoryLabel('roses', 'Penelope'), 'Roses for Penelope');
    expect(tributeHistoryLabel('laurel', 'Penelope'),
        'Golden Laurel for Penelope');
    // A custom character the roster does not know drops the name, not the gift.
    expect(tributeHistoryLabel('roses', null), 'Roses');
    expect(tributeHistoryLabel('laurel', null), 'Golden Laurel');
    // An item this build does not sell still reads as something.
    expect(tributeHistoryLabel('lyre', 'Penelope'), 'Tribute');
  });

  test('worn pendants come back off the wire as character ids', () {
    final state = CoinWalletState.fromResponse({
      'enabled': true,
      'wallet': {
        'balance': 400,
        'prices': {
          'gift': {'roses': 50, 'ambrosia': 150, 'pendant': 500},
        },
        'pendants': ['odysseus', 'penelope'],
      },
    });
    expect(state!.pendants, ['odysseus', 'penelope']);
    expect(state.tributePrices['pendant'], 500);
  });

  test('a wallet that has never been read prices nothing, rather than zero', () {
    // An empty price map means "not priced yet". The sheet must disable those
    // rows — a row showing 0 would look free.
    final state = CoinWalletState.fromResponse({
      'enabled': true,
      'wallet': {'balance': 100},
    });
    expect(state!.tributePrices, isEmpty);
    expect(state.pendants, isEmpty);
  });

  test('a single gift is handed over with an article, a plural without', () {
    // "*gives golden laurel to Zeus*" reads like a telegram.
    String giving(String item) =>
        kTributeOptions.firstWhere((o) => o.item == item).givingPhrase;
    expect(giving('roses'), 'roses');
    expect(giving('ambrosia'), 'ambrosia');
    expect(giving('pendant'), 'a pendant');
    expect(giving('laurel'), 'a golden laurel');
  });

  test('the launch cache keeps the keepsakes, so a cold start does not sell a laurel twice', () {
    final live = CoinWalletState.fromResponse({
      'enabled': true,
      'wallet': {
        'balance': 616,
        'prices': {'gift': {'roses': 50, 'laurel': 1500}},
        'pendants': ['odysseus'],
        'keepsakes': [
          {'item': 'laurel', 'ref': 'penelope', 'at': '2026-10-06 11:00:00'},
        ],
      },
    })!;
    final back = CoinWalletState.fromCacheJson(live.toCacheJson())!;
    expect(back.balance, 616);
    expect(back.tributePrices['laurel'], 1500);
    expect(back.holds('laurel', 'penelope'), isTrue);
    expect(back.holds('pendant', 'odysseus'), isTrue);
    expect(back.keepsakesFor('penelope').single.givenAt,
        DateTime.utc(2026, 10, 6, 11));
    // An older cache without keepsakes still reads, and claims nothing.
    final old = CoinWalletState.fromCacheJson({'enabled': true, 'balance': 5})!;
    expect(old.keepsakes, isEmpty);
    expect(CoinWalletState.fromCacheJson({'enabled': false}), isNull);
  });

  group('earn checklist', () {
    test('once-only bonuses and the last daily are read off the wallet', () {
      final state = CoinWalletState.fromResponse({
        'enabled': true,
        'wallet': {
          'balance': 120,
          'collected': ['link'],
          'last_daily_on': '2026-12-19',
        },
      })!;
      expect(state.collected, {'link'});
      expect(state.dailyClaimedOn(DateTime(2026, 12, 19, 23, 59)), isTrue);
      expect(state.dailyClaimedOn(DateTime(2026, 12, 20)), isFalse);
      // A chat turn moves only the balance; the ticks must survive it.
      expect(state.copyWith(balance: 128).collected, {'link'});
    });

    test('an older worker that says nothing ticks nothing', () {
      final state = CoinWalletState.fromResponse({
        'enabled': true,
        'wallet': {'balance': 120},
      })!;
      expect(state.collected, isNull);
      expect(state.dailyClaimedOn(DateTime(2026, 12, 19)), isFalse);
    });
  });
}
