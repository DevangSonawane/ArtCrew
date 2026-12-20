import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../galleries/shared_gallery_screen.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../widgets/common.dart';
import '../../widgets/auth_widgets.dart';
import '../auth/auth_screen.dart';
import '../auth/creator_signup_screen.dart';
import '../vendor/earnings_screen.dart';
import '../vendor/payouts_screen.dart';
import '../vendor/kyc_screen.dart';
import '../vendor/packages_screen.dart';
import 'my_bookings_screen.dart';
import '../enquiries/client_enquiries_screens.dart';
import '../enquiries/partner_enquiries_screens.dart';
import 'account_screens.dart';
import 'notifications_screen.dart';
import 'place_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    // Logged out while this screen is still animating away.
    if (user == null) return const SizedBox.shrink();
    final isVendor = state.role == Role.vendor;
    final v = state.myVendorProfile;
    final stats = isVendor
        ? [
            (v.reviewCount == 0 ? 'New' : v.ratingLabel, 'Rating'),
            ('${v.portfolio.length}', 'Photos'),
            (state.partnerStatus.label, 'Status'),
          ]
        : [
            ('${state.favourites.length}', 'Saved'),
            ('${state.addresses.length}', 'Addresses'),
            (user.area.isEmpty ? 'Ludhiana' : user.area, 'Locality'),
          ];

    void push(Widget w) => Navigator.of(context).push(fadeRoute(w));
    final items = <(IconData, String, VoidCallback)>[
      (Icons.person_outline_rounded, 'Edit profile', () => push(const EditProfileScreen())),
      if (isVendor) ...[
        (Icons.storefront_outlined, 'Business profile', () => push(const CreatorSignupScreen())),
        (Icons.photo_library_outlined, 'Portfolio', () => push(const CreatorSignupScreen(startAt: 'work'))),
        (Icons.sell_outlined, 'Packages & add-ons', () => push(const PackagesScreen())),
        (Icons.verified_user_outlined, 'Verification & payouts', () => push(const KycScreen())),
        (Icons.event_busy_outlined, 'Working hours', () => push(const CreatorSignupScreen(startAt: 'availability'))),
        (Icons.event_note_outlined, 'Bookings', () => push(const MyBookingsScreen(showBack: true, startOnUpcoming: true))),
        (Icons.request_quote_outlined, 'Enquiries', () => push(const EnquiryInboxScreen())),
        (Icons.people_outline_rounded, 'Customers', () => push(const CustomersScreen())),
        (Icons.account_balance_outlined, 'Earnings', () => push(const EarningsScreen())),
        (Icons.payments_outlined, 'Payouts', () => push(const PayoutsScreen())),
      ] else ...[
        (Icons.request_quote_outlined, 'Quote requests', () => push(const MyEnquiriesScreen())),
        (Icons.favorite_border_rounded, 'Saved', () => push(const SavedPartnersScreen())),
        (Icons.photo_library_outlined, 'Open a gallery link', () => openPastedLink(context)),
        (Icons.location_on_outlined, 'Saved addresses', () => push(const AddressesScreen())),
        (Icons.tune_rounded, 'Preferences', () => push(const PreferencesScreen())),
      ],
      (Icons.language_rounded, state.canPickCity ? 'Language & city' : 'Language', () => push(const PlaceScreen())),
      (Icons.notifications_none_rounded, 'Notifications', () => push(const NotificationsScreen())),
      (Icons.shield_outlined, 'Password & security', () => push(const SecurityScreen())),
      (Icons.help_outline_rounded, 'Help & support', () => showComingSoon(context, 'Support')),
    ];

    return SafeArea(
      bottom: false,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 120),
        children: [
          Row(children: [
            Expanded(child: Text('Profile', style: Txt.display)),
            const ThemeToggleButton(),
          ]),
          const SizedBox(height: 20),
          Center(
            child: Column(children: [
              Avatar(url: state.userAvatar, name: user.name, size: 76, ring: true)
                  .animate()
                  .scale(duration: 500.ms, curve: Curves.easeOutBack),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(child: Text(user.name, style: Txt.h2, textAlign: TextAlign.center)),
                if (isVendor && v.verified) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.verified_rounded, color: AppColors.info, size: 20),
                ],
              ]),
              const SizedBox(height: 2),
              Text(isVendor ? [v.typeLabel, if (v.area.isNotEmpty) v.area].join(' · ') : user.email, style: Txt.bodyMuted),
            ]),
          ),
          const SizedBox(height: 22),
          Card2(
            child: Row(
              children: [
                for (final (i, s) in stats.indexed) ...[
                  if (i > 0) Container(width: 1, height: 36, color: AppColors.border),
                  Expanded(
                    child: Column(children: [
                      Text(s.$1, style: Txt.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(s.$2, style: Txt.small.copyWith(fontSize: 11.5)),
                    ]),
                  ),
                ],
              ],
            ),
          ).animate().fadeIn(delay: 100.ms),
          const SizedBox(height: 18),
          Card2(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Material(
              type: MaterialType.transparency,
              child: Column(children: [
              for (final (i, it) in items.indexed) ...[
                if (i > 0) Divider(height: 1, indent: 56, color: AppColors.border),
                ListTile(
                  onTap: it.$3,
                  leading: Icon(it.$1, size: 21, color: AppColors.text),
                  minLeadingWidth: 24,
                  title: Text(it.$2, style: Txt.body),
                  dense: true,
                  trailing: Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.muted),
                ),
              ],
              ]),
            ),
          ).animate().fadeIn(delay: 180.ms),
          const SizedBox(height: 18),
          OutlineBtn(
            label: 'Log out',
            icon: Icons.logout_rounded,
            color: AppColors.danger,
            onTap: () async {
              // Leave first, then clear the session once the old screens are gone.
              Navigator.of(context).pushAndRemoveUntil(fadeRoute(const AuthScreen()), (_) => false);
              await Future.delayed(const Duration(milliseconds: 500));
              await state.logout();
            },
          ),
          const SizedBox(height: 14),
          Center(child: Text('Art Crew v2.1.0', style: Txt.small.copyWith(fontSize: 11))),
        ],
      ),
    );
  }
}
