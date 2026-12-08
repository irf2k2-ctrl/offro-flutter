// Store location picker - the screen. The Google map itself is replaced by a stand-in (a platform view cannot run in a widget test); the
// stand-in receives exactly the configuration the real map gets, so taps / marker drags / "map ready" are driven through the same callbacks.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offro_user/core/services/store_location_picker_logic.dart';
import 'package:offro_user/l10n/gen/app_localizations.dart';
import 'package:offro_user/screens/merchant/store_location_picker_page.dart';

class _Backend implements StoreLocationBackend {
  List<PlacePrediction> predictions = const [
    PlacePrediction(placeId: 'ChIJabcdefghij', text: 'Sunrise Bakery, MG Road', main: 'Sunrise Bakery', secondary: 'MG Road, Bengaluru'),
  ];
  Object? searchError;
  Object? reverseError;
  Object? positionError;
  String country = 'IN';
  Completer<PickedStoreLocation>? reverseGate; // holds the address lookup open so the "finding address" state can be seen
  final List<String> queries = [];

  @override
  Future<List<PlacePrediction>> autocomplete(String query, {required String session, GeoPoint? near}) async {
    queries.add(query);
    if (searchError != null) throw searchError!;
    return predictions;
  }

  @override
  Future<PickedStoreLocation> placeDetails(String placeId, {required String session}) async => const PickedStoreLocation(
        lat: 12.9716, lng: 77.5946, address: '12 MG Road, Bengaluru 560001', city: 'Bengaluru', state: 'Karnataka', country: 'IN', postalCode: '560001');

  @override
  Future<PickedStoreLocation> reverseGeocode(GeoPoint p) async {
    if (reverseGate != null) return reverseGate!.future;
    if (reverseError != null) throw reverseError!;
    return PickedStoreLocation(lat: p.lat, lng: p.lng, address: 'Near ${p.lat.toStringAsFixed(2)}', city: 'Bengaluru', state: 'Karnataka', country: country);
  }

  @override
  Future<GeoPoint> currentPosition() async {
    if (positionError != null) throw positionError!;
    return const GeoPoint(12.9, 77.5);
  }
}

class _Harness {
  late StoreMapConfig cfg;
  int mapBuilds = 0;
  PickedStoreLocation? result;
  bool popped = false;

