import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/notifications/expiry_reminder_route.dart';

void main() {
  group('ExpiryReminderRoute.parse', () {
    test('parses all four targets with item and store ids', () {
      final cases = {
        'subscription': ExpiryTarget.subscription,
        'product': ExpiryTarget.product,
        'banner': ExpiryTarget.banner,
        'deal': ExpiryTarget.deal,
      };
      cases.forEach((name, target) {
        final r = ExpiryReminderRoute.parse('merchant_expiry:$name:i1:s1')!;
        expect(r.target, target);
        expect(r.itemId, 'i1');
        expect(r.storeId, 's1');
      });
    });

    test('missing ids still route to the target', () {
      final r = ExpiryReminderRoute.parse('merchant_expiry:banner')!;
      expect(r.target, ExpiryTarget.banner);
      expect(r.itemId, '');
      expect(r.storeId, '');
    });

    test('unknown or malformed payloads return null', () {
      expect(ExpiryReminderRoute.parse(null), isNull);
      expect(ExpiryReminderRoute.parse(''), isNull);
      expect(ExpiryReminderRoute.parse('promo'), isNull);
      expect(ExpiryReminderRoute.parse('merchant_expiry:'), isNull);
      expect(ExpiryReminderRoute.parse('merchant_expiry:wallet:1:2'), isNull);
    });

    test('matches by type or by screen prefix (local-notification tap)', () {
      expect(ExpiryReminderRoute.matches('', 'expiry_reminder'), isTrue);
      expect(ExpiryReminderRoute.matches('merchant_expiry:deal:1:2', 'promo'),
          isTrue);
      expect(ExpiryReminderRoute.matches('x', 'promo'), isFalse);
    });
  });

  group('ExpiryReminderRouter pending destination', () {
    test('is kept until taken, then forgotten', () {
      ExpiryReminderRouter.clear();
      final r = ExpiryReminderRoute.parse('merchant_expiry:deal:1:2')!;
      ExpiryReminderRouter.setPending(r);
      expect(ExpiryReminderRouter.pending, same(r));
      expect(ExpiryReminderRouter.take(), same(r));
      expect(ExpiryReminderRouter.take(), isNull);
    });

    test('notifies the attached merchant home only while attached', () {
      var calls = 0;
      void consumer() => calls++;
      expect(ExpiryReminderRouter.notifyMerchantHome(), isFalse);
      ExpiryReminderRouter.attach(consumer);
      expect(ExpiryReminderRouter.merchantHomeActive, isTrue);
      expect(ExpiryReminderRouter.notifyMerchantHome(), isTrue);
      expect(calls, 1);
      ExpiryReminderRouter.detach(consumer);
      expect(ExpiryReminderRouter.merchantHomeActive, isFalse);
    });
  });

  group('wiring (source checks)', () {
    String read(String p) => File(p).readAsStringSync();

    test('main.dart routes expiry pushes before the generic fallback', () {
      final s = read('lib/main.dart');
      final fn = s.indexOf('void _handleNotificationNavigation');
      expect(fn, greaterThan(-1));
      expect(s.indexOf('ExpiryReminderRoute.matches', fn),
          lessThan(s.indexOf('const NotificationsPage()', fn)));
      expect(s, contains("goSwitchMode(tok"));
    });

    test('language is sent with the token and re-sent when it changes', () {
      expect(read('lib/core/services/api_service.dart'),
          contains('"language":LocaleController.normalize'));
      expect(read('lib/main.dart'),
          contains('addListener(FcmService.resyncLanguage)'));
    });

    test('MerchantHome opens the pending destination', () {
      final s = read('lib/screens/merchant/merchant_screens.dart');
      expect(s, contains('ExpiryReminderRouter.attach(_consumeExpiry)'));
      expect(s, contains('SubscribePage(token: widget.token, store: store)'));
      expect(s, contains('MerchantBannersPage(token: widget.token)'));
    });
  });
}
