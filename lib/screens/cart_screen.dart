import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../models/order_model.dart';
import '../models/restaurant_model.dart';
import '../models/pricing_quote_model.dart';
import '../models/coupon_model.dart';
import '../providers/app_providers.dart';
import '../services/location_service.dart';
import '../services/storage_service.dart';
import '../services/user_api_service.dart';
import '../widgets/swiggy_address_modal.dart';
import '../widgets/swiggy_location_loading.dart';
import 'home_screen.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();

  // Granular Address Controllers (Start empty — no fake hardcoded defaults)
  final TextEditingController _houseNoController = TextEditingController();
  final TextEditingController _streetAreaController = TextEditingController();
  final TextEditingController _landmarkController = TextEditingController();
  final TextEditingController _cityStateController = TextEditingController();
  final TextEditingController _pincodeController = TextEditingController();

  bool _isPlacingOrder = false;
  bool _isDetectingLocation = false;
  double? _latitude;
  double? _longitude;

  PricingQuoteResponse? _pricingQuote;
  bool _isLoadingQuote = false;
  String? _selectedCouponCode;

  @override
  void initState() {
    super.initState();
    _loadSavedUserData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchPricingQuote();
    });
  }

  Future<void> _fetchPricingQuote() async {
    final cartState = ref.read(cartProvider);
    if (cartState.restaurantId == null || cartState.items.isEmpty) {
      if (mounted) setState(() => _pricingQuote = null);
      return;
    }

    if (mounted) setState(() => _isLoadingQuote = true);

    try {
      final api = ref.read(userApiServiceProvider);
      final savedAddresses = ref.read(savedAddressesProvider);
      final selectedAddress = ref.read(selectedAddressProvider);
      final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

      final double? lat = activeAddress?.latitude ?? _latitude;
      final double? lng = activeAddress?.longitude ?? _longitude;

      final quote = await api.getPricingQuote(
        restaurantId: cartState.restaurantId!,
        foodSubtotal: cartState.itemTotal,
        deliveryLatitude: lat,
        deliveryLongitude: lng,
        couponCode: _selectedCouponCode,
        autoApplyBestCoupon: true,
      );

      if (mounted) {
        setState(() {
          _pricingQuote = quote;
          if (quote.appliedCouponCode != null && quote.appliedCouponCode!.isNotEmpty) {
            _selectedCouponCode = quote.appliedCouponCode;
          }
          _isLoadingQuote = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingQuote = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _houseNoController.dispose();
    _streetAreaController.dispose();
    _landmarkController.dispose();
    _cityStateController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedUserData() async {
    // 1. Load user auth profile info
    final authState = ref.read(authProvider);
    if (authState.name != null && authState.name!.isNotEmpty) {
      _nameController.text = authState.name!;
    } else {
      _nameController.text = 'User';
    }

    if (authState.phone != null && authState.phone!.isNotEmpty) {
      _phoneController.text = authState.phone!;
    } else {
      _phoneController.text = '';
    }

    // 2. Read saved address and coordinates from StorageService
    final hNo = await StorageService.getString('userHouseNo');
    final stArea = await StorageService.getString('userStreetArea');
    final lm = await StorageService.getString('userLandmark');
    final cState = await StorageService.getString('userCityState');
    final pin = await StorageService.getString('userPincode');
    final savedLat = await StorageService.getString('userLat');
    final savedLng = await StorageService.getString('userLng');

    if (savedLat != null && savedLng != null) {
      _latitude = double.tryParse(savedLat);
      _longitude = double.tryParse(savedLng);
    }

    // Clean out old fake dummy address if it was saved previously
    final isDummyAddress = stArea == 'LIG Square, Ambedkar Nagar' || stArea == 'Vijay Nagar' || stArea == 'Unnamed Road';

    if (!isDummyAddress && stArea != null && stArea.isNotEmpty) {
      if (hNo != null) _houseNoController.text = hNo;
      _streetAreaController.text = stArea;
      if (lm != null) _landmarkController.text = lm;
      if (cState != null) _cityStateController.text = cState;
      if (pin != null) _pincodeController.text = pin;
      if (mounted) setState(() {});
    }
  }

  /// Ensures GPS permissions and services are active on the device
  Future<Position?> _ensureGpsPosition({bool silent = false}) async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Location services are disabled. Please turn on GPS.'),
              action: SnackBarAction(
                label: 'SETTINGS',
                onPressed: () => Geolocator.openLocationSettings(),
              ),
            ),
          );
        }
        return null;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (!silent && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Location permission was denied.')),
            );
          }
          return null;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        if (!silent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Location permissions are permanently denied.'),
              action: SnackBarAction(
                label: 'APP SETTINGS',
                onPressed: () => Geolocator.openAppSettings(),
              ),
            ),
          );
        }
        return null;
      }

      // Fetch precise GPS position with timeout
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );
    } catch (e) {
      // Fallback to last known position if active GPS timed out
      try {
        return await Geolocator.getLastKnownPosition();
      } catch (_) {
        return null;
      }
    }
  }

  // ignore: unused_element
  Future<void> _autoDetectGpsLocation({bool silent = false}) async {
    if (_isDetectingLocation) return;
    setState(() => _isDetectingLocation = true);

    if (!silent && mounted) {
      SwiggyLocationPulseDialog.show(context, title: 'Locating your delivery address...');
    }

    try {
      Position? position;

      // 1. Try custom LocationService first
      try {
        position = await LocationService.getCurrentLocation(
          onError: (msg) {
            if (!silent && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
            }
          },
        );
      } catch (_) {}

      // 2. Direct Geolocator fallback if LocationService didn't return
      position ??= await _ensureGpsPosition(silent: silent);

      if (position == null) {
        if (!silent && mounted) {
          Navigator.pop(context); // Dismiss dialog if open
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not obtain GPS location. Please check device GPS.')),
          );
        }
        return;
      }

      _latitude = position.latitude;
      _longitude = position.longitude;

      String houseNo = '';
      String streetArea = '';
      String landmark = '';
      String cityState = '';
      String pincode = '';

      // 3. Attempt reverse geocoding via LocationService
      try {
        final addressDetails = await LocationService.reverseGeocode(position.latitude, position.longitude);
        if (addressDetails.houseNo.isNotEmpty) houseNo = addressDetails.houseNo;
        if (addressDetails.streetArea.isNotEmpty) streetArea = addressDetails.streetArea;
        if (addressDetails.landmark.isNotEmpty) landmark = addressDetails.landmark;
        if (addressDetails.cityState.isNotEmpty) cityState = addressDetails.cityState;
        if (addressDetails.pincode.isNotEmpty) pincode = addressDetails.pincode;
      } catch (_) {}

      // 4. Resilient Fallback: If streetArea or cityState is still blank, query reverse geocode API
      if (streetArea.isEmpty || cityState.isEmpty) {
        try {
          final url = Uri.parse(
            'https://nominatim.openstreetmap.org/reverse?format=json&lat=${position.latitude}&lon=${position.longitude}&zoom=18&addressdetails=1',
          );
          final res = await http.get(url, headers: {'User-Agent': 'ParindeyFoodApp/1.0'}).timeout(const Duration(seconds: 5));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body);
            final addr = data['address'] as Map<String, dynamic>?;
            if (addr != null) {
              houseNo = addr['house_number'] ?? addr['building'] ?? houseNo;
              streetArea = [
                addr['road'] ?? addr['suburb'] ?? addr['neighbourhood'] ?? addr['residential'],
                addr['city_district'] ?? addr['subdistrict'],
              ].where((e) => e != null && e.toString().trim().isNotEmpty).join(', ');

              final city = addr['city'] ?? addr['town'] ?? addr['village'] ?? addr['county'] ?? 'Indore';
              final state = addr['state'] ?? 'Madhya Pradesh';
              cityState = '$city, $state';
              pincode = addr['postcode'] ?? pincode;
            }
          }
        } catch (_) {}
      }

      // 5. Update UI controllers
      if (mounted) {
        setState(() {
          if (houseNo.isNotEmpty) _houseNoController.text = houseNo;
          if (streetArea.isNotEmpty) _streetAreaController.text = streetArea;
          if (landmark.isNotEmpty) _landmarkController.text = landmark;
          if (cityState.isNotEmpty) _cityStateController.text = cityState;
          if (pincode.isNotEmpty) _pincodeController.text = pincode;
        });

        final fullAddr = _getFormattedFullAddress();

        // 6. Persist to storage
        await StorageService.setString('userHouseNo', _houseNoController.text.trim());
        await StorageService.setString('userStreetArea', _streetAreaController.text.trim());
        await StorageService.setString('userLandmark', _landmarkController.text.trim());
        await StorageService.setString('userCityState', _cityStateController.text.trim());
        await StorageService.setString('userPincode', _pincodeController.text.trim());
        await StorageService.setString('userAddress', fullAddr);
        await StorageService.setString('userLat', position.latitude.toString());
        await StorageService.setString('userLng', position.longitude.toString());
      }
    } catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to detect location: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (!silent && mounted) {
        Navigator.pop(context); // Dismiss pulse dialog when finished
      }
      if (mounted) {
        setState(() => _isDetectingLocation = false);
      }
    }
  }

  Widget _buildUpsellProgressBanner(PricingQuoteResponse quote) {
    final String? couponMsg = quote.couponUpsellMessage;
    final String? freeDelMsg = quote.freeDeliveryMessage;

    if (couponMsg == null && freeDelMsg == null && quote.amountNeededForNextCoupon <= 0 && quote.amountNeededForFreeDelivery <= 0) {
      return const SizedBox.shrink();
    }

    double progress = 1.0;
    if (quote.nextCouponMinOrder > 0) {
      progress = (quote.foodSubtotal / quote.nextCouponMinOrder).clamp(0.0, 1.0);
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.orange[50],
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.orange[200]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_offer, color: Color(0xFFfc8019), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  couponMsg ?? freeDelMsg ?? 'Unlock extra savings on your order!',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                ),
              ),
            ],
          ),
          if (quote.nextCouponMinOrder > 0 && quote.amountNeededForNextCoupon > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: Colors.orange[100],
                color: const Color(0xFFfc8019),
                minHeight: 6,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Add ₹${quote.amountNeededForNextCoupon.toStringAsFixed(0)} more items',
                  style: const TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Unlock ₹${quote.nextCouponDiscount.toStringAsFixed(0)} OFF (${quote.nextCouponCode ?? "PARINDEY"})',
                  style: const TextStyle(fontSize: 11, color: Color(0xFFfc8019), fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildServiceabilityWarning(PricingQuoteResponse quote) {
    if (quote.serviceable) return const SizedBox.shrink();

    final String message = quote.serviceabilityMessage ??
        'Delivery address is ${quote.distanceKm.toStringAsFixed(1)} km away, which exceeds our max delivery radius of ${quote.maxDeliveryRadiusKm.toStringAsFixed(1)} km.';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red[50],
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.red[200]!),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Location Unserviceable 🛑',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.red),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: const TextStyle(color: Colors.black87, fontSize: 12, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showCouponsBottomSheet(PricingQuoteResponse quote) async {
    final cartState = ref.read(cartProvider);
    if (cartState.restaurantId == null) return;

    final api = ref.read(userApiServiceProvider);
    final coupons = await api.getAvailableCoupons(
      restaurantId: cartState.restaurantId!,
      foodSubtotal: cartState.itemTotal,
    );

    final displayCoupons = coupons.isNotEmpty ? coupons : quote.availableCoupons;

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Apply Coupon & Offers 🏷️', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                  ],
                ),
                if (quote.commissionGapPercent > 0) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.green[50],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '🎉 Extra ${quote.commissionGapPercent.toStringAsFixed(0)}% savings vs other food delivery apps!',
                      style: const TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const Divider(),
                const SizedBox(height: 8),

                if (displayCoupons.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24.0),
                    child: Center(child: Text('No coupons available right now')),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: displayCoupons.length,
                      itemBuilder: (context, index) {
                        final coupon = displayCoupons[index];
                        final isApplied = quote.appliedCouponCode == coupon.code;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: coupon.unlocked ? Colors.white : Colors.grey[50],
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isApplied
                                  ? const Color(0xFF60b246)
                                  : (coupon.unlocked ? const Color(0xFFfc8019) : Colors.grey[300]!),
                              width: isApplied ? 2.0 : 1.0,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: coupon.unlocked ? Colors.orange[50] : Colors.grey[200],
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  coupon.unlocked ? Icons.local_offer : Icons.lock_outline,
                                  color: coupon.unlocked ? const Color(0xFFfc8019) : Colors.grey,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          coupon.code,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 15,
                                            color: coupon.unlocked ? Colors.black : Colors.grey[700],
                                          ),
                                        ),
                                        if (isApplied) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(color: Colors.green[50], borderRadius: BorderRadius.circular(4)),
                                            child: const Text('APPLIED', style: TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 10)),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      coupon.description.isNotEmpty ? coupon.description : 'Get ₹${coupon.discountAmount.toStringAsFixed(0)} OFF on min order ₹${coupon.minOrderAmount.toStringAsFixed(0)}',
                                      style: const TextStyle(color: Colors.black54, fontSize: 12),
                                    ),
                                    if (!coupon.unlocked && coupon.amountToAdd > 0)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(
                                          'Add ₹${coupon.amountToAdd.toStringAsFixed(0)} more items to unlock',
                                          style: const TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.bold, fontSize: 11),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (coupon.unlocked)
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: isApplied ? Colors.red[50] : const Color(0xFFfc8019),
                                    foregroundColor: isApplied ? Colors.red : Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(context);
                                    if (isApplied) {
                                      setState(() => _selectedCouponCode = null);
                                    } else {
                                      setState(() => _selectedCouponCode = coupon.code);
                                    }
                                    _fetchPricingQuote();
                                  },
                                  child: Text(isApplied ? 'REMOVE' : 'APPLY', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _getFormattedFullAddress() {
    final parts = <String>[];
    final h = _houseNoController.text.trim();
    final s = _streetAreaController.text.trim();
    final l = _landmarkController.text.trim();
    final c = _cityStateController.text.trim();
    final p = _pincodeController.text.trim();

    if (h.isNotEmpty) parts.add(h);
    if (s.isNotEmpty) parts.add(s);
    if (l.isNotEmpty) {
      final lower = l.toLowerCase();
      if (lower.startsWith('near') || lower.startsWith('landmark')) {
        parts.add(l);
      } else {
        parts.add('Near $l');
      }
    }
    if (c.isNotEmpty) parts.add(c);
    if (p.isNotEmpty) parts.add('- $p');

    if (parts.isNotEmpty) return parts.join(', ');
    return _isDetectingLocation ? 'Detecting current GPS location...' : 'Tap CHANGE to set delivery address';
  }

  void _showAddressEditBottomSheet() async {
    final selected = await SwiggyAddressModal.showSelectionSheet(context, ref);
    if (selected != null) {
      ref.read(selectedAddressProvider.notifier).selectAddress(selected);
      _nameController.text = selected.receiverName;
      _phoneController.text = selected.receiverPhone;
      if (selected.latitude != null) _latitude = selected.latitude;
      if (selected.longitude != null) _longitude = selected.longitude;
      if (mounted) setState(() {});
    }
  }

  double _calculateDistanceInKm(RestaurantModel? rest) {
    if (_latitude == null || _longitude == null || rest == null) {
      return 2.5; // default fallback distance
    }
    final shopLat = rest.latitude ?? 22.7196;
    final shopLng = rest.longitude ?? 75.8577;

    final meters = Geolocator.distanceBetween(_latitude!, _longitude!, shopLat, shopLng);
    final km = meters / 1000.0;
    return km < 0.5 ? 0.5 : km;
  }

  double _calculateDeliveryFee(double distanceKm) {
    if (distanceKm <= 3.0) {
      return 40.0;
    } else {
      double extraKm = distanceKm - 3.0;
      return 40.0 + (extraKm * 5.0);
    }
  }

  void _showSwiggyOrderSuccessAnimation(OrderResponse order) {
    final int estimatedMins = order.prepTimeMinutes > 0
        ? order.prepTimeMinutes
        : (order.remainingPrepSeconds > 0 ? (order.remainingPrepSeconds / 60).ceil() : 30);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            backgroundColor: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 20, offset: Offset(0, 10))
                ],
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF60b246).withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check_circle, size: 64, color: Color(0xFF60b246)),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'ORDER PLACED!',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.black, letterSpacing: 1),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Order #${order.id.length > 8 ? order.id.substring(0, 8) : order.id}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFfc8019), fontSize: 15),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Sent to restaurant partner live.\nEstimated delivery in ~$estimatedMins mins.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(color: Color(0xFF60b246), strokeWidth: 2.5),
                    ),
                    const SizedBox(height: 6),
                    const Text('Redirecting to Home...', style: TextStyle(color: Colors.grey, fontSize: 11)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const HomeScreen()),
              (route) => false,
        );
      }
    });
  }

  Future<void> _placeOrder(double computedTotal) async {
    FocusScope.of(context).unfocus();

    final cartState = ref.read(cartProvider);
    if (cartState.items.isEmpty || cartState.restaurantId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your cart is empty')),
      );
      return;
    }

    final savedAddresses = ref.read(savedAddressesProvider);
    final selectedAddress = ref.read(selectedAddressProvider);
    final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

    final authState = ref.read(authProvider);
    final name = activeAddress?.receiverName ?? (_nameController.text.trim().isNotEmpty ? _nameController.text.trim() : (authState.name ?? 'Customer'));
    final phone = activeAddress?.receiverPhone ?? (_phoneController.text.trim().isNotEmpty ? _phoneController.text.trim() : (authState.phone ?? ''));
    final fullAddress = activeAddress?.fullAddress ?? _getFormattedFullAddress();

    if (fullAddress.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select or add a delivery address')),
      );
      _showAddressEditBottomSheet();
      return;
    }

    final quote = _pricingQuote;
    if (quote != null && !quote.serviceable) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(quote.serviceabilityMessage ?? 'Delivery address is out of max delivery range'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final double finalLat = activeAddress?.latitude ?? _latitude ?? 22.7196;
    final double finalLng = activeAddress?.longitude ?? _longitude ?? 75.8577;

    setState(() => _isPlacingOrder = true);

    try {
      final orderRequest = OrderRequest(
        restaurantId: cartState.restaurantId!,
        customerName: name,
        customerPhone: phone,
        deliveryAddress: fullAddress,
        latitude: finalLat,
        longitude: finalLng,
        paymentMethod: 'ONLINE',
        totalAmount: quote?.grandTotal ?? computedTotal,
        items: cartState.items.values.toList(),
        couponCode: _selectedCouponCode ?? quote?.appliedCouponCode,
        applyCoupon: true,
        useServerPricing: true,
      );

      final api = ref.read(userApiServiceProvider);
      final createdOrder = await api.placeOrder(orderRequest);

      // Save granular address to StorageService
      await StorageService.setString('userHouseNo', _houseNoController.text.trim());
      await StorageService.setString('userStreetArea', _streetAreaController.text.trim());
      await StorageService.setString('userLandmark', _landmarkController.text.trim());
      await StorageService.setString('userCityState', _cityStateController.text.trim());
      await StorageService.setString('userPincode', _pincodeController.text.trim());
      await StorageService.setString('userAddress', fullAddress);

      // Set Active Order and Clear Cart
      ref.read(activeOrderProvider.notifier).setActiveOrder(createdOrder);
      ref.read(cartProvider.notifier).clearCart();

      setState(() => _isPlacingOrder = false);

      if (mounted) {
        _showSwiggyOrderSuccessAnimation(createdOrder);
      }
    } catch (e) {
      setState(() => _isPlacingOrder = false);
      if (mounted) {
        String msg = e is UserApiException ? e.message : e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Order failed: $msg'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartState = ref.watch(cartProvider);
    final savedAddresses = ref.watch(savedAddressesProvider);
    final selectedAddress = ref.watch(selectedAddressProvider);
    final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

    final quote = _pricingQuote ?? PricingQuoteResponse(foodSubtotal: cartState.itemTotal, grandTotal: cartState.itemTotal + 35.0 + 8.0 + (cartState.itemTotal * 0.05));
    final bool isUnserviceable = quote.serviceable == false;

    if (cartState.items.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Checkout', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          backgroundColor: Colors.white,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.black),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.shopping_cart_outlined, size: 80, color: Colors.grey[400]),
              const SizedBox(height: 16),
              const Text('Your cart is empty', style: TextStyle(fontSize: 18, color: Colors.grey, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Good food is always waiting for you', style: TextStyle(color: Colors.grey)),
              const SizedBox(height: 24),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFfc8019)),
                onPressed: () => Navigator.pop(context),
                child: const Text('BROWSE RESTAURANTS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: Text(
          cartState.restaurantName ?? 'Checkout',
          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Restaurant Name Banner
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(Icons.storefront, color: Color(0xFFfc8019), size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Ordering from', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        Text(
                          cartState.restaurantName ?? 'Restaurant',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.black),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Upsell Progress Banner (Coupon / Free Delivery)
            if (_pricingQuote != null) _buildUpsellProgressBanner(_pricingQuote!),

            // Serviceability Warning Banner
            if (_pricingQuote != null && !quote.serviceable) _buildServiceabilityWarning(_pricingQuote!),

            // Delivery Address Summary Card
            Builder(
              builder: (context) {
                final String displayLabel = activeAddress != null ? activeAddress.label.toUpperCase() : 'HOME';
                final String displayFullAddr = activeAddress != null ? activeAddress.fullAddress : _getFormattedFullAddress();
                final String displayContact = activeAddress != null
                    ? '${activeAddress.receiverName} • +91 ${activeAddress.receiverPhone}'
                    : '${_nameController.text.isEmpty ? 'User' : _nameController.text} • +91 ${_phoneController.text.isEmpty ? '...' : _phoneController.text}';

                IconData labelIcon = Icons.home_filled;
                Color badgeBg = const Color(0xFFFFF3E0);
                Color iconColor = const Color(0xFFfc8019);

                if (activeAddress != null) {
                  if (activeAddress.label.toUpperCase() == 'WORK') {
                    labelIcon = Icons.work_rounded;
                    badgeBg = Colors.blue[50]!;
                    iconColor = Colors.blue;
                  } else if (activeAddress.label.toUpperCase() == 'OTHER') {
                    labelIcon = Icons.location_on_rounded;
                    badgeBg = Colors.purple[50]!;
                    iconColor = Colors.purple;
                  }
                }

                return Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(labelIcon, color: iconColor, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text('Delivery Address ($displayLabel)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  displayFullAddr,
                                  style: const TextStyle(color: Colors.black54, fontSize: 13, height: 1.3),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              await SwiggyAddressModal.showSelectionSheet(context, ref);
                              _fetchPricingQuote();
                            },
                            child: const Text('CHANGE', style: TextStyle(color: Color(0xFFfc8019), fontWeight: FontWeight.bold, fontSize: 13)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: () async {
                          await SwiggyAddressModal.showSelectionSheet(context, ref);
                          _fetchPricingQuote();
                        },
                        child: Row(
                          children: [
                            const Icon(Icons.person_outline, size: 16, color: Colors.grey),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                displayContact,
                                style: const TextStyle(color: Colors.black87, fontSize: 13, fontWeight: FontWeight.w500),
                              ),
                            ),
                            const Icon(Icons.edit_outlined, size: 16, color: Color(0xFFfc8019)),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            // Order Items List
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Your Items', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      TextButton(
                        onPressed: () {
                          ref.read(cartProvider.notifier).clearCart();
                          _fetchPricingQuote();
                        },
                        child: const Text('Clear Cart', style: TextStyle(color: Colors.red)),
                      )
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...cartState.items.values.map((item) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        children: [
                          Icon(
                            Icons.circle,
                            color: item.isVeg ? Colors.green[700] : Colors.red[700],
                            size: 14,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.dishName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                Text('₹${item.unitPrice.toStringAsFixed(0)} each', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                              ],
                            ),
                          ),
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.grey[300]!),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.remove, size: 16, color: Colors.green),
                                  onPressed: () {
                                    ref.read(cartProvider.notifier).decrementQuantity(item.dishId);
                                    _fetchPricingQuote();
                                  },
                                ),
                                Text('${item.quantity}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                                IconButton(
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.add, size: 16, color: Colors.green),
                                  onPressed: () {
                                    ref.read(cartProvider.notifier).incrementQuantity(item.dishId);
                                    _fetchPricingQuote();
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          Text('₹${item.totalPrice.toStringAsFixed(0)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    );
                  }).toList(),
                ],
              ),
            ),

            // Coupons & Offers Card
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              margin: const EdgeInsets.only(bottom: 12),
              child: InkWell(
                onTap: () => _showCouponsBottomSheet(quote),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Colors.orange[50], borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.local_offer, color: Color(0xFFfc8019), size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            quote.appliedCouponCode != null && quote.appliedCouponCode!.isNotEmpty
                                ? 'Coupon ${quote.appliedCouponCode} Applied 🎉'
                                : 'Apply Coupon & Offers',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: quote.appliedCouponCode != null && quote.appliedCouponCode!.isNotEmpty
                                  ? const Color(0xFF60b246)
                                  : Colors.black87,
                            ),
                          ),
                          Text(
                            quote.couponDiscount > 0
                                ? 'Saving ₹${quote.couponDiscount.toStringAsFixed(0)} on this order'
                                : 'Save extra with coupons and bank offers',
                            style: const TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
              ),
            ),

            // Live Bill Details
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Bill Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      if (quote.commissionGapPercent > 0)
                        Text(
                          'Save ${quote.commissionGapPercent.toStringAsFixed(0)}% vs other apps',
                          style: const TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 11),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Item Total
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Item Total (Food Subtotal)', style: TextStyle(color: Colors.black87, fontSize: 13)),
                      Text('₹${quote.foodSubtotal.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                    ],
                  ),

                  // Packaging Charge
                  if (quote.packagingCharge > 0) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Packaging Charge', style: TextStyle(color: Colors.black87, fontSize: 13)),
                        Text('₹${quote.packagingCharge.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ],

                  // Delivery Fee
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Text('Delivery Fee ', style: TextStyle(color: Colors.black87, fontSize: 13)),
                          if (quote.distanceKm > 0) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: Colors.orange[50], borderRadius: BorderRadius.circular(4)),
                              child: Text(
                                '${quote.distanceKm.toStringAsFixed(1)} km',
                                style: const TextStyle(fontSize: 11, color: Color(0xFFfc8019), fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ],
                      ),
                      quote.deliveryFee == 0
                          ? const Text('FREE', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF60b246), fontSize: 13))
                          : Text('₹${quote.deliveryFee.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                    ],
                  ),

                  // Long Distance Fee
                  if (quote.longDistanceFee > 0) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Long Distance Fee', style: TextStyle(color: Colors.black87, fontSize: 13)),
                        Text('₹${quote.longDistanceFee.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ],

                  // Platform Fee
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Platform Fee', style: TextStyle(color: Colors.black87, fontSize: 13)),
                      Text('₹${quote.platformFee.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                    ],
                  ),

                  // GST Taxes
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('GST Taxes (${quote.gstRatePercent.toStringAsFixed(0)}%)', style: const TextStyle(color: Colors.black87, fontSize: 13)),
                      Text('₹${quote.gstAmount.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                    ],
                  ),

                  // Coupon Discount
                  if (quote.couponDiscount > 0) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Coupon Discount (${quote.appliedCouponCode ?? "Applied"})', style: const TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 13)),
                        Text('-₹${quote.couponDiscount.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF60b246), fontSize: 13)),
                      ],
                    ),
                  ],

                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Divider(),
                  ),

                  // Grand Total
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('To Pay', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                      Text('₹${quote.grandTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Colors.black)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomSheet: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 10, offset: const Offset(0, -5))
          ],
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('₹${quote.grandTotal.toStringAsFixed(0)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const Text('ONLINE PAYMENT', style: TextStyle(fontSize: 11, color: Color(0xFFfc8019), fontWeight: FontWeight.bold)),
                ],
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: isUnserviceable ? Colors.grey[400] : const Color(0xFF60b246),
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: (_isPlacingOrder || isUnserviceable) ? null : () => _placeOrder(quote.grandTotal),
                child: _isPlacingOrder
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : Text(
                        isUnserviceable ? 'UNSERVICEABLE' : 'PROCEED TO PAY',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}