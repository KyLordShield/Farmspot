import '../legal/legal.dart';
import '../widgets/association_contact_dialog.dart';
import 'package:flutter/material.dart';
import '../theme.dart';
import '../widgets/home_widgets.dart';
import '../widgets/seller_widgets.dart';
import '../widgets/app_feedback.dart';
import '../widgets/premium_widgets.dart';
import '../widgets/premium_member_badge.dart';
import '../premium/premium_nav.dart';
import '../premium/premium_state.dart';
import 'home_screen.dart';
import 'map_screen.dart';
import 'insights_screen.dart';
import 'edit_profile_screen.dart';
import 'contact_numbers_screen.dart';
import 'seller/farm_setup_details_screen.dart';
import 'seller/my_farm_screen.dart';
import '../services/auth_service.dart';
import '../services/session_state.dart';
import '../services/farm_service.dart';
import '../models/farm_setup_data.dart';
import 'login_screen.dart';
import 'package:image_picker/image_picker.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String _firstName = '';
  String _lastName = '';
  String _address = 'Address';
  String _phone = '';
  String _email = '';
  String _photoUrl = '';
  bool _photoBusy = false;
  bool _hasPendingReview = false;
  bool _sellerBusy = false;
  String? _sellerError;

  /// The role itself is not tracked here. It lives in [SessionState] because the
  /// bottom nav on every screen has to agree on it; a private copy here is
  /// exactly what let Profile disagree with Map about whether My Farm existed.
  bool get isSellerNav => SessionState.instance.isSeller;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async => _syncStateFromServer();

  /// Fetches latest user + farm count from the server and updates local state.
  ///
  /// `AuthService.fetchUser()` writes through the session, so the shared role
  /// is refreshed here as a side effect and every other screen's nav follows
  /// without re-deriving anything.
  Future<void> _syncStateFromServer() async {
    var user = await AuthService.fetchUser();
    user ??= await AuthService.getUser();
    if (user == null || !mounted) return;

    final fullName = (user['USR_NAME'] as String? ?? '').trim();
    final parts = fullName.split(' ');
    final firstName = parts.isNotEmpty ? parts.first : '';
    final lastName = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    final phone = user['USR_MOBILE_NUMBER'] as String? ?? '';
    final email = user['USR_EMAIL'] as String? ?? '';
    // Real server values — an empty USR_ADDRESS/USR_PHOTO_PATH means the buyer
    // simply hasn't set one yet (this replaces the old hardcoded 'Address').
    final address = user['USR_ADDRESS'] as String? ?? '';
    final photoUrl = user['USR_PHOTO_PATH'] as String? ?? '';

    final farms = await FarmService.getFarms();
    if (!mounted) return;

    final hasPending = farms.any(
      (f) => (f['FRM_STATUS'] as String? ?? '') == 'PENDING_REVIEW',
    );
    final hasApproved = farms.any(
      (f) => (f['FRM_STATUS'] as String? ?? '') == 'APPROVED',
    );

    setState(() {
      _firstName = firstName;
      _lastName = lastName;
      _phone = phone;
      _email = email;
      _address = address;
      _photoUrl = photoUrl;
      _hasPendingReview = hasPending && !hasApproved;
    });
  }

  /// Calls the real activate/deactivate endpoint, re-fetches fresh state,
  /// then either navigates to the seller shell (activation) or stays on
  /// profile (deactivation). On failure, reverts the switch and shows an
  /// inline error.
  Future<void> _toggleSeller(bool enable) async {
    if (_sellerBusy) return;

    setState(() {
      _sellerBusy = true;
      _sellerError = null;
    });

    if (enable &&
        !await LegalService.ensureAccepted(context, [
          'seller',
        ], label: 'I agree to the Seller Agreement.')) {
      if (mounted) setState(() => _sellerBusy = false);
      return;
    }
    if (!mounted) return;
    final result = enable
        ? await AuthService.activateSeller()
        : (error: await AuthService.deactivateSeller(), reactivated: false);
    final error = result.error;

    if (error != null) {
      if (!mounted) return;
      setState(() {
        _sellerBusy = false;
        _sellerError = error;
      });
      return;
    }

    await _syncStateFromServer();
    if (!mounted) return;
    setState(() => _sellerBusy = false);

    if (enable) {
      // Case A: the server found an APPROVED farm and flipped the seller flags
      // back on, so refund straight onto seller Home (seller nav + My Farm +
      // listings restored) without re-running the setup wizard.
      if (result.reactivated) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
          (route) => false,
        );
        return;
      }

      // Case B: first-timer or no approved farm yet — enter the wizard.
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              FarmSetupDetailsScreen(farmSetupData: FarmSetupData()),
        ),
      );
    }
  }

  void _handleNavTap(int i) {
    if (i == (isSellerNav ? 4 : 3)) return; // already on Profile
    switch (i) {
      case 0:
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
        break;
      case 1:
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const MapScreen()));
        break;
      case 2:
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const InsightsScreen()),
        );
        break;
      case 3:
        if (isSellerNav) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const MyFarmScreen()),
          );
        }
        break;
    }
  }

  Future<void> _openEditProfile() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(
          firstName: _firstName,
          lastName: _lastName,
          address: _address,
          phone: _phone,
          email: _email,
          photoUrl: _photoUrl,
        ),
      ),
    );
    // Re-pull the authoritative user no matter how the editor closed (saved or
    // not) — the server is the single source of truth for every profile field.
    await _syncStateFromServer();
  }

  /// Picks a photo (gallery or camera, same sheet the seller screens use) and
  /// immediately uploads it as the new profile photo. The upload result is the
  /// fresh user object, so the avatar can update in place without refetching.
  Future<void> _changePhoto() async {
    if (_photoBusy) return;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Photo Library'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Camera'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;

    final picked = await ImagePicker().pickImage(
      source: source,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    setState(() => _photoBusy = true);

    final result = await AuthService.uploadProfilePhoto(picked);
    if (!mounted) return;

    setState(() => _photoBusy = false);

    if (result.error != null) {
      showFarmSpotSnackBar(context, result.error!, isError: true);
      return;
    }

    final newUrl = result.user?['USR_PHOTO_PATH'] as String? ?? '';
    setState(() => _photoUrl = newUrl);
  }

  Future<void> _logout() async {
    final confirmed = await showFarmSpotDialog(
      context,
      title: 'Log out',
      message: 'Are you sure you want to log out?',
      cancelLabel: 'Cancel',
      confirmLabel: 'Log out',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    await AuthService.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false, // clears the whole nav stack
    );
  }

  @override
  Widget build(BuildContext context) {
    final fullName = '$_firstName $_lastName';
    return Scaffold(
      backgroundColor: Colors.white,
      // The whole body listens, not just the nav: the "Seller Account" badge and
      // the Become-a-Seller switch read the same shared role, so a toggle can
      // never leave them disagreeing with the nav above them.
      body: ListenableBuilder(
        listenable: Listenable.merge([SessionState.instance, isPremium]),
        builder: (context, _) => SafeArea(
          child: RefreshIndicator(
            // Pull-to-refresh: re-pull user + farm state from the server (same
            // pattern as MyFarmScreen) so changes made elsewhere show up here.
            onRefresh: _syncStateFromServer,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              children: [
                _buildHeaderCard(fullName),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildBecomeSellerCard(),
                      // Keep the plan card available, but hide its profile promotion.
                      Visibility(visible: false, child: _buildBusinessCard()),
                      const SizedBox(height: 20),
                      const SectionHeader(title: 'BUSINESS TOOLS'),
                      const SizedBox(height: 4),
                      BusinessToolRow(
                        icon: Icons.campaign_outlined,
                        label: 'My Buy Requests',
                        showPremiumTag: !isPremium.value,
                        onTap: () => openBuyRequests(context),
                      ),
                      BusinessToolRow(
                        icon: Icons.favorite_border,
                        label: 'Saved Farms',
                        showPremiumTag: !isPremium.value,
                        onTap: () => openSavedFarms(context),
                      ),
                      BusinessToolRow(
                        icon: Icons.route_outlined,
                        label: 'Weekly Sourcing List',
                        showPremiumTag: !isPremium.value,
                        onTap: () => openSourcingList(context),
                      ),
                      BusinessToolRow(
                        icon: Icons.notifications_active_outlined,
                        label: 'Alert Settings',
                        showPremiumTag: !isPremium.value,
                        onTap: () => openAlertSettings(context),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'ACCOUNT',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          letterSpacing: 0.5,
                          color: Colors.black45,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _accountTile(
                        icon: Icons.person_outline,
                        label: 'Personal Info',
                        value: fullName,
                        onTap: _openEditProfile,
                      ),
                      _accountTile(
                        icon: Icons.email_outlined,
                        label: 'Email',
                        value: _email,
                      ),
                      _accountTile(
                        icon: Icons.phone_outlined,
                        label: 'Primary Contact',
                        value: _phone,
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => const ContactNumbersScreen(),
                          ));
                          if (mounted) await _syncStateFromServer();
                        },
                      ),
                      _accountTile(
                        icon: Icons.privacy_tip_outlined,
                        label: 'Privacy & Terms',
                        value: '',
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const LegalScreen(),
                          ),
                        ),
                      ),
                      _accountTile(
                        icon: Icons.logout,
                        label: 'log out',
                        value: '',
                        iconColor: Colors.red,
                        labelColor: Colors.red,
                        onTap: _logout,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: SessionState.instance,
        builder: (context, _) => SessionState.instance.isSeller
            ? SellerBottomNav(currentIndex: 4, onTap: _handleNavTap)
            : FarmSpotBottomNav(currentIndex: 3, onTap: _handleNavTap),
      ),
    );
  }

  /// Header avatar: the real profile photo when one is set (Image.network),
  /// falling back to the initials disc otherwise — the same fallback used for
  /// farm/crop cards. The small camera badge lets the buyer pick & upload a
  /// new photo right from Profile.
  Widget _buildAvatar() {
    final hasPhoto = _photoUrl.isNotEmpty;

    return Stack(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: Colors.white,
          backgroundImage: hasPhoto
              ? ResizeImage(NetworkImage(_photoUrl), width: 160)
              : null,
          child: hasPhoto
              ? null
              : Text(
                  _firstName.isNotEmpty ? _firstName[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: AppColors.primaryGreen,
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
        ),
        Positioned(
          right: -6,
          bottom: -6,
          child: GestureDetector(
            onTap: _photoBusy ? null : _changePhoto,
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4)],
              ),
              child: _photoBusy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.camera_alt,
                      size: 14,
                      color: AppColors.primaryGreen,
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderCard(String fullName) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      decoration: const BoxDecoration(
        color: AppColors.primaryGreen,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.topRight,
            child: OutlinedButton.icon(
              onPressed: _openEditProfile,
              icon: const Icon(Icons.edit, size: 14, color: Colors.white),
              label: const Text(
                'Edit Profile',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.white54),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildAvatar(),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fullName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on,
                          size: 12,
                          color: Colors.white70,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          _address,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildAccountBadge(),
              PremiumMemberBadge(
                isPremium: isPremium.value,
                expiresAt: premiumExpiresAt,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Role and membership are displayed separately for both buyers and sellers.
  Widget _buildAccountBadge() {
    if (isSellerNav) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white24,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Text(
          'Seller Account',
          style: TextStyle(color: Colors.white, fontSize: 12),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Text(
        'Buyer Account',
        style: TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
  }

  /// Upgrade pitch for free users, or compact "Premium active" for Business.
  Widget _buildBusinessCard() {
    if (isPremium.value) {
      return PremiumCard(
        background: AppColors.successSoft,
        borderColor: AppColors.primaryGreen.withValues(alpha: 0.25),
        onTap: () => openUpgrade(context),
        child: Row(
          children: [
            const Icon(Icons.check_circle, color: AppColors.primaryGreen),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Subscription active\nAccess until $premiumExpiryLabel',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.darkGreen,
                ),
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.premiumGold),
          ],
        ),
      );
    }

    return PremiumCard(
      padding: EdgeInsets.zero,
      borderColor: AppColors.premiumGold.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: const BoxDecoration(
              color: AppColors.premiumGold,
              borderRadius: BorderRadius.vertical(top: Radius.circular(13)),
            ),
            child: const Text(
              'NEW · FARMSPOT BUSINESS',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Source produce faster for your kitchen — alerts, buy requests, and multi-farm trips.',
                  style: TextStyle(fontSize: 12.5, height: 1.35),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => openUpgrade(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.premiumGold,
                      side: const BorderSide(color: AppColors.premiumGold),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      'See Premium plan',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBecomeSellerCard() {
    if (_hasPendingReview) {
      return _buildPendingApprovalCard();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF6EC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.primaryGreen.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.storefront,
                color: AppColors.primaryGreen,
                size: 30,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Become a Seller\nList your crops and appear on the farm map',
                  style: TextStyle(fontSize: 12, height: 1.3),
                ),
              ),
              Switch(
                value: isSellerNav,
                activeThumbColor: AppColors.primaryGreen,
                onChanged: _sellerBusy ? null : _toggleSeller,
              ),
            ],
          ),
        ),
        if (_sellerError != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.red, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _sellerError!,
                    style: const TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Non-interactive "Pending Approval" status row shown while a farm is
  /// awaiting review. Replaces the Become-a-Seller toggle so the user can't
  /// re-trigger the wizard while a request is pending.
  Widget _buildPendingApprovalCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.amber.shade400),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hourglass_top, color: Colors.amber, size: 26),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Pending Approval',
                  style: TextStyle(
                    color: Color(0xFFB26A00),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Your seller application is under review. You\u2019ll be notified '
            'once it\u2019s approved.',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF8A6D1A),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _showContactSupport,
              icon: const Icon(Icons.support_agent, size: 16),
              label: const Text('Contact Support'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primaryGreen,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showContactSupport() {
    showAssociationContactDialog(context);
  }

  Widget _accountTile({
    required IconData icon,
    required String label,
    required String value,
    VoidCallback? onTap,
    Color iconColor = AppColors.primaryGreen,
    Color labelColor = Colors.black87,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: labelColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (value.isNotEmpty)
              Flexible(
                flex: 2,
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.black45, fontSize: 12),
                ),
              ),
            if (onTap != null && label != 'log out') ...[
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right, color: Colors.black26, size: 18),
            ],
          ],
        ),
      ),
    );
  }
}
