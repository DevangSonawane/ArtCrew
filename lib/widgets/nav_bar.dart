import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

class NavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int badge;
  const NavItem(this.icon, this.activeIcon, this.label, {this.badge = 0});
}

/// Floating glass capsule, Instagram-style: it sits off the screen edges over
/// the content, the active tab gets a rounded "bubble" that slides between tabs,
/// and it shrinks while the user scrolls down ([compact]).
class FloatingNavBar extends StatelessWidget {
  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final bool compact;
  const FloatingNavBar({super.key, required this.items, required this.index, required this.onTap, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final height = compact ? 52.0 : 62.0;
    final side = compact ? 56.0 : 24.0;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(side, 0, side, bottom + 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(height / 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: AppColors.dark ? 0.5 : 0.10),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height / 2),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: AppColors.dark ? 0.72 : 0.78),
                borderRadius: BorderRadius.circular(height / 2),
                border: Border.all(
                  color: AppColors.dark ? Colors.white.withValues(alpha: 0.10) : Colors.white.withValues(alpha: 0.9),
                ),
              ),
              child: LayoutBuilder(builder: (context, c) {
                final w = c.maxWidth / items.length;
                return Stack(children: [
                  // Sliding bubble behind the active tab.
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 380),
                    curve: Curves.easeOutBack,
                    left: w * index,
                    width: w,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.dark ? Colors.white.withValues(alpha: 0.12) : Colors.black.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(height / 2),
                      ),
                    ),
                  ),
                  Row(children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == index,
                          label: items[i].label,
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              onTap(i);
                            },
                            child: Center(child: _Icon(item: items[i], selected: i == index, size: compact ? 21 : 24)),
                          ),
                        ),
                      ),
                  ]),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _Icon extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final double size;
  const _Icon({required this.item, required this.selected, required this.size});

  @override
  Widget build(BuildContext context) {
    return Stack(clipBehavior: Clip.none, children: [
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: Icon(
          selected ? item.activeIcon : item.icon,
          key: ValueKey(selected),
          size: size,
          color: selected ? AppColors.text : AppColors.muted,
        ),
      ),
      if (item.badge > 0)
        Positioned(
          right: -2,
          top: -1,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: AppColors.danger,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.surface, width: 1.5),
            ),
          ),
        ),
    ]);
  }
}
