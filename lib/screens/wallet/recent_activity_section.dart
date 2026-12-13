// lib/screens/wallet/recent_activity_section.dart
// Rewards > Recent Activity: a collapsible list. Collapsed it shows the latest few items; the arrow beside the heading expands it to the
// complete activity history already loaded by the Rewards screen (no extra request), and collapses it again. Rows look exactly as before.
import 'package:flutter/material.dart';

import '../../core/design/design.dart';
import '../../core/l10n/l10n.dart';
import '../../core/pay_by_points/pay_by_points_logic.dart' show activityPointsLabel;

/// How many items the collapsed section shows.
const int kRecentActivityCollapsedCount = 3;

class RecentActivitySection extends StatefulWidget {
  /// The merged activity list the Rewards screen already holds (scans, Share & Earn credits, store-subscription points).
  final List history;
  /// Formats a raw date string for display (the Rewards screen's own localized date label).
  final String Function(BuildContext context, String raw) dateLabel;
  const RecentActivitySection({super.key, required this.history, required this.dateLabel});

  @override
  State<RecentActivitySection> createState() => _RecentActivitySectionState();
}

class _RecentActivitySectionState extends State<RecentActivitySection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final all = widget.history;
    final rows = _open ? all : all.take(kRecentActivityCollapsedCount).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 32, OffroSpacing.gutter, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: const ValueKey('recent_activity_toggle'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(context.l10n.walletRecent, style: OffroText.title.copyWith(fontSize: 20))),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: const Icon(Icons.keyboard_arrow_down_rounded, size: 26, color: OffroColors.primary),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(22)),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: rows.isEmpty
                ? Padding(
                    key: const ValueKey('recent_activity_empty'),
                    padding: const EdgeInsets.all(20),
                    child: Text(context.l10n.walletNoScansHint,
                        style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w400, color: OffroColors.textSubtle)),
                  )
                : Column(children: [for (int i = 0; i < rows.length; i++) _row(context, rows[i] as Map, i, last: i == rows.length - 1)]),
          ),
        ),
      ]),
    );
  }

  Widget _row(BuildContext context, Map r, int index, {required bool last}) {
    final pts = r["points"] ?? 0;
    final isStore = (r["source"] ?? "").toString().startsWith("STORE_SUBSCRIPTION");
    final date = widget.dateLabel(context, (r["date"] ?? "").toString());
    return Container(
      key: ValueKey('recent_activity_row_$index'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0x0D000000)))),
      child: Row(children: [
        Container(
          width: 36, height: 36,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0x8CB8D9C3), shape: BoxShape.circle),
          child: const OffroIcon(OffroIcons.star, size: 16, color: OffroColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((r["store_name"] ?? "").toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: OffroText.cardTitle.copyWith(fontSize: 12)),
          const SizedBox(height: 2),
          Text(isStore ? "${r["description"] ?? ""} · $date" : context.l10n.walletEarnedOn(date),
              style: OffroText.caption.copyWith(fontSize: 10, fontWeight: FontWeight.w400, color: OffroColors.textFaint)),
        ])),
        Text(activityPointsLabel(pts),
            style: OffroText.caption.copyWith(
                fontSize: 12, fontWeight: FontWeight.w600,
                color: (pts is num && pts < 0) ? const Color(0xFFB3261E) : const Color(0xFF4F8068))),
      ]),
    );
  }
}
