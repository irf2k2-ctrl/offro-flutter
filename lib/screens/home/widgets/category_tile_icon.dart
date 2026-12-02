// lib/screens/home/widgets/category_tile_icon.dart
//
// The square icon area of a Home category tile. Normally the category icon on the category's own background colour; while
// [showCount] is true the icon is replaced, in the centre of the SAME square and background, by a dark-brown circle with the store
// count in white. Size, shape and background never change, so the grid does not move.
import 'package:flutter/material.dart';

import '../../../core/utils/category_counts.dart';

/// Dark brown of the count circle.
const Color kCategoryCountCircleBrown = Color(0xFF4A2C1D);

const double kCategoryTileIconSize = 56;
const double kCategoryCountCircleSize = 38; // proportional to the 56 px icon area

class CategoryTileIcon extends StatelessWidget {
  const CategoryTileIcon({super.key, required this.background, required this.icon, required this.count, required this.showCount});

  final Color background;
  final Widget icon;
  final int count;
  final bool showCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: kCategoryTileIconSize,
      height: kCategoryTileIconSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(18)),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) =>
            FadeTransition(opacity: anim, child: ScaleTransition(scale: Tween<double>(begin: .85, end: 1).animate(anim), child: child)),
        child: showCount
            ? Container(
                key: const ValueKey('category_count_circle'),
                width: kCategoryCountCircleSize,
                height: kCategoryCountCircleSize,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: kCategoryCountCircleBrown, shape: BoxShape.circle),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      categoryCountLabel(count),
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, height: 1.0),
                    ),
                  ),
                ),
              )
            : KeyedSubtree(key: const ValueKey('category_icon'), child: icon),
      ),
    );
  }
}
