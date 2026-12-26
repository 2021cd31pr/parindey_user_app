import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/auth_model.dart';
import '../models/saved_address_model.dart';
import '../providers/app_providers.dart';
import '../services/location_service.dart';
import '../services/storage_service.dart';
import '../services/fcm_service.dart';
import '../widgets/swiggy_address_modal.dart';
import '../theme/app_colors.dart';
import 'about_us_screen.dart';
import 'help_support_screen.dart';
import 'order_history_screen.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _isLoadingProfile = false;

  @override
  void initState() {
    super.initState();
    _fetchProfileDetails();
  }

  Future<void> _fetchProfileDetails() async {
    if (mounted) setState(() => _isLoadingProfile = true);
    try {
      final api = ref.read(userApiServiceProvider);
      final profileData = await api.getProfile();
      if (profileData != null) {
        final name = profileData['fullName']?.toString() ?? profileData['name']?.toString();
        final email = profileData['email']?.toString();
        final phone = profileData['phone']?.toString();
        if (name != null && name.trim().isNotEmpty) {
          await StorageService.setString('userName', name.trim());
        }
        if (email != null && email.trim().isNotEmpty) {
          await StorageService.setString('userEmail', email.trim());
        }
        if (phone != null && phone.trim().isNotEmpty) {
          await StorageService.setString('userPhone', phone.trim());
        }
        ref.read(authProvider.notifier).checkLoginStatus();
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _isLoadingProfile = false);
    }
  }

  void _showEditProfileBottomSheet(BuildContext context, WidgetRef ref, AuthState authState) async {
    final nameController = TextEditingController(text: authState.name ?? '');
    final phoneController = TextEditingController(text: authState.phone ?? '');

    final hNo = await StorageService.getString('userHouseNo') ?? '';
    final stArea = await StorageService.getString('userStreetArea') ?? '';
    final lm = await StorageService.getString('userLandmark') ?? '';
    final cState = await StorageService.getString('userCityState') ?? '';
    final pin = await StorageService.getString('userPincode') ?? '';

    final houseNoController = TextEditingController(text: hNo);
    final streetAreaController = TextEditingController(text: stArea);
    final landmarkController = TextEditingController(text: lm);
    final cityStateController = TextEditingController(text: cState);
    final pincodeController = TextEditingController(text: pin);

    bool isDetectingGps = false;

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                top: 20,
                left: 20,
                right: 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Edit Profile & Address',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameController,
                      decoration: InputDecoration(
                        labelText: 'Full Name *',
                        prefixIcon: const Icon(Icons.person_outline, color: AppColors.royalNavy),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneController,
                      enabled: false,
                      decoration: InputDecoration(
                        labelText: 'Mobile Number (Non-editable)',
                        prefixIcon: const Icon(Icons.phone_android, color: Colors.grey),
                        filled: true,
                        fillColor: Colors.grey[100],
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Delivery Address Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        TextButton.icon(
                          icon: isDetectingGps
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.royalNavy))
                              : const Icon(Icons.my_location, size: 16, color: AppColors.royalNavy),
                          label: const Text('AUTO GPS', style: TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold, fontSize: 13)),
                          onPressed: isDetectingGps
                              ? null
                              : () async {
                                  setState(() => isDetectingGps = true);
                                  final pos = await LocationService.getCurrentLocation(
                                    onError: (msg) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                                      }
                                    },
                                  );
                                  if (pos != null) {
                                    final details = await LocationService.reverseGeocode(pos.latitude, pos.longitude);
                                    if (details.houseNo.isNotEmpty) houseNoController.text = details.houseNo;
                                    if (details.streetArea.isNotEmpty) streetAreaController.text = details.streetArea;
                                    if (details.landmark.isNotEmpty) landmarkController.text = details.landmark;
                                    if (details.cityState.isNotEmpty) cityStateController.text = details.cityState;
                                    if (details.pincode.isNotEmpty) pincodeController.text = details.pincode;

                                    setState(() => isDetectingGps = false);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Auto-detected real-time GPS location address!'), backgroundColor: Colors.green),
                                      );
                                    }
                                  } else {
                                    setState(() => isDetectingGps = false);
                                  }
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: houseNoController,
                      decoration: InputDecoration(
                        labelText: 'Flat / House / Building No. *',
                        prefixIcon: const Icon(Icons.home_outlined, color: AppColors.royalNavy),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: streetAreaController,
                      decoration: InputDecoration(
                        labelText: 'Street / Area / Colony *',
                        prefixIcon: const Icon(Icons.add_road, color: AppColors.royalNavy),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: landmarkController,
                            decoration: InputDecoration(
                              labelText: 'Landmark (Optional)',
                              prefixIcon: const Icon(Icons.explore_outlined, color: AppColors.royalNavy),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            controller: pincodeController,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            decoration: InputDecoration(
                              labelText: 'Pincode *',
                              counterText: '',
                              prefixIcon: const Icon(Icons.pin_drop_outlined, color: AppColors.royalNavy),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: cityStateController,
                      decoration: InputDecoration(
                        labelText: 'City & State *',
                        prefixIcon: const Icon(Icons.location_city, color: AppColors.royalNavy),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.royalNavy,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final String newName = nameController.text.trim();
                          if (newName.length < 2) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Full Name is mandatory and must contain at least 2 characters'),
                                backgroundColor: Colors.redAccent,
                              ),
                            );
                            return;
                          }

                          final h = houseNoController.text.trim();
                          final s = streetAreaController.text.trim();
                          final l = landmarkController.text.trim();
                          final c = cityStateController.text.trim();
                          final p = pincodeController.text.trim();

                          final parts = <String>[];
                          if (h.isNotEmpty) parts.add(h);
                          if (s.isNotEmpty) parts.add(s);
                          if (l.isNotEmpty) parts.add('Near $l');
                          if (c.isNotEmpty) parts.add(c);
                          if (p.isNotEmpty) parts.add('- $p');

                          final fullAddr = parts.isNotEmpty ? parts.join(', ') : '';

                          final api = ref.read(userApiServiceProvider);

                          try {
                            await api.updateProfile(newName);
                          } catch (_) {}

                          if (fullAddr.isNotEmpty) {
                            final newAddr = SavedAddressModel(
                              id: '',
                              label: 'HOME',
                              houseFlatNo: h,
                              landmark: l,
                              fullAddress: fullAddr,
                              receiverName: newName,
                              receiverPhone: phoneController.text.trim(),
                              isDefault: true,
                            );
                            await ref.read(savedAddressesProvider.notifier).addAddress(newAddr);
                          }

                          await StorageService.setString('userAddress', fullAddr);

                          final dummyAuth = AuthResponse(
                            userId: authState.userId ?? '',
                            phone: phoneController.text.trim(),
                            role: 'ROLE_CUSTOMER',
                            accessToken: authState.token ?? '',
                            refreshToken: '',
                          );

                          ref.read(authProvider.notifier).setLoggedIn(
                                dummyAuth,
                                name: newName,
                                email: authState.email,
                                address: fullAddr,
                              );

                          if (context.mounted) {
                            Navigator.pop(context);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Profile & Address updated successfully!')),
                            );
                          }
                        },
                        child: const Text('SAVE CHANGES', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showPrivacyPolicyBottomSheet(BuildContext context) async {
    bool isAccepted = (await StorageService.getString('privacy_accepted')) == 'true';

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                top: 20,
                left: 20,
                right: 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Terms of Service & Privacy Policy', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 12),
                    const Text('🔒 Privacy & Terms Confirmation', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFFfc8019))),
                    const SizedBox(height: 8),
                    const Text(
                      'Parindey Foods values your privacy. By using our food delivery platform, you confirm agreement to the following terms:',
                      style: TextStyle(color: Colors.black87, fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    const Text('1. GPS Location Usage', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    const Text('Your GPS coordinates are strictly used to calculate exact restaurant distance, delivery fees, and live courier tracking.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    const SizedBox(height: 10),
                    const Text('2. Account & Contact Protection', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    const Text('Your phone number is securely encrypted and only shared with assigned delivery partners for order coordination.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    const SizedBox(height: 10),
                    const Text('3. Food & FSSAI Standards', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    const Text('All listed restaurant partners comply with statutory food safety guidelines.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    const SizedBox(height: 20),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            activeColor: const Color(0xFFfc8019),
                            value: isAccepted,
                            onChanged: (val) {
                              setState(() {
                                isAccepted = val ?? false;
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: const [
                              Text('I have read and agree to the ', style: TextStyle(fontSize: 12, color: Colors.black87)),
                              Text('Terms of Service', style: TextStyle(fontSize: 12, color: Color(0xFFfc8019), fontWeight: FontWeight.bold, decoration: TextDecoration.underline)),
                              Text(' & ', style: TextStyle(fontSize: 12, color: Colors.black87)),
                              Text('Privacy Policy', style: TextStyle(fontSize: 12, color: Color(0xFFfc8019), fontWeight: FontWeight.bold, decoration: TextDecoration.underline)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isAccepted ? const Color(0xFF60b246) : Colors.grey[400],
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: isAccepted
                            ? () async {
                                await StorageService.setString('privacy_accepted', 'true');
                                if (context.mounted) {
                                  Navigator.pop(context);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Privacy Policy confirmed & accepted!'), backgroundColor: Colors.green),
                                  );
                                }
                              }
                            : null,
                        child: const Text('I ACCEPT & CONFIRM', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showLogoutConfirmationDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Confirm Logout', style: TextStyle(fontWeight: FontWeight.bold)),
          content: const Text('Are you sure you want to log out of Parindey Foods?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('CANCEL', style: TextStyle(color: Colors.grey)),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                try {
                  final api = ref.read(userApiServiceProvider);
                  await FcmService().unregisterToken(api);
                } catch (_) {}
                await ref.read(authProvider.notifier).logout();
                ref.read(cartProvider.notifier).clearCart();
                ref.read(activeOrderProvider.notifier).clearActiveOrder();
                if (context.mounted) {
                  Navigator.pushNamedAndRemoveUntil(context, '/auth', (route) => false);
                }
              },
              child: const Text('LOGOUT', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    // Unauthenticated New User Sign In First Guard
    if (!authState.isLoggedIn) {
      return Scaffold(
        backgroundColor: const Color(0xFFF5F6F8),
        appBar: AppBar(
          title: const Text('My Account', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 18)),
          backgroundColor: Colors.white,
          elevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.account_circle_outlined, size: 80, color: Colors.grey[400]),
                const SizedBox(height: 20),
                const Text('Sign In to View Profile', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.black87)),
                const SizedBox(height: 8),
                const Text(
                  'Please sign in or register a new account to manage your profile, saved addresses, and past orders.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFfc8019),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      Navigator.pushNamedAndRemoveUntil(context, '/auth', (route) => false);
                    },
                    child: const Text('SIGN IN / REGISTER', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final displayName = (authState.name != null && authState.name!.isNotEmpty)
        ? authState.name!
        : 'Customer';
    final displayPhone = (authState.phone != null && authState.phone!.isNotEmpty)
        ? authState.phone!
        : '';

    final selectedAddress = ref.watch(selectedAddressProvider);
    final savedAddresses = ref.watch(savedAddressesProvider);
    final activeAddr = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

    String displayAddress = activeAddr != null
        ? activeAddr.fullAddress
        : ((authState.address != null && authState.address!.isNotEmpty)
            ? authState.address!
            : 'Tap MANAGE to add your delivery address');
    displayAddress = displayAddress.replaceAll(RegExp(r'\s*\(Lat:.*, Lng:.*\)', caseSensitive: false), '');

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        title: const Text('My Account', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 18)),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. User Profile Header Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [AppColors.royalNavy, AppColors.royalBlue],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        displayName.isNotEmpty ? displayName.substring(0, 1).toUpperCase() : 'U',
                        style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(displayName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                        const SizedBox(height: 2),
                        Text(displayPhone.isNotEmpty ? '+91 $displayPhone' : '', style: const TextStyle(color: Colors.grey, fontSize: 13, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.royalNavy,
                      side: const BorderSide(color: AppColors.royalNavy),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    ),
                    icon: const Text('EDIT', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.royalNavy)),
                    label: const Icon(Icons.edit_outlined, size: 14, color: AppColors.royalNavy),
                    onPressed: () => _showEditProfileBottomSheet(context, ref, authState),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 2. Delivery Address Section
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: Row(
                      children: const [
                        Icon(Icons.location_on_outlined, size: 16, color: Colors.grey),
                        SizedBox(width: 6),
                        Text('DELIVERY ADDRESS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.5)),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.lightBlueTint,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.home_outlined, color: AppColors.royalNavy, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(activeAddr?.label ?? 'Home', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87)),
                              const SizedBox(height: 4),
                              Text(displayAddress, style: const TextStyle(color: Colors.black54, fontSize: 13, height: 1.3)),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: () => SwiggyAddressModal.showSelectionSheet(context, ref),
                          child: Row(
                            children: const [
                              Text('MANAGE ', style: TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold, fontSize: 13)),
                              Icon(Icons.arrow_forward, size: 14, color: AppColors.royalNavy),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 3. Grouped Options Card
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(color: AppColors.lightBlueTint, shape: BoxShape.circle),
                      child: const Icon(Icons.shopping_bag_outlined, color: AppColors.royalNavy, size: 20),
                    ),
                    title: const Text('Orders', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: const Text('Past orders history', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderHistoryScreen()));
                    },
                  ),
                  const Divider(height: 1, indent: 64),
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.blue[50], shape: BoxShape.circle),
                      child: const Icon(Icons.verified_user_outlined, color: Colors.blue, size: 20),
                    ),
                    title: const Text('Terms of Service & Privacy Policy', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: const Text('Terms of service & privacy confirmation', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () => _showPrivacyPolicyBottomSheet(context),
                  ),
                  const Divider(height: 1, indent: 64),
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.amber[50], shape: BoxShape.circle),
                      child: const Icon(Icons.help_outline, color: Colors.amber, size: 20),
                    ),
                    title: const Text('Help & Support', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: const Text('FAQ & 24/7 customer care', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpSupportScreen()));
                    },
                  ),
                  const Divider(height: 1, indent: 64),
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: AppColors.lightBlueTint, shape: BoxShape.circle),
                      child: Icon(Icons.info_outline_rounded, color: AppColors.royalNavy, size: 20),
                    ),
                    title: const Text('About Us', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    subtitle: const Text('Our story, mission & app details', style: TextStyle(color: Colors.grey, fontSize: 12)),
                    trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutUsScreen()));
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 4. Logout Card
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: Colors.red[50], shape: BoxShape.circle),
                  child: const Icon(Icons.power_settings_new, color: Colors.red, size: 20),
                ),
                title: const Text('Logout', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red, fontSize: 15)),
                trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                onTap: () => _showLogoutConfirmationDialog(context, ref),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
