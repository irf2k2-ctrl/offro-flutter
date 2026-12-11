// lib/core/pay_by_points/pay_by_points_panel.dart
// The "Pay by Points" card on Subscribe Store (below Total Payable, above UPI AutoPay). Presentation only: the page owns the state.
import 'package:flutter/material.dart';

import '../../l10n/gen/app_localizations.dart';
import '../constants/app_constants.dart';
import 'pay_by_points_logic.dart';

class PayByPointsPanel extends StatelessWidget {
  final PointsOption option;
  final bool value;
  final bool busy;
  final ValueChanged<bool> onChanged;
  const PayByPointsPanel({super.key, required this.option, required this.value, required this.onChanged, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final enabled = option.canUse && !busy;
    return Container(
      key: const ValueKey('pay_by_points_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: value ? kMerchantPrimary : kMerchantBorder, width: value ? 1.5 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SwitchListTile(
          key: const ValueKey('pay_by_points_switch'),
          contentPadding: EdgeInsets.zero,
          activeColor: kMerchantPrimary,
          title: Text(t.payByPointsTitle, style: const TextStyle(fontWeight: FontWeight.w600, color: kMerchantText, fontSize: 14)),
          subtitle: Text(t.payByPointsDesc, style: const TextStyle(fontSize: 12, color: kMerchantMuted, height: 1.4)),
          value: value && option.canUse,
          onChanged: enabled ? onChanged : null,
        ),
        const SizedBox(height: 8),
        // Available / Required as small rounded pills with a small label below each (live values from the page's PointsOption).
        Row(children: [
          _pill(const ValueKey('pay_by_points_available'), option.loaded ? t.payByPointsPillValue('${option.available}') : t.payByPointsPillValue('-'),
              t.payByPointsAvailableLabel, kMerchantLight.withValues(alpha: .6), kMerchantPrimary),
          const SizedBox(width: 14),
          _pill(const ValueKey('pay_by_points_required'), t.payByPointsPillValue('${option.required}'), t.payByPointsRequiredLabel,
              const Color(0xFFF1EFE8), kMerchantText),
        ]),
        if (option.shortfall > 0) ...[
          const SizedBox(height: 6),
          Text(t.payByPointsShortfall('${option.shortfall}'),
              key: const ValueKey('pay_by_points_shortfall'), style: TextStyle(fontSize: 12, color: Colors.red.shade700, height: 1.4)),
        ],
      ]),
    );
  }

  Widget _pill(Key key, String value, String label, Color bg, Color fg) => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
          child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
        ),
        const SizedBox(height: 3),
        Text(label, style: const TextStyle(fontSize: 11, color: kMerchantMuted)),
      ]);
}
