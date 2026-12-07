// lib/core/autopay/autopay_diag.dart
// AutoPay diagnostic recorder (DIAGNOSTIC ONLY - no payment logic lives here).
// OFF by default. The backend decides who may switch it on (GET /merchant/autopay/eligibility returns `diag.authorised` only for allow-listed
// testing accounts), so ONE APK serves Test and Live backends: the Razorpay mode is whatever the backend reports (from its key PREFIX).
// Nothing secret is ever stored or shown: ids are masked, free text is sanitised, signatures/keys/phones never enter the recorder.
import 'dart:math';

String newCorrelationId([Random? rnd]) {
  final r = rnd ?? Random.secure();
  const hex = '0123456789abcdef';
  return 'ap-${List.generate(16, (_) => hex[r.nextInt(16)]).join()}';
}

/// pay_ABCDEF123456 -> pay_...3456 (type prefix + last 4).
String? maskId(Object? v) {
  final s = v?.toString() ?? '';
  if (s.isEmpty) return null;
  final m = RegExp(r'^([a-z]+)_(.+)$').firstMatch(s);
  if (m == null) return '...${s.length > 4 ? s.substring(s.length - 4) : s}';
  final t = m.group(2)!;
  return '${m.group(1)}_...${t.length > 4 ? t.substring(t.length - 4) : t}';
}

/// "dns:HTTP 400 razorpay_id_not_found | ip1:network_unreachable | ip2:network_unreachable" - one entry per connection attempt, in order.
String formatAttempts(Object? attempts) {
  if (attempts is! List || attempts.isEmpty) return '';
  return attempts.whereType<Map>().map((a) {
    final t = a['target']?.toString() ?? '?';
    final r = a['ok'] == true ? 'OK${a['http'] != null ? ' ${a['http']}' : ''}' : '${a['http'] != null ? 'HTTP ${a['http']} ' : ''}${a['code'] ?? a['exception'] ?? 'failed'}';
    return sanitizeDiagText('$t:$r${a['ms'] != null ? ' (${a['ms']}ms)' : ''}', limit: 90);
  }).join(' | ');
}

