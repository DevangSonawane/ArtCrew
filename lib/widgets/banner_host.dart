import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../screens/shared/push_router.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Shows in-app "push notification" banners that slide down from the top.
class BannerHost extends StatelessWidget {
  const BannerHost({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    return ValueListenableBuilder<AppNotification?>(
      valueListenable: state.banner,
      builder: (context, n, _) {
        if (n != null) HapticFeedback.mediumImpact();
        return AnimatedPositioned(
          duration: const Duration(milliseconds: 520),
          curve: n != null ? Curves.easeOutBack : Curves.easeInCubic,
          top: n != null ? MediaQuery.of(context).padding.top + 8 : -160,
          left: 12,
          right: 12,
          child: Material(
            type: MaterialType.transparency,
            child: n == null ? const SizedBox(height: 80) : _BannerCard(n: n),
          ),
        );
      },
    );
  }
}

class _BannerCard extends StatelessWidget {
  final AppNotification n;
  const _BannerCard({required this.n});

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    return Pressable(
      onTap: () {
        state.hideBanner();
        // Opens the booking, chat or KYC it's about (the bell otherwise),
        // and marks the bell item read.
        PushRouter.open({...n.data, if (n.type.isNotEmpty && n.kind != NotifKind.message) 'notification_id': n.data['notification_id'] ?? n.id});
      },
      child: Dismissible(
        key: ValueKey(n.id),
        direction: DismissDirection.up,
        onDismissed: (_) => state.hideBanner(),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 30, offset: const Offset(0, 10)),
                ],
              ),
              child: Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.surface2,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(n.icon, color: AppColors.text, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Text(tr('ART CREW'), style: Txt.tiny.copyWith(fontSize: 10, letterSpacing: Txt.sp(1.2))),
                      const Spacer(),
                      Text(tr('now'), style: Txt.tiny.copyWith(fontSize: 10)),
                    ]),
                    const SizedBox(height: 2),
                    Text(n.title, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(n.body, style: Txt.small, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
