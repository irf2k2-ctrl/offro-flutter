// Store location picker (Add / Edit Store): an interactive Google Map, Places search, a draggable pin, "My location" and the address of the
// chosen spot. It only RETURNS a [PickedStoreLocation]; the Add / Edit Store form decides what to do with it (same rules as before).
import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;

import '../../core/constants/app_constants.dart';
import '../../core/design/design.dart' show OffroColors, OffroText;
import '../../core/l10n/l10n.dart';
import '../../core/services/api_service.dart';
import '../../core/services/store_location_picker_logic.dart';

/// What a map widget needs to draw and to report back. The default builder draws a real GoogleMap; tests pass their own.
class StoreMapConfig {
  final GeoPoint initialTarget;
  final double initialZoom;
  final GeoPoint? marker;
  final GeoPoint? cameraTarget;
  final int cameraSeq;
  final void Function(GeoPoint) onTap;
  final void Function(GeoPoint) onMarkerDragged;
  final VoidCallback onMapCreated;
  const StoreMapConfig({
    required this.initialTarget,
    required this.initialZoom,
    required this.marker,
    required this.cameraTarget,
    required this.cameraSeq,
    required this.onTap,
    required this.onMarkerDragged,
    required this.onMapCreated,
  });
}

typedef StoreMapBuilder = Widget Function(BuildContext context, StoreMapConfig config);

/// Where the map starts when the store has no saved spot: the account country's middle, else a world view. Never a permission prompt.
({GeoPoint center, double zoom}) defaultMapView(String? iso) {
  switch ((iso ?? '').trim().toUpperCase()) {
    case 'SA':
      return (center: const GeoPoint(23.8859, 45.0792), zoom: 5.0);
    case 'JO':
      return (center: const GeoPoint(31.2, 36.5), zoom: 6.5);
    case 'AE':
      return (center: const GeoPoint(24.3, 54.3), zoom: 6.5);
    case 'IN':
    case '':
      return (center: const GeoPoint(20.5937, 78.9629), zoom: 4.5);
    default:
      return (center: const GeoPoint(20.0, 20.0), zoom: 2.0);
  }
}

/// The real backend: server-side Places + reverse geocoding (the app holds no Places / Geocoding key) and the device GPS.
class ApiStoreLocationBackend implements StoreLocationBackend {
  final String token;
  final String? accountIso;
  const ApiStoreLocationBackend({required this.token, this.accountIso});

  @override
  Future<List<PlacePrediction>> autocomplete(String query, {required String session, GeoPoint? near}) async {
    final rows = await Api.placesAutocomplete(token, query, session: session, country: accountIso, lat: near?.lat, lng: near?.lng);
    return [for (final r in rows) if (PlacePrediction.fromMap(r) != null) PlacePrediction.fromMap(r)!];
  }

  @override
  Future<PickedStoreLocation> placeDetails(String placeId, {required String session}) async =>
      PickedStoreLocation.fromMap(await Api.placeDetails(token, placeId, session: session));

  @override
  Future<PickedStoreLocation> reverseGeocode(GeoPoint point) async {
    final r = await Api.reverseGeocode(point.lat, point.lng);
    if (r.containsKey('error')) throw Exception('reverse geocoding failed');
    return PickedStoreLocation.fromMap(r, lat: point.lat, lng: point.lng);
  }

  @override
  Future<GeoPoint> currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw const PickerLocationException(PickerLocationFailure.serviceDisabled);
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.deniedForever) throw const PickerLocationException(PickerLocationFailure.permissionDeniedForever);
      if (perm == LocationPermission.denied) throw const PickerLocationException(PickerLocationFailure.permissionDenied);
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high).timeout(const Duration(seconds: 15));
      return GeoPoint(pos.latitude, pos.longitude);
    } on PickerLocationException {
      rethrow;
    } catch (_) {
      throw const PickerLocationException(PickerLocationFailure.failed);
    }
  }
}

