// lib/screens/wallet/wallet_page.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/constants/app_constants.dart';
import '../../core/pricing/reward_money.dart';
import '../../core/services/api_service.dart';
import '../../core/services/error_mapper.dart';
import '../../core/services/prefs_service.dart';
import '../../core/services/rewards_state.dart';
import '../../core/pay_by_points/pay_by_points_logic.dart';
import '../../core/services/share_earn_service.dart';
import '../../core/services/voucher_filter.dart';
import '../share_earn/share_earn_screens.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/design/design.dart';
import '../../core/l10n/l10n.dart';

class WalletPage extends StatefulWidget {
  final String token;
  // true when shown as the Rewards tab inside Home (no own Scaffold / back
  // button, the floating bottom nav stays visible).
  final bool embedded;
  const WalletPage({super.key, required this.token, this.embedded = false});
  @override State<WalletPage> createState() => _WalletState();
}

class _WalletState extends State<WalletPage> {
  // The redemption rule (points needed, voucher value, currency, partner names) comes from the server for the account's country
  // (Pricing & Plans -> Reward Redemption Points). Nothing about it is hard-coded here: India's 200 points = ₹20 is simply what the
  // server returns for India, and a country with no reward settings returns "not redeemable".
  RewardConfig _reward = RewardConfig.unknown;
  int get _redeemAt => _reward.voucherPoints ?? 0;
  String get _lang => Localizations.localeOf(context).languageCode;

  int vp = 0, pp = 0;
  bool loading = true;
  List _history = [];
  List _vouchers = [];

  @override void initState() {
    super.initState();
    _load();
    RewardsState.instance.revision.addListener(_load); // a scan credited points while this tab stays alive
  }

  @override void dispose() {
    RewardsState.instance.revision.removeListener(_load);
    super.dispose();
  }

  int _loadGen = 0;   // only the newest _load() may change the list (overlapping refreshes must not merge the same rows twice)

