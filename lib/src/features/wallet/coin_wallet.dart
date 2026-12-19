import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/app_config.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/delivery_log.dart';
import '../../core/services/device_identity.dart';

/// Mythos Coins, client side.
///
/// Everything that involves trust lives on the worker: amounts, prices, caps,
/// idempotency. This file only asks, caches, and draws — the client never
/// decides what anything costs (it reads prices out of every wallet response)
/// and never computes a balance (it shows the one the server said).
///
/// The server may also say the feature is off (`enabled: false`), which is a
/// normal answer, not an error: the UI hides and nothing retries. That is the
/// DELIVERY_LOGGING off-switch contract, seen from this side.

/// One grant the server just made, for the "+10 Dawn offering" moment.
class CoinGrant {
  final String reason;
  final int delta;
  const CoinGrant(this.reason, this.delta);

  /// Player-facing name for a grant reason. Server vocabulary on the left so
  /// a new reason shows up as itself rather than crashing a toast.
  String get label => switch (reason) {
        'welcome' => 'Welcome gift',
        'daily' => 'Dawn offering',
        'reply' => 'Conversation',
        'link' => 'Account linked',
        'profile' => 'Profile complete',
        // A support credit or correction made from the admin side.
        'admin' => 'Adjustment',
        // Money rows (ledger reason 'pack', kind purchase or refund).
        'pack' => delta < 0 ? 'Refund' : 'Coin pack',
        _ => reason,
      };
}

/// A once-only gift this person gave one character — the pendant, the laurel.
/// Server-derived from the ledger, like everything else in the wallet.
class Keepsake {
  /// Catalogue key: pendant | laurel.
  final String item;
  final String characterId;

  /// When it was given, or null where the server did not say (a pendant read
  /// from the older `pendants` list).
  final DateTime? givenAt;

  const Keepsake(this.item, this.characterId, {this.givenAt});

  /// Ledger timestamps are SQLite CURRENT_TIMESTAMP: UTC, space-separated.
  static DateTime? parseAt(Object? raw) {
    if (raw == null) return null;
    final s = '$raw'.trim();
    if (s.isEmpty) return null;
    final iso = s.contains('T') ? s : s.replaceFirst(' ', 'T');
    return DateTime.tryParse(
        iso.endsWith('Z') || iso.contains('+') ? iso : '${iso}Z');
  }
}

class CoinWalletState {
  final bool enabled;
  final int balance;
  final int lifetimeEarned;
  final int lifetimeSpent;
  final int replyGrantsToday;
  final int replyGrantCap;

  /// Gift prices by catalogue key (roses/ambrosia/pendant), straight from the
  /// server. Empty until a full wallet read has happened — the client never
  /// invents a price, so an empty map means "not priced yet", not "free".
  final Map<String, int> tributePrices;

  /// The most recent ledger rows, newest first, as the server sent them.
  final List<Map<String, dynamic>> recent;

  /// Character ids this person has already given a pendant to. Derived by the
  /// server from the ledger, so it cannot drift from what was charged. The
  /// pre-laurel shape; [keepsakes] supersedes it where the server sends both.
  final List<String> pendants;

  /// Every keepsake given, oldest first, with who holds it and when.
  final List<Keepsake> keepsakes;

  /// What each faucet pays, by server key (daily/reply/link/profile). Like
  /// [tributePrices], the client holds no opinion of its own — an empty map
  /// means "not read yet", and the earn list simply shows no figures.
  final Map<String, int> grantValues;

  /// Days in a row the dawn offering has been claimed, counted by the server
  /// from the ledger. 0 or 1 draws nothing; 2+ is a streak worth saying.
  final int streakDays;

  /// The once-only faucets this wallet has already had, by server key
  /// (link/profile). Null where the worker does not say (an older worker):
  /// the sheet then ticks nothing it cannot vouch for.
  final Set<String>? collected;

  /// The user's own local date (YYYY-MM-DD) of their last daily, as the
  /// server recorded it. Null when never claimed or not sent.
  final String? lastDailyOn;

  /// What the latest sync or chat turn granted — consumed once by the UI for
  /// a toast (see [CoinWalletNotifier.takeGrants]), never persisted.
  final List<CoinGrant> lastGranted;

