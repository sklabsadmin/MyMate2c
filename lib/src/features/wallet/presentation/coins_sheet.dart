import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/data/characters.dart';
import '../../../core/data/remote_catalogue.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/storage_service.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_theme.dart';
import 'mythos_coin.dart';
import '../../auth/presentation/sign_in_sheet.dart';
import '../coin_wallet.dart';
import '../sign_in_bonus.dart';

/// The tribute a player can offer a character, priced by the server.
/// One gift in the catalogue. The price is NOT here: it arrives with every
/// wallet read, because the server owns what things cost.
class TributeOption {
  /// The API key the worker prices — roses | ambrosia | pendant | laurel.
  final String item;
  final String label;
  final String detail;

  /// The painted gift. Prepared from the source art at 256px and quantised —
  /// 50KB for all three — because `assets/images/` is globbed into every
  /// deploy and this app has had a payload emergency before.
  final String asset;

  /// A keepsake: given once per character and kept from then on, rather than
  /// consumed.
  final bool once;

  /// What a keepsake's row says once the character holds it, in place of the
  /// price and the description. Only read when [once].
  final String heldBadge;
  final String heldDetail;

  /// The gift as the stage direction names it — "*gives [giving] to Zeus*".
  /// Null reads the label in lower case, which suits a plural or a mass noun
  /// (roses, ambrosia) but not a single thing (a pendant).
  final String? giving;

  const TributeOption(
    this.item,
    this.label,
    this.detail,
    this.asset, {
    this.once = false,
    this.heldBadge = 'Given',
    this.heldDetail = 'Theirs since you gave it.',
    this.giving,
  });

  String get givingPhrase => giving ?? label.toLowerCase();
}

/// The gifts this build ships with, in ascending price. The asset names match
/// the item keys the worker prices, so the mapping is mechanical rather than
/// remembered.
///
/// What the app offers is [kTributeOptions]: this list with the worker's
/// catalogue laid over it, which is how a gift added after this build was
/// made gets a row in the sheet.
const List<TributeOption> kBundledTributeOptions = [
  TributeOption('roses', 'Roses', 'A small kindness — they will notice.',
      'assets/images/gift_roses.png'),
  TributeOption('ambrosia', 'Ambrosia', 'Food of the gods, offered by hand.',
      'assets/images/gift_ambrosia.png'),
  TributeOption('pendant', 'Pendant', 'Theirs to wear. Given once.',
      'assets/images/gift_pendant.png',
      once: true,
      heldBadge: 'Worn',
      heldDetail: 'Worn since you gave it.',
      giving: 'a pendant'),
  // gift_laurel.png is a drawn stand-in until Adam's artwork replaces it.
  TributeOption('laurel', 'Golden Laurel',
      'The crown of gods and heroes. Given once.',
      'assets/images/gift_laurel.png',
      once: true,
      heldBadge: 'Crowned',
      heldDetail: 'Crowned with it since you gave it.',
      giving: 'a golden laurel'),
];

RemoteCatalogue? _tributesFrom;
List<TributeOption>? _tributes;

