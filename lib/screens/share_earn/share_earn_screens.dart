// lib/screens/share_earn/share_earn_screens.dart
// OffrO Share & Earn (Phase 1) - Home pager (second swipeable card), the card, and the details screen.
// The existing Reward Points card is passed in and shown exactly as before; this file never changes it.
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design/design.dart';
import '../../core/services/share_earn_service.dart';
import '../../core/utils/navigation.dart';
import 'share_earn_strings.dart';

/// Home: the Reward Points card, plus a second swipeable Share & Earn card ONLY when the backend says the campaign is enabled for this
/// customer's country. Guests, a disabled campaign, or any load failure leave the original single card untouched.
class HomeRewardsPager extends StatefulWidget {
  final Widget rewardsCard;
  final String token;
  final bool isGuest;
  const HomeRewardsPager({super.key, required this.rewardsCard, required this.token, required this.isGuest});

  @override
  State<HomeRewardsPager> createState() => _HomeRewardsPagerState();
}

class _HomeRewardsPagerState extends State<HomeRewardsPager> {
  ShareEarnInfo? _info;
  int _page = 0;
  final _ctl = PageController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HomeRewardsPager old) {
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
    _load();          // counters may have changed while the screen was open
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (info == null || !info.enabled) return widget.rewardsCard;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        height: 176,
        child: PageView(
          controller: _ctl,
          onPageChanged: (p) => setState(() => _page = p),
          children: [
            Align(alignment: Alignment.topCenter, child: widget.rewardsCard),
            Align(alignment: Alignment.topCenter, child: ShareEarnCard(info: info, onTap: _open)),
          ],
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (int i = 0; i < 2; i++)
          Container(
            width: i == _page ? 18 : 6,
            height: 6,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
                color: i == _page ? OffroColors.primary : OffroColors.mint, borderRadius: BorderRadius.circular(3)),
          ),
      ]),
    ]);
  }
}

class ShareEarnCard extends StatelessWidget {
  final ShareEarnInfo info;
  final VoidCallback onTap;
  const ShareEarnCard({super.key, required this.info, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 36, OffroSpacing.gutter, 0),
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Container(
            color: OffroColors.mint,
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .60), borderRadius: OffroRadii.pillRadius),
                    child: Text(ShareEarnStrings.badge,
                        style: OffroText.eyebrow.copyWith(
                            fontSize: 10, letterSpacing: 1.2, fontWeight: FontWeight.w600, color: OffroColors.primary)),
                  ),
                  const SizedBox(height: 12),
                  Text(info.title.isEmpty ? ShareEarnStrings.badge : info.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: OffroText.titleSm),
                  const SizedBox(height: 4),
                  if (info.limitReached)
                    Text(ShareEarnStrings.limitReached,
                        style: OffroText.caption.copyWith(fontWeight: FontWeight.w600, color: OffroColors.primary))
                  else
                    Text('${ShareEarnStrings.shared} ${info.shared}  ·  ${ShareEarnStrings.registered} ${info.registered}',
                        style: OffroText.caption.copyWith(fontWeight: FontWeight.w400, color: OffroColors.secondarySolid)),
                ]),
              ),
              const SizedBox(width: 12),
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: OffroColors.primary, shape: BoxShape.circle),
                child: const OffroIcon(OffroIcons.share, size: 20, color: Colors.white),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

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
  String? _pendingShareId;          // reused if the same share action is retried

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
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
      final res = await SharePlus.instance.share(ShareParams(text: _info.shareText, sharePositionOrigin: origin));
      if (res.status != ShareResultStatus.dismissed) {
        // A share is only counted after the system share sheet reports it was not dismissed. The backend decides what it means.
        _pendingShareId ??= ShareEarnService.newShareId();
        final updated = await ShareEarnService.recordShare(widget.token, _pendingShareId!);
        if (updated != null) {
          _pendingShareId = null;
          if (mounted) setState(() => _info = updated);
        }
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

  @override
  Widget build(BuildContext context) {
    final i = _info;
    final img = i.imageUrl(kBaseUrl);
    return Scaffold(
      backgroundColor: OffroColors.background,
      appBar: AppBar(
          title: Text(i.title.isEmpty ? ShareEarnStrings.badge : i.title),
          backgroundColor: OffroColors.primary,
          foregroundColor: Colors.white),
      body: ListView(padding: const EdgeInsets.all(OffroSpacing.gutter), children: [
        if (img.isNotEmpty)
          ClipRRect(borderRadius: BorderRadius.circular(20), child: Image.network(img, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())),
        if (i.description.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(i.description, style: OffroText.body),
        ],
        const SizedBox(height: 16),
        Text('${i.points} ${ShareEarnStrings.pointsPerReferral}',
            style: OffroText.cardTitle.copyWith(color: OffroColors.primary)),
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
            icon: const Icon(Icons.share),
            label: Text(i.limitReached ? ShareEarnStrings.limitReached : ShareEarnStrings.shareButton),
            style: ElevatedButton.styleFrom(backgroundColor: OffroColors.primary, foregroundColor: Colors.white),
          ),
        ),
        const SizedBox(height: 12),
        if (i.referralCode.isNotEmpty)
          Center(child: Text('${ShareEarnStrings.yourCode}: ${i.referralCode}', style: OffroText.caption)),
        const SizedBox(height: 24),
        Text(ShareEarnStrings.howItWorksTitle, style: OffroText.cardTitle),
        const SizedBox(height: 6),
        Text(ShareEarnStrings.howItWorks, style: OffroText.body),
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