  /// Net paid coins ever credited (packs bought minus refunds), and how the
  /// current balance splits between free income not yet spent and paid coins.
  /// Free coins are spent first, so for an active user [freeUnspent] is
  /// mostly 0 and [paidUnspent] is the balance. Negative [paidUnspent] is a
  /// refund debt the next pack pays off first. All server-computed.
  final int lifetimePurchased;
  final int freeUnspent;
  final int paidUnspent;

  /// The packs for sale, store product id → coins, from the server. The store
  /// screen shows the coin count from here and the price from the store; the
  /// client never states either on its own. Empty until a wallet read.
  final Map<String, int> packs;

  const CoinWalletState({
    required this.enabled,
    this.balance = 0,
    this.lifetimeEarned = 0,
    this.lifetimeSpent = 0,
    this.replyGrantsToday = 0,
    this.replyGrantCap = 0,
    this.tributePrices = const {},
    this.recent = const [],
    this.pendants = const [],
    this.keepsakes = const [],
    this.grantValues = const {},
    this.streakDays = 0,
    this.collected,
    this.lastDailyOn,
    this.lastGranted = const [],
    this.lifetimePurchased = 0,
    this.freeUnspent = 0,
    this.paidUnspent = 0,
    this.packs = const {},
  });

  /// Whether the daily was claimed on [today] (the device's calendar).
  bool dailyClaimedOn(DateTime today) {
    final d = '${today.year.toString().padLeft(4, '0')}-'
        '${today.month.toString().padLeft(2, '0')}-'
        '${today.day.toString().padLeft(2, '0')}';
    return lastDailyOn == d;
  }

  /// The keepsakes [characterId] holds from this person, oldest first. A
  /// pendant known only from the older `pendants` list is included, undated.
  List<Keepsake> keepsakesFor(String? characterId) {
    if (characterId == null || characterId.isEmpty) return const [];
    final held = [
      for (final k in keepsakes)
        if (k.characterId == characterId) k,
    ];
    if (pendants.contains(characterId) &&
        !held.any((k) => k.item == 'pendant')) {
      held.insert(0, Keepsake('pendant', characterId));
    }
    return held;
  }

  /// Whether [characterId] already holds the once-only gift [item].
  bool holds(String item, String? characterId) =>
      keepsakesFor(characterId).any((k) => k.item == item);

  CoinWalletState copyWith({
    int? balance,
    List<CoinGrant>? lastGranted,
    List<Map<String, dynamic>>? recent,
    List<String>? pendants,
    List<Keepsake>? keepsakes,
  }) {
    return CoinWalletState(
      enabled: enabled,
      balance: balance ?? this.balance,
      lifetimeEarned: lifetimeEarned,
      lifetimeSpent: lifetimeSpent,
      replyGrantsToday: replyGrantsToday,
      replyGrantCap: replyGrantCap,
      tributePrices: tributePrices,
      recent: recent ?? this.recent,
      pendants: pendants ?? this.pendants,
      keepsakes: keepsakes ?? this.keepsakes,
      grantValues: grantValues,
      streakDays: streakDays,
      collected: collected,
      lastDailyOn: lastDailyOn,
      lastGranted: lastGranted ?? this.lastGranted,
      lifetimePurchased: lifetimePurchased,
      // A chat turn moves the balance but says nothing about the split; the
      // next wallet read corrects these. Carrying the old values is closer
      // than zeroing them.
      freeUnspent: freeUnspent,
      paidUnspent: paidUnspent,
      packs: packs,
    );
  }

  /// The slice of the wallet worth keeping between launches: the balance,
  /// the prices, and the keepsakes — without the last, a cold start offered
  /// a crowned character's laurel for sale again until the network answered.
  Map<String, dynamic> toCacheJson() => {
        'enabled': enabled,
        'balance': balance,
        'prices': tributePrices,
        'pendants': pendants,
        'keepsakes': [
          for (final k in keepsakes)
            {
              'item': k.item,
              'ref': k.characterId,
              'at': k.givenAt?.toUtc().toIso8601String(),
            },
        ],
      };

