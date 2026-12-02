// lib/screens/home/widgets/category_count_spotlight_host.dart
//
// Owns the Home categories' [CategoryCountSpotlight] and runs it ONLY while Home is really visible:
//   * [active] (the Home tab is selected), AND
//   * the route is not covered by another screen (TickerMode is on: Flutter turns it off for a route hidden under another), AND
//   * the app is in the foreground.
// Any of these turning false stops it (the count disappears at once); turning true again starts it afresh (5 s wait, as on opening).
// dispose() stops and releases the timer.
import 'package:flutter/material.dart';

import '../../../core/utils/category_count_spotlight.dart';

class CategorySpotlightHost extends StatefulWidget {
  const CategorySpotlightHost({super.key, required this.active, required this.tileCount, required this.builder, this.spotlight});

  final bool active;
  final int tileCount;
  final Widget Function(BuildContext context, CategoryCountSpotlight spotlight) builder;

  /// Test hook: a spotlight with short / seeded timings. Owned (and disposed) by the host when given.
  final CategoryCountSpotlight? spotlight;

  @override
  State<CategorySpotlightHost> createState() => _CategorySpotlightHostState();
}

class _CategorySpotlightHostState extends State<CategorySpotlightHost> with WidgetsBindingObserver {
  late final CategoryCountSpotlight _spotlight = widget.spotlight ?? CategoryCountSpotlight();
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _spotlight.setTileCount(widget.tileCount);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CategorySpotlightHost old) {
    super.didUpdateWidget(old);
    _spotlight.setTileCount(widget.tileCount);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final shouldRun = widget.active && _foreground && TickerMode.of(context);
    if (shouldRun) {
      _spotlight.start();
    } else {
      _spotlight.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _spotlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _spotlight.setTileCount(widget.tileCount);
    return widget.builder(context, _spotlight);
  }
}