  Future<void> open(WidgetTester t, _Backend be,
      {String? iso = 'IN', GeoPoint? initial, String initialAddress = '', Locale? locale}) async {
    await t.pumpWidget(MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const Key('open'),
              onPressed: () async {
                result = await Navigator.of(context).push<PickedStoreLocation>(MaterialPageRoute(
                  builder: (_) => StoreLocationPickerPage(
                    backend: be,
                    accountIso: iso,
                    accountCountryName: 'India',
                    initial: initial,
                    initialAddress: initialAddress,
                    mapBuilder: (ctx, c) {
                      cfg = c;
                      mapBuilds++;
                      return Container(key: const Key('fake-map'), color: Colors.green.shade100);
                    },
                  ),
                ));
                popped = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
  }
}

Future<void> typeQuery(WidgetTester t, String q) async {
  await t.enterText(find.byKey(const Key('picker-search')), q);
  await t.pump(const Duration(milliseconds: 400)); // debounce
  await t.pump();
}

Future<void> closeAll(WidgetTester t) async {
  await t.pumpWidget(const SizedBox()); // dispose the page so its timers are cancelled
}

ElevatedButton confirmButton(WidgetTester t) => t.widget<ElevatedButton>(find.byKey(const Key('picker-confirm')));

void main() {
  group('map loading', () {
    testWidgets('the map is shown, starts on the account country, and nothing can be confirmed yet', (t) async {
      final h = _Harness();
      await h.open(t, _Backend());
      expect(find.byKey(const Key('fake-map')), findsOneWidget);
      expect(h.cfg.marker, isNull);
      expect(h.cfg.initialTarget, defaultMapView('IN').center);
      expect(find.text('Store location'), findsOneWidget);
      expect(find.byKey(const Key('picker-hint')), findsOneWidget);
      expect(find.text('Choose a spot on the map first'), findsOneWidget);
      expect(confirmButton(t).onPressed, isNull);
      await closeAll(t);
    });

    testWidgets('a map that never reports ready shows the load-failed message; search stays usable; it clears when the map arrives', (t) async {
      final h = _Harness();
      await h.open(t, _Backend());
      expect(find.byKey(const Key('picker-map-error')), findsNothing);
      await t.pump(const Duration(seconds: 13));
      expect(find.byKey(const Key('picker-map-error')), findsOneWidget);
      expect(find.byKey(const Key('picker-search')), findsOneWidget);
      h.cfg.onMapCreated();
      await t.pump();
      expect(find.byKey(const Key('picker-map-error')), findsNothing);
      await closeAll(t);
    });

    testWidgets('a map that is ready in time never shows the error', (t) async {
      final h = _Harness();
      await h.open(t, _Backend());
      h.cfg.onMapCreated();
      await t.pump(const Duration(seconds: 13));
      expect(find.byKey(const Key('picker-map-error')), findsNothing);
      await closeAll(t);
    });

    testWidgets('the default map views: India, Saudi Arabia, unknown', (t) async {
      expect(defaultMapView('IN').center.lat, closeTo(20.59, .01));
      expect(defaultMapView('sa').center.lat, closeTo(23.88, .01));
      expect(defaultMapView(null).center, defaultMapView('IN').center);
      expect(defaultMapView('ZZ').zoom, lessThan(3));
    });
  });

  group('search', () {
    testWidgets('typing shows suggestions; choosing one puts the marker there, fills the address and moves the camera', (t) async {
      final h = _Harness();
      final be = _Backend();
      await h.open(t, be);
      await typeQuery(t, 'Sunrise');
      expect(be.queries, ['Sunrise']);
      expect(find.text('Sunrise Bakery'), findsOneWidget);
      expect(find.text('MG Road, Bengaluru'), findsOneWidget);
      await t.tap(find.byKey(const Key('picker-result-0')));
      await t.pumpAndSettle();
      expect(h.cfg.marker, const GeoPoint(12.9716, 77.5946));
      expect(h.cfg.cameraTarget, const GeoPoint(12.9716, 77.5946));
      expect(h.cfg.cameraSeq, 1);
      expect(find.text('12 MG Road, Bengaluru 560001'), findsOneWidget);
      expect(find.text('Postal code: 560001'), findsOneWidget);
      expect(find.byKey(const Key('picker-results')), findsNothing);
      expect(confirmButton(t).onPressed, isNotNull);
      await closeAll(t);
    });

    testWidgets('rapid typing is debounced into one request', (t) async {
      final h = _Harness();
      final be = _Backend();
      await h.open(t, be);
      for (final q in ['Su', 'Sun', 'Sunr']) {
        await t.enterText(find.byKey(const Key('picker-search')), q);
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
      expect(be.queries, ['Sunr']);
      await closeAll(t);
    });

    testWidgets('no results and a failed search are both explained', (t) async {
      final h = _Harness();
      final be = _Backend()..predictions = const [];
      await h.open(t, be);
      await typeQuery(t, 'zzzzzz');
      expect(find.byKey(const Key('picker-no-results')), findsOneWidget);
      be.searchError = Exception('offline');
      await typeQuery(t, 'Sunrise');
      expect(find.byKey(const Key('picker-search-error')), findsOneWidget);
      // the merchant can still tap the map
      h.cfg.onTap(const GeoPoint(12.95, 77.6));
      await t.pump();
      expect(confirmButton(t).onPressed, isNotNull);
      await closeAll(t);
    });

    testWidgets('clearing the search removes the suggestions', (t) async {
      final h = _Harness();
      await h.open(t, _Backend());
      await typeQuery(t, 'Sunrise');
      expect(find.byKey(const Key('picker-results')), findsOneWidget);
      await t.tap(find.byKey(const Key('picker-search-clear')));
      await t.pump();
      expect(find.byKey(const Key('picker-results')), findsNothing);
      await closeAll(t);
    });
  });

  group('selecting and moving the marker', () {
    testWidgets('tapping the map places the marker, finds the address and confirm returns the exact spot', (t) async {
      final h = _Harness();
      final be = _Backend()..reverseGate = Completer<PickedStoreLocation>();
      await h.open(t, be);
      h.cfg.onTap(const GeoPoint(12.95, 77.6));
      await t.pump();
      expect(find.byKey(const Key('picker-finding')), findsOneWidget);
      expect(confirmButton(t).onPressed, isNull, reason: 'not while the address is being looked up');
      be.reverseGate!.complete(const PickedStoreLocation(lat: 12.95, lng: 77.6, address: 'Near 12.95', city: 'Bengaluru', state: 'Karnataka', country: 'IN'));
      be.reverseGate = null;
      await t.pumpAndSettle();
      expect(h.cfg.marker, const GeoPoint(12.95, 77.6));
      expect(find.text('Near 12.95'), findsOneWidget);
      expect(find.byKey(const Key('picker-coords')), findsOneWidget);
      await t.tap(find.byKey(const Key('picker-confirm')));
      await t.pumpAndSettle();
      expect(h.popped, isTrue);
      expect(h.result!.lat, 12.95);
      expect(h.result!.lng, 77.6);
      expect(h.result!.city, 'Bengaluru');
      await closeAll(t);
    });

    testWidgets('dragging the pin moves it and refreshes the address before confirming', (t) async {
      final h = _Harness();
      await h.open(t, _Backend());
      h.cfg.onTap(const GeoPoint(12.95, 77.6));
      await t.pumpAndSettle();
      h.cfg.onMarkerDragged(const GeoPoint(13.01, 77.7));
      await t.pumpAndSettle();
      expect(h.cfg.marker, const GeoPoint(13.01, 77.7));
      expect(find.text('Near 13.01'), findsOneWidget);
      await t.tap(find.byKey(const Key('picker-confirm')));
      await t.pumpAndSettle();
      expect(h.result!.lat, 13.01);
      expect(h.result!.lng, 77.7);
      await closeAll(t);
    });

    testWidgets('closing without confirming returns nothing', (t) async {
      final h = _Harness();
      await h.open(t, _Backend());
      h.cfg.onTap(const GeoPoint(12.95, 77.6));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await t.pumpAndSettle();
      expect(h.popped, isTrue);
      expect(h.result, isNull);
      await closeAll(t);
    });

    testWidgets('when the address cannot be read the merchant is told, and can still confirm the coordinates', (t) async {
      final h = _Harness();
      await h.open(t, _Backend()..reverseError = Exception('Google error'));
      h.cfg.onTap(const GeoPoint(12.95, 77.6));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('picker-address-error')), findsOneWidget);
      expect(confirmButton(t).onPressed, isNotNull);
      await t.tap(find.byKey(const Key('picker-confirm')));
      await t.pumpAndSettle();
      expect(h.result!.lat, 12.95);
      expect(h.result!.hasAddress, isFalse);
      await closeAll(t);
    });

    testWidgets('a spot in another country is explained and cannot be confirmed', (t) async {
      final h = _Harness();
      await h.open(t, _Backend()..country = 'SA', iso: 'IN');
      h.cfg.onTap(const GeoPoint(24.7, 46.7));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('picker-foreign')), findsOneWidget);
      expect(find.textContaining('India'), findsWidgets);
      expect(confirmButton(t).onPressed, isNull);
      await closeAll(t);
    });
  });

  group('current location', () {
    testWidgets('moves the marker to the device position and resolves the address', (t) async {
      final h = _Harness();
      await h.open(t, _Backend());
      await t.tap(find.byKey(const Key('picker-my-location')));
      await t.pumpAndSettle();
      expect(h.cfg.marker, const GeoPoint(12.9, 77.5));
      expect(h.cfg.cameraTarget, const GeoPoint(12.9, 77.5));
      expect(find.byKey(const Key('picker-notice')), findsNothing);
      await closeAll(t);
    });

    testWidgets('permission denied: a clear message, and the merchant can still pick on the map', (t) async {
      final h = _Harness();
      await h.open(t, _Backend()..positionError = const PickerLocationException(PickerLocationFailure.permissionDenied));
      await t.tap(find.byKey(const Key('picker-my-location')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('picker-notice')), findsOneWidget);
      expect(find.byKey(const Key('picker-open-settings')), findsNothing);
      h.cfg.onTap(const GeoPoint(12.95, 77.6));
      await t.pumpAndSettle();
      expect(confirmButton(t).onPressed, isNotNull);
      await closeAll(t);
    });

    testWidgets('permission denied for good offers the settings shortcut', (t) async {
      final h = _Harness();
      await h.open(t, _Backend()..positionError = const PickerLocationException(PickerLocationFailure.permissionDeniedForever));
      await t.tap(find.byKey(const Key('picker-my-location')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('picker-open-settings')), findsOneWidget);
      await closeAll(t);
    });

    testWidgets('location services off, and a GPS failure, each show their own message', (t) async {
      final h = _Harness();
      final be = _Backend()..positionError = const PickerLocationException(PickerLocationFailure.serviceDisabled);
      await h.open(t, be);
      await t.tap(find.byKey(const Key('picker-my-location')));
      await t.pumpAndSettle();
      expect(find.textContaining('Device location is turned off'), findsOneWidget);
      be.positionError = const PickerLocationException(PickerLocationFailure.failed);
      await t.tap(find.byKey(const Key('picker-my-location')));
      await t.pumpAndSettle();
      expect(find.textContaining('Could not get your location'), findsOneWidget);
      await closeAll(t);
    });
  });

  group('editing a saved store', () {
    testWidgets('opens on the saved spot with the saved address; confirming without a change returns nothing (nothing is overwritten)', (t) async {
      final h = _Harness();
      await h.open(t, _Backend(), initial: const GeoPoint(12.9716, 77.5946), initialAddress: 'Saved address, Bengaluru');
      expect(h.cfg.marker, const GeoPoint(12.9716, 77.5946));
      expect(h.cfg.initialTarget, const GeoPoint(12.9716, 77.5946));
      expect(find.text('Saved address, Bengaluru'), findsOneWidget);
      expect(confirmButton(t).onPressed, isNotNull);
      await t.tap(find.byKey(const Key('picker-confirm')));
      await t.pumpAndSettle();
      expect(h.popped, isTrue);
      expect(h.result, isNull);
      await closeAll(t);
    });

    testWidgets('moving the pin on a saved store returns the new location', (t) async {
      final h = _Harness();
      await h.open(t, _Backend(), initial: const GeoPoint(12.9716, 77.5946), initialAddress: 'Saved address');
      h.cfg.onMarkerDragged(const GeoPoint(12.98, 77.60));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('picker-confirm')));
      await t.pumpAndSettle();
      expect(h.result!.lat, 12.98);
      expect(h.result!.lng, 77.60);
      await closeAll(t);
    });
  });

  group('Arabic', () {
    testWidgets('the picker is translated and laid out right-to-left', (t) async {
      final h = _Harness();
      await h.open(t, _Backend(), locale: const Locale('ar'));
      expect(find.text('موقع المتجر'), findsOneWidget);
      expect(find.text('اختر موقعًا على الخريطة أولًا'), findsOneWidget);
      expect(Directionality.of(t.element(find.byKey(const Key('picker-search')))), TextDirection.rtl);
      await closeAll(t);
    });
  });
}
