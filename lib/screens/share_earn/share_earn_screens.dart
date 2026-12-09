// lib/screens/share_earn/share_earn_screens.dart
// OffrO Share & Earn - Rewards-tab pager (second swipeable card), the card, the details screen and My Activity > Share & Earn.
// The existing Reward Points card is passed in and shown as before; this file never changes its logic.
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design/design.dart';
import '../../core/services/share_earn_service.dart';
import '../../core/utils/navigation.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/widgets/share_earn_share.dart';
import 'share_earn_strings.dart';

/// Rewards tab: the Reward Points balance card, plus a second swipeable Share & Earn card ONLY when the backend says the campaign is
/// enabled for this customer's country. Guests, a disabled campaign, or any load failure leave the original single card untouched.
/// The balance card is also laid out (invisibly) underneath so the pager is exactly as tall as that card and both cards match.
class RewardsCardPager extends StatefulWidget {
  final Widget rewardsCard;
  final String token;
  final bool isGuest;
  const RewardsCardPager({super.key, required this.rewardsCard, required this.token, this.isGuest = false});

  @override
  State<RewardsCardPager> createState() => _RewardsCardPagerState();
}

class _RewardsCardPagerState extends State<RewardsCardPager> {
  ShareEarnInfo? _info;
  int _page = 0;
  final _ctl = PageController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RewardsCardPager old) {
    super.didUpdateWidget(old);
    if (old.token != widget.token || old.isGuest != widget.isGuest) _load();
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.isGuest || widget.token.isEmpty) {
      if (_info != null && mounted) setState(() => _info = null);
      return;
    }
    final i = await ShareEarnService.fetch(widget.token);
    if (mounted) setState(() => _info = i);
  }

  Future<void> _open() async {
    final i = _info;
    if (i == null) return;
    await Navigator.push(context, appRoute(ShareEarnScreen(token: widget.token, info: i)));
    _load(); // counters may have changed while the screen was open
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (info == null || !info.enabled) return widget.rewardsCard;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Stack(children: [
        // Invisible copy of the balance card: gives the pager the card's exact height.
        Visibility(
            visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: widget.rewardsCard),
        Positioned.fill(
          child: PageView(
            controller: _ctl,
            onPageChanged: (p) => setState(() => _page = p),
            children: [
              widget.rewardsCard,
              ShareEarnCard(info: info, onTap: _open),
            ],
          ),
        ),
      ]),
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

/// Curved divider with a soft glossy gradient. The area above the curve is a lighter tint (the image sits there).
class _DividerPainter extends CustomPainter {
  final double curveY;
  const _DividerPainter(this.curveY);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final curve = Path()
      ..moveTo(0, curveY + 16)
      ..quadraticBezierTo(w * 0.5, curveY - 30, w, curveY + 16);
    final above = Path.from(curve)
      ..lineTo(w, 0)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(above, Paint()..color = Colors.white.withValues(alpha: .30));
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
/// colour (beige with dark-green text) so the two cards read apart.
class ShareEarnCard extends StatelessWidget {
  final ShareEarnInfo info;
  final VoidCallback onTap;
  const ShareEarnCard({super.key, required this.info, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final img = info.imageUrl(kBaseUrl);
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 24, OffroSpacing.gutter, 0),
      child: Semantics(
        button: true,
        label: '${ShareEarnStrings.heading}. ${ShareEarnStrings.earnLine(info.points)}',
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(OffroRadii.hero),
            child: Container(
              color: OffroColors.beige,
              child: LayoutBuilder(builder: (context, c) {
                final h = c.maxHeight.isFinite ? c.maxHeight : 264.0;
                final curveY = h * 0.45;
                return Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _DividerPainter(curveY))),
                  // Image (or the unmodified OffrO logo as the brand fallback) above the divider.
                  Positioned(
                    left: 24,
                    right: 24,
                    top: 16,
                    height: curveY - 22,
                    child: img.isEmpty
                        ? Center(child: buildImageLogo(height: 44))
                        : Image.network(img,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Center(child: buildImageLogo(height: 44))),
                  ),
                  PositionedDirectional(
                    start: 18,
                    top: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(color: OffroColors.primary, borderRadius: OffroRadii.pillRadius),
                      child: Text(ShareEarnStrings.badge,
                          style: OffroText.eyebrow.copyWith(fontSize: 10, letterSpacing: 1.2, color: Colors.white)),
                    ),
                  ),
                  Positioned(
                    left: 24,
                    right: 24,
                    top: curveY + 20,
                    bottom: 18,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '${info.points}', style: OffroText.titleSm.copyWith(fontSize: 30, color: OffroColors.text)),
                            TextSpan(
                                text: ' ${ShareEarnStrings.pointsUnit} ${ShareEarnStrings.perReferral}',
                                style: OffroText.caption.copyWith(fontWeight: FontWeight.w500, color: OffroColors.primary)),
                          ]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 10),
                      Row(children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                          decoration: BoxDecoration(color: OffroColors.primary, borderRadius: OffroRadii.pillRadius),
                          child: Text(info.limitReached ? ShareEarnStrings.limitReached : ShareEarnStrings.cardAction,
                              style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                        ),
                        const Spacer(),
                        Flexible(
                          child: Text('${ShareEarnStrings.shared} ${info.shared}  ·  ${ShareEarnStrings.registered} ${info.registered}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OffroText.caption.copyWith(fontWeight: FontWeight.w500, color: OffroColors.primary)),
                        ),
                      ]),
                    ]),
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

const Color kWhatsAppGreen = Color(0xFF25D366);

class ShareEarnScreen extends StatefulWidget {
  final String token;
  final ShareEarnInfo info;
  const ShareEarnScreen({super.key, required this.token, required this.info});

  @override
  State<ShareEarnScreen> createState() => _ShareEarnScreenState();
}

class _ShareEarnScreenState extends State<ShareEarnScreen> {
  late ShareEarnInfo _info = widget.info;
  bool _busy = false;
  String? _pendingShareId; // reused if the same share action is retried

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final i = await ShareEarnService.fetch(widget.token);
    if (mounted && i != null) setState(() => _info = i);
  }

  Future<void> _share() async {
    if (_busy || _info.limitReached) return;
    setState(() => _busy = true);
    try {
      // Branded image + caption (real clickable link and the referral code), the same pipeline as the Product Share Card.
      final opened = await ShareEarnShare.share(context, _info);
      if (opened) {
        // The backend counts a share only after the share sheet was opened for this action (idempotent per share id).
        _pendingShareId ??= ShareEarnService.newShareId();
        final updated = await ShareEarnService.recordShare(widget.token, _pendingShareId!);
        if (updated != null) {
          _pendingShareId = null;
          if (mounted) setState(() => _info = updated);
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(ShareEarnStrings.shareFailed)));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(ShareEarnStrings.shareFailed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _counter(String label, int value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            Text('$value', style: OffroText.titleSm),
            const SizedBox(height: 2),
            Text(label, style: OffroText.caption.copyWith(fontWeight: FontWeight.w400, color: OffroColors.textSubtle)),
          ]),
        ),
      );

  Widget _step(int n, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: OffroColors.primary, shape: BoxShape.circle),
            child: Text('$n', style: OffroText.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: OffroText.body)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final i = _info;
    final img = i.imageUrl(kBaseUrl);
    return Scaffold(
      backgroundColor: OffroColors.background,
      appBar: AppBar(
          title: const Text(ShareEarnStrings.heading), backgroundColor: OffroColors.primary, foregroundColor: Colors.white),
      body: ListView(padding: const EdgeInsets.all(OffroSpacing.gutter), children: [
        if (img.isNotEmpty)
          ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.network(img, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())),
        const SizedBox(height: 16),
        Row(children: [
          _counter(ShareEarnStrings.shared, i.shared),
          const SizedBox(width: 12),
          _counter(ShareEarnStrings.registered, i.registered),
        ]),
        const SizedBox(height: 20),
        if (i.limitReached) ...[
          Text(ShareEarnStrings.limitReached, style: OffroText.cardTitle.copyWith(color: OffroColors.primary)),
          const SizedBox(height: 4),
          Text(ShareEarnStrings.limitReachedHint, style: OffroText.caption),
          const SizedBox(height: 12),
        ],
        SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            onPressed: (_busy || i.limitReached) ? null : _share,
            icon: Image.asset('assets/whatsapp_white.png', width: 24, height: 24, semanticLabel: 'WhatsApp'),
            label: Text(i.limitReached ? ShareEarnStrings.limitReached : ShareEarnStrings.shareButton,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(
              backgroundColor: kWhatsAppGreen,
              foregroundColor: Colors.white,
              disabledBackgroundColor: kWhatsAppGreen.withValues(alpha: .45),
              disabledForegroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (i.referralCode.isNotEmpty)
          Center(child: Text('${ShareEarnStrings.yourCode}: ${i.referralCode}', style: OffroText.caption)),
        const SizedBox(height: 24),
        Text(ShareEarnStrings.howItWorksTitle, style: OffroText.cardTitle),
        const SizedBox(height: 10),
        _step(1, ShareEarnStrings.step1),
        _step(2, ShareEarnStrings.step2),
        _step(3, ShareEarnStrings.step3),
        _step(4, ShareEarnStrings.earnLine(i.points)), // the Admin-configured points for this customer's country
        if (i.terms.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(ShareEarnStrings.termsTitle, style: OffroText.cardTitle),
          const SizedBox(height: 6),
          Text(i.terms, style: OffroText.caption.copyWith(fontWeight: FontWeight.w400)),
        ],
      ]),
    );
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
