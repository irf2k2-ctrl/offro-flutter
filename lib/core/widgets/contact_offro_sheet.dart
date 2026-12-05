// lib/core/widgets/contact_offro_sheet.dart
//
// Profile > Contact OffrO: a small sheet with up to two WhatsApp options, as mint-green cards with a dark-green border.
//   * "Chat with OffrO Associates" - ONLY when the server finds an associate for the customer's city + country (an empty answer hides it).
//     It opens WhatsApp with that associate's number. No name / role / number is shown.
//   * "Chat with Customer Support" - always shown; runs the existing global WhatsApp flow ([onSupport]) unchanged.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/design.dart' show OffroColors, OffroText;
import '../l10n/l10n.dart';
import '../services/api_service.dart';
import '../services/location_store.dart';

/// Digits for wa.me from whatever the server returned ('' when unusable).
String contactOffroWaDigits(String raw) {
  final d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  return (d.length >= 7 && d.length <= 15) ? d : '';
}

/// The existing global WhatsApp flow ("Chat with Customer Support"): the ONE central number from the dashboard (Social Media).
Future<void> openGlobalSupportWhatsapp() async {
  final s = await Api.getSocialLinks();
  final rawWa = (s["whatsapp"] ?? "").toString();
  if (rawWa.isEmpty) return;
  final digits = rawWa.replaceAll(RegExp(r'[^0-9]'), '');
  final waNum = digits.length >= 10 ? (digits.length == 10 ? "91$digits" : digits) : digits;
  await launchUrl(Uri.parse("https://wa.me/$waNum"), mode: LaunchMode.externalApplication);
}

bool _contactOffroOpening = false;

/// Profile > Contact OffrO for BOTH the Customer and the Merchant profile (one implementation, one behaviour).
/// The associate lookup finishes BEFORE the sheet opens, so the options appear together (never one now and one 1-2 s later).
/// The wait is capped (4 s): on a slow or failed lookup the sheet opens with Customer Support only.
Future<void> openContactOffro(BuildContext context, {LocationMode mode = LocationMode.customer}) async {
  if (_contactOffroOpening) return;
  _contactOffroOpening = true;
  try {
    var loc = await LocationStore.load(mode);
    if ((loc?.city ?? '').isEmpty && mode != LocationMode.customer) loc = await LocationStore.load(LocationMode.customer);
    final country = (loc?.country.isNotEmpty ?? false) ? loc!.country : Api.customerCountry;
    final associate = await Api.getSupportAssociateWhatsapp(city: loc?.city ?? '', country: country)
        .timeout(const Duration(seconds: 4), onTimeout: () => '');
    if (!context.mounted) return;
    await showContactOffroSheet(context, associateWhatsapp: associate, onSupport: openGlobalSupportWhatsapp);
  } finally {
    _contactOffroOpening = false;
  }
}

Future<void> showContactOffroSheet(BuildContext context, {required String associateWhatsapp, required Future<void> Function() onSupport}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => ContactOffroSheet(associateWhatsapp: associateWhatsapp, onSupport: onSupport),
  );
}

class ContactOffroSheet extends StatelessWidget {
  /// Already resolved before the sheet opens ('' = no associate for this city + country).
  final String associateWhatsapp;
  final Future<void> Function() onSupport;
  /// Tests replace the launcher; the app opens WhatsApp externally.
  final Future<void> Function(Uri uri)? debugLaunch;
  const ContactOffroSheet({super.key, required this.associateWhatsapp, required this.onSupport, this.debugLaunch});

  Future<void> _open(String digits) async {
    final uri = Uri.parse('https://wa.me/$digits');
    if (debugLaunch != null) { await debugLaunch!(uri); return; }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = contactOffroWaDigits(associateWhatsapp);
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(l.contactOffroTitle, style: OffroText.cardTitle.copyWith(fontSize: 18)),
          const SizedBox(height: 14),
          if (d.isNotEmpty)                                            // no associate for this city -> the option is not shown
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _OptionCard(key: const ValueKey('contact_associate'), label: l.contactOffroAssociate, onTap: () { Navigator.pop(context); _open(d); }),
            ),
          _OptionCard(key: const ValueKey('contact_support'), label: l.contactOffroSupport, onTap: () { Navigator.pop(context); onSupport(); }),
        ]),
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _OptionCard({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: OffroColors.mint,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: OffroColors.primary, width: 1.2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            const Icon(Icons.chat_rounded, color: Color(0xFF25D366), size: 24),     // WhatsApp green
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: OffroText.cardTitle.copyWith(fontSize: 15, color: OffroColors.primary))),
            const Icon(Icons.chevron_right_rounded, color: OffroColors.primary),
          ]),
        ),
      ),
    );
  }
}