class StoreLocationPickerPage extends StatefulWidget {
  final StoreLocationBackend backend;
  final String? accountIso;
  final String accountCountryName;
  final GeoPoint? initial;
  final String initialAddress;
  final StoreMapBuilder? mapBuilder;
  const StoreLocationPickerPage({
    super.key,
    required this.backend,
    this.accountIso,
    this.accountCountryName = '',
    this.initial,
    this.initialAddress = '',
    this.mapBuilder,
  });

  @override
  State<StoreLocationPickerPage> createState() => _StoreLocationPickerPageState();
}

class _StoreLocationPickerPageState extends State<StoreLocationPickerPage> {
  late final StoreLocationPickerController _c;
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  Timer? _mapWatchdog;
  bool _mapReady = false;
  bool _mapSlow = false;

  @override
  void initState() {
    super.initState();
    _c = StoreLocationPickerController(
      backend: widget.backend,
      accountIso: widget.accountIso,
      initial: widget.initial,
      initialAddress: widget.initialAddress,
    )..addListener(_onChanged);
    // A map that never reports ready (offline, bad key) must not look like an empty screen: say so, search still works.
    _mapWatchdog = Timer(const Duration(seconds: 12), () {
      if (mounted && !_mapReady) setState(() => _mapSlow = true);
    });
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _mapWatchdog?.cancel();
    _searchCtrl.dispose();
    _c.removeListener(_onChanged);
    _c.dispose();
    super.dispose();
  }