/// Every gift the app knows how to draw: [kBundledTributeOptions], with the
/// worker's catalogue applied — rewritten labels and art for the ones this
/// build has, and whole new entries for the ones it does not.
///
/// A gift the worker has since stopped offering is STILL here. A keepsake
/// given last month has to keep its name and picture on the profile, and an
/// old chat bubble its art; what leaves is the row in the sheet, which reads
/// [offeredTributeOptions].
List<TributeOption> get kTributeOptions {
  final catalogue = RemoteCatalogue.current;
  if (catalogue.gifts.isEmpty) return kBundledTributeOptions;
  final cached = _tributes;
  if (cached != null && identical(_tributesFrom, catalogue)) return cached;

  final remote = {for (final g in catalogue.gifts) g['item'] as String: g};
  final merged = <TributeOption>[];
  for (final option in kBundledTributeOptions) {
    final g = remote.remove(option.item);
    merged.add(g == null
        ? option
        : TributeOption(
            option.item,
            g['label'] as String? ?? option.label,
            g['detail'] as String? ?? option.detail,
            g['image'] as String? ?? option.asset,
            // Never from the catalogue: whether a gift is once-only is baked
            // into the ledger keys of every one already given.
            once: option.once,
            heldBadge: g['heldBadge'] as String? ?? option.heldBadge,
            heldDetail: g['heldDetail'] as String? ?? option.heldDetail,
            giving: g['giving'] as String? ?? option.giving,
          ));
  }
  for (final g in remote.values) {
    final label = g['label'] as String?;
    final detail = g['detail'] as String?;
    final image = g['image'] as String?;
    // A new gift missing what its row draws is left out until it arrives
    // whole.
    if (label == null || detail == null || image == null) continue;
    final once = g['once'] == true;
    merged.add(TributeOption(
      g['item'] as String,
      label,
      detail,
      image,
      once: once,
      heldBadge: g['heldBadge'] as String? ?? 'Given',
      heldDetail: g['heldDetail'] as String? ?? 'Theirs since you gave it.',
      giving: g['giving'] as String?,
    ));
  }
  _tributesFrom = catalogue;
  return _tributes = List.unmodifiable(merged);
}

/// The gifts to offer in the sheet, cheapest first.
///
/// [prices] is the worker's price list from the latest wallet read. It is
/// the authority on what can be bought: a gift from the catalogue that the
/// wallet does not price (the catalogue cached on this phone is older or
/// newer than the worker answering) is not offered, because tapping it could
/// only fail. The gifts compiled into the build are always listed, priced or
/// not, exactly as before — an unpriced one draws disabled.
List<TributeOption> offeredTributeOptions(Map<String, int> prices) {
  final hidden = RemoteCatalogue.current.hiddenGifts;
  final bundled = {for (final o in kBundledTributeOptions) o.item};
  final offered = [
    for (final option in kTributeOptions)
      if (!hidden.contains(option.item) &&
          (bundled.contains(option.item) || (prices[option.item] ?? 0) > 0))
        option,
  ];
  // Before the first wallet read nothing is priced: keep the written order.
  if (offered.any((o) => (prices[o.item] ?? 0) <= 0)) return offered;
  // Index as the tiebreak keeps equal prices in their written order.
  final indexed = offered.indexed.toList()
    ..sort((a, b) {
      final byPrice = prices[a.$2.item]!.compareTo(prices[b.$2.item]!);
      return byPrice != 0 ? byPrice : a.$1.compareTo(b.$1);
    });
  return [for (final entry in indexed) entry.$2];
}

/// The name a gift goes by in the history and on a profile: "Golden Laurel
/// for Penelope". [characterName] is null for a character the roster does not
/// know (a custom one), which drops the name.
String tributeHistoryLabel(String item, String? characterName) {
  final option = kTributeOptions.where((o) => o.item == item).firstOrNull;
  if (option == null) return 'Tribute';
  return characterName == null
      ? option.label
      : '${option.label} for $characterName';
}

/// What a character sends back for a gift, by character then gift.
///
/// Per-character on purpose: these are photographs of a specific person, and
/// Hercules flexing in answer to roses given to Penelope would be a bug you
/// could see from space. A character with no entry simply answers in words,
/// which is what every one of them did before this existed.
///
/// Empty since the 1.0.6 App Review cleanup removed the one entry (Hercules'
/// roses photo); every character thanks in words. The plumbing stays so a
/// reward can be added back as one line here plus its asset.
const Map<String, Map<String, String>> kGiftRewards = {};

/// The reward for [item] from [characterId], or null when there isn't one.
String? giftRewardAsset(String? characterId, String item) =>
    characterId == null ? null : kGiftRewards[characterId]?[item];

