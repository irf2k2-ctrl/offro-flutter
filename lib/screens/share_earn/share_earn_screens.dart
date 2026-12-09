// lib/screens/share_earn/share_earn_screens.dart
// OffrO Share & Earn - Rewards-tab pager (second swipeable card), the card, its How it works / Terms panels and My Activity > Share & Earn.
// The existing Reward Points card is passed in and shown as before; this file never changes its logic.
// All text comes from the app's translation keys (`shareEarn*`), so English and Arabic (RTL) are managed in Translation Management.
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design/design.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/share_earn_service.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/widgets/share_earn_share.dart';
import 'share_earn_strings.dart';

const Color kWhatsAppGreen = Color(0xFF25D366);

/// The two information panels of the card (the same bottom-sheet presentation as "How rewards work" on the Reward Points card).
enum ShareEarnSection { how, terms }

/// Rewards tab: the Reward Points balance card, plus a second swipeable Share & Earn card ONLY when the backend says the campaign is
/// enabled for this customer's country. Guests, a disabled campaign, or any load failure leave the original single card untouched.
/// The balance card is also laid out (invisibly) underneath so the pager is exactly as tall as that card and both cards match.
/// Tapping the card itself does nothing; only its own buttons (WhatsApp, How it works, Terms & conditions) act.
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
    final failed = ctx.l10n.shareEarnShareFailed;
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
        messenger?.showSnackBar(SnackBar(content: Text(failed)));
      }
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    } finally {
      _busyN.value = false;
    }
  }

  void _openSheet(ShareEarnSection section) {
    if (_info == null) return;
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
            builder: (_, info, __) => ShareEarnDetails(info: info, section: section),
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

/// The WhatsApp-style button used on the card: official white glyph + "WhatsApp" on #25D366 (rounded pill).
class WhatsAppButton extends StatelessWidget {
  final bool enabled;
  final bool busy;
  final String label;
  final VoidCallback onPressed;
  const WhatsAppButton({super.key, required this.enabled, required this.onPressed, required this.label, this.busy = false});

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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Image.asset('assets/whatsapp_white.png', width: 22, height: 22, semanticLabel: 'WhatsApp'),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700, decoration: TextDecoration.none)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Rounded pill with an (i) icon: "How it works" and "Terms & conditions" on the card.
class _InfoPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _InfoPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: const Color(0xFFE4F5DA),
        elevation: 1.5,
        shadowColor: Colors.black.withValues(alpha: .25),
        borderRadius: OffroRadii.pillRadius,
        child: InkWell(
          borderRadius: OffroRadii.pillRadius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, size: 17, color: OffroColors.primary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OffroText.caption.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: OffroColors.text)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

Path _curvePath(double w, double curveY) => Path()
  ..moveTo(0, curveY + 16)
  ..quadraticBezierTo(w * 0.5, curveY - 30, w, curveY + 16);

/// Clips the image to the area above the curved divider; the image runs to the top-left and top-right corners of the card.
class _AboveCurveClipper extends CustomClipper<Path> {
  final double curveY;
  const _AboveCurveClipper(this.curveY);

  @override
  Path getClip(Size size) => Path.from(_curvePath(size.width, curveY))
    ..lineTo(size.width, 0)
    ..lineTo(0, 0)
    ..close();

  @override
  bool shouldReclip(covariant _AboveCurveClipper old) => old.curveY != curveY;
}

/// Soft glossy highlight along the curve between the image and the lower content section.
class _CurveGlossPainter extends CustomPainter {
  final double curveY;
  const _CurveGlossPainter(this.curveY);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final curve = _curvePath(w, curveY);
    final rect = Rect.fromLTWH(0, curveY - 30, w, 60);
    final gloss = LinearGradient(colors: [
      Colors.white.withValues(alpha: .55),
      Colors.white.withValues(alpha: .95),
      Colors.white.withValues(alpha: .55),
    ]).createShader(rect);
    canvas.drawPath(
        curve,
        Paint()
          ..shader = gloss
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
    canvas.drawPath(
        curve,
        Paint()
          ..shader = gloss
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant _CurveGlossPainter old) => old.curveY != curveY;
}

/// The Share & Earn card. Same footprint as the Reward Points balance card (same padding and corner radius), a different solid brand
/// colour (beige lower section, green promotional image on top). The image fills the whole top section edge to edge (cover: never
/// stretched); below the curve are the points line, the statistics line, the WhatsApp button and the two information pills. The lower block
/// is scaled down as one piece on a small card so nothing is clipped. Tapping the card itself does nothing.
class ShareEarnCard extends StatelessWidget {
  final ShareEarnInfo info;
  final bool busy;
  final VoidCallback onHow, onTerms;
  final void Function(BuildContext) onShare;
  const ShareEarnCard({super.key, required this.info, required this.onHow, required this.onTerms, required this.onShare, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final img = info.imageUrl(kBaseUrl);
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 24, OffroSpacing.gutter, 0),
      child: Semantics(
        label: '${l.shareEarnHeading}. ${l.shareEarnEarn(info.points)}',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(OffroRadii.hero),
          child: Container(
            color: OffroColors.beige,
            child: LayoutBuilder(builder: (context, c) {
              final h = c.maxHeight.isFinite ? c.maxHeight : 264.0;
              final curveY = h * 0.44;
              final innerW = (c.maxWidth - 40).clamp(120.0, 2000.0);
              return Stack(children: [
                // Promotional image: left edge to right edge, top edge down to the curve (a little runs behind the curve line).
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: curveY + 20,
                  child: ClipPath(
                    clipper: _AboveCurveClipper(curveY),
                    child: ColoredBox(
                      color: const Color(0xFFEAF7E2),
                      child: img.isEmpty
                          ? Center(child: buildImageLogo(height: 44))
                          : Image.network(img,
                              fit: BoxFit.cover,
                              alignment: Alignment.center,
                              width: double.infinity,
                              height: double.infinity,
                              errorBuilder: (_, __, ___) => Center(child: buildImageLogo(height: 44))),
                    ),
                  ),
                ),
                Positioned.fill(child: CustomPaint(painter: _CurveGlossPainter(curveY))),
                // Name badge: same style as the Reward Points badge (pill, small spaced capitals).
                PositionedDirectional(
                  end: 14,
                  top: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .70), borderRadius: OffroRadii.pillRadius),
                    child: Text(l.shareEarnHeading.toUpperCase(),
                        style: OffroText.eyebrow.copyWith(fontSize: 10, letterSpacing: 1.6, fontWeight: FontWeight.w500, color: OffroColors.primary)),
                  ),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  top: curveY + 16,
                  bottom: 14,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      width: innerW,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '${info.points}', style: OffroText.titleSm.copyWith(fontSize: 28, color: OffroColors.text)),
                              TextSpan(
                                  text: ' ${l.shareEarnPointsPerReferral}',
                                  style: OffroText.caption.copyWith(fontSize: 13, fontWeight: FontWeight.w500, color: OffroColors.text)),
                            ]),
                            maxLines: 2),
                        const SizedBox(height: 2),
                        // Its own full-width line below the points line.
                        Text('${l.shareEarnShared} ${info.shared}  |  ${l.shareEarnRegistered} ${info.registered}',
                            style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w500, color: OffroColors.text)),
                        const SizedBox(height: 10),
                        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                          Expanded(
                            flex: 11,
                            child: Builder(
                                builder: (bc) => WhatsAppButton(
                                    enabled: !info.limitReached,
                                    busy: busy,
                                    label: info.limitReached ? l.shareEarnLimitReached : l.shareEarnWhatsApp,
                                    onPressed: () => onShare(bc))),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 10,
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              _InfoPill(label: l.shareEarnHowItWorks, onTap: onHow),
                              const SizedBox(height: 6),
                              _InfoPill(label: l.shareEarnTermsLink, onTap: onTerms),
                            ]),
                          ),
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
    );
  }
}