  /// The cached slice back, or null for anything that is not an enabled
  /// wallet. Tolerant of older caches that carry only balance and prices.
  static CoinWalletState? fromCacheJson(Map<String, dynamic> data) {
    if (data['enabled'] != true) return null;
    return CoinWalletState(
      enabled: true,
      balance: _asInt(data['balance']),
      tributePrices: (data['prices'] is Map)
          ? (data['prices'] as Map)
              .map((k, v) => MapEntry(k.toString(), _asInt(v)))
          : const {},
      pendants: (data['pendants'] is List)
          ? [for (final id in data['pendants'] as List) '$id']
          : const [],
      keepsakes: (data['keepsakes'] is List)
          ? [
              for (final k in data['keepsakes'] as List)
                if (k is Map && k['item'] != null && k['ref'] != null)
                  Keepsake('${k['item']}', '${k['ref']}',
                      givenAt: Keepsake.parseAt(k['at'])),
            ]
          : const [],
    );
  }

  /// Parses a /api/wallet response body. Returns null for shapes that carry
  /// no wallet at all (unrecognised id → `wallet: null`), and a disabled
  /// state for `enabled: false`.
  static CoinWalletState? fromResponse(Map<String, dynamic> data) {
    if (data['enabled'] == false) return const CoinWalletState(enabled: false);
    final wallet = data['wallet'];
    if (wallet is! Map) return null;
    final today = wallet['today'];
    final prices = wallet['prices'];
    final gift = prices is Map ? prices['gift'] : null;
    return CoinWalletState(
      enabled: true,
      balance: _asInt(wallet['balance']),
      lifetimeEarned: _asInt(wallet['lifetime_earned']),
      lifetimeSpent: _asInt(wallet['lifetime_spent']),
      replyGrantsToday: today is Map ? _asInt(today['reply_grants']) : 0,
      replyGrantCap: today is Map ? _asInt(today['reply_grant_cap']) : 0,
      tributePrices: gift is Map
          ? gift.map((k, v) => MapEntry(k.toString(), _asInt(v)))
          : const {},
      recent: (wallet['recent'] is List)
          ? [
              for (final row in wallet['recent'] as List)
                if (row is Map) Map<String, dynamic>.from(row),
            ]
          : const [],
      pendants: (wallet['pendants'] is List)
          ? [for (final id in wallet['pendants'] as List) '$id']
          : const [],
      keepsakes: (wallet['keepsakes'] is List)
          ? [
              for (final k in wallet['keepsakes'] as List)
                if (k is Map && k['item'] != null && k['ref'] != null)
                  Keepsake('${k['item']}', '${k['ref']}',
                      givenAt: Keepsake.parseAt(k['at'])),
            ]
          : const [],
      grantValues: wallet['grants'] is Map
          ? (wallet['grants'] as Map)
              .map((k, v) => MapEntry(k.toString(), _asInt(v)))
          : const {},
      streakDays: _asInt(wallet['streak_days']),
      collected: wallet['collected'] is List
          ? {for (final r in wallet['collected'] as List) '$r'}
          : null,
      lastDailyOn: wallet['last_daily_on'] is String
          ? wallet['last_daily_on'] as String
          : null,
      lastGranted: parseGrants(data['granted']),
      lifetimePurchased: _asInt(wallet['lifetime_purchased']),
      freeUnspent: _asInt(wallet['free_unspent']),
      paidUnspent: _asInt(wallet['paid_unspent']),
      packs: wallet['packs'] is Map
          ? (wallet['packs'] as Map)
              .map((k, v) => MapEntry(k.toString(), _asInt(v)))
          : const {},
    );
  }

  static List<CoinGrant> parseGrants(dynamic granted) {
    if (granted is! List) return const [];
    return [
      for (final g in granted)
        if (g is Map) CoinGrant(g['reason'].toString(), _asInt(g['delta'])),
    ];
  }

  static int _asInt(dynamic v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);
}

/// Talks to /api/wallet on the worker. Same request shape as OpenAIService:
/// HMAC over body + timestamp, the canonical device id in x-user-id, and
/// credentials sent so a signed-in session's cookie decides identity instead.
class CoinWalletService {
  final Dio _dio = Dio();

