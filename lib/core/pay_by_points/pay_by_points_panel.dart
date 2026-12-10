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
        const SizedBox(height: 6),
        Text(t.payByPointsRequired('${option.required}'),
            key: const ValueKey('pay_by_points_required'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kMerchantText)),
        const SizedBox(height: 2),
        Text(option.loaded ? t.payByPointsAvailable('${option.available}') : t.payByPointsAvailable('-'),
            key: const ValueKey('pay_by_points_available'), style: const TextStyle(fontSize: 13, color: kMerchantMuted)),
        if (option.shortfall > 0) ...[
          const SizedBox(height: 6),
          Text(t.payByPointsShortfall('${option.shortfall}'),
              key: const ValueKey('pay_by_points_shortfall'), style: TextStyle(fontSize: 12, color: Colors.red.shade700, height: 1.4)),
        ],
      ]),
    );
  }
}
