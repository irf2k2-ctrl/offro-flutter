// OffrO UI corrections (staging): location pop-up, hidden video option, compact checkout, collapsible rows.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/widgets/collapsible_row.dart';

String src(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('CollapsibleRow', () {
    testWidgets('collapsed by default, tap expands and collapses, content stays in the tree only when open', (t) async {
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(body: CollapsibleRow(title: 'UPI', subtitle: 'Renew', child: Text('INSIDE')))));
      expect(find.text('UPI'), findsOneWidget);
      expect(find.text('Renew'), findsOneWidget);
      expect(find.text('INSIDE'), findsNothing);
      await t.tap(find.byKey(const ValueKey('collapsible_header')));
      await t.pumpAndSettle();
      expect(find.text('INSIDE'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('collapsible_header')));
      await t.pumpAndSettle();
      expect(find.text('INSIDE'), findsNothing);
    });
    testWidgets('active shows a tick', (t) async {
      await t.pumpWidget(const MaterialApp(
          home: Scaffold(body: CollapsibleRow(title: 'A', subtitle: 'b', active: true, child: SizedBox()))));
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    });
  });

  group('Add Store: current location pop-up (source checks)', () {
    final s = src('lib/screens/merchant/merchant_screens.dart');
    test('services off opens a pop-up with Open Location Settings and Cancel, never the red inline text', () {
      expect(s, contains('Future<void> _askOpenLocationSettings({required bool appSettings})'));
      expect(s, contains('l.bizLocOffOpenSettings'));
      expect(s, contains('l.commonCancel'));
      expect(s.contains('_locMsg = context.l10n.bizDeviceLocationIsTurnedOff'), isFalse);
      expect(s, contains('LocationService.openDeviceLocationSettings()'));
    });
    test('settings open only after the merchant confirms', () {
      final body = s.substring(s.indexOf('Future<void> _askOpenLocationSettings'), s.indexOf('Future<void> _captureGpsLocation'));
      expect(body, contains('if (open == true)'));
    });
    test('permanently denied guides to app settings; the normal denied message stays; Pick on map unchanged', () {
      expect(s, contains('LocationAccess.permissionDeniedForever'));
      expect(s, contains('context.l10n.bizLocationPermissionNeeded'));
      expect(s, contains('StoreLocationPickerPage'));
    });
  });

  group('Add Banner: video option hidden, video code kept', () {
    final s = src('lib/screens/merchant/merchant_screens.dart');
    test('chooser is behind a false flag', () {
      expect(s, contains('static const bool _kShowVideoOption = false;'));
      expect(s, contains('if (_kShowVideoOption) Row(children:['));
    });
    test('video upload, validation and playback are still there', () {
      for (final w in ['_pickVideo()', '_uploadVideoIfNeeded()', '_kVideoMaxBytes', '_kVideoMaxDuration', '_BannerThumbVideo', '"media_type": _mediaType']) {
        expect(s.contains(w), isTrue, reason: w);
      }
    });
  });

  group('Subscribe Store: compact checkout (source checks)', () {
    final s = src('lib/screens/merchant/merchant_screens.dart');
    final page = s.substring(s.indexOf('class _SubscribeState'));
    test('plan cards scroll horizontally and keep price, GST, total and selection', () {
      expect(page, contains("ValueKey('plan_cards')"));
      expect(page, contains('scrollDirection:Axis.horizontal'));
      expect(page, contains('context.l10n.bizPricePlusGst('));
      expect(page, contains("CountryMoney.from(p).raw(p['total'])"));
      expect(page, contains('_selectedPlan=p["id"];_selectedPlanData=Map.from(p);}); _loadPoints();'));
    });
    test('AutoPay and discount code are collapsible rows with their original content and logic', () {
      expect(page, contains("ValueKey('autopay_row')"));
      expect(page, contains("ValueKey('discount_row')"));
      expect(page, contains("ValueKey('autopay_switch')"));
      expect(page, contains('_validateDiscount'));
      expect(page, contains('bizDiscountCodeHint'));
    });
    test('Pay by Points pills show live Available / Required', () {
      final panel = src('lib/core/pay_by_points/pay_by_points_panel.dart');
      expect(panel, contains('payByPointsPillValue'));
      expect(panel, contains('payByPointsAvailableLabel'));
      expect(panel, contains('payByPointsRequiredLabel'));
      expect(panel, contains('option.shortfall > 0'));
    });
  });
}