/// "Your Coins": balance, a way to buy more, tributes (in a chat), how to
/// earn, recent history.
///
/// Same sheet language as the login gate (chat_screen's _showLoginGate):
/// transparent barrier, white container with a 24px top radius, Playfair
/// title, Lato body, and a quiet way out — the app's one established way of
/// asking for something.
///
/// [onGetCoins] opens the coin store, called AFTER the sheet has closed. Both
/// callers always pass it, so "Buy More Coins" shows everywhere; null hides
/// every buy affordance and leaves unaffordable tributes disabled. With it, an unaffordable
/// tribute is no longer a dead end: tapping it goes to the store, carrying a
/// line that says what it costs and what the player has.
Future<void> showCoinsSheet(
  BuildContext context, {
  required WidgetRef ref,
  String? characterName,
  String? characterId,
  void Function(String item, int price)? onTribute,
  void Function(String? reason)? onGetCoins,
}) {
  // The page the sheet opens over. Inside the builder `context` is the
  // sheet's own, which is closing by the time sign-in opens.
  final pageContext = context;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    // Keeps a tall sheet (three tributes and a history) clear of the status
    // bar and Dynamic Island; it scrolls inside instead of sliding under them.
    useSafeArea: true,
    builder: (sheetContext) => Consumer(
      builder: (context, sheetRef, _) {
        final wallet = sheetRef.watch(coinWalletProvider).value;
        final balance = wallet?.balance ?? 0;
        final prices = wallet?.tributePrices ?? const <String, int>{};
        final grants = wallet?.grantValues ?? const <String, int>{};
        final offered = offeredTributeOptions(prices);
        // The sign-in bonus while it is still to be had: a card of its own
        // near the top, in place of its row in "How to earn".
        final signInBonus = watchSignInBonus(sheetRef);
        // Sign-in opens from the page underneath, once this sheet has gone.
        void signIn() {
          Navigator.of(sheetContext).pop();
          if (!pageContext.mounted) return;
          showSignInSheet(
            pageContext,
            ref,
            // The sign-in sheet states the bonus itself.
            title: 'Keep your coins safe',
            message: 'Your coins and conversations are saved to your account, so they '
                'are safe if you lose or replace this device.',
          );
        }

        // One gift says what it would take, not all of them: the cheapest
        // one still out of reach. The others stay a tap from the store, just
        // without the red line, so the list reads as gifts rather than
        // things they cannot have. [offered] is cheapest first once priced.
        final nudgeItem = offered
            .where((o) =>
                (prices[o.item] ?? 0) > balance &&
                !(o.once && (wallet?.holds(o.item, characterId) ?? false)))
            .map((o) => o.item)
            .firstOrNull;

        // Closes the sheet, then hands over to the store — in that order, so
        // the store is pushed from the chat, not stacked on a closing sheet.
        void getCoins([String? reason]) {
          Navigator.of(sheetContext).pop();
          onGetCoins?.call(reason);
        }

        return Container(
          padding: EdgeInsets.fromLTRB(
            24, 28, 24, 32 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: AppTheme.hairlineColor),
            boxShadow: [
              BoxShadow(
                color: AppTheme.inkColor.withOpacity(0.10),
                blurRadius: 24,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The coin, the balance counting up under it, and the ♥
                // level with its bar (the level moved here from the header on
                // 2026-08-20: gifts raise it, so it sits beside them).
                _CoinsHeader(
                  balance: balance,
                  score: sheetRef.watch(userScoreProvider),
                ),
                // Buying, right under the number it changes. Every coin moment
                // reaches the store from here: the chip opens this sheet, and
                // so does a tribute the player cannot afford.
                if (onGetCoins != null) ...[
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    key: const ValueKey('coins_sheet_get_more'),
                    onPressed: () => getCoins(),
                    icon: const Icon(Icons.add_circle_outline, size: 20),
                    label: Text(
                      'Buy More Coins',
                      style: GoogleFonts.outfit(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      elevation: 1,
                    ),
                  ),
                ],
                if (signInBonus != null) ...[
                  const SizedBox(height: 10),
                  _SignInBonusCard(amount: signInBonus, onTap: signIn),
                ],
                if (onTribute != null && characterName != null) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Offer a tribute to $characterName',
                    style: GoogleFonts.lato(
                      color: AppTheme.mutedInkColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final option in offered)
                    Builder(
                      builder: (context) {
                        final price = prices[option.item] ?? 0;
                        final affordable = price > 0 && balance >= price;
                        return _TributeRow(
                          option: option,
                          price: price,
                          // A keepsake already given reads "Worn"/"Given"
                          // instead of a price — it cannot be bought twice, and
                          // offering it again would look like a way to waste
                          // the coins.
                          held:
                              option.once &&
                              (wallet?.holds(option.item, characterId) ??
                                  false),
                          enabled: affordable,
                          // Priced but unaffordable, where coins can be bought:
                          // the row stays live and leads to the store, saying
                          // how many more it needs. Unpriced (no wallet read
                          // yet), or nowhere to buy, it stays disabled.
                          shortfall:
                              !affordable && price > 0 && onGetCoins != null
                              ? price - balance
                              : 0,
                          nudge: option.item == nudgeItem,
                          onTap: () {
                            if (affordable) {
                              Navigator.of(sheetContext).pop();
                              onTribute(option.item, price);
                            } else {
                              getCoins(
                                '${option.label} costs $price coins. '
                                'You have $balance.',
                              );
                            }
                          },
                        );
                      },
                    ),
                ],
                const SizedBox(height: 18),
                Text(
                  'HOW TO EARN',
                  style: GoogleFonts.lato(
                    color: AppTheme.faintInkColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                // Every figure below comes off the wire. None are written
                // down here, because the last time they were, replyGrant was
                // retuned server-side from 1 to 8 and this list carried on
                // advertising the old number to everyone who opened it.
                Builder(
                  // Named apart from the caller's [context]: sign-in opens
                  // from the page underneath, after this sheet has closed.
                  builder: (rowContext) {
                    final authed =
                        sheetRef.watch(authProvider).value?.authenticated ??
                        false;
                    final collected = wallet?.collected;
                    final dailyDone =
                        wallet?.dailyClaimedOn(DateTime.now()) ?? false;
                    final streak = wallet?.streakDays ?? 0;
                    final cap = wallet?.replyGrantCap ?? 0;
                    final replies = wallet?.replyGrantsToday ?? 0;
                    // Signed in is as good as collected where an older worker
                    // does not say: the link bonus is paid at sign-in.
                    final linkDone =
                        collected?.contains('link') ?? authed;
                    final profileDone = collected?.contains('profile') ?? false;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _EarnRow(
                          key: const ValueKey('earn_daily'),
                          icon: Icons.wb_twilight,
                          label: 'Return each day',
                          amount: _grant(grants, 'daily'),
                          done: dailyDone,
                          note: streak >= 2 ? '$streak days in a row' : null,
                          noteIcon: Icons.local_fire_department,
                        ),
                        _EarnRow(
                          key: const ValueKey('earn_reply'),
                          icon: Icons.chat_bubble_outline,
                          label: 'Every reply in a conversation',
                          amount: _grant(grants, 'reply'),
                          done: cap > 0 && replies >= cap,
                          note: cap > 0 ? '$replies of $cap today' : null,
                          progress: cap > 0 ? replies / cap : null,
                        ),
                        if (signInOnThisPlatform && signInBonus == null)
                          _EarnRow(
                            key: const ValueKey('earn_link'),
                            icon: Icons.account_circle_outlined,
                            label: AuthNotifier.appleAvailable
                                ? 'Sign in with Apple or Google'
                                : 'Sign in with Google',
                            amount: _grant(grants, 'link'),
                            done: linkDone,
                            onTap: linkDone || authed
                                ? null
                                : signIn,
                          ),
                        _EarnRow(
                          key: const ValueKey('earn_profile'),
                          icon: Icons.badge_outlined,
                          label: 'Complete your profile',
                          amount: _grant(grants, 'profile'),
                          done: profileDone,
                          onTap: profileDone
                              ? null
                              : () {
                                  final router = GoRouter.maybeOf(rowContext);
                                  Navigator.of(sheetContext).pop();
                                  router?.go('/my-profile');
                                },
                        ),
                      ],
                    );
                  },
                ),
                if (wallet != null && wallet.recent.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    'RECENT',
                    style: GoogleFonts.lato(
                      color: AppTheme.faintInkColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final row in wallet.recent.take(5))
                    _RecentRow(row: row),
                ],
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(
                    'Close',
                    style: GoogleFonts.lato(color: AppTheme.mutedInkColor),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// A faucet's amount as the server states it, or an em dash when the wallet
/// has not been read yet — never a number this file made up.
String _grant(Map<String, int> grants, String key) {
  final value = grants[key];
  return value == null ? '—' : '+$value';
}

class _TributeRow extends StatelessWidget {
  final TributeOption option;
  final int price;
  final bool enabled;
  final bool held;

  /// Coins still needed, when the row is unaffordable but can lead to the
  /// store. 0 means "not that case" (affordable, held, or nowhere to buy).
  final int shortfall;

  /// Whether this row says "Needs N more coins" in red. Only the cheapest
  /// gift out of reach does; the rest keep their own line.
  final bool nudge;
  final VoidCallback onTap;

  const _TributeRow({
    required this.option,
    required this.price,
    required this.enabled,
    required this.onTap,
    this.held = false,
    this.shortfall = 0,
    this.nudge = false,
  });

  @override
  Widget build(BuildContext context) {
    final gold = Theme.of(context).colorScheme.secondary;
    // A keepsake already given is not a disabled row — it is a finished one.
    // Same gold as an affordable gift, so the sheet reads as an achievement
    // rather than something switched off.
    final toStore = shortfall > 0 && !held;
    final live = (enabled || toStore) && !held;
    final ink = held
        ? AppTheme.goldInkColor
        : enabled || toStore
            ? AppTheme.inkColor
            : AppTheme.faintInkColor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: held
            ? gold.withOpacity(0.10)
            : enabled
                ? gold.withOpacity(0.14)
                : AppTheme.panelColor,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: live ? onTap : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: held
                    ? gold.withOpacity(0.45)
                    : enabled
                        ? gold.withOpacity(0.7)
                        : AppTheme.hairlineColor,
              ),
            ),
            child: Row(
              children: [
                // Fixed box, BoxFit.contain: the three pieces have different
                // aspect ratios, and left to themselves the tall pendant would
                // sit taller than the rose and unbalance the list. Dimmed
                // rather than greyed when unaffordable — the art is the
                // advertisement.
                SizedBox(
                  width: 40,
                  height: 40,
                  child: Opacity(
                    opacity: held || enabled ? 1.0 : toStore ? 0.6 : 0.35,
                    child: CatalogueImage(option.asset, fit: BoxFit.contain),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.label,
                        style: GoogleFonts.lato(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        held
                            ? option.heldDetail
                            : toStore && nudge
                            ? shortfall == 1
                                ? 'Needs 1 more coin — tap to get it'
                                : 'Needs $shortfall more coins — tap to get them'
                            : option.detail,
                        style: GoogleFonts.lato(
                          color: toStore && nudge
                              ? AppTheme.primaryColor
                              : enabled || held
                                  ? AppTheme.mutedInkColor
                                  : AppTheme.faintInkColor,
                          fontSize: 12,
                          fontWeight: toStore && nudge
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                if (held)
                  Text(
                    option.heldBadge,
                    style: GoogleFonts.lato(
                      color: AppTheme.goldInkColor,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                else ...[
                  Opacity(
                    opacity: enabled ? 1.0 : 0.45,
                    child: const MythosCoin(size: 14),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    price > 0 ? '$price' : '—',
                    style: GoogleFonts.lato(
                      color: enabled
                          ? AppTheme.goldInkColor
                          : AppTheme.faintInkColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The sign-in bonus as a card of its own, while it is still to be had:
/// the clearest free coins on the sheet, so it does not sit third in a list.
class _SignInBonusCard extends StatelessWidget {
  final int amount;
  final VoidCallback onTap;

  const _SignInBonusCard({required this.amount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final gold = Theme.of(context).colorScheme.secondary;
    return Material(
      key: const ValueKey('coins_sheet_sign_in_bonus'),
      color: gold.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: gold.withValues(alpha: 0.7)),
          ),
          child: Row(
            children: [
              const MythosCoin(size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sign in for +$amount coins',
                      style: GoogleFonts.lato(
                        color: AppTheme.inkColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      'With Apple or Google. Your coins and conversations stay safe.',
                      style: GoogleFonts.lato(
                        color: AppTheme.mutedInkColor,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: AppTheme.goldInkColor),
            ],
          ),
        ),
      ),
    );
  }
}

/// The top of the sheet: the coin, the balance, and the ♥ level.
///
/// The coin turns once and the number counts up as the sheet opens, and again
/// whenever the balance changes while it is open (a pack landing, a reply
/// grant). With reduce-motion on, everything is simply there.
class _CoinsHeader extends StatefulWidget {
  final int balance;
  final int score;

  const _CoinsHeader({required this.balance, required this.score});

  @override
  State<_CoinsHeader> createState() => _CoinsHeaderState();
}

class _CoinsHeaderState extends State<_CoinsHeader>
    with SingleTickerProviderStateMixin {
  /// The balance as this person last saw it here, kept between launches so
  /// the number only climbs when coins have actually arrived since.
  static const String kSeenKey = 'coins_sheet_seen_balance';

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  /// Where the count starts. The balance itself until the last-seen figure
  /// is read, so nothing counts up from 0 by mistake.
  late int _from = widget.balance;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// The coin turns on every opening; the number moves only by what changed
  /// since the last look. A first look ever counts up from 0.
  Future<void> _start() async {
    int? seen;
    try {
      final prefs = await SharedPreferences.getInstance();
      seen = prefs.getInt(kSeenKey);
      await prefs.setInt(kSeenKey, widget.balance);
    } catch (_) {
      // Restricted storage: no count, the coin still turns.
    }
    if (!mounted) return;
    _from = seen ?? 0;
    _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(_CoinsHeader old) {
    super.didUpdateWidget(old);
    if (old.balance != widget.balance) {
      _from = old.balance;
      _controller.forward(from: 0);
      SharedPreferences.getInstance()
          .then((p) => p.setInt(kSeenKey, widget.balance))
          .catchError((_) => false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final gold = theme.colorScheme.secondary;
    final still = MediaQuery.of(context).disableAnimations;
    // Ten points a level, the same sum the header's ♥ column always used.
    final level = 1 + (widget.score ~/ 10);
    final towards = (widget.score % 10) / 10;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = still ? 1.0 : Curves.easeOutCubic.transform(_controller.value);
        final shown = (_from + (widget.balance - _from) * t).round();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                // A breath of glow that swells with the turn and settles.
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: gold.withOpacity(0.35 * math.sin(t * math.pi)),
                        blurRadius: 22,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                ),
                // One full turn, landing face-on.
                MythosCoin(size: 46, spin: (1 - t) * 2 * math.pi),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Your Coins',
              textAlign: TextAlign.center,
              style: GoogleFonts.playfairDisplay(
                color: AppTheme.inkColor,
                fontSize: 24,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Semantics(
              label: '${widget.balance} coins',
              excludeSemantics: true,
              child: Text(
                '$shown',
                key: const ValueKey('coins_sheet_balance'),
                textAlign: TextAlign.center,
                style: GoogleFonts.lato(
                  color: AppTheme.goldInkColor,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  // Tabular, so the line does not jitter as it counts.
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.favorite, size: 13, color: theme.primaryColor),
                const SizedBox(width: 4),
                Text(
                  'Level $level',
                  style: GoogleFonts.lato(
                    color: AppTheme.mutedInkColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 90,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      key: const ValueKey('coins_sheet_level_bar'),
                      value: towards * t,
                      minHeight: 6,
                      backgroundColor: AppTheme.hairlineColor,
                      color: theme.primaryColor,
                      semanticsLabel: 'Progress to level ${level + 1}',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Level ${level + 1}',
                  style: GoogleFonts.lato(
                    color: AppTheme.faintInkColor,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// One way to earn, as a line of a checklist: a tick once it is had (for
/// today, or for good), a bar where it fills through the day, and a tap
/// through to the thing itself where there is somewhere to go.
class _EarnRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String amount;
  final bool done;

  /// A second line: the streak, or today's count.
  final String? note;
  final IconData? noteIcon;

  /// 0..1 for a faucet that fills through the day; null draws no bar.
  final double? progress;
  final VoidCallback? onTap;

  const _EarnRow({
    super.key,
    required this.icon,
    required this.label,
    required this.amount,
    this.done = false,
    this.note,
    this.noteIcon,
    this.progress,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final gold = Theme.of(context).colorScheme.secondary;
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Row(
            children: [
              Icon(
                done ? Icons.check_circle : icon,
                size: 18,
                color: done ? gold : AppTheme.faintInkColor,
                semanticLabel: done ? 'Done' : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: GoogleFonts.lato(
                        color: onTap != null
                            ? AppTheme.inkColor
                            : AppTheme.mutedInkColor,
                        fontSize: 13.5,
                        fontWeight: onTap != null
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                    if (note != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Row(
                          children: [
                            if (noteIcon != null) ...[
                              Icon(noteIcon, size: 13, color: gold),
                              const SizedBox(width: 3),
                            ],
                            Text(
                              note!,
                              style: GoogleFonts.lato(
                                color: noteIcon != null
                                    ? AppTheme.goldInkColor
                                    : AppTheme.faintInkColor,
                                fontSize: 11.5,
                                fontWeight: noteIcon != null
                                    ? FontWeight.w700
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (progress != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, right: 24),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress!.clamp(0.0, 1.0),
                            minHeight: 5,
                            backgroundColor: AppTheme.hairlineColor,
                            color: gold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                amount,
                style: GoogleFonts.lato(
                  color: done ? AppTheme.faintInkColor : AppTheme.goldInkColor,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              if (onTap != null)
                Icon(Icons.chevron_right,
                    size: 18, color: AppTheme.faintInkColor),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  final Map<String, dynamic> row;
  const _RecentRow({required this.row});

  @override
  Widget build(BuildContext context) {
    final delta = row['delta'] is int
        ? row['delta'] as int
        : int.tryParse('${row['delta']}') ?? 0;
    final label = delta < 0 && '${row['reason']}' == 'gift'
        ? _giftRowLabel(row)
        : CoinGrant('${row['reason']}', delta).label;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.lato(
                  color: AppTheme.mutedInkColor, fontSize: 12.5),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            delta > 0 ? '+$delta' : '$delta',
            style: GoogleFonts.lato(
              color: delta > 0
                  ? AppTheme.goldInkColor
                  : AppTheme.mutedInkColor,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Roses for Penelope" for a gift row in the history. The ledger row carries
/// the item in meta_json and the character in ref; a row missing either (or
/// written before items were recorded) still reads as a plain "Tribute".
String _giftRowLabel(Map<String, dynamic> row) {
  String? item;
  final meta = row['meta_json'];
  try {
    final decoded = meta is String ? jsonDecode(meta) : meta;
    if (decoded is Map && decoded['item'] is String) {
      item = decoded['item'] as String;
    }
  } catch (_) {
    item = null;
  }
  if (item == null) return 'Tribute';
  final name = characterById(row['ref'] as String?)?['name'] as String?;
  return tributeHistoryLabel(item, name);
}
