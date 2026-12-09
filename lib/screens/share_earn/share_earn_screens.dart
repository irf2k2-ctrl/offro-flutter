// lib/screens/share_earn/share_earn_screens.dart
// OffrO Share & Earn - Rewards-tab pager (second swipeable card), the card, the in-place detail sheet and My Activity > Share & Earn.
// The existing Reward Points card is passed in and shown as before; this file never changes its logic.
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design/design.dart';
import '../../core/services/share_earn_service.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/widgets/share_earn_share.dart';
import 'share_earn_strings.dart';

const Color kWhatsAppGreen = Color(0xFF25D366);

enum ShareEarnSection { all, how, terms }

/// Rewards tab: the Reward Points balance card, plus a second swipeable Share & Earn card ONLY when the backend says the campaign is
/// enabled for this customer's country. Guests, a disabled campaign, or any load failure leave the original single card untouched.
/// The balance card is also laid out (invisibly) underneath so the pager is exactly as tall as that card and both cards match.
/// Details (counts, WhatsApp, How it works, Terms) open in a bottom sheet over the Rewards tab, like "How rewards work": no new screen.
class RewardsCardPager extends StatefulWidget {
  final Widget rewardsCard;
  final String token;
  final bool isGuest;
  const RewardsCardPager({super.key, required this.rewardsCard, required this.token, this.isGuest = false});

  @override
  State<RewardsCardPager> createState() => _RewardsCardPagerState();
}

class _RewardsCardPagerState extends State<RewardsCardPager> {
  /// Share of the width one page takes: the rest lets the second card peek in from the right.
  static const double _fraction = 0.88;

  ShareEarnInfo? _info;
  int _page = 0;
  PageController? _ctl;
  final _infoN = ValueNotifier<ShareEarnInfo>(const ShareEarnInfo());
  final _busyN = ValueNotifier<bool>(false);
  String? _pendingShareId; // reused if the same share action is retried

  @override
  void initState() {
    super.initState();
    _ctl = PageController(viewportFraction: _fraction);
    _load();
  }

  @override
  void didUpdateWidget(covariant RewardsCardPager old) {
    super.didUpdateWidget(old);
    if (old.token != widget.token || old.isGuest != widget.isGuest) _load();
  }

  @override
  void dispose() {
    _ctl?.dispose();
    _infoN.dispose();
    _busyN.dispose();
    super.dispose();
  }

  void _set(ShareEarnInfo? i) {
    if (!mounted) return;
    setState(() => _info = i);
    if (i != null) _infoN.value = i;
  }

  Future<void> _load() async {
    if (widget.isGuest || widget.token.isEmpty) {
      if (_info != null) _set(null);
      return;
    }
    _set(await ShareEarnService.fetch(widget.token));
  }

  /// Shares the image + link, then tells the backend (a share is counted only after the share action opened; idempotent per share id).
  Future<void> _share(BuildContext ctx) async {
    final i = _info;
    if (i == null || _busyN.value || i.limitReached) return;
    _busyN.value = true;
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    try {
      final opened = await ShareEarnShare.share(ctx, i);
      if (opened) {
        _pendingShareId ??= ShareEarnService.newShareId();
        final updated = await ShareEarnService.recordShare(widget.token, _pendingShareId!);
        if (updated != null) {
          _pendingShareId = null;
          _set(updated);
        }
      } else {
        messenger?.showSnackBar(const SnackBar(content: Text(ShareEarnStrings.shareFailed)));
      }
    } catch (_) {
      messenger?.showSnackBar(const SnackBar(content: Text(ShareEarnStrings.shareFailed)));
    } finally {
      _busyN.value = false;
    }
  }

