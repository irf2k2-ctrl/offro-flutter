// lib/screens/payment/payment_success_screen.dart
import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/design/offro_tokens.dart' show OffroColors;
import '../../core/l10n/l10n.dart';

class PaymentSuccessScreen extends StatelessWidget {
  final String storeName;
  final String invoiceNo;
  final VoidCallback onDone;
  /// Optional extra section shown between the info box and the button (null for every existing caller).
  final Widget? extraSection;

  const PaymentSuccessScreen({
    super.key,
    required this.storeName,
    required this.invoiceNo,
    required this.onDone,
    this.extraSection,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OffroColors.background,
      body: SafeArea(
        // Centered exactly as before when it fits; scrolls on small screens / large text instead of overflowing.
        child: Center(
          child: SingleChildScrollView(
           child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // ── Success icon ──────────────────────────────────────
                Container(
                  width: 90, height: 90,
                  decoration: const BoxDecoration(
                    color: OffroColors.statusLive,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_rounded, color: Colors.white, size: 52),
                ),
                const SizedBox(height: 24),

                Text(
                  context.l10n.bizPaymentSuccessful,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: kPrimary,
                  ),
                ),
                const SizedBox(height: 12),

                Text(
                  storeName.isNotEmpty
                      ? context.l10n.bizPurchasePendingNamed(storeName)
                      : context.l10n.bizYourPurchaseIsNowPending,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: OffroColors.textMuted, fontSize: 15),
                ),

                // ── Invoice badge ─────────────────────────────────────
                if (invoiceNo.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(
                      color: kLight.withOpacity(.5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.receipt_long, color: kPrimary, size: 16),
                        const SizedBox(width: 6),
                        Text(
                          context.l10n.bizInvoiceColon(invoiceNo),
                          style: const TextStyle(
                            color: kPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 12),

                // ── Info box ──────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: OffroColors.mint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, size: 16, color: OffroColors.statusLive),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          context.l10n.bizAdminWillReviewAndActivate,
                          style: TextStyle(color: OffroColors.statusLive, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),

                if (extraSection != null) extraSection!,

                const SizedBox(height: 32),

                // ── Button ────────────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: onDone,   // ← calls the callback passed from merchant_screens.dart
                    child: Text(
                      context.l10n.homeBackToHome,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
           ),
          ),
        ),
      ),
    );
  }
}
