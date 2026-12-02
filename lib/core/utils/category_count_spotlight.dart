// lib/core/utils/category_count_spotlight.dart
//
// Decides WHICH Home category briefly shows its store count in place of its icon, and WHEN. Pure Dart + one Timer: no widgets, no
// data. The counts themselves are never held here (the tiles read them from the existing category data), only a tile position.
//
// Behaviour:
//   * start(): nothing for [firstDelay] (5 s), then ONE random tile is "active" for [showFor] (2 s), then none for a random
//     [minGap]..[maxGap] (3-5 s), then another random tile, and so on until stop().
//   * Never two tiles at once. Every tile is eligible whatever its count (0 included). With more than one tile the same tile is not
//     chosen twice in a row; with exactly one tile that tile repeats. When all counts are 0 nothing changes: it keeps going.
//   * One timer at most: start() while running is a no-op, stop() cancels it, so returning to Home never stacks timers.
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

class CategoryCountSpotlight extends ChangeNotifier {
  CategoryCountSpotlight({
    Random? random,
    this.firstDelay = const Duration(seconds: 5),
    this.showFor = const Duration(seconds: 2),
    this.minGap = const Duration(seconds: 3),
    this.maxGap = const Duration(seconds: 5),
  })  : assert(maxGap >= minGap),
        _random = random ?? Random();

  final Duration firstDelay;
  final Duration showFor;
  final Duration minGap;
  final Duration maxGap;
  final Random _random;

  Timer? _timer;
  bool _running = false;
  bool _disposed = false;
  int _tiles = 0;
  int? _active;
  int? _last;

  /// Position of the tile currently showing its count, or null.
  int? get active => (_active != null && _active! < _tiles) ? _active : null;

  bool get isRunning => _running;

  /// True while a timer is pending (for tests: proves there is never more than the one).
  @visibleForTesting
  bool get hasPendingTimer => _timer != null;

  /// How many tiles exist now (set by the grid on every build; no notification, the tiles are being built anyway).
  void setTileCount(int n) => _tiles = n < 0 ? 0 : n;

  void start() {
    if (_running || _disposed) return;
    _running = true;
    _arm(firstDelay);
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
    _last = null;
    if (_active != null) {
      _active = null;
      if (!_disposed) notifyListeners();
    }
  }

  void _arm(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, _show);
  }

  Duration _nextGap() {
    final span = (maxGap - minGap).inMilliseconds;
    return minGap + Duration(milliseconds: span <= 0 ? 0 : _random.nextInt(span + 1));
  }

  int _pick() {
    if (_tiles == 1) return 0;
    var i = _random.nextInt(_tiles - 1);
    if (_last != null && i >= _last!) i++; // uniform over every tile except the previous one
    return i;
  }

  void _show() {
    _timer = null;
    if (!_running || _disposed) return;
    if (_tiles <= 0) {
      _arm(_nextGap()); // nothing to show yet (data still loading): keep waiting
      return;
    }
    _active = _pick();
    _last = _active;
    notifyListeners();
    _timer = Timer(showFor, _hide);
  }

  void _hide() {
    _timer = null;
    if (_active != null) {
      _active = null;
      if (!_disposed) notifyListeners();
    }
    if (_running && !_disposed) _arm(_nextGap());
  }

  @override
  void dispose() {
    _disposed = true;
    _running = false;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
