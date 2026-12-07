import '../pricing/country_money.dart' show ApiException;

// Razorpay UPI AutoPay (merchant store subscription, India / INR only) - pure logic kept out of the widget so it can be unit tested.
// Pay Once is unchanged and does not use anything in this file.

/// AutoPay is offered only when the server says so (India + INR + configured) AND no discount code is applied
/// (discount codes stay a Pay Once feature).
bool autopayOffered({required bool serverAvailable, required bool discountApplied}) => serverAvailable && !discountApplied;

/// The merchant's choice is only honoured while AutoPay is offered; applying a discount code always falls back to Pay Once.
bool autopayEffective({required bool userChoice, required bool serverAvailable, required bool discountApplied}) =>
    userChoice && autopayOffered(serverAvailable: serverAvailable, discountApplied: discountApplied);

/// Razorpay Checkout options for a SUBSCRIPTION (subscription_id, never order_id). Returns null when the server gave no key / id.
Map<String, dynamic>? autopayCheckoutOptions(Map order, {required String logoUrl}) {
  final key = order['razorpay_key']?.toString() ?? '';
  final sub = order['razorpay_subscription_id']?.toString() ?? '';
  if (key.isEmpty || sub.isEmpty) return null;
  return {
    'key': key,
    'subscription_id': sub,
    'name': 'Offro',
    'description': order['plan_label']?.toString() ?? 'Store Subscription',
    'prefill': {'contact': order['merchant_phone']?.toString() ?? ''},
    'image': logoUrl,
    'theme': {'color': '#3E5F55'},
  };
}

/// /merchant/autopay/verify answers 200 {confirmed:true} once Razorpay confirmed the payment, or 202 {confirmed:false} while it is
/// still being confirmed. Only an explicit `confirmed == true` counts as paid - anything else is "not confirmed yet".
bool autopayVerifyConfirmed(Map? result) => result != null && result['confirmed'] == true;

/// AutoPay pays for ONE thing: a Store subscription. The server refuses anything else, and this is the only place the request is built.
const String kAutopayKind = 'store_subscription';

Map<String, dynamic> autopaySubscribeBody({required String storeId, required String plan, required String fromDate}) =>
    {'kind': kAutopayKind, 'store_id': storeId, 'plan': plan, 'from_date': fromDate};

/// Verification request: the payment id (and the signature only when the plugin gave one - it is supporting evidence, never required).
/// The subscription id is deliberately NOT sent: the server uses its own mandate for this merchant + store.
Map<String, dynamic> autopayVerifyBody({required String storeId, required String paymentId, String? signature}) =>
    {'store_id': storeId, 'razorpay_payment_id': paymentId, if (signature != null && signature.isNotEmpty) 'razorpay_signature': signature};

/// "Not confirmed yet" - the server could not decide (Razorpay still processing / unreachable). Never shown as paid.
class AutopayPending implements Exception {
  final String message;
  const AutopayPending(this.message);
  @override
  String toString() => 'Exception: $message';
}

/// Whether a failed verification call is worth repeating: only network / timeout / server-trouble failures. A definite answer from the
/// server (400 not verified, 404, 409 payment already used, 429 too many attempts) is permanent - repeating it only repeats the refusal.
bool autopayShouldRetry(Object e) {
  if (e is AutopayPending) return true;
  if (e is ApiException) return (e.status ?? 0) >= 500;
  final t = e.toString();
  const transient = ['SocketException', 'TimeoutException', 'HandshakeException', 'ClientException', 'Failed host lookup',
    'Connection', 'Invalid server response', 'Error 5'];
  return transient.any(t.contains);
}

/// Outcome of confirming one checkout with the server.
class AutopayConfirmResult {
  final bool verified;
  final String invoiceNo;
  final Object? error;
  const AutopayConfirmResult({required this.verified, this.invoiceNo = '', this.error});
}

/// Bounded waits (seconds) between server checks. Total: success callback ~40 s, error callback ~50 s, explicit gateway failure ~9 s.
/// Never unbounded: when the budget is spent the checkout is "confirmation pending", never silently "failed" and never polled forever.
const List<int> kAutopaySuccessWaits = [3, 3, 3, 3, 3, 5, 5, 5, 5, 5];
const List<int> kAutopayErrorWaits = [2, 3, 4, 5, 6, 8, 10, 12];
const List<int> kAutopayQuickErrorWaits = [2, 3, 4];
const List<int> kAutopayRecheckWaits = [2, 3, 5, 5];

