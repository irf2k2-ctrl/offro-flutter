// Routing for merchant expiry-reminder pushes.
//
// The backend sends data.type == 'expiry_reminder' and
// data.screen == 'merchant_expiry:<target>:<itemId>:<storeId>'.
// This file is pure Dart (no Flutter / Firebase imports) so it can be unit
// tested. It parses the payload and holds ONE pending destination until the
// merchant home is on screen (cold start, or the merchant was in user mode).

enum ExpiryTarget { subscription, product, banner, deal }

class ExpiryReminderRoute {
  final ExpiryTarget target;
  final String itemId;
  final String storeId;
  const ExpiryReminderRoute(this.target, this.itemId, this.storeId);

  static const String type = 'expiry_reminder';
  static const String prefix = 'merchant_expiry:';

  /// True when the push is an expiry reminder (by type or by screen prefix).
  static bool matches(String? screen, String? pushType) =>
      pushType == type || (screen ?? '').startsWith(prefix);

  /// Returns null for anything malformed or unknown — callers then fall back
  /// to the normal notifications page.
  static ExpiryReminderRoute? parse(String? screen) {
    final s = (screen ?? '').trim();
    if (!s.startsWith(prefix)) return null;
    final parts = s.substring(prefix.length).split(':');
    if (parts.isEmpty) return null;
    ExpiryTarget? t;
    switch (parts[0]) {
      case 'subscription':
        t = ExpiryTarget.subscription;
        break;
      case 'product':
        t = ExpiryTarget.product;
        break;
      case 'banner':
        t = ExpiryTarget.banner;
        break;
      case 'deal':
        t = ExpiryTarget.deal;
        break;
    }
    if (t == null) return null;
    final itemId = parts.length > 1 ? parts[1] : '';
    final storeId = parts.length > 2 ? parts[2] : '';
    return ExpiryReminderRoute(t, itemId, storeId);
  }
}

/// Holds the destination until MerchantHome can open it.
class ExpiryReminderRouter {
  ExpiryReminderRouter._();

  static ExpiryReminderRoute? _pending;
  static void Function()? _consumer;
  static DateTime _boot = DateTime.now();

  static ExpiryReminderRoute? get pending => _pending;

  /// Called once at app start; used to tell a cold start from a warm tap.
  static void markStart() => _boot = DateTime.now();
  static bool get isColdStart =>
      DateTime.now().difference(_boot) < const Duration(seconds: 12);

  static void setPending(ExpiryReminderRoute r) => _pending = r;
  static void clear() => _pending = null;

  /// Returns the pending destination once and forgets it.
  static ExpiryReminderRoute? take() {
    final r = _pending;
    _pending = null;
    return r;
  }

  /// MerchantHome registers itself while it is on screen.
  static void attach(void Function() consumer) => _consumer = consumer;
  static void detach(void Function() consumer) {
    if (identical(_consumer, consumer)) _consumer = null;
  }

  static bool get merchantHomeActive => _consumer != null;

  /// Asks the visible MerchantHome to open the pending destination.
  static bool notifyMerchantHome() {
    final c = _consumer;
    if (c == null) return false;
    c();
    return true;
  }
}