  void _openSheet(ShareEarnSection section) {
    if (_info == null) return;
    _load(); // counters may have changed since the card was drawn
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: OffroColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: ValueListenableBuilder<ShareEarnInfo>(
            valueListenable: _infoN,
            builder: (_, info, __) => ValueListenableBuilder<bool>(
              valueListenable: _busyN,
              builder: (_, busy, __) => ShareEarnDetails(
                  info: info, section: section, busy: busy, onShare: (bc) => _share(bc)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (info == null || !info.enabled) return widget.rewardsCard;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      LayoutBuilder(builder: (context, c) {
        final pageW = c.maxWidth * _fraction;
        return Stack(children: [
          // Invisible copy of the balance card at the page width: gives the pager the card's exact height.
          Align(
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: pageW,
              child: Visibility(
                  visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: widget.rewardsCard),
            ),
          ),
          Positioned.fill(
            child: PageView(
              controller: _ctl,
              padEnds: false,
              onPageChanged: (p) => setState(() => _page = p),
              children: [
                widget.rewardsCard,
                ValueListenableBuilder<bool>(
                  valueListenable: _busyN,
                  builder: (_, busy, __) => ShareEarnCard(
                    info: info,
                    busy: busy,
                    onOpen: () => _openSheet(ShareEarnSection.all),
                    onHow: () => _openSheet(ShareEarnSection.how),
                    onTerms: () => _openSheet(ShareEarnSection.terms),
                    onShare: (bc) => _share(bc),
                  ),
                ),
              ],
            ),
          ),
        ]);
      }),
      const SizedBox(height: 12),
      Semantics(
        label: 'Card ${_page + 1} of 2',
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (int i = 0; i < 2; i++)
            Container(
              width: i == _page ? 18 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                  color: i == _page ? OffroColors.primary : OffroColors.sage.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(3)),
            ),
        ]),
      ),
    ]);
  }
}

/// The WhatsApp-style button used on the card and in the detail sheet: official white glyph + "WhatsApp" on #25D366.
class WhatsAppButton extends StatelessWidget {
  final bool enabled;
  final bool busy;
  final bool compact;
  final String label;
  final VoidCallback onPressed;
  const WhatsAppButton(
      {super.key, required this.enabled, required this.onPressed, this.busy = false, this.compact = false, this.label = ShareEarnStrings.shareButton});