/// True only for an UNAMBIGUOUS bank / gateway decline ("declined", "insufficient balance", ...). Razorpay's generic "Something went wrong"
/// screen, a back-press, "undefined" or an empty message are NOT clean declines: the payment may still have been captured, so those get the
/// full bounded wait and never an early "failed".
bool autopayIsCleanDecline(String? message) {
  final t = (message ?? '').toLowerCase();
  if (t.trim().isEmpty || t.contains('something went wrong') || t.contains('try again later') || t.contains('undefined')) return false;
  const decline = ['declin', 'insufficient', 'rejected', 'limit exceeded', 'expired', 'not authori', 'blocked', 'wrong pin', 'incorrect pin', 'invalid vpa', 'invalid upi'];
  return decline.any(t.contains);
}

enum AutopayCheckoutPhase { idle, open, resolving, succeeded, pending, failed }

/// Owns the outcome of ONE AutoPay checkout attempt, whatever order the Razorpay SDK callbacks arrive in.
///  * Only the SERVER decides success (verify / status); a callback is never proof.
///  * Success is reported exactly once; after that every late callback (error or success) is ignored.
///  * One resolver at a time; a success callback takes over from a running error check.
///  * Polling is bounded; an unresolved attempt ends in [AutopayCheckoutPhase.pending] and blocks a new AutoPay until it is checked again.
///  * A definite failure ends in [AutopayCheckoutPhase.failed] and a retry is allowed.
class AutopayCheckoutController {
  AutopayCheckoutController({
    required this.verify,
    required this.status,
    required this.onChecking,
    required this.onSuccess,
    required this.onPending,
    required this.onFailed,
    this.delay = _realDelay,
  });

  /// POST /autopay/verify with the ids the SDK gave. Throws on a transport / server problem.
  final Future<Map?> Function(String paymentId, String signature) verify;
  final Future<AutopayStatus?> Function() status;
  /// An open check started (`blocking` = the success callback arrived: show the confirming dialog) / ended.
  final void Function(bool active, {required bool blocking}) onChecking;
  final void Function(String invoiceNo) onSuccess;
  final void Function() onPending;
  final void Function(Object? error) onFailed;
  final Future<void> Function(Duration) delay;

  AutopayCheckoutPhase phase = AutopayCheckoutPhase.idle;
  int _gen = 0;
  bool _blockingShown = false;

  static Future<void> _realDelay(Duration d) => Future.delayed(d);

  /// A new AutoPay checkout must not start while one is open, being resolved, or unresolved (pending).
  bool get blocksNewCheckout => phase == AutopayCheckoutPhase.open || phase == AutopayCheckoutPhase.resolving || phase == AutopayCheckoutPhase.pending;
  bool get isSettled => phase == AutopayCheckoutPhase.succeeded;

  bool begin() {
    if (blocksNewCheckout) return false;
    phase = AutopayCheckoutPhase.open;
    _gen++;
    _blockingShown = false;
    return true;
  }

  /// The checkout could not even be opened: nothing was charged, retry is fine.
  void openFailed() {
    if (phase == AutopayCheckoutPhase.open) phase = AutopayCheckoutPhase.failed;
  }

  Future<void> onSuccessCallback(String paymentId, String signature) async {
    if (phase == AutopayCheckoutPhase.succeeded || phase == AutopayCheckoutPhase.idle) return;
    await _resolve(paymentId, signature, kAutopaySuccessWaits, blocking: true);
  }

  /// [quick] = the SDK reported a clean gateway failure (not a cancel / unknown): check briefly; if the server still has nothing, it IS a
  /// failure and a retry is allowed. Ambiguous errors (cancel / back / unknown) get the full window and end as pending, never as failed.
  Future<void> onErrorCallback({bool quick = false}) async {
    if (phase == AutopayCheckoutPhase.succeeded || phase == AutopayCheckoutPhase.idle || phase == AutopayCheckoutPhase.resolving) return;
    await _resolve('', '', quick ? kAutopayQuickErrorWaits : kAutopayErrorWaits, blocking: false, failIfUnresolved: quick);
  }

  /// The merchant asked to check an unresolved ("confirmation pending") attempt again.
  Future<void> recheck() async {
    if (phase != AutopayCheckoutPhase.pending) return;
    await _resolve('', '', kAutopayRecheckWaits, blocking: false);
  }