/// Removes keys, bearer tokens, e-mails, long hex (signatures), phone-like numbers and full Razorpay ids from any text, then shortens it.
String sanitizeDiagText(Object? text, {int limit = 200}) {
  var s = text?.toString() ?? '';
  s = s.replaceAll(RegExp(r'\brzp_(?:live|test)_[A-Za-z0-9]+\b|\bwhsec_[A-Za-z0-9]+\b'), '[key]');
  s = s.replaceAll(RegExp(r'(bearer|basic)\s+[A-Za-z0-9._~+/=-]{8,}', caseSensitive: false), '[auth]');
  s = s.replaceAll(RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+'), '[email]');
  s = s.replaceAllMapped(RegExp(r'\b(pay|sub|plan|inv|order|cust|acc|evt)_[A-Za-z0-9]{6,}\b'), (m) => maskId(m.group(0))!);
  s = s.replaceAll(RegExp(r'\b[a-fA-F0-9]{32,}\b'), '[hex]');
  s = s.replaceAll(RegExp(r'(?<![\w])\+?\d[\d\s-]{7,}\d(?![\w])'), '[number]');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > limit ? s.substring(0, limit) : s;
}

/// One stage of one attempt. [ok]: true = succeeded, false = failed, null = UNKNOWN (never assumed either way).
class AutopayDiagEvent {
  final DateTime time;
  final String stage;
  final bool? ok;
  final String code;
  final int? http;
  final String message;
  final String? mode;
  final String corr;
  final Map<String, String> extra;
  const AutopayDiagEvent({required this.time, required this.stage, required this.ok, this.code = '', this.http, this.message = '', this.mode,
      required this.corr, this.extra = const {}});

  String get result => ok == true ? 'SUCCESS' : ok == false ? 'FAILURE' : 'UNKNOWN';
}

class AutopayDiag {
  AutopayDiag._();
  static final AutopayDiag I = AutopayDiag._();
  static AutopayDiag forTest() => AutopayDiag._();

  bool enabled = false;
  String mode = ''; // TEST / LIVE / UNKNOWN - reported by the backend, never hardcoded
  String environment = '';
  String corr = '';
  DateTime Function() now = DateTime.now;
  final List<AutopayDiagEvent> events = [];
  static const maxEvents = 300;

  /// From GET /merchant/autopay/eligibility: only an authorised account's response contains `diag`.
  void configureFromEligibility(Map? el) {
    final d = el?['diag'];
    if (d is Map && d['authorised'] == true) {
      enabled = true;
      mode = _mode(d['mode']);
      environment = sanitizeDiagText(d['environment'], limit: 40);
    } else {
      enabled = false;
      events.clear();
    }
  }

  static String _mode(Object? m) {
    final s = m?.toString().toUpperCase() ?? '';
    return const {'TEST', 'LIVE'}.contains(s) ? s : 'UNKNOWN';
  }

  /// A fresh attempt gets a fresh correlation id (sent as X-Correlation-Id so backend log lines match).
  void startAttempt() {
    if (!enabled) return;
    corr = newCorrelationId();
  }

  /// Extra request headers; empty unless diagnostics are on, so ordinary customers send exactly what they always did.
  Map<String, String> get headers => enabled ? {'X-Autopay-Diag': '1', 'X-Correlation-Id': corr.isEmpty ? (corr = newCorrelationId()) : corr} : const {};

  void record(String stage, {bool? ok, String code = '', int? http, String message = '', Map<String, Object?> extra = const {}}) {
    if (!enabled) return;
    final ex = <String, String>{};
    extra.forEach((k, v) {
      if (v != null) ex[k] = sanitizeDiagText(v, limit: 120);
    });
    events.add(AutopayDiagEvent(time: now(), stage: stage, ok: ok, code: sanitizeDiagText(code, limit: 60), http: http,
        message: sanitizeDiagText(message), mode: mode.isEmpty ? null : mode, corr: corr, extra: ex));
    if (events.length > maxEvents) events.removeRange(0, events.length - maxEvents);
  }

  /// Backend answer for [what] ('subscribe' | 'verify' | 'cancel'): records the HTTP result and, from the server's safe `diag` block, the
  /// plan / subscription / verification stages. A 2xx is only "request answered" - activation is recorded separately from server state.
  void onBackend(String what, int status, Map? body) {
    if (!enabled) return;
    final d = body?['diag'] is Map ? Map<String, dynamic>.from(body!['diag'] as Map) : const <String, dynamic>{};
    final srvMode = d['mode']?.toString();
    if (srvMode != null && srvMode.isNotEmpty) mode = _mode(srvMode);
    final okHttp = status >= 200 && status < 300;
    final outcome = d['outcome']?.toString();
    final bool? ok = status == 202 || outcome == 'unknown' ? null : okHttp;
    record('$what.backend_response', ok: ok, code: d['code']?.toString() ?? (okHttp ? 'http_$status' : 'http_$status'), http: status,
        message: d['description']?.toString() ?? (body?['detail'] is String ? body!['detail'] as String : ''),
        extra: {'backend_corr': d['corr'], 'razorpay_http': d['razorpay_http'], 'razorpay_code': d['razorpay_code'],
          'razorpay_description': d['razorpay_description'], 'hint': d['hint'], 'attempts': formatAttempts(d['attempts']),
          'final_attempt_code': d['final_attempt_code']});
    if (what == 'subscribe') {
      final st = d['stage']?.toString() ?? '';
      final planFailed = !okHttp && st == 'subscribe_plan';
      record('plan_creation', ok: planFailed ? (outcome == 'unknown' ? null : false) : (okHttp || st == 'subscribe_subscription' ? true : null),
          code: planFailed ? (d['code']?.toString() ?? '') : '', http: planFailed ? status : null,
          message: planFailed ? (d['razorpay_description']?.toString() ?? d['description']?.toString() ?? '') : '',
          extra: {'plan_source': d['plan_source'], 'plan_id': d['plan_id'], 'plan_cache_mode': d['plan_cache_mode']});
      if (!planFailed) {
        final subFailed = !okHttp && st == 'subscribe_subscription';
        record('subscription_creation', ok: subFailed ? (outcome == 'unknown' ? null : false) : (okHttp ? true : null),
            code: subFailed ? (d['code']?.toString() ?? '') : '', http: subFailed ? status : null,
            message: subFailed ? (d['razorpay_description']?.toString() ?? d['description']?.toString() ?? '') : '');
      }
    }
    if (what == 'verify' && d['paid_via'] != null) {
      record('webhook_or_reconcile', ok: true, code: 'recorded_via_${d['paid_via']}', message: 'The server recorded the first payment');
    }
  }

  void onNetwork(String what, Object error) {
    if (!enabled) return;
    final t = error.toString();
    final tls = RegExp(r'HandshakeException|CERTIFICATE|certificate', caseSensitive: false).hasMatch(t);
    final timeout = RegExp(r'Timeout', caseSensitive: false).hasMatch(t);
    // After a timeout the request may still have reached the server: UNKNOWN, never assumed.
    record('$what.backend_response', ok: tls ? false : null, code: tls ? 'tls_certificate_error' : timeout ? 'client_timeout' : 'network_error',
        message: t);
  }

  void clear() => events.clear();

  /// Plain-text report safe to share: masked ids, sanitised text, no keys / signatures / phone numbers / customer data.
  String buildReport({Map<String, dynamic>? server, String appVersion = ''}) {
    final b = StringBuffer()
      ..writeln('OffrO AutoPay diagnostic report')
      ..writeln('Generated: ${now().toUtc().toIso8601String()}')
      ..writeln('Razorpay mode (reported by backend): ${mode.isEmpty ? 'UNKNOWN' : mode}')
      ..writeln('Backend environment: ${environment.isEmpty ? 'unknown' : environment}');
    if (appVersion.isNotEmpty) b.writeln('App: ${sanitizeDiagText(appVersion, limit: 40)}');
    if (server != null) {
      final el = server['eligibility'];
      b.writeln('AutoPay eligibility: ${el is Map ? (el['available'] == true ? 'available' : 'not available (${sanitizeDiagText(el['reason'])})') : 'unknown'}');
      b.writeln('Keys configured: ${server['keys_configured']}   Webhook secret configured: ${server['webhook_secret_configured']}');
      final pc = server['plan_cache_by_mode'];
      if (pc is Map) b.writeln('Cached plan ids by mode: ${sanitizeDiagText(pc, limit: 80)}');
      final m = server['mandate'];
      if (m is Map) {
        b.writeln('Mandate: status=${sanitizeDiagText(m['status'])} plan=${sanitizeDiagText(m['plan'])} paid_count=${m['paid_count']} '
            'activated=${m['activated']} sub=${sanitizeDiagText(m['subscription_id'])} first_payment_via=${sanitizeDiagText(m['first_payment_recorded_via'])} '
            'webhook_received=${m['webhook_received_for_first_payment']}');
      }
      final planChecks = server['plan_check'];
      if (planChecks is List) {
        for (final p in planChecks.whereType<Map>()) {
          b.writeln('Cached plan ${sanitizeDiagText(p['plan_id'])}: verdict=${sanitizeDiagText(p['verdict'])} cached_mode=${sanitizeDiagText(p['cached_mode'])} '
              'current_key_mode=${sanitizeDiagText(p['current_key_mode'])} http=${p['razorpay_http']} code=${sanitizeDiagText(p['razorpay_code'])} '
              'desc="${sanitizeDiagText(p['razorpay_description'])}" amount_matches=${p['matches_cached_amount']} attempts=${formatAttempts(p['attempts'])}');
        }
      }
      final pr = server['probe'];
      if (pr is Map) b.writeln('Razorpay read-only check: ${pr['ok'] == true ? 'OK' : 'FAILED code=${sanitizeDiagText(pr['code'])} http=${pr['razorpay_http']} ${sanitizeDiagText(pr['razorpay_description'])}'} attempts=${formatAttempts(pr['attempts'])}');
    }
    b.writeln('Correlation id (latest attempt): ${corr.isEmpty ? '-' : corr}');
    b.writeln('--- stages ---');
    for (final e in events) {
      b.write('${e.time.toUtc().toIso8601String()}  ${e.stage}  ${e.result}');
      if (e.code.isNotEmpty) b.write('  code=${e.code}');
      if (e.http != null) b.write('  http=${e.http}');
      if (e.mode != null) b.write('  mode=${e.mode}');
      b.write('  corr=${e.corr}');
      if (e.message.isNotEmpty) b.write('  msg="${e.message}"');
      e.extra.forEach((k, v) => b.write('  $k=$v'));
      b.writeln();
    }
    b.writeln('Note: a checkout callback is NOT proof of payment; activation counts only when the server shows the payment recorded.');
    return b.toString();
  }
}
