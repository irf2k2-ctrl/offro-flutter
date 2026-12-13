// lib/core/autopay/autopay_panel.dart
// The AutoPay section shown on the EXISTING Payment Successful screen after a Store subscription paid with UPI AutoPay.
// It only talks to the injected callbacks (no networking here) so it can be tested with fakes. Pay Once never builds it.
import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../design/offro_tokens.dart' show OffroColors;
import '../widgets/collapsible_row.dart';
import 'autopay_logic.dart';

class AutopayPanel extends StatefulWidget {
  final Future<AutopayStatus?> Function() loadStatus;
  final Future<AutopayCancelOutcome> Function() cancel;
  final AutopayStrings? strings; // tests; defaults to the app language
  final VoidCallback? onContinue;

  const AutopayPanel({super.key, required this.loadStatus, required this.cancel, this.strings, this.onContinue});

  @override
  State<AutopayPanel> createState() => _AutopayPanelState();
}

class _AutopayPanelState extends State<AutopayPanel> {
  AutopayStatus? _status;
  bool _loaded = false;
  bool _busy = false;      // a cancellation is running: both buttons are disabled (no duplicate requests)
  bool _continued = false; // "OK - Continue": the mandate stays active, nothing is sent
  String _message = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    AutopayStatus? st;
    try {
      st = await widget.loadStatus();
    } catch (_) {
      st = null;
    }
    if (!mounted) return;
    setState(() {
      _status = st;
      _loaded = true;
    });
  }

  Future<void> _onCancel(AutopayStrings t) async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(t.cancelConfirmBody, key: const ValueKey('autopay_cancel_dialog_text')),
        actions: [
          TextButton(
            key: const ValueKey('autopay_go_back'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t.goBack),
          ),
          TextButton(
            key: const ValueKey('autopay_confirm_cancel'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.yesCancel, style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return; // Go Back: nothing is sent, AutoPay stays active
    setState(() {
      _busy = true;
      _message = '';
    });
    AutopayCancelOutcome outcome;
    try {
      outcome = await widget.cancel();
    } catch (_) {
      outcome = AutopayCancelOutcome.failed;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (outcome == AutopayCancelOutcome.cancelled) {
        _status = AutopayStatus(status: 'cancelled', plan: _status?.plan ?? '', amount: _status?.amount, activated: _status?.activated ?? false);
        _message = t.cancelledDone;
      } else if (outcome == AutopayCancelOutcome.pending) {
        _message = t.cancelPending; // never shown as Cancelled
      } else {
        _message = t.cancelFailed;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.strings ?? AutopayStrings.forLanguage(Localizations.localeOf(context).languageCode);
    if (!_loaded) {
      return const Padding(
        padding: EdgeInsets.only(top: 16),
        child: SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final st = _status;
    if (st == null || st.status.isEmpty) return const SizedBox.shrink();
    final cancelled = st.status == 'cancelled';
    final showButtons = st.canCancel && !_continued && !cancelled;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        key: const ValueKey('autopay_panel'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cancelled ? Colors.grey.shade400 : OffroColors.statusLive),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(t.mandateStatus, style: const TextStyle(fontWeight: FontWeight.w700, color: kPrimary, fontSize: 14))),
              Text(t.statusLabel(st.status),
                  key: const ValueKey('autopay_status_text'),
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: cancelled ? Colors.grey.shade700 : OffroColors.statusLive)),
            ]),
            if (_message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_message, key: const ValueKey('autopay_message'), style: const TextStyle(fontSize: 12, height: 1.4)),
              ),
            if (_continued && !cancelled)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(t.stayActive, key: const ValueKey('autopay_stay_active'), style: const TextStyle(fontSize: 12, height: 1.4)),
              ),
            if (showButtons) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('autopay_cancel_button'),
                    onPressed: _busy ? null : () => _onCancel(t),
                    child: _busy
                        ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(t.cancel, style: const TextStyle(color: Colors.red)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    key: const ValueKey('autopay_ok_button'),
                    style: ElevatedButton.styleFrom(backgroundColor: kPrimary),
                    onPressed: _busy
                        ? null
                        : () {
                            setState(() => _continued = true);
                            widget.onContinue?.call();
                          },
                    child: Text(t.okContinue, style: const TextStyle(color: Colors.white)),
                  ),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}


/// The UPI AutoPay choice on the Store subscription screen: ONE heading (collapsed row), and when expanded the description once with the
/// single toggle on the right. Presentation only - the caller owns the value and every payment rule.
class AutopayToggleCard extends StatelessWidget {
  final String title;
  final String description;
  final String discountNote;
  final bool value;
  /// True while a discount code is applied: the toggle is off and disabled, and [discountNote] explains why.
  final bool locked;
  final ValueChanged<bool> onChanged;
  const AutopayToggleCard({
    super.key,
    required this.title,
    required this.description,
    required this.discountNote,
    required this.value,
    required this.locked,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return CollapsibleRow(
      title: title,
      active: value,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: Text(description, style: const TextStyle(fontSize: 12, color: kMerchantMuted, height: 1.4))),
          const SizedBox(width: 12),
          Switch(
            key: const ValueKey('autopay_switch'),
            activeColor: kMerchantPrimary,
            value: value,
            onChanged: locked ? null : onChanged,
          ),
        ]),
        if (locked) Padding(padding: const EdgeInsets.only(top: 4), child: Text(discountNote, style: const TextStyle(fontSize: 11, color: kMerchantMuted))),
      ]),
    );
  }
}
