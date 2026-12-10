// lib/core/pay_by_points/pay_by_points_logic.dart
// Pay by Reward Points for a STORE subscription (Subscribe Store only). Pure logic, kept out of the widget so it can be unit tested.
// The requirement always comes from the server (Admin > Pricing & Plans -> /merchant/plans `points_required`); the balance comes from the
// existing Rewards wallet. Nothing here is a price, a conversion or a wallet of its own.
import 'dart:math';

import '../pricing/country_money.dart' show ApiException;

int _asInt(dynamic v) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim()) ?? 0;
  return 0;
}

/// Points Required for the plan, from the server (0 / missing = the plan cannot be paid with points).
int pointsRequiredOf(Map? plan) => plan == null ? 0 : max(0, _asInt(plan['points_required']));

/// The Rewards balance from the existing wallet response (`total_points`, else visit + pool). Null when the response carries none
/// (a failed refresh), so a failed refresh never shows a balance of 0.
int? availablePointsFrom(Map? wallet) {
  if (wallet == null || wallet.isEmpty) return null;
  if (wallet['total_points'] != null) return max(0, _asInt(wallet['total_points']));
  if (wallet['visit_points'] == null && wallet['pool_points'] == null) return null;
  return max(0, _asInt(wallet['visit_points']) + _asInt(wallet['pool_points']));
}

class PointsOption {
  final int required;
  final int? available; // null = not loaded yet
  const PointsOption(this.required, this.available);

  /// The section is shown only for a plan that has a points requirement.
  bool get offered => required > 0;
  bool get loaded => available != null;
  bool get sufficient => offered && loaded && available! >= required;

  /// Shortfall to show under a disabled toggle (0 when sufficient or unknown).
  int get shortfall => (offered && loaded && available! < required) ? required - available! : 0;

  /// The switch can be turned on only with enough points.
  bool get canUse => sufficient;
}

/// The merchant's choice counts only while the plan can really be paid with the balance (so a plan change or a lower balance switches it off).
bool payByPointsEffective({required bool userChoice, required PointsOption option}) => userChoice && option.canUse;

/// A request id for ONE payment attempt. Reused if the outcome is unknown (a dropped connection) so the server never processes it twice.
String newPointsRequestId([Random? rnd]) {
  final r = rnd ?? Random.secure();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return 'pts-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-${List.generate(12, (_) => chars[r.nextInt(chars.length)]).join()}';
}

/// The ONLY request body for a points payment: no discount code, no AutoPay, no amount.
Map<String, dynamic> payByPointsBody({
  required String storeId,
  required String plan,
  required String fromDate,
  required String requestId,
  required int expectedRequired,
  required int expectedAvailable,
}) =>
    {
      'store_id': storeId,
      'plan': plan,
      'from_date': fromDate,
      'request_id': requestId,
      'expected_required': expectedRequired,
      'expected_available': expectedAvailable,
    };

enum PointsFailure { insufficient, changed, other }

/// What kind of failure the server reported (it answers 409 with a code); anything else is `other` (shown with the usual error text).
PointsFailure classifyPointsFailure(Object e) {
  if (e is ApiException) {
    if (e.code == 'insufficient_points') return PointsFailure.insufficient;
    if (e.code == 'points_changed') return PointsFailure.changed;
  }
  return PointsFailure.other;
}

/// Server answers that prove the request was REFUSED or fully undone (nothing is held, nothing will complete later): the next tap may use a
/// new request id. Everything else - HTTP 500 / 502 / 503, timeouts, dropped connections, "already being processed", unknown errors - may
/// leave a payment that completed or is completing, so the SAME request id is retried (the server then returns the existing result or
/// finishes it, and never deducts twice).
const Set<String> kPointsDefinitiveCodes = {
  'insufficient_points', 'points_changed', 'points_not_available', 'points_failed', 'points_activation_failed',
  'points_no_discount', 'points_no_recurring', 'request_id_required', 'request_id_reused', 'invalid_expected_points',
  'no_rewards_account', 'points_recovered',
};

bool isDefinitiveAnswer(Object e) =>
    e is ApiException && e.status != null && e.status! >= 400 && e.status! < 500 && e.code != null && kPointsDefinitiveCodes.contains(e.code);

const String kPointsSpendSource = 'STORE_SUBSCRIPTION';
const String kPointsReversalSource = 'STORE_SUBSCRIPTION_REVERSAL';

/// Rewards > Recent Activity: the existing scan / Share & Earn rows plus the points payments (and reversals) from the existing wallet ledger
/// (`/user/wallet/history`), newest first. A payment is a NEGATIVE row (-50), a reversal a positive one. Rows keep the keys the list reads
/// (`store_name` = title, `date`, `points`). Any other ledger row (vouchers, older credits) is ignored: the list is unchanged for them.
List mergePointsActivity(List history, List ledger, {required String spendTitle, required String reversalTitle}) {
  final extra = <Map>[];
  // Never twice: a row already in the list (a refresh that ran twice, two overlapping loads) or repeated in the ledger is skipped.
  final seen = <String>{for (final h in history) if (h is Map && h['key'] != null) '${h['key']}'};
  for (final r in ledger) {
    if (r is! Map) continue;
    final src = '${r['source'] ?? ''}';
    if (src != kPointsSpendSource && src != kPointsReversalSource) continue;
    final k = '$src|${r['subscription_id'] ?? ''}|${r['date_iso'] ?? r['date'] ?? ''}|${r['points'] ?? ''}';
    if (!seen.add(k)) continue;
    final pts = _asInt(r['points']).abs();
    final spend = src == kPointsSpendSource;
    extra.add({
      'store_name': spend ? spendTitle : reversalTitle,
      'description': '${r['description'] ?? ''}',
      'date': '${r['date_iso'] ?? r['date'] ?? ''}',
      'points': spend ? -pts : pts,
      'source': src,
      'key': k,
    });
  }
  if (extra.isEmpty) return history;
  final all = [...history, ...extra];
  DateTime? t(dynamic r) => r is Map ? DateTime.tryParse('${r['date'] ?? ''}') : null;
  final idx = {for (int i = 0; i < all.length; i++) all[i]: i};
  all.sort((a, b) {
    final ta = t(a), tb = t(b);
    if (ta != null && tb != null) {
      final c = tb.compareTo(ta);
      if (c != 0) return c;
    }
    return idx[a]!.compareTo(idx[b]!);
  });
  return all;
}

/// "+10" for a credit, "-50" for a points payment.
String activityPointsLabel(dynamic points) {
  final n = _asInt(points);
  return n < 0 ? '$n' : '+$n';
}