  Future<void> _resolve(String payId, String sig, List<int> waits, {required bool blocking, bool failIfUnresolved = false}) async {
    final gen = ++_gen;                                   // a newer resolver supersedes an older one
    phase = AutopayCheckoutPhase.resolving;
    _blockingShown = blocking || _blockingShown;
    onChecking(true, blocking: _blockingShown);
    Object? err;
    for (var i = 0; i <= waits.length; i++) {
      if (gen != _gen || phase == AutopayCheckoutPhase.succeeded) return;
      if (payId.isNotEmpty) {
        try {
          final r = await verify(payId, sig);
          if (gen != _gen) return;
          if (autopayVerifyConfirmed(r)) return _succeed(r?['invoice_no']?.toString() ?? payId);
        } catch (e) {
          if (gen != _gen) return;
          err = e;
          if (!autopayShouldRetry(e)) {
            // a refusal is never final on its own: the signed webhook may have recorded the payment - the status decides
            final st0 = await _safeStatus();
            if (gen != _gen) return;
            if (st0 != null && st0.activated) return _succeed(st0.invoiceNo.isNotEmpty ? st0.invoiceNo : payId);
            return _end(AutopayCheckoutPhase.failed, e);
          }
        }
      }
      final st = await _safeStatus();
      if (gen != _gen || phase == AutopayCheckoutPhase.succeeded) return;
      if (st != null && st.activated) return _succeed(st.invoiceNo.isNotEmpty ? st.invoiceNo : payId);
      if (i == waits.length) break;
      await delay(Duration(seconds: waits[i]));
    }
    if (gen != _gen || phase == AutopayCheckoutPhase.succeeded) return;
    _end(failIfUnresolved ? AutopayCheckoutPhase.failed : AutopayCheckoutPhase.pending, err);   // a clean gateway failure with nothing recorded = a real failure
  }

  Future<AutopayStatus?> _safeStatus() async {
    try {
      return await status();
    } catch (_) {
      return null;                                        // a network blip is "not decided yet", never a failure
    }
  }

  void _succeed(String invoiceNo) {
    if (phase == AutopayCheckoutPhase.succeeded) return;  // exactly once
    phase = AutopayCheckoutPhase.succeeded;
    _gen++;                                               // cancels every other resolver
    onChecking(false, blocking: _blockingShown);          // the confirming dialog is closed BEFORE the success screen is pushed
    _blockingShown = false;
    onSuccess(invoiceNo);
  }

  void _end(AutopayCheckoutPhase p, Object? err) {
    phase = p;
    onChecking(false, blocking: _blockingShown);
    _blockingShown = false;
    if (p == AutopayCheckoutPhase.pending) {
      onPending();
    } else {
      onFailed(err);
    }
  }
}

/// Result of a cancel request. `cancelled` is reported ONLY when the backend confirmed it (the backend itself verifies with Razorpay).
enum AutopayCancelOutcome { cancelled, pending, failed }

/// Runs one cancellation. [call] posts to the backend; [status] re-reads the mandate. 'Cancelled' is returned only if the backend said so AND the
/// re-read does not contradict it; any error, an unconfirmed answer or a contradicting status never counts as cancelled.
Future<AutopayCancelOutcome> autopayRunCancel({
  required Future<Map> Function() call,
  required Future<AutopayStatus?> Function() status,
}) async {
  try {
    final r = await call();
    final s = r['status']?.toString();
    if (s == 'cancelled') {
      final st = await status();
      if (st != null && st.status != 'cancelled') return AutopayCancelOutcome.pending;
      return AutopayCancelOutcome.cancelled;
    }
    if (s == 'cancelling') return AutopayCancelOutcome.pending;
    return AutopayCancelOutcome.failed;
  } catch (_) {
    return AutopayCancelOutcome.failed;
  }
}

/// Snapshot of GET /merchant/autopay/status.
class AutopayStatus {
  final String status;
  final String plan;
  final num? amount;
  final bool activated; // the first payment has been recorded by the server
  final String invoiceNo; // invoice of that first payment ('' until recorded)
  final String? noticeKind;
  final String? noticeMessage;
  const AutopayStatus({required this.status, this.plan = '', this.amount, this.activated = false, this.invoiceNo = '', this.noticeKind, this.noticeMessage});

  static AutopayStatus? fromResponse(Map? r) {
    final a = r?['autopay'];
    if (a is! Map) return null;
    final n = a['notice'];
    return AutopayStatus(
      status: a['status']?.toString() ?? '',
      plan: a['plan']?.toString() ?? '',
      amount: a['amount'] is num ? a['amount'] as num : null,
      activated: a['activated'] == true,
      invoiceNo: a['invoice_no']?.toString() ?? '',
      noticeKind: n is Map ? n['kind']?.toString() : null,
      noticeMessage: n is Map ? n['message']?.toString() : null,
    );
  }

  /// A mandate the merchant can still cancel (also blocks creating a second one).
  bool get isLive => const {'authenticated', 'active', 'pending', 'created', 'halted'}.contains(status);
  bool get canCancel => isLive;
  bool get hasProblem => status == 'pending' || status == 'halted' || noticeKind == 'payment_failed' || noticeKind == 'halted';
}