  /// Reads the wallet WITHOUT granting anything — GET /api/wallet, which the
  /// worker answers with the current balance and creates no wallet row. This
  /// is what runs at app start, so a passive visitor who never taps "Claim
  /// Coins" is never granted the welcome/daily and never gets a wallet.
  ///
  /// The granting path is [sync] (POST /api/wallet/sync), and it fires only on
  /// the claim tap — see CoinWalletNotifier.claim.
  Future<CoinWalletState?> fetch() async {
    final url = AppConfig.apiUrl('/api/wallet');
    if (url.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = DeliveryLog.ensureUserId(prefs);
      // GET signs over the empty body, the same shape the worker verifies.
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      final res = await _dio.get(
        url,
        options: Options(
          headers: {
            'x-signature': _sign('', timestamp),
            'x-timestamp': timestamp,
            'x-user-id': userId,
            ..._claimHeader(),
            ...AuthSession.header(),
          },
          extra: {'withCredentials': true},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final data = res.data;
      if (res.statusCode != 200 || data is! Map) return null;
      return CoinWalletState.fromResponse(Map<String, dynamic>.from(data));
    } catch (e) {
      if (kDebugMode) debugPrint('Coin fetch failed: $e');
      return null;
    }
  }

  /// Asks the worker to check with RevenueCat for any pack this wallet was
  /// not credited for — POST /api/wallet/reconcile. The "Didn't get your
  /// coins?" path, and the fallback when a purchase's webhook is slow. Returns
  /// the fresh wallet, or null when the worker could not ask.
  Future<CoinWalletState?> reconcile() async {
    final url = AppConfig.apiUrl('/api/wallet/reconcile');
    if (url.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = DeliveryLog.ensureUserId(prefs);
      const body = '{}';
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      final res = await _dio.post(
        url,
        data: body,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'x-signature': _sign(body, timestamp),
            'x-timestamp': timestamp,
            'x-user-id': userId,
            ..._claimHeader(),
            ...AuthSession.header(),
          },
          extra: {'withCredentials': true},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final data = res.data;
      if (res.statusCode != 200 || data is! Map) return null;
      return CoinWalletState.fromResponse(Map<String, dynamic>.from(data));
    } catch (e) {
      if (kDebugMode) debugPrint('Coin reconcile failed: $e');
      return null;
    }
  }

  /// A short-lived ticket that lets a sign-in carry this device's CLAIMED
  /// wallet onto the account — POST /api/wallet/merge-ticket. Null when the
  /// wallet is unclaimed (nothing to prove; the merge happens anyway) or the
  /// worker cannot be reached (the account still links; coins stay here).
  Future<String?> mergeTicket() async {
    if (DeviceIdentity.claimToken == null) return null;
    final url = AppConfig.apiUrl('/api/wallet/merge-ticket');
    if (url.isEmpty) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final userId = DeliveryLog.ensureUserId(prefs);
      const body = '{}';
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
      final res = await _dio.post(
        url,
        data: body,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'x-signature': _sign(body, timestamp),
            'x-timestamp': timestamp,
            'x-user-id': userId,
            ..._claimHeader(),
            ...AuthSession.header(),
          },
          extra: {'withCredentials': true},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final data = res.data;
      if (res.statusCode != 200 || data is! Map) return null;
      final ticket = data['ticket'];
      return ticket is String && ticket.isNotEmpty ? ticket : null;
    } catch (e) {
      if (kDebugMode) debugPrint('Merge ticket failed: $e');
      return null;
    }
  }

  /// The wallet claim, when this device holds one. On a sync with no claim
  /// yet, asks for one ("new") — the server answers with the token exactly
  /// once and [sync] stores it. See DeviceIdentity.
  Map<String, String> _claimHeader({bool requestNew = false}) {
    final claim = DeviceIdentity.claimToken;
    if (claim != null) return {'x-wallet-claim': claim};
    if (requestNew) return {'x-wallet-claim': 'new'};
    return const {};
  }

  /// GRANTS the welcome/daily and returns the new state — POST
  /// /api/wallet/sync. Call this ONLY when the user has asked for their coins
  /// (the claim tap); calling it at app load is what handed every passive
  /// arrival a 100-coin wallet.
  Future<CoinWalletState?> sync({bool retrying = false}) async {
    final url = AppConfig.apiUrl('/api/wallet/sync');
    if (url.isEmpty) return null;
    try {
      // The one true minting path for the device id — reading the pref
      // directly is how 100% of character_tap rows lost their user id.
      final prefs = await SharedPreferences.getInstance();
      final userId = DeliveryLog.ensureUserId(prefs);

      final now = DateTime.now();
      final localDate = '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final body = jsonEncode({
        'local_date': localDate,
        'app_version': await _appVersion(),
      });
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();

      final res = await _dio.post(
        url,
        data: body,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'x-signature': _sign(body, timestamp),
            'x-timestamp': timestamp,
            'x-user-id': userId,
            ..._claimHeader(requestNew: true),
            ...AuthSession.header(),
          },
          extra: {'withCredentials': true},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final data = res.data;
      if (res.statusCode == 403 && !retrying) {
        // The server does not accept what we hold (or we hold nothing and
        // the wallet is claimed). The realistic cause is a lost response: the
        // server minted a token that never reached us. Drop ours and ask
        // once for a fresh one; the server re-mints only if the old one was
        // never used, so a stranger gets nothing from the same move.
        await DeviceIdentity.clearClaimToken();
        return sync(retrying: true);
      }
      if (res.statusCode != 200 || data is! Map) return null;
      // The one time the server says the secret out loud. Stored before the
      // state is returned, so no later call can go out without it.
      final token = data['claim_token'];
      if (token is String && token.isNotEmpty) {
        await DeviceIdentity.saveClaimToken(token);
      }
      return CoinWalletState.fromResponse(Map<String, dynamic>.from(data));
    } catch (e) {
      // Offline, blocked storage, mid-deploy — all normal here. The cached
      // state stays on screen and the next sync tells the truth.
      if (kDebugMode) debugPrint('Coin sync failed: $e');
      return null;
    }
  }

  /// The version the beacon and delivery receipts already report; absent is
  /// fine (the ledger stores NULL, which means "not measured"). Short timeout
  /// for the same reason DeliveryLog has one: on web this is a fetch of
  /// version.json, and a sync must not wait on it.
  Future<String?> _appVersion() async {
    try {
      final info = await PackageInfo.fromPlatform()
          .timeout(const Duration(seconds: 3));
      return '${info.version}+${info.buildNumber}';
    } catch (_) {
      return null;
    }
  }

  String _sign(String body, String timestamp) {
    final secret = AppConfig.appSecret;
    if (secret.isEmpty) return '';
    return Hmac(sha256, utf8.encode(secret))
        .convert(utf8.encode(body + timestamp))
        .toString();
  }
}

