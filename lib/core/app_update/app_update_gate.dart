// lib/core/app_update/app_update_gate.dart
// Wraps the whole app. Checks the update policy at launch and every time the app returns from the background (this also covers coming back
// from the store). While the installed version is below the minimum, a full-screen "Update Required" page covers everything and cannot be
// dismissed. When the policy is off, unreachable, or the version is supported the child is shown untouched.
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_constants.dart' show kBaseUrl;
import '../design/design.dart';
import '../l10n/l10n.dart';
import 'app_update_logic.dart';

/// Real installed version/build from the platform package info.
Future<InstalledApp?> installedAppFromPackage() async {
  try {
    final i = await PackageInfo.fromPlatform();
    return InstalledApp(i.version, int.tryParse(i.buildNumber) ?? 0);
  } catch (_) {
    return null;
  }
}

String currentPlatformName() => Platform.isIOS ? 'ios' : 'android';

Future<bool> openStoreUrl(String url) async {
  try {
    final u = Uri.tryParse(url);
    if (u == null) return false;
    return await launchUrl(u, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

class AppUpdateGate extends StatefulWidget {
  final Widget child;
  /// Test seams. Defaults use the real package info, the real policy endpoint and the real store launcher.
  final Future<InstalledApp?> Function()? installed;
  final Future<AppUpdatePolicy?> Function()? policy;
  final Future<bool> Function(String url)? openStore;
  const AppUpdateGate({super.key, required this.child, this.installed, this.policy, this.openStore});

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate> with WidgetsBindingObserver {
  AppUpdatePolicy? _required;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_checking) return; // never two requests at once
    _checking = true;
    try {
      final r = await checkForRequiredUpdate(
        installed: widget.installed ?? installedAppFromPackage,
        policy: widget.policy ?? () => AppUpdateService(baseUrl: kBaseUrl).fetch(currentPlatformName()),
      );
      if (mounted) setState(() => _required = r);
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final req = _required;
    return Stack(children: [
      widget.child,
      if (req != null)
        Positioned.fill(
          child: MandatoryUpdateScreen(
            key: const ValueKey('mandatory_update_screen'),
            message: req.message,
            storeUrl: req.storeUrl,
            openStore: widget.openStore ?? openStoreUrl,
          ),
        ),
    ]);
  }
}

class MandatoryUpdateScreen extends StatefulWidget {
  final String message;
  final String storeUrl;
  final Future<bool> Function(String url) openStore;
  const MandatoryUpdateScreen({super.key, required this.message, required this.storeUrl, required this.openStore});

  @override
  State<MandatoryUpdateScreen> createState() => _MandatoryUpdateScreenState();
}

class _MandatoryUpdateScreenState extends State<MandatoryUpdateScreen> {
  bool _failed = false;

  Future<void> _update() async {
    final ok = await widget.openStore(widget.storeUrl);
    if (mounted) setState(() => _failed = !ok);
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.message.trim().isEmpty ? context.l10n.updateRequiredFallbackMessage : widget.message.trim();
    // canPop:false = the system back button / gesture cannot dismiss this page.
    return PopScope(
      canPop: false,
      child: Material(
        color: OffroColors.background,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: const BoxDecoration(color: OffroColors.primary, shape: BoxShape.circle),
                    child: const Icon(Icons.system_update_alt_rounded, color: Colors.white, size: 38),
                  ),
                  const SizedBox(height: 28),
                  Text(context.l10n.updateRequiredTitle, textAlign: TextAlign.center, style: OffroText.headline),
                  const SizedBox(height: 12),
                  Text(msg, key: const ValueKey('update_message'), textAlign: TextAlign.center, style: OffroText.body),
                  const SizedBox(height: 32),
                  OffroButton(
                    key: const ValueKey('update_now_button'),
                    label: context.l10n.updateRequiredButton,
                    onPressed: _update,
                  ),
                  if (_failed) ...[
                    const SizedBox(height: 12),
                    Text(context.l10n.updateStoreOpenFailed,
                        key: const ValueKey('update_store_failed'), textAlign: TextAlign.center, style: OffroText.caption.copyWith(color: OffroColors.error)),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