/// Self-contained en/ar copy for the AutoPay UI (kept out of the generated l10n bundle so no generated file is hand-edited).
class AutopayStrings {
  final bool ar;
  const AutopayStrings(this.ar);
  factory AutopayStrings.forLanguage(String code) => AutopayStrings(code == 'ar');

  String get title => ar ? 'الدفع التلقائي عبر UPI' : 'UPI AutoPay';
  String get subtitle => ar
      ? 'جدّد اشتراكك تلقائيًا في كل فترة عبر PhonePe أو أي تطبيق UPI. يمكنك الإلغاء في أي وقت.'
      : 'Renew automatically every period using PhonePe or any UPI app. Cancel any time.';
  String get discountNote => ar ? 'لا يمكن استخدام أكواد الخصم مع الدفع التلقائي. استخدم "الدفع مرة واحدة".' : 'Discount codes can\'t be used with AutoPay. Use Pay Once to apply a code.';
  String get payOnce => ar ? 'الدفع مرة واحدة' : 'Pay Once';
  String get setUp => ar ? 'إعداد الدفع التلقائي' : 'Set up AutoPay';
  String get cancel => ar ? 'إلغاء الدفع التلقائي' : 'Cancel AutoPay';
  String get cancelAsk => ar ? 'إلغاء الدفع التلقائي؟ سيبقى اشتراكك الحالي فعّالًا حتى تاريخ انتهائه.' : 'Cancel AutoPay? Your current subscription stays active until its end date.';
  String get keep => ar ? 'إبقاء' : 'Keep';
  String get cancelled => ar ? 'تم إلغاء الدفع التلقائي.' : 'AutoPay cancelled.';
  String get confirmationPending => ar ? 'تأكيد الدفع قيد الانتظار. لم نتلقَّ التأكيد بعد؛ لا تدفع مرة أخرى. اضغط تحقق من الحالة بعد لحظات.' : 'Payment confirmation pending. We have not received the confirmation yet - please do not pay again. Tap Check status in a moment.';
  String get checkStatus => ar ? 'تحقق من الحالة' : 'Check status';
  String get confirming => ar ? 'نتحقق من دفعتك. سيتم تحديث اشتراكك قريبًا.' : 'We are confirming your payment. Your subscription will update shortly.';
  String get cancelConfirmBody => ar
      ? 'هل أنت متأكد أنك تريد إلغاء الدفع التلقائي؟ سيظل اشتراكك الحالي ودفعتك الناجحة ساريين. سيتم إيقاف الدفعات التلقائية المستقبلية فقط.'
      : 'Are you sure you want to cancel AutoPay? Your current purchase and successful payment will remain valid. Only future automatic payments will be stopped.';
  String get goBack => ar ? 'رجوع' : 'Go Back';
  String get yesCancel => ar ? 'نعم، إلغاء الدفع التلقائي' : 'Yes, Cancel AutoPay';
  String get okContinue => ar ? 'حسنًا – متابعة' : 'OK – Continue';
  String get stayActive => ar ? 'سيبقى الدفع التلقائي نشطًا ويتجدد تلقائيًا.' : 'AutoPay will stay active and renew automatically.';
  String get cancelledDone => ar ? 'تم إلغاء الدفع التلقائي. يظل شراؤك الحالي ودفعتك ساريين.' : 'AutoPay has been cancelled. Your current purchase and payment remain valid.';
  String get cancelPending => ar
      ? 'تم استلام طلب الإلغاء لكنه لم يتأكد بعد. يبقى الدفع التلقائي نشطًا حتى يتم التأكيد.'
      : 'Your cancellation request was received but is not confirmed yet. AutoPay stays active until it is confirmed.';
  String get cancelFailed => ar ? 'تعذر إلغاء الدفع التلقائي. لا يزال نشطًا. يرجى المحاولة مرة أخرى.' : 'We could not cancel AutoPay. It is still active. Please try again.';
  String get mandateStatus => ar ? 'حالة تفويض الدفع التلقائي' : 'AutoPay mandate status';
  String get statusTitle => ar ? 'حالة الدفع التلقائي' : 'AutoPay status';
  String statusLabel(String s) {
    switch (s) {
      case 'active': return ar ? 'نشط' : 'Active';
      case 'authenticated': return ar ? 'تمت الموافقة' : 'Authorised';
      case 'pending': return ar ? 'فشلت الدفعة - جارٍ إعادة المحاولة' : 'Payment failed - retrying';
      case 'halted': return ar ? 'متوقف' : 'Stopped';
      case 'cancelled': return ar ? 'ملغى' : 'Cancelled';
      case 'completed': return ar ? 'مكتمل' : 'Completed';
      default: return ar ? 'قيد الإعداد' : 'Setting up';
    }
  }
}