  Future<void> _load() async {
    final gen = ++_loadGen;
    bool stale() => gen != _loadGen || !mounted;
    try {
      final d = await Api.getWallet(widget.token);
      if (mounted) setState(() { vp = d["visit_points"] ?? 0; pp = d["pool_points"] ?? 0; _reward = RewardConfig.fromWallet(d); loading = false; });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
    // Vouchers genuinely requested/allocated for this customer (empty list = empty state).
    try {
      final v = await Api.walletVouchers(widget.token);
      if (mounted) setState(() => _vouchers = allocatedVouchersOnly(v));
    } catch (_) {}
    // Recent activity = the user's real scan history (same call as Scan History).
    try {
      final h = await Api.getRedemptions(widget.token);
      if (stale()) return;
      setState(() => _history = h);
    } catch (e) {
      debugPrint('[OffrO] rewards activity load error: $e');
    }
    // Share & Earn credits are added to the SAME list (additive: scan history and /user/redemptions are unchanged). Any failure
    // leaves the list exactly as it was.
    try {
      final se = await ShareEarnService.fetch(widget.token);
      if (stale()) return;
      if (se != null && se.recent.isNotEmpty) {
        setState(() => _history = mergeShareEarnActivity(_history, se.recent, title: context.l10n.shareEarnActivityTitle));
      }
    } catch (e) {
      debugPrint('[OffrO] share & earn activity load error: $e');
    }
    // Store subscriptions paid with Reward Points (and their reversals) come from the same Rewards ledger; failure leaves the list as it was.
    try {
      final ledger = await Api.walletHistory(widget.token);
      if (stale()) return;
      if (ledger.isNotEmpty) {
        setState(() => _history = mergePointsActivity(_history, ledger,
            spendTitle: context.l10n.payByPointsActivityTitle, reversalTitle: context.l10n.payByPointsReversalTitle));
      }
    } catch (e) {
      debugPrint('[OffrO] points activity load error: $e');
    }
  }

  Future<void> _withdraw() async {
    // NOTE: function kept named _withdraw() internally and still calls Api.withdraw()
    // (same backend endpoint) — this is purely a UI/wording change for Google Play
    // policy compliance. No business logic, API, or DB fields were changed.
    if (!_reward.redeemable) return;
    try {
      final r = await Api.withdraw(widget.token, _redeemAt);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r["message"] ?? context.l10n.walletDone)));
      _load();
    } catch (e) {
      debugPrint('[OffrO] wallet withdraw error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(e, l10n: context.l10n))));
    }
  }

  static String _fmt(int n) =>
      n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');

  static String _dateLabel(BuildContext ctx, String raw) {
    try {
      final dt = DateTime.parse(raw);
      final months = localizedMonthsShort(ctx);
      return "${dt.day} ${months[dt.month - 1]} ${dt.year}";
    } catch (_) {
      return raw;
    }
  }

  Widget _balanceCard(int total) {
    final redeemable = _reward.redeemable;
    final canRedeem = redeemable && total >= _redeemAt;
    final toGo = redeemable ? (_redeemAt - total).clamp(0, _redeemAt) : 0;
    final progress = redeemable ? (total / _redeemAt).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 24, OffroSpacing.gutter, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(OffroRadii.hero),
        child: Container(
          color: OffroColors.primary,
          padding: const EdgeInsets.all(24),
          child: Stack(clipBehavior: Clip.hardEdge, children: [
            PositionedDirectional(
              end: -80, top: -88,
              child: Container(
                width: 208, height: 208,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withValues(alpha: .05), width: 42),
                ),
              ),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                buildImageLogo(height: 32, white: true),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .10),
                    borderRadius: OffroRadii.pillRadius,
                  ),
                  child: Text(context.l10n.walletBadge,
                    style: OffroText.eyebrow.copyWith(fontSize: 10, letterSpacing: 1.6, fontWeight: FontWeight.w500, color: Colors.white.withValues(alpha: .70))),
                ),
              ]),
              const SizedBox(height: 44),
              Text(context.l10n.walletBalance,
                style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w400, color: Colors.white.withValues(alpha: .50))),
              const SizedBox(height: 4),
              Text.rich(TextSpan(children: [
                TextSpan(text: _fmt(total),
                  style: OffroText.display.copyWith(fontSize: 43, letterSpacing: -2.6, height: 1.1, color: Colors.white)),
                TextSpan(text: "  ${context.l10n.walletPointsWord}",
                  style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w400, color: Colors.white.withValues(alpha: .45))),
              ])),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: canRedeem ? _withdraw : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: canRedeem ? .20 : .12),
                    borderRadius: OffroRadii.pillRadius,
                  ),
                  child: Text(context.l10n.walletRedeem,
                    style: OffroText.caption.copyWith(fontSize: 10.5, fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: canRedeem ? 1 : .55))),
                ),
              ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Stack(children: [
                  Container(height: 6, color: Colors.white.withValues(alpha: .10)),
                  FractionallySizedBox(
                    widthFactor: progress,
                    child: Container(height: 6, color: OffroColors.mint),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                if (redeemable) ...[
                  Text(context.l10n.walletVoucherRate('$_redeemAt', _reward.amountLabel(_lang) ?? ''),
                    style: OffroText.caption.copyWith(fontSize: 10, fontWeight: FontWeight.w400, color: Colors.white.withValues(alpha: .45))),
                  Text(canRedeem ? context.l10n.walletReadyToRedeem : context.l10n.walletToGo('$toGo'),
                    style: OffroText.caption.copyWith(fontSize: 10, fontWeight: FontWeight.w400, color: Colors.white.withValues(alpha: .45))),
                ],
              ]),
              const SizedBox(height: 12),
              // Opens the existing "How rewards work" explanation in a bottom sheet (it used to be a separate section below).
              GestureDetector(
                onTap: _showHowSheet,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.info_outline_rounded, size: 14, color: Colors.white.withValues(alpha: .85)),
                    const SizedBox(width: 6),
                    Text(context.l10n.walletHowTitle,
                      style: OffroText.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: .90),
                        decoration: TextDecoration.underline, decorationColor: Colors.white.withValues(alpha: .60))),
                  ]),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  /// Vouchers Admin has actually ALLOCATED (fulfilled) to THIS customer, with the provider and code. A pending request is not a voucher
  /// and a placeholder is never shown; with none, a clean empty state.
  Widget _vouchersSection() {
    Widget shell(Widget child) => Padding(
      padding: OffroSpacing.gutterH,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: OffroColors.surface, borderRadius: BorderRadius.circular(24)),
        child: child,
      ),
    );
    if (_vouchers.isEmpty) {
      return shell(Row(children: [
        const OffroIcon(OffroIcons.gift, size: 22, color: OffroColors.primary),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.l10n.walletVouchersEmptyTitle, style: OffroText.cardTitle.copyWith(fontSize: 14)),
          const SizedBox(height: 2),
          Text(context.l10n.walletVouchersEmptyNote,
            style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w400, color: OffroColors.textMuted)),
        ])),
      ]));
    }
    return Column(children: [
      for (final v in _vouchers)
        if (v is Map)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: OffroSpacing.gutterH,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: OffroColors.beige, borderRadius: BorderRadius.circular(24)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const OffroIcon(OffroIcons.gift, size: 20, color: OffroColors.primary),
                    const Spacer(),
                    Text(context.l10n.walletVoucherAllocated,
                      style: OffroText.caption.copyWith(fontSize: 11, fontWeight: FontWeight.w600, color: OffroColors.primary)),
                  ]),
                  const SizedBox(height: 20),
                  Text('${v['currency_symbol'] ?? ''}${v['voucher_value'] ?? ''}',
                    style: OffroText.headline.copyWith(fontSize: 30, letterSpacing: -1.8)),
                  if ('${v['voucher_type'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text('${v['voucher_type']}', style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w400, color: OffroColors.textMuted)),
                  ],
                  if ('${v['voucher_code'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('${context.l10n.walletVoucherCode}: ${v['voucher_code']}',
                      style: OffroText.caption.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: OffroColors.text)),
                  ],
                ]),
              ),
            ),
          ),
    ]);
  }

  void _showHowSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: OffroColors.background,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.only(bottom: 16), child: _howItWorks())),
    );
  }

  Widget _howItWorks() {
    Widget line(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 20, height: 20,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0x8CB8D9C3), shape: BoxShape.circle),
          child: const OffroIcon(OffroIcons.check, size: 11, color: OffroColors.primary),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: OffroText.bodySmall.copyWith(fontSize: 12, color: OffroColors.text))),
      ]),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 20, OffroSpacing.gutter, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        decoration: BoxDecoration(
          color: OffroColors.surface,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.l10n.walletHowTitle, style: OffroText.cardTitle.copyWith(fontSize: 13)),
          const SizedBox(height: 12),
          if (_reward.redeemable) line(context.l10n.walletHowLine1('$_redeemAt', _reward.amountLabel(_lang) ?? '')),
          line(context.l10n.walletHowLine2),
          line(context.l10n.walletHowLine3),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              context.l10n.walletHowDisclaimer,
              style: OffroText.caption.copyWith(fontSize: 10, fontWeight: FontWeight.w400, color: OffroColors.textSubtle)),
          ),
        ]),
      ),
    );
  }

  Widget _activity() {
    final rows = _history.take(5).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(OffroSpacing.gutter, 32, OffroSpacing.gutter, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.l10n.walletRecent, style: OffroText.title.copyWith(fontSize: 20)),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: OffroColors.surface,
            borderRadius: BorderRadius.circular(22),
          ),
          child: rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(context.l10n.walletNoScansHint,
                    style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w400, color: OffroColors.textSubtle)),
                )
              : Column(children: [
                  for (int i = 0; i < rows.length; i++)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        border: i < rows.length - 1
                            ? const Border(bottom: BorderSide(color: Color(0x0D000000)))
                            : null,
                      ),
                      child: Row(children: [
                        Container(
                          width: 36, height: 36,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(color: Color(0x8CB8D9C3), shape: BoxShape.circle),
                          child: const OffroIcon(OffroIcons.star, size: 16, color: OffroColors.primary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(((rows[i] as Map)["store_name"] ?? "").toString(),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: OffroText.cardTitle.copyWith(fontSize: 12)),
                          const SizedBox(height: 2),
                          Text(((rows[i] as Map)["source"] ?? "").toString().startsWith("STORE_SUBSCRIPTION")
                              ? "${(rows[i] as Map)["description"] ?? ""} · ${_dateLabel(context, ((rows[i] as Map)["date"] ?? "").toString())}"
                              : context.l10n.walletEarnedOn(_dateLabel(context, ((rows[i] as Map)["date"] ?? "").toString())),
                            style: OffroText.caption.copyWith(fontSize: 10, fontWeight: FontWeight.w400, color: OffroColors.textFaint)),
                        ])),
                        Text(activityPointsLabel((rows[i] as Map)["points"] ?? 0),
                          style: OffroText.caption.copyWith(fontSize: 12, fontWeight: FontWeight.w600,
                              color: (((rows[i] as Map)["points"] is num) && ((rows[i] as Map)["points"] as num) < 0) ? const Color(0xFFB3261E) : const Color(0xFF4F8068))),
                      ]),
                    ),
                ]),
        ),
      ]),
    );
  }

  @override Widget build(BuildContext ctx) {
    final total = vp;
    final topPad = MediaQuery.of(ctx).padding.top;

    final content = loading
        ? const Center(child: CircularProgressIndicator(color: OffroColors.primary))
        : RefreshIndicator(
            color: OffroColors.primary,
            onRefresh: _load,
            child: ListView(
              padding: EdgeInsets.only(top: widget.embedded ? topPad : 0, bottom: widget.embedded ? 124 : 32),
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              children: [
                OffroScreenHeader(
                  eyebrow: ctx.l10n.walletEyebrow,
                  title: ctx.l10n.walletTitle,
                  description: ctx.l10n.walletDesc,
                  showBack: !widget.embedded,
                ),
                // Share & Earn: a second swipeable card, shown only when the campaign is enabled for this customer.
                RewardsCardPager(token: widget.token, rewardsCard: _balanceCard(total)),
                Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: OffroSectionTitle(
                    eyebrow: ctx.l10n.walletVouchersEyebrow,
                    title: ctx.l10n.walletVouchersTitle,
                    actionLabel: ctx.l10n.walletViewHistory,
                    onAction: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => HistoryPage(token: widget.token))),
                  ),
                ),
                const SizedBox(height: 16),
                _vouchersSection(),
                _activity(),
              ],
            ),
          );

    if (widget.embedded) return content;
    return Scaffold(
      backgroundColor: OffroColors.background,
      body: SafeArea(bottom: false, child: content),
    );
  }
}