  @override
  Widget build(BuildContext context) {
    final on = enabled && !busy;
    return Semantics(
      button: true,
      enabled: on,
      label: label,
      child: Material(
        color: on ? kWhatsAppGreen : kWhatsAppGreen.withValues(alpha: .45),
        borderRadius: OffroRadii.pillRadius,
        child: InkWell(
          borderRadius: OffroRadii.pillRadius,
          onTap: on ? onPressed : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 20, vertical: compact ? 8 : 14),
            child: Row(mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max, mainAxisAlignment: MainAxisAlignment.center, children: [
              Image.asset('assets/whatsapp_white.png', width: compact ? 18 : 22, height: compact ? 18 : 22, semanticLabel: 'WhatsApp'),
              const SizedBox(width: 8),
              Text(label,
                  style: TextStyle(color: Colors.white, fontSize: compact ? 12 : 15, fontWeight: FontWeight.w700, decoration: TextDecoration.none)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Curved divider with a soft glossy line. The campaign image sits above it; a small part of the image may run behind the line.
class _DividerPainter extends CustomPainter {
  final double curveY;
  const _DividerPainter(this.curveY);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final curve = Path()
      ..moveTo(0, curveY + 16)
      ..quadraticBezierTo(w * 0.5, curveY - 30, w, curveY + 16);
    // Below the curve: solid card colour (covers any image part that runs past the line).
    final below = Path.from(curve)
      ..lineTo(w, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(below, Paint()..color = OffroColors.beige);
    final rect = Rect.fromLTWH(0, curveY - 30, w, 60);
    final gloss = LinearGradient(colors: [
      Colors.white.withValues(alpha: 0),
      Colors.white.withValues(alpha: .95),
      Colors.white.withValues(alpha: .25),
      Colors.white.withValues(alpha: .90),
      Colors.white.withValues(alpha: 0),
    ], stops: const [0, .25, .5, .75, 1]).createShader(rect);
    canvas.drawPath(
        curve,
        Paint()
          ..shader = gloss
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawPath(
        curve,
        Paint()
          ..shader = gloss
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant _DividerPainter old) => old.curveY != curveY;
}

/// The Share & Earn card. Same footprint as the Reward Points balance card (same padding and corner radius), a different solid brand
/// colour (beige with dark-green text). The campaign image is shown whole (contain) above the curve; everything below the curve is
/// scaled down as one block if the card is small, so the stats line and the buttons are never clipped.
class ShareEarnCard extends StatelessWidget {
  final ShareEarnInfo info;
  final bool busy;
  final VoidCallback onOpen, onHow, onTerms;
  final void Function(BuildContext) onShare;
  const ShareEarnCard(
      {super.key, required this.info, required this.onOpen, required this.onHow, required this.onTerms, required this.onShare, this.busy = false});

  Widget _link(String text, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(text,
              style: OffroText.caption.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: OffroColors.primary,
                  decoration: TextDecoration.underline,
                  decorationColor: OffroColors.primary.withValues(alpha: .6))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final img = info.imageUrl(kBaseUrl);
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 24, OffroSpacing.gutter, 0),
      child: Semantics(
        button: true,
        label: '${ShareEarnStrings.heading}. ${ShareEarnStrings.earnLine(info.points)}',
        child: GestureDetector(
          onTap: onOpen,
          behavior: HitTestBehavior.opaque,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(OffroRadii.hero),
            child: Container(
              color: OffroColors.beige,
              child: LayoutBuilder(builder: (context, c) {
                final h = c.maxHeight.isFinite ? c.maxHeight : 264.0;
                final curveY = h * 0.40;
                final innerW = (c.maxWidth - 48).clamp(120.0, 2000.0);
                return Stack(children: [
                  // Whole image (never cropped or stretched) above the curve; it may run a little behind the curve line.
                  Positioned(
                    left: 20,
                    right: 20,
                    top: 12,
                    height: (curveY - 4 - 12).clamp(20.0, 1000.0),
                    child: img.isEmpty
                        ? Center(child: buildImageLogo(height: 44))
                        : Image.network(img,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Center(child: buildImageLogo(height: 44))),
                  ),
                  Positioned.fill(child: CustomPaint(painter: _DividerPainter(curveY))),
                  Positioned(
                    left: 24,
                    right: 24,
                    top: curveY + 14,
                    bottom: 14,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: SizedBox(
                        width: innerW,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text.rich(
                              TextSpan(children: [
                                TextSpan(text: '${info.points}', style: OffroText.titleSm.copyWith(fontSize: 26, color: OffroColors.text)),
                                TextSpan(
                                    text: ' ${ShareEarnStrings.pointsUnit} ${ShareEarnStrings.perReferral}',
                                    style: OffroText.caption.copyWith(fontWeight: FontWeight.w500, color: OffroColors.primary)),
                              ]),
                              maxLines: 2),
                          const SizedBox(height: 2),
                          // Own full-width line below the points line; never clipped (the whole block scales down instead).
                          Text('${ShareEarnStrings.shared} ${info.shared}  |  ${ShareEarnStrings.registered} ${info.registered}',
                              style: OffroText.caption.copyWith(fontWeight: FontWeight.w500, color: OffroColors.primary)),
                          const SizedBox(height: 10),
                          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                            Builder(
                                builder: (bc) => WhatsAppButton(
                                    compact: true,
                                    enabled: !info.limitReached,
                                    busy: busy,
                                    label: info.limitReached ? ShareEarnStrings.limitReached : ShareEarnStrings.shareButton,
                                    onPressed: () => onShare(bc))),
                            const SizedBox(width: 16),
                            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              _link(ShareEarnStrings.howItWorksTitle, onHow),
                              if (info.terms.isNotEmpty) _link(ShareEarnStrings.termsLink, onTerms),
                            ]),
                          ]),
                        ]),
                      ),
                    ),
                  ),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom-sheet content: same look as the "How rewards work" block of the Reward Points card (surface panel, check-circle lines,
/// same typography). `section` = all (counts + WhatsApp + How it works + Terms) or just one of the two information blocks.
class ShareEarnDetails extends StatelessWidget {
  final ShareEarnInfo info;
  final ShareEarnSection section;
  final bool busy;
  final void Function(BuildContext) onShare;
  const ShareEarnDetails({super.key, required this.info, required this.section, required this.onShare, this.busy = false});

  Widget _panel(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 20, OffroSpacing.gutter, 0),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: OffroText.cardTitle.copyWith(fontSize: 13)),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      );

  Widget _line(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0x8CB8D9C3), shape: BoxShape.circle),
            child: const OffroIcon(OffroIcons.check, size: 11, color: OffroColors.primary),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: OffroText.bodySmall.copyWith(fontSize: 12, color: OffroColors.text))),
        ]),
      );

  Widget _counter(String label, int value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            Text('$value', style: OffroText.titleSm),
            const SizedBox(height: 2),
            Text(label, style: OffroText.caption.copyWith(fontWeight: FontWeight.w400, color: OffroColors.textSubtle)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final all = section == ShareEarnSection.all;
    final showHow = all || section == ShareEarnSection.how;
    final showTerms = (all || section == ShareEarnSection.terms) && info.terms.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (all) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 22, OffroSpacing.gutter, 0),
          child: Text(ShareEarnStrings.heading, style: OffroText.title.copyWith(fontSize: 20)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 14, OffroSpacing.gutter, 0),
          child: Row(children: [
            _counter(ShareEarnStrings.shared, info.shared),
            const SizedBox(width: 12),
            _counter(ShareEarnStrings.registered, info.registered),
          ]),
        ),
        if (info.limitReached)
          Padding(
            padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 12, OffroSpacing.gutter, 0),
            child: Text(ShareEarnStrings.limitReachedHint, style: OffroText.caption),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 14, OffroSpacing.gutter, 0),
          child: Builder(
              builder: (bc) => WhatsAppButton(
                  enabled: !info.limitReached,
                  busy: busy,
                  label: info.limitReached ? ShareEarnStrings.limitReached : ShareEarnStrings.shareButton,
                  onPressed: () => onShare(bc))),
        ),
      ],
      if (showHow)
        _panel(ShareEarnStrings.howItWorksTitle, [
          _line(ShareEarnStrings.step1),
          _line(ShareEarnStrings.step2),
          _line(ShareEarnStrings.step3),
          _line(ShareEarnStrings.earnLine(info.points)), // the Admin-configured points for this customer's country
        ]),
      if (showTerms)
        _panel(ShareEarnStrings.termsTitle, [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(info.terms, style: OffroText.bodySmall.copyWith(fontSize: 12, color: OffroColors.text)),
          ),
        ]),
      const SizedBox(height: 8),
    ]);
  }
}