  void _onSearchChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _c.runSearch(v));
    setState(() {});
  }

  void _confirm() {
    final r = _c.confirm();
    if (r == null) return;
    // An untouched edit returns nothing, so the saved store fields are never overwritten by a picker that did not change anything.
    Navigator.of(context).pop(_c.changed ? r : null);
  }

  String? _noticeText(BuildContext context) {
    final l = context.l10n;
    switch (_c.notice) {
      case LocationNotice.none:
        return null;
      case LocationNotice.permissionDenied:
        return l.bizMapPermissionDenied;
      case LocationNotice.permissionDeniedForever:
        return l.bizMapPermissionDeniedForever;
      case LocationNotice.serviceOff:
        return l.bizMapServiceOff;
      case LocationNotice.failed:
        return l.bizMapCouldNotLocate;
    }
  }

  Widget _map(BuildContext context) {
    final view = defaultMapView(widget.accountIso);
    final start = _c.point ?? view.center;
    final cfg = StoreMapConfig(
      initialTarget: start,
      initialZoom: _c.point != null ? 16 : view.zoom,
      marker: _c.point,
      cameraTarget: _c.cameraTarget,
      cameraSeq: _c.cameraSeq,
      onTap: (p) => _c.setPoint(p),
      onMarkerDragged: (p) => _c.setPoint(p),
      onMapCreated: () {
        if (mounted) setState(() { _mapReady = true; _mapSlow = false; });
      },
    );
    return (widget.mapBuilder ?? _googleMapBuilder)(context, cfg);
  }

  Widget _searchBox(BuildContext context) {
    final l = context.l10n;
    return Material(
      elevation: 3,
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          key: const Key('picker-search'),
          controller: _searchCtrl,
          textInputAction: TextInputAction.search,
          onChanged: _onSearchChanged,
          onSubmitted: (v) => _c.runSearch(v),
          decoration: InputDecoration(
            hintText: l.bizMapSearchHint,
            hintStyle: const TextStyle(fontSize: 13, color: kMerchantMuted),
            prefixIcon: const Icon(Icons.search_rounded, color: kMerchantPrimary),
            suffixIcon: _searchCtrl.text.isEmpty
                ? null
                : IconButton(
                    key: const Key('picker-search-clear'),
                    icon: const Icon(Icons.close_rounded, size: 18, color: kMerchantMuted),
                    onPressed: () {
                      _debounce?.cancel();
                      _searchCtrl.clear();
                      _c.clearSearch();
                      setState(() {});
                    }),
            border: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
        if (_c.search == SearchStatus.loading)
          const LinearProgressIndicator(minHeight: 2, color: kMerchantPrimary, backgroundColor: OffroColors.mint),
        if (_c.search == SearchStatus.results)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: ListView.separated(
              key: const Key('picker-results'),
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: _c.predictions.length,
              separatorBuilder: (_, __) => const Divider(height: 1, color: kMerchantBorder),
              itemBuilder: (_, i) {
                final p = _c.predictions[i];
                return ListTile(
                  key: Key('picker-result-$i'),
                  dense: true,
                  leading: const Icon(Icons.place_outlined, color: kMerchantPrimary, size: 20),
                  title: Text(p.main, maxLines: 1, overflow: TextOverflow.ellipsis, style: OffroText.value.copyWith(fontSize: 13)),
                  subtitle: p.secondary.isEmpty
                      ? null
                      : Text(p.secondary, maxLines: 1, overflow: TextOverflow.ellipsis, style: OffroText.caption),
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    _searchCtrl.text = p.main;
                    _c.selectPrediction(p);
                  },
                );
              },
            ),
          ),
        if (_c.search == SearchStatus.empty)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(l.bizMapNoResults, key: const Key('picker-no-results'), style: OffroText.caption),
          ),
        if (_c.search == SearchStatus.failed)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(l.bizMapSearchFailed, key: const Key('picker-search-error'), style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
          ),
      ]),
    );
  }

  Widget _bottomCard(BuildContext context) {
    final l = context.l10n;
    final notice = _noticeText(context);
    final r = _c.resolved;
    final foreign = _c.foreignCountry;
    String addressLine = '';
    if (r != null) {
      addressLine = r.address.isNotEmpty ? r.address : [r.area, r.city, r.state].where((e) => e.isNotEmpty).join(', ');
    }
    return Material(
      elevation: 8,
      color: Colors.white,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!_c.hasPoint)
              Text(l.bizMapMoveMarkerHint, key: const Key('picker-hint'), style: OffroText.caption.copyWith(color: OffroColors.secondarySolid))
            else ...[
              Row(children: [
                const Icon(Icons.place, color: kMerchantPrimary, size: 18),
                const SizedBox(width: 6),
                Text(l.bizMapSelectedSpot, style: OffroText.caption.copyWith(color: kMerchantPrimary, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 6),
              if (_c.address == AddressStatus.loading)
                Row(children: [
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: kMerchantPrimary)),
                  const SizedBox(width: 8),
                  Text(l.bizMapFindingAddress, key: const Key('picker-finding'), style: OffroText.caption),
                ])
              else if (addressLine.isNotEmpty)
                Text(addressLine, key: const Key('picker-address'), maxLines: 3, overflow: TextOverflow.ellipsis, style: OffroText.value.copyWith(fontSize: 13)),
              if (_c.address == AddressStatus.failed)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(l.bizMapAddressUnavailable, key: const Key('picker-address-error'), style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
                ),
              if (foreign != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(l.bizStoreLocationOtherCountry(widget.accountCountryName),
                      key: const Key('picker-foreign'), style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
                ),
              if (r != null && r.postalCode.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text('${l.bizPostalCode}: ${r.postalCode}', style: OffroText.caption)),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('${_c.point!.lat.toStringAsFixed(6)}, ${_c.point!.lng.toStringAsFixed(6)}',
                    key: const Key('picker-coords'), style: OffroText.caption.copyWith(color: kMerchantMuted)),
              ),
              Text(l.bizMapMoveMarkerHint, style: OffroText.caption.copyWith(color: kMerchantMuted, fontSize: 10)),
            ],
            if (notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(notice, key: const Key('picker-notice'), style: TextStyle(color: Colors.red.shade700, fontSize: 12))),
                  if (_c.notice == LocationNotice.permissionDeniedForever)
                    TextButton(
                      key: const Key('picker-open-settings'),
                      onPressed: () => Geolocator.openAppSettings(),
                      child: Text(l.bizMapOpenSettings),
                    ),
                ]),
              ),
            const SizedBox(height: 10),
            ElevatedButton(
              key: const Key('picker-confirm'),
              onPressed: _c.canConfirm ? _confirm : null,
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: kMerchantPrimary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: kMerchantBorder,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: const StadiumBorder(),
              ),
              child: Text(_c.hasPoint ? l.bizMapConfirmLocation : l.bizMapChooseSpotFirst, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      backgroundColor: kMerchantBg,
      appBar: AppBar(
        title: Text(l.bizPickLocationTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: kMerchantPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Stack(children: [
        Positioned.fill(child: _map(context)),
        if (_mapSlow)
          PositionedDirectional(
            top: 76,
            start: 12,
            end: 12,
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(l.bizMapLoadFailed, key: const Key('picker-map-error'), style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
              ),
            ),
          ),
        PositionedDirectional(top: 10, start: 12, end: 12, child: _searchBox(context)),
        // The My-location button sits in the same column as the card, so it is always just above it whatever the card's height.
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 12, bottom: 10),
                child: _MyLocationButton(label: l.bizMapMyLocation, busy: _c.locating, onPressed: _c.locating ? null : _c.useCurrentLocation),
              ),
            ),
            _bottomCard(context),
          ]),
        ),
      ]),
    );
  }
}

