// lib/core/widgets/collapsible_row.dart
// A compact, tap-to-expand row (title, one-line hint, down arrow). Presentation only: the child keeps all of its own state/logic.
import 'package:flutter/material.dart';

import '../constants/app_constants.dart';

class CollapsibleRow extends StatefulWidget {
  final String title;
  /// One-line hint under the title when collapsed. Null = none (the content below carries the description).
  final String? subtitle;
  /// Small green tick on the collapsed row when the option inside is switched on / applied.
  final bool active;
  final bool initiallyExpanded;
  final Widget child;
  final Color? borderColor;
  const CollapsibleRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.active = false,
    this.initiallyExpanded = false,
    this.borderColor,
  });

  @override
  State<CollapsibleRow> createState() => _CollapsibleRowState();
}

class _CollapsibleRowState extends State<CollapsibleRow> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: widget.borderColor ?? (widget.active ? kMerchantPrimary : kMerchantBorder)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: const ValueKey('collapsible_header'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w600, color: kMerchantText, fontSize: 14)),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(widget.subtitle!, style: const TextStyle(fontSize: 12, color: kMerchantMuted, height: 1.3)),
                  ],
                ]),
              ),
              if (widget.active) const Padding(
                padding: EdgeInsetsDirectional.only(end: 6),
                child: Icon(Icons.check_circle_rounded, size: 18, color: kMerchantPrimary),
              ),
              AnimatedRotation(
                turns: _open ? 0.5 : 0,
                duration: const Duration(milliseconds: 180),
                child: const Icon(Icons.keyboard_arrow_down_rounded, color: kMerchantMuted),
              ),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), child: widget.child)
              : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }
}