// ─────────────────────── HISTORY PAGE ───────────────────────
class HistoryPage extends StatefulWidget {
  final String token; const HistoryPage({super.key,required this.token});
  @override State<HistoryPage> createState()=>_HistoryState();
}
class _HistoryState extends State<HistoryPage>{
  List _h=[]; bool _l=true;
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    // Round 9 FIX: Api.getRedemptions() already swallows its own failures
    // and returns [] (an intentional "silent empty" case, unchanged here),
    // but the await itself was previously unguarded — if the call ever
    // threw for an unrelated reason the whole screen would be stuck
    // loading forever. Guard it so the screen always settles.
    try {
      _h = await Api.getRedemptions(widget.token);
    } catch (e) {
      debugPrint('[OffrO] scan history load error: $e');
      _h = [];
    }
    if(mounted)setState(()=>_l=false);
  }
  @override Widget build(BuildContext ctx)=>Scaffold(
    appBar:AppBar(title:Text(ctx.l10n.scanHistoryTitle),backgroundColor:kPrimary,foregroundColor:Colors.white),backgroundColor:kBg,
    body:_l?const Center(child:CircularProgressIndicator(color:kPrimary)):
    _h.isEmpty?Center(child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[buildLogo(44,kAccent),const SizedBox(height:12),Text(ctx.l10n.scanHistoryEmpty,style:TextStyle(color:OffroColors.textMuted,fontSize:16))])):
    ListView.separated(padding:const EdgeInsets.all(16),itemCount:_h.length,separatorBuilder:(_,__)=>const SizedBox(height:8),
      itemBuilder:(_,i){
        final h=_h[i] as Map;
        final String? storeImg = h["store_image"]?.toString();
        final String dateRaw = h["date"]?.toString() ?? "";
        // Try to format date nicely
        String dateLabel = dateRaw;
        try {
          final dt = DateTime.parse(dateRaw);
          final months=localizedMonthsShort(ctx);
          dateLabel = "${dt.day} ${months[dt.month-1]} ${dt.year}  ${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}";
        } catch(_) {}
        return Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(14),border:Border.all(color:OffroColors.border)),
          child:Row(children:[
            // store image or fallback icon
            ClipRRect(borderRadius:BorderRadius.circular(10),
              child: SizedBox(width:48,height:48,
                child: storeImg!=null && storeImg.startsWith("data:image")
                  ? (() { try { return Image.memory(base64Decode(storeImg.split(",").last),fit:BoxFit.cover,gaplessPlayback:true); } catch(_) { return const SizedBox(); } })()
                  : Container(color:kLight,child:const Icon(Icons.store_rounded,color:kPrimary,size:22)))),
            const SizedBox(width:12),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(h["store_name"]??"",style:const TextStyle(fontWeight:FontWeight.bold,color:OffroColors.text,fontSize:13)),
              const SizedBox(height:3),
              Row(children:[
                const Icon(Icons.calendar_today_rounded,color:OffroColors.textMuted,size:11),const SizedBox(width:4),
                Text(dateLabel,style:const TextStyle(color:OffroColors.textMuted,fontSize:11)),
              ]),
            ])),
            Container(
              padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
              decoration:BoxDecoration(color:kLight,borderRadius:BorderRadius.circular(12)),
              child:Text(ctx.l10n.walletPtsPlus('${h['points']}'),style:const TextStyle(color:kPrimary,fontWeight:FontWeight.bold,fontSize:13)),
            )]));
      },));
}

// ─────────────────────── RAZORPAY WEBVIEW ───────────────────────



// ─────────────────────── GRID STORE CARD (2-per-row, image overlay) ───────────────────────
