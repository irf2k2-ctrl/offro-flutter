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

/// Snapshot of GET /merchant/autopay/status.
class AutopayStatus {
  final String status;
  final String plan;
  final num? amount;
  final String? noticeKind;
  final String? noticeMessage;
  const AutopayStatus({required this.status, this.plan = '', this.amount, this.noticeKind, this.noticeMessage});

  static AutopayStatus? fromResponse(Map? r) {
    final a = r?['autopay'];
    if (a is! Map) return null;
    final n = a['notice'];
    return AutopayStatus(
      status: a['status']?.toString() ?? '',
      plan: a['plan']?.toString() ?? '',
      amount: a['amount'] is num ? a['amount'] as num : null,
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
  String get confirming => ar ? 'نتحقق من دفعتك. سيتم تحديث اشتراكك قريبًا.' : 'We are confirming your payment. Your subscription will update shortly.';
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
