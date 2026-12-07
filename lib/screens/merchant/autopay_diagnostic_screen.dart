// Authorised testing accounts only (reached from the Subscribe page when the backend authorised diagnostics). Read-only: it shows the
// recorded stages of the latest AutoPay attempt plus the backend's own environment report. Nothing here starts a payment.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/autopay/autopay_diag.dart';
import '../../core/services/api_service.dart';

class AutopayDiagnosticScreen extends StatefulWidget {
  final String token;
  final String storeId;
  const AutopayDiagnosticScreen({super.key, required this.token, required this.storeId});
  @override
  State<AutopayDiagnosticScreen> createState() => _AutopayDiagnosticScreenState();
}

class _AutopayDiagnosticScreenState extends State<AutopayDiagnosticScreen> {
  Map<String, dynamic>? _server;
  String _error = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load(probe: false);
  }

  Future<void> _load({required bool probe, bool planCheck = false}) async {
    setState(() { _busy = true; _error = ''; });
    try {
      final r = await Api.autopayDiagnostic(widget.token, widget.storeId, probe: probe, planCheck: planCheck);
      if (r['mode'] != null) AutopayDiag.I.mode = r['mode'].toString();
      if (r['environment'] != null) AutopayDiag.I.environment = sanitizeDiagText(r['environment'], limit: 40);
      if (mounted) setState(() => _server = r);
    } catch (e) {
      if (mounted) setState(() => _error = sanitizeDiagText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: AutopayDiag.I.buildReport(server: _server)));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Diagnostic report copied (no keys, signatures or personal data)')));
  }

  Color _c(bool? ok) => ok == true ? Colors.green.shade700 : ok == false ? Colors.red.shade700 : Colors.orange.shade800;

  @override
  Widget build(BuildContext context) {
    final d = AutopayDiag.I;
    final el = _server?['eligibility'];
    return Scaffold(
      appBar: AppBar(title: const Text('AutoPay diagnostics')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _row('Backend environment', d.environment.isEmpty ? 'unknown' : d.environment),
        _row('Razorpay mode', d.mode.isEmpty ? 'UNKNOWN' : d.mode),
        _row('AutoPay eligibility', el is Map ? (el['available'] == true ? 'available' : 'not available (${sanitizeDiagText(el['reason'])})') : 'unknown'),
        if (_server != null) _row('Webhook secret configured', '${_server!['webhook_secret_configured']}'),
        if (_server?['plan_cache_by_mode'] is Map) _row('Cached plan ids by mode', sanitizeDiagText(_server!['plan_cache_by_mode'], limit: 80)),
        if (_server?['mandate'] is Map) _row('Mandate', sanitizeDiagText(_server!['mandate'], limit: 220)),
        if (_server?['plan_check'] is List)
          for (final p in (_server!['plan_check'] as List).whereType<Map>())
            _row('Cached plan ${sanitizeDiagText(p['plan_id'])}', '${sanitizeDiagText(p['verdict'])} (cached mode ${sanitizeDiagText(p['cached_mode'])}, key mode ${sanitizeDiagText(p['current_key_mode'])}) '
                'HTTP ${p['razorpay_http']} ${sanitizeDiagText(p['razorpay_description'])} ${formatAttempts(p['attempts'])}'),
        if (_server?['probe'] is Map) _row('Razorpay read-only check', (_server!['probe'] as Map)['ok'] == true ? 'OK' : sanitizeDiagText(_server!['probe'], limit: 220)),
        _row('Correlation id (latest attempt)', d.corr.isEmpty ? '-' : d.corr),
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: TextStyle(color: Colors.red.shade700))),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          ElevatedButton(key: const ValueKey('diag_copy'), onPressed: _copy, child: const Text('Copy Diagnostic Report')),
          OutlinedButton(key: const ValueKey('diag_refresh'), onPressed: _busy ? null : () => _load(probe: false), child: const Text('Refresh')),
          OutlinedButton(key: const ValueKey('diag_probe'), onPressed: _busy ? null : () => _load(probe: true), child: const Text('Run read-only Razorpay check')),
          OutlinedButton(key: const ValueKey('diag_plan_check'), onPressed: _busy ? null : () => _load(probe: false, planCheck: true), child: const Text('Check cached plan (read-only)')),
        ]),
        const Divider(height: 28),
        Text('Stages (latest first)', style: Theme.of(context).textTheme.titleSmall),
        if (d.events.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Nothing recorded yet. Tap "Set up AutoPay" once, then return here.')),
        for (final e in d.events.reversed)
          Card(
            child: ListTile(
              dense: true,
              leading: Icon(e.ok == true ? Icons.check_circle : e.ok == false ? Icons.cancel : Icons.help, color: _c(e.ok)),
              title: Text('${e.stage} - ${e.result}'),
              subtitle: Text([
                e.time.toUtc().toIso8601String(),
                if (e.http != null) 'HTTP ${e.http}',
                if (e.code.isNotEmpty) 'code ${e.code}',
                if (e.mode != null) 'mode ${e.mode}',
                'corr ${e.corr}',
                if (e.message.isNotEmpty) e.message,
                ...e.extra.entries.map((x) => '${x.key}: ${x.value}'),
              ].join('\n')),
            ),
          ),
      ]),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 150, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 12))),
        ]),
      );
}