final coinWalletServiceProvider = Provider<CoinWalletService>((ref) {
  return CoinWalletService();
});

final coinWalletProvider =
    AsyncNotifierProvider<CoinWalletNotifier, CoinWalletState?>(
        CoinWalletNotifier.new);

/// Holds the wallet the UI draws.
///
/// Two rules learned from the counters that came before it:
///  - build() returns the cached copy first, so the chip never flashes 0 (or
///    pops into existence) on every launch the way user_score_v1 does;
///  - the fresh truth arrives from the network afterwards and replaces it.
///
/// null state = nothing known yet AND nothing cached — the UI shows the old
/// ♥ Level column, which is also what a disabled wallet shows. The flag can
/// therefore flip off in production and the header simply goes back to what
/// it was.
class CoinWalletNotifier extends AsyncNotifier<CoinWalletState?> {
  static const String _kCacheKey = 'coin_wallet_cache_v1';

  @override
  Future<CoinWalletState?> build() async {
    if (!AppConfig.coinsUiEnabled) return null;
    final cached = await _readCache();
    // Deliberately un-awaited: the cached paint must not wait on the network.
    // READ-ONLY: app start reads the wallet, it does not grant. Granting only
    // happens when the visitor taps "Claim Coins" — see [claim].
    _refresh();
    return cached;
  }

  /// Reads the current wallet without granting anything. Used at app start and
  /// wherever the balance just needs refreshing (e.g. after a profile save).
  Future<void> _refresh() async {
    final fresh = await ref.read(coinWalletServiceProvider).fetch();
    if (fresh == null) {
      // Keep whatever we had. With nothing at all, settle on "off" so that
      // null keeps meaning "still checking" — the entry card shows the coins
      // promise while it waits and needs to know when the answer is no.
      // Not cached: the next launch asks again.
      if (state.value == null) {
        state = const AsyncData(CoinWalletState(enabled: false));
      }
      return;
    }
    state = AsyncData(fresh);
    await _writeCache(fresh);
  }