class _MyLocationButton extends StatelessWidget {
  final String label;
  final bool busy;
  final VoidCallback? onPressed;
  const _MyLocationButton({required this.label, required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
        key: const Key('picker-my-location'),
        heroTag: 'picker-my-location',
        onPressed: onPressed,
        backgroundColor: Colors.white,
        foregroundColor: kMerchantPrimary,
        elevation: 3,
        icon: busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: kMerchantPrimary))
            : const Icon(Icons.my_location_rounded, size: 20),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

// ── Real map ─────────────────────────────────────────────────────────────────
Widget _googleMapBuilder(BuildContext context, StoreMapConfig cfg) => _GoogleMapView(cfg: cfg);

class _GoogleMapView extends StatefulWidget {
  final StoreMapConfig cfg;
  const _GoogleMapView({required this.cfg});
  @override
  State<_GoogleMapView> createState() => _GoogleMapViewState();
}

class _GoogleMapViewState extends State<_GoogleMapView> {
  gm.GoogleMapController? _ctl;
  int _seenSeq = 0;

  /// iOS only: whether the app was built with a Google Maps iOS key (see AppDelegate). Without it the native map view must NOT be
  /// created (it terminates the app); the picker then shows its normal "map could not be loaded" message and search still works.
  static const MethodChannel _mapsChannel = MethodChannel('offro/maps');
  bool _mapAllowed = defaultTargetPlatform != TargetPlatform.iOS || kIsWeb;

  @override
  void initState() {
    super.initState();
    if (!_mapAllowed) _checkIosKey();
  }

  Future<void> _checkIosKey() async {
    var ok = false;
    try {
      ok = (await _mapsChannel.invokeMethod<bool>('isConfigured')) ?? false;
    } catch (_) {
      ok = false;
    }
    if (ok && mounted) setState(() => _mapAllowed = true);
  }

  gm.LatLng _ll(GeoPoint p) => gm.LatLng(p.lat, p.lng);

  @override
  void didUpdateWidget(covariant _GoogleMapView old) {
    super.didUpdateWidget(old);
    final t = widget.cfg.cameraTarget;
    if (t != null && widget.cfg.cameraSeq != _seenSeq) {
      _seenSeq = widget.cfg.cameraSeq;
      _ctl?.animateCamera(gm.CameraUpdate.newLatLngZoom(_ll(t), 17));
    }
  }

  @override
  void dispose() {
    _ctl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.cfg;
    _seenSeq = _seenSeq == 0 ? cfg.cameraSeq : _seenSeq;
    if (!_mapAllowed) return const SizedBox.expand();
    return gm.GoogleMap(
      initialCameraPosition: gm.CameraPosition(target: _ll(cfg.initialTarget), zoom: cfg.initialZoom),
      onMapCreated: (c) {
        _ctl = c;
        cfg.onMapCreated();
      },
      onTap: (p) => cfg.onTap(GeoPoint(p.latitude, p.longitude)),
      markers: {
        if (cfg.marker != null)
          gm.Marker(
            markerId: const gm.MarkerId('store'),
            position: _ll(cfg.marker!),
            draggable: true,
            onDragEnd: (p) => cfg.onMarkerDragged(GeoPoint(p.latitude, p.longitude)),
          ),
      },
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      compassEnabled: false,
    );
  }
}