/// Customer Profile > My Activity > Share & Earn: the customer's OWN counts and Share & Earn reward credits only.
class ShareEarnActivityScreen extends StatefulWidget {
  final String token;
  const ShareEarnActivityScreen({super.key, required this.token});

  @override
  State<ShareEarnActivityScreen> createState() => _ShareEarnActivityScreenState();
}

class _ShareEarnActivityScreenState extends State<ShareEarnActivityScreen> {
  ShareEarnActivityData? _data;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await ShareEarnService.fetchActivity(widget.token);
    if (mounted) setState(() {
      _data = d;
      _loading = false;
    });
  }

  String _date(String raw) {
    final d = DateTime.tryParse(raw);
    return d == null ? raw : '${d.toLocal().day.toString().padLeft(2, '0')}/${d.toLocal().month.toString().padLeft(2, '0')}/${d.toLocal().year}';
  }

  Widget _stat(String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            Text(value, style: OffroText.titleSm),
            const SizedBox(height: 2),
            Text(label, style: OffroText.caption.copyWith(fontWeight: FontWeight.w400, color: OffroColors.textSubtle)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = _data;
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator(color: OffroColors.primary));
    } else if (d == null) {
      body = const Center(child: Text(ShareEarnStrings.activityLoadFailed));
    } else {
      body = RefreshIndicator(
        color: OffroColors.primary,
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(OffroSpacing.gutter), children: [
          if (!d.enabled && d.credits.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 16), child: Text(ShareEarnStrings.activityOff)),
          Row(children: [
            _stat(ShareEarnStrings.shared, '${d.shared}'),
            const SizedBox(width: 12),
            _stat(ShareEarnStrings.registered, '${d.registered}'),
            const SizedBox(width: 12),
            _stat(ShareEarnStrings.pointsEarned, '${d.pointsEarned}'),
          ]),
          if (d.limitReached) ...[
            const SizedBox(height: 12),
            Text(ShareEarnStrings.limitReached, style: OffroText.cardTitle.copyWith(color: OffroColors.primary)),
          ],
          const SizedBox(height: 24),
          Text(ShareEarnStrings.activityCreditsTitle, style: OffroText.title.copyWith(fontSize: 20)),
          const SizedBox(height: 12),
          if (d.credits.isEmpty)
            Text(ShareEarnStrings.activityNone, style: OffroText.caption.copyWith(fontWeight: FontWeight.w400))
          else
            Container(
              decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(22)),
              child: Column(children: [
                for (final c in d.credits)
                  ListTile(
                    title: const Text(ShareEarnStrings.activityTitle),
                    subtitle: Text(_date(c.date)),
                    trailing: Text('+${c.points}', style: OffroText.cardTitle.copyWith(color: OffroColors.primary)),
                  ),
              ]),
            ),
        ]),
      );
    }
    return Scaffold(
      backgroundColor: OffroColors.background,
      appBar: AppBar(
          title: const Text(ShareEarnStrings.activityScreenTitle), backgroundColor: OffroColors.primary, foregroundColor: Colors.white),
      body: body,
    );
  }
}