  /// Public nudge for moments identity changes under us (returning from
  /// Google sign-in) or the user asks to see the latest. Read-only.
  Future<void> refresh() => _refresh();

  /// After the store has taken a payment: waits for the worker to credit the
  /// pack, which arrives by webhook a moment behind the purchase. Polls the
  /// wallet until `lifetimePurchased` rises above [beforePurchased] or
  /// [timeout] passes, then asks the worker to reconcile with RevenueCat once
  /// as a last resort. Watches the paid counter, not the balance: a reply
  /// grant from a turn still in flight must not pass for a pack.
  /// Returns true when the coins are visibly there.
  Future<bool> awaitCredit(
    int beforePurchased, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final service = ref.read(coinWalletServiceProvider);
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final fresh = await service.fetch();
      if (fresh != null && fresh.enabled) {
        state = AsyncData(fresh);
        await _writeCache(fresh);
        if (fresh.lifetimePurchased > beforePurchased) return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    return reconcile(beforePurchased: beforePurchased);
  }

  /// "Didn't get your coins?" — asks the worker to check with RevenueCat and
  /// credit anything missing. Returns true when `lifetimePurchased` is above
  /// [beforePurchased] afterwards (or, with none given, when the call
  /// succeeded at all).
  Future<bool> reconcile({int? beforePurchased}) async {
    final fresh = await ref.read(coinWalletServiceProvider).reconcile();
    if (fresh == null || !fresh.enabled) return false;
    state = AsyncData(fresh);
    await _writeCache(fresh);
    return beforePurchased == null || fresh.lifetimePurchased > beforePurchased;
  }

  /// Grants the welcome/daily NOW and returns what landed — the claim tap, and
  /// the only place granting happens. A returning visitor with nothing pending
  /// gets an empty list (and no claim screen); a fresh visitor gets their
  /// welcome + daily. Never throws: on a network failure it returns empty and
  /// the visitor simply enters the chat without a claim screen, to try again
  /// next time rather than be stranded on the card.
  Future<List<CoinGrant>> claim() async {
    final fresh = await ref.read(coinWalletServiceProvider).sync();
    if (fresh == null || !fresh.enabled) return const [];
    state = AsyncData(fresh);
    await _writeCache(fresh);
    return fresh.lastGranted;
  }

  /// Applies the `wallet` block that rides on every /api/chat response, so
  /// the chip moves with the conversation without a second request.
  void applyFromChat(Map<String, dynamic> wallet) {
    if (wallet['enabled'] == false) {
      state = const AsyncData(CoinWalletState(enabled: false));
      return;
    }
    final current = state.value;
    if (current == null || !current.enabled) {
      // First sight of an enabled wallet mid-chat: take the balance now, let
      // the next sync fill in prices and history.
      state = AsyncData(CoinWalletState(
        enabled: true,
        balance: CoinWalletState._asInt(wallet['balance']),
        lastGranted: CoinWalletState.parseGrants(wallet['granted']),
      ));
      return;
    }
    final next = current.copyWith(
      balance: CoinWalletState._asInt(wallet['balance']),
      lastGranted: CoinWalletState.parseGrants(wallet['granted']),
    );
    state = AsyncData(next);
    _writeCache(next);
  }

  /// Hands the pending grant toasts to the UI exactly once.
  List<CoinGrant> takeGrants() {
    final current = state.value;
    final grants = current?.lastGranted ?? const [];
    if (current != null && grants.isNotEmpty) {
      state = AsyncData(current.copyWith(lastGranted: const []));
    }
    return grants;
  }

  Future<CoinWalletState?> _readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kCacheKey);
      if (raw == null) return null;
      final data = jsonDecode(raw);
      if (data is! Map) return null;
      return CoinWalletState.fromCacheJson(Map<String, dynamic>.from(data));
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(CoinWalletState s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kCacheKey, jsonEncode(s.toCacheJson()));
    } catch (_) {
      // Restricted storage: the chip just re-syncs next launch.
    }
  }
}