/// Panel content for the "How it works" and "Terms & conditions" buttons: same look as the "How rewards work" block of the Reward Points
/// card (surface panel, check-circle lines, same typography). The terms come from the translation system (`shareEarnTermsText`).
class ShareEarnDetails extends StatelessWidget {
  final ShareEarnInfo info;
  final ShareEarnSection section;
  const ShareEarnDetails({super.key, required this.info, required this.section});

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

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (section == ShareEarnSection.how)
        _panel(l.shareEarnHowItWorks, [
          _line(l.shareEarnStep1),
          _line(l.shareEarnStep2),
          _line(l.shareEarnStep3),
          _line(l.shareEarnEarn(info.points)), // the Admin-configured points for this customer's country
        ])
      else
        _panel(l.shareEarnTermsLink, [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(l.shareEarnTermsText, style: OffroText.bodySmall.copyWith(fontSize: 12, color: OffroColors.text)),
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
      body = Center(child: Text(context.l10n.shareEarnActivityLoadFailed));
    } else {
      body = RefreshIndicator(
        color: OffroColors.primary,
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(OffroSpacing.gutter), children: [
          if (!d.enabled && d.credits.isEmpty) Padding(padding: EdgeInsets.only(bottom: 16), child: Text(context.l10n.shareEarnActivityOff)),
          Row(children: [
            _stat(context.l10n.shareEarnShared, '${d.shared}'),
            const SizedBox(width: 12),
            _stat(context.l10n.shareEarnRegistered, '${d.registered}'),
            const SizedBox(width: 12),
            _stat(context.l10n.shareEarnPointsEarned, '${d.pointsEarned}'),
          ]),
          if (d.limitReached) ...[
            const SizedBox(height: 12),
            Text(context.l10n.shareEarnLimitReached, style: OffroText.cardTitle.copyWith(color: OffroColors.primary)),
          ],
          const SizedBox(height: 24),
          Text(context.l10n.shareEarnActivityCreditsTitle, style: OffroText.title.copyWith(fontSize: 20)),
          const SizedBox(height: 12),
          if (d.credits.isEmpty)
            Text(context.l10n.shareEarnActivityNone, style: OffroText.caption.copyWith(fontWeight: FontWeight.w400))
          else
            Container(
              decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(22)),
              child: Column(children: [
                for (final c in d.credits)
                  ListTile(
                    title: Text(context.l10n.shareEarnActivityTitle),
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
          title: Text(context.l10n.shareEarnActivityScreenTitle), backgroundColor: OffroColors.primary, foregroundColor: Colors.white),
      body: body,
    );
  }
}
