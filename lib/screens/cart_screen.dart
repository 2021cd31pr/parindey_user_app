import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/coupon_model.dart';
import '../models/order_model.dart';
import '../models/pricing_quote_model.dart';
import '../providers/app_providers.dart';
import '../services/storage_service.dart';
import '../services/user_api_service.dart';
import '../widgets/shimmer_loading.dart';
import '../widgets/swiggy_address_modal.dart';
import '../theme/app_colors.dart';
import 'home_screen.dart';
import 'order_tracking_screen.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();

  final TextEditingController _houseNoController = TextEditingController();
  final TextEditingController _streetAreaController = TextEditingController();
  final TextEditingController _landmarkController = TextEditingController();
  final TextEditingController _cityStateController = TextEditingController();
  final TextEditingController _pincodeController = TextEditingController();

  bool _isPlacingOrder = false;
  double? _latitude;
  double? _longitude;

  PricingQuoteResponse? _pricingQuote;
  bool _isLoadingQuote = false;
  bool _isTaxesExpanded = false;
  String? _selectedCouponCode;

  String _paymentMethod = 'ONLINE'; // 'ONLINE' or 'COD'
  String? _cachedRequestId;
  String? _currentCheckoutId;
  late Razorpay _razorpay;

  Timer? _quoteDebounceTimer;
  Timer? _successRedirectTimer;
  int _quoteRequestSeq = 0;

  @override
  void initState() {
    super.initState();
    _loadSavedUserData();
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchPricingQuote();
    });
  }

  @override
  void dispose() {
    _razorpay.clear();
    _quoteDebounceTimer?.cancel();
    _successRedirectTimer?.cancel();
    _nameController.dispose();
    _phoneController.dispose();
    _houseNoController.dispose();
    _streetAreaController.dispose();
    _landmarkController.dispose();
    _cityStateController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) async {
    if (_currentCheckoutId != null) {
      await _verifyAndCompleteCheckout(_currentCheckoutId!);
    }
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    if (mounted) setState(() => _isPlacingOrder = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Payment failed: ${response.message}'), backgroundColor: Colors.red),
    );
  }

  void _handleExternalWallet(ExternalWalletResponse response) {}

  Future<void> _verifyAndCompleteCheckout(String checkoutId) async {
    if (!mounted) return;
    setState(() => _isPlacingOrder = true);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(color: Color(0xFFfc8019)),
              SizedBox(width: 20),
              Text('Verifying payment...'),
            ],
          ),
        ),
      ),
    );

    try {
      final api = ref.read(userApiServiceProvider);
      int attempts = 0;
      Map<String, dynamic> res = {};

      while (attempts < 6) {
        res = await api.refreshRazorpayCheckout(checkoutId);
        final status = res['status']?.toString().toUpperCase() ?? '';
        if (status == 'PAID' && res['orderId'] != null) {
          break;
        }
        await Future.delayed(const Duration(seconds: 2));
        attempts++;
      }

      if (Navigator.canPop(context)) Navigator.pop(context);

      final status = res['status']?.toString().toUpperCase() ?? '';
      final orderId = res['orderId']?.toString();

      if (status == 'PAID' && orderId != null && orderId.isNotEmpty) {
        final orderDetails = await api.getOrderById(orderId);
        ref.read(activeOrderProvider.notifier).setActiveOrder(orderDetails);
        ref.read(cartProvider.notifier).clearCart();
        _cachedRequestId = null;

        if (mounted) {
          setState(() => _isPlacingOrder = false);
          _showSwiggyOrderSuccessAnimation(orderDetails);
        }
      } else {
        if (mounted) {
          setState(() => _isPlacingOrder = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Payment verification pending. Check My Orders.'), backgroundColor: Colors.orange),
          );
        }
      }
    } catch (e) {
      if (Navigator.canPop(context)) Navigator.pop(context);
      if (mounted) {
        setState(() => _isPlacingOrder = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Payment verification error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _schedulePricingQuote() {
    _quoteDebounceTimer?.cancel();
    if (mounted && !_isLoadingQuote) {
      setState(() => _isLoadingQuote = true);
    }
    _quoteDebounceTimer = Timer(const Duration(milliseconds: 220), () {
      _fetchPricingQuote();
    });
  }

  Future<void> _fetchPricingQuote() async {
    _quoteDebounceTimer?.cancel();
    final cartState = ref.read(cartProvider);
    if (cartState.restaurantId == null || cartState.items.isEmpty) {
      if (mounted) {
        setState(() {
          _pricingQuote = null;
          _isLoadingQuote = false;
        });
      }
      return;
    }

    final int reqSeq = ++_quoteRequestSeq;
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

      if (!mounted || reqSeq != _quoteRequestSeq) return;

      setState(() {
        _pricingQuote = quote;
        if (quote.appliedCouponCode != null && quote.appliedCouponCode!.isNotEmpty) {
          _selectedCouponCode = quote.appliedCouponCode;
        }
        _isLoadingQuote = false;
      });
    } catch (_) {
      if (mounted && reqSeq == _quoteRequestSeq) {
        setState(() => _isLoadingQuote = false);
      }
    }
  }

  Future<void> _loadSavedUserData() async {
    final authState = ref.read(authProvider);
    _nameController.text = (authState.name != null && authState.name!.isNotEmpty)
        ? authState.name!
        : 'User';
    _phoneController.text = (authState.phone != null && authState.phone!.isNotEmpty)
        ? authState.phone!
        : '';

    final results = await Future.wait<String?>([
      StorageService.getString('userHouseNo'),
      StorageService.getString('userStreetArea'),
      StorageService.getString('userLandmark'),
      StorageService.getString('userCityState'),
      StorageService.getString('userPincode'),
      StorageService.getString('userLat'),
      StorageService.getString('userLng'),
    ]);

    final hNo = results[0];
    final stArea = results[1];
    final lm = results[2];
    final cState = results[3];
    final pin = results[4];
    final savedLat = results[5];
    final savedLng = results[6];

    if (savedLat != null && savedLng != null) {
      _latitude = double.tryParse(savedLat);
      _longitude = double.tryParse(savedLng);
    }

    final isDummyAddress = stArea == 'LIG Square, Ambedkar Nagar' ||
        stArea == 'Vijay Nagar' ||
        stArea == 'Unnamed Road';

    if (!isDummyAddress && stArea != null && stArea.isNotEmpty) {
      if (hNo != null) _houseNoController.text = hNo;
      _streetAreaController.text = stArea;
      if (lm != null) _landmarkController.text = lm;
      if (cState != null) _cityStateController.text = cState;
      if (pin != null) _pincodeController.text = pin;
      if (mounted) setState(() {});
    }
  }

  Widget _buildUpsellProgressBanner(PricingQuoteResponse quote) {
    final String? couponMsg = quote.couponUpsellMessage;
    final double discount = quote.couponDiscount;
    final String? appliedCode = quote.appliedCouponCode;

    return InkWell(
      onTap: () => _showCouponsBottomSheet(quote),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.lightAmberTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderAmberTint),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('🎉 ', style: TextStyle(fontSize: 18)),
                Expanded(
                  child: Text(
                    discount > 0 && appliedCode != null
                        ? '$appliedCode Applied • You saved ₹${discount.toStringAsFixed(2)}! 🎉'
                        : (couponMsg ?? 'Unlock extra savings with coupons!'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                  ),
                ),
              ],
            ),
            if (quote.nextCouponMinOrder > 0 && quote.amountNeededForNextCoupon > 0) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  tween: Tween<double>(begin: 0, end: (quote.foodSubtotal / quote.nextCouponMinOrder).clamp(0.0, 1.0)),
                  builder: (context, value, _) => LinearProgressIndicator(
                    value: value,
                    backgroundColor: AppColors.lightAmberTint,
                    color: AppColors.royalNavy,
                    minHeight: 5,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Add ₹${quote.amountNeededForNextCoupon.toStringAsFixed(0)} more food to unlock ₹${quote.nextCouponDiscount.toStringAsFixed(0)} OFF (${quote.nextCouponCode ?? "PARINDEY75"})',
                      style: const TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.w500),
                    ),
                  ),
                  const Icon(Icons.info_outline, size: 14, color: Colors.grey),
                ],
              ),
            ],
          ],
        ),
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
                const Text('Out of Delivery Range', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red, fontSize: 14)),
                const SizedBox(height: 2),
                Text(message, style: const TextStyle(color: Colors.black87, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showCouponsBottomSheet(PricingQuoteResponse quote) {
    final cartState = ref.read(cartProvider);
    if (cartState.restaurantId == null) return;

    List<CouponModel> displayCoupons = List<CouponModel>.from(quote.availableCoupons);
    bool isLoading = displayCoupons.isEmpty;
    bool fetchTriggered = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            if (!fetchTriggered) {
              fetchTriggered = true;
              final api = ref.read(userApiServiceProvider);
              api
                  .getAvailableCoupons(
                    restaurantId: cartState.restaurantId!,
                    foodSubtotal: cartState.itemTotal,
                  )
                  .then((freshCoupons) {
                if (!sheetContext.mounted) return;
                setSheetState(() {
                  if (freshCoupons.isNotEmpty) {
                    displayCoupons = freshCoupons;
                  }
                  isLoading = false;
                });
              }).catchError((_) {
                if (!sheetContext.mounted) return;
                setSheetState(() => isLoading = false);
              });
            }

            return Container(
              padding: const EdgeInsets.all(20),
              constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * 0.72),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Apply Coupon & Offers 🏷️', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(sheetContext)),
                    ],
                  ),
                  if (isLoading && displayCoupons.isNotEmpty) ...[
                    const LinearProgressIndicator(minHeight: 2, color: Color(0xFFfc8019)),
                    const SizedBox(height: 8),
                  ] else
                    const SizedBox(height: 8),

                  if (isLoading && displayCoupons.isEmpty)
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: 3,
                        itemBuilder: (_, __) => Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.grey[200]!),
                          ),
                          child: const Row(
                            children: [
                              ShimmerWidget.rectangular(width: 40, height: 40),
                              SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ShimmerWidget.rectangular(width: 110, height: 14),
                                    SizedBox(height: 8),
                                    ShimmerWidget.rectangular(width: double.infinity, height: 12),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (displayCoupons.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Center(child: Text('No coupons available right now')),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: displayCoupons.length,
                        itemBuilder: (_, index) {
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
                                    : (coupon.unlocked ? AppColors.royalNavy : Colors.grey[300]!),
                                width: isApplied ? 2.0 : 1.0,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: coupon.unlocked ? AppColors.lightBlueTint : Colors.grey[200],
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    coupon.unlocked ? Icons.local_offer : Icons.lock_outline,
                                    color: coupon.unlocked ? AppColors.royalNavy : Colors.grey,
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
                                        coupon.description.isNotEmpty
                                            ? coupon.description
                                            : 'Get ₹${coupon.discountAmount.toStringAsFixed(0)} OFF on min order ₹${coupon.minOrderAmount.toStringAsFixed(0)}',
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
                                      Navigator.pop(sheetContext);
                                      setState(() {
                                        _selectedCouponCode = isApplied ? null : coupon.code;
                                      });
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
            );
          },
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
    return 'Tap CHANGE to set delivery address';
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
      _fetchPricingQuote();
    }
  }

  void _navigateToTracking(OrderResponse order) {
    _successRedirectTimer?.cancel();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (route) => false,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderTrackingScreen(orderId: order.id, order: order),
      ),
    );
  }

  void _showSwiggyOrderSuccessAnimation(OrderResponse order) {
    int cancelSeconds = 6;
    Timer? cancelTimer;
    bool isCancelled = false;
    bool isConfirmed = false;

    void goTracking() {
      cancelTimer?.cancel();
      if (!mounted) return;
      _navigateToTracking(order);
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            cancelTimer ??= Timer.periodic(const Duration(seconds: 1), (timer) {
              if (cancelSeconds > 1) {
                setDialogState(() {
                  cancelSeconds--;
                });
              } else {
                timer.cancel();
                setDialogState(() {
                  isConfirmed = true;
                });

                // Clear Cart & Set Active Order AFTER 6s Countdown Completes!
                ref.read(activeOrderProvider.notifier).setActiveOrder(order);
                ref.read(cartProvider.notifier).clearCart();

                Future.delayed(const Duration(milliseconds: 1000), () {
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  goTracking();
                });
              }
            });

            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              backgroundColor: Colors.white,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!isConfirmed && !isCancelled) ...[
                      // Zomato-Style 6-Second Countdown Ring
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 90,
                            height: 90,
                            child: CircularProgressIndicator(
                              value: (7 - cancelSeconds) / 6.0,
                              strokeWidth: 7,
                              color: const Color(0xFFfc8019),
                              backgroundColor: Colors.orange[100],
                            ),
                          ),
                          Text(
                            '${cancelSeconds}s',
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Color(0xFFfc8019)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'PLACING YOUR ORDER... ⌛',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.black87),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Order #${order.id.length > 8 ? order.id.substring(0, 8).toUpperCase() : order.id.toUpperCase()}',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFfc8019), fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Sending order to restaurant partner...\nYou can cancel within 6 seconds if placed by mistake.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey, fontSize: 12.5, height: 1.4),
                      ),
                      const SizedBox(height: 24),

                      // Cancel Order Button
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red, width: 1.5),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.cancel_outlined, size: 20),
                          label: Text('CANCEL ORDER (${cancelSeconds}s)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          onPressed: () async {
                            cancelTimer?.cancel();
                            setDialogState(() => isCancelled = true);

                            try {
                              final api = ref.read(userApiServiceProvider);
                              await api.cancelOrder(order.id);
                            } catch (_) {}

                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Order cancelled successfully. Items remain in your cart.'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ] else ...[
                      // Confirmed Success State
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF60b246).withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check_circle_rounded, size: 68, color: Color(0xFF60b246)),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'ORDER CONFIRMED! 🎉',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.black87),
                      ),
                      const SizedBox(height: 6),
                      const Text('Opening live order tracking...', style: TextStyle(color: Colors.grey, fontSize: 13)),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showPaymentMethodPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Select Payment Method', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.grey),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                  const SizedBox(height: 16),

                  // Option 1: Razorpay
                  InkWell(
                    onTap: () {
                      setState(() => _paymentMethod = 'ONLINE');
                      setModalState(() {});
                      Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _paymentMethod == 'ONLINE' ? const Color(0xFFFFF3E0) : Colors.grey[50],
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _paymentMethod == 'ONLINE' ? const Color(0xFFfc8019) : Colors.grey[200]!,
                          width: _paymentMethod == 'ONLINE' ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: Colors.orange[50], borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.credit_card, color: Color(0xFFfc8019), size: 22),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: const [
                                Text('Razorpay Prepaid (UPI, Cards, NetBanking)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87)),
                                SizedBox(height: 2),
                                Text('Instant confirmation • Google Pay, PhonePe, Cards', style: TextStyle(color: Colors.grey, fontSize: 11)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            _paymentMethod == 'ONLINE' ? Icons.check_circle : Icons.circle_outlined,
                            color: _paymentMethod == 'ONLINE' ? const Color(0xFFfc8019) : Colors.grey[400],
                            size: 22,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Option 2: Cash on Delivery
                  InkWell(
                    onTap: () {
                      setState(() => _paymentMethod = 'COD');
                      setModalState(() {});
                      Navigator.pop(ctx);
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _paymentMethod == 'COD' ? Colors.green[50] : Colors.grey[50],
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _paymentMethod == 'COD' ? const Color(0xFF60b246) : Colors.grey[200]!,
                          width: _paymentMethod == 'COD' ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: Colors.green[50], borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.money, color: Color(0xFF60b246), size: 22),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: const [
                                Text('Cash on Delivery (COD)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black87)),
                                SizedBox(height: 2),
                                Text('Pay via Cash or UPI on delivery', style: TextStyle(color: Colors.grey, fontSize: 11)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            _paymentMethod == 'COD' ? Icons.check_circle : Icons.circle_outlined,
                            color: _paymentMethod == 'COD' ? const Color(0xFF60b246) : Colors.grey[400],
                            size: 22,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            );
          },
        );
      },
    );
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
    final name = activeAddress?.receiverName ??
        (_nameController.text.trim().isNotEmpty ? _nameController.text.trim() : (authState.name ?? 'Customer'));
    final phone = activeAddress?.receiverPhone ??
        (_phoneController.text.trim().isNotEmpty ? _phoneController.text.trim() : (authState.phone ?? ''));
    final fullAddress = activeAddress?.fullAddress ?? _getFormattedFullAddress();

    if (fullAddress.trim().isEmpty || fullAddress.startsWith('Tap CHANGE')) {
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
        addressId: activeAddress?.id,
        latitude: finalLat,
        longitude: finalLng,
        paymentMethod: _paymentMethod,
        totalAmount: quote?.grandTotal ?? computedTotal,
        items: cartState.items.values.toList(),
        couponCode: _selectedCouponCode ?? quote?.appliedCouponCode,
        applyCoupon: true,
        useServerPricing: true,
      );

      final api = ref.read(userApiServiceProvider);

      if (_paymentMethod == 'COD') {
        final createdOrder = await api.placeOrder(orderRequest);

        await Future.wait([
          StorageService.setString('userHouseNo', _houseNoController.text.trim()),
          StorageService.setString('userStreetArea', _streetAreaController.text.trim()),
          StorageService.setString('userLandmark', _landmarkController.text.trim()),
          StorageService.setString('userCityState', _cityStateController.text.trim()),
          StorageService.setString('userPincode', _pincodeController.text.trim()),
          StorageService.setString('userAddress', fullAddress),
        ]);

        ref.read(activeOrderProvider.notifier).setActiveOrder(createdOrder);
        ref.read(cartProvider.notifier).clearCart();

        if (!mounted) return;
        setState(() => _isPlacingOrder = false);
        _showSwiggyOrderSuccessAnimation(createdOrder);
      } else {
        // ONLINE via Razorpay Standard Checkout
        _cachedRequestId ??= const Uuid().v4();
        final checkoutRes = await api.initiateRazorpayCheckout(_cachedRequestId!, orderRequest);

        final checkoutId = checkoutRes['id']?.toString() ?? '';
        final keyId = checkoutRes['keyId']?.toString() ?? '';
        final razorpayOrderId = checkoutRes['razorpayOrderId']?.toString() ?? '';
        final amountPaise = (checkoutRes['amountPaise'] as num?)?.toInt() ?? ((quote?.grandTotal ?? computedTotal) * 100).toInt();
        final currency = checkoutRes['currency']?.toString() ?? 'INR';
        final initialStatus = checkoutRes['status']?.toString() ?? 'PENDING';

        if (initialStatus == 'PAID' && checkoutRes['orderId'] != null) {
          await _verifyAndCompleteCheckout(checkoutId);
          return;
        }

        final options = {
          'key': keyId,
          'amount': amountPaise,
          'name': 'Parindey Foods',
          'description': 'Food Order Payment',
          'order_id': razorpayOrderId,
          'currency': currency,
          'prefill': {'contact': phone, 'email': authState.email ?? ''},
          'theme': {'color': '#fc8019'},
        };

        _currentCheckoutId = checkoutId;
        _razorpay.open(options);
        if (mounted) setState(() => _isPlacingOrder = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isPlacingOrder = false);
        final msg = e is UserApiException ? e.message : e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Order failed: $msg'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _buildBillShimmerCard() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 12),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerWidget.rectangular(width: 110, height: 18),
              ShimmerWidget.rectangular(width: 120, height: 14),
            ],
          ),
          SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerWidget.rectangular(width: 160, height: 14),
              ShimmerWidget.rectangular(width: 55, height: 14),
            ],
          ),
          SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerWidget.rectangular(width: 130, height: 14),
              ShimmerWidget.rectangular(width: 45, height: 14),
            ],
          ),
          SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerWidget.rectangular(width: 110, height: 14),
              ShimmerWidget.rectangular(width: 50, height: 14),
            ],
          ),
          SizedBox(height: 16),
          Divider(),
          SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ShimmerWidget.rectangular(width: 80, height: 20),
              ShimmerWidget.rectangular(width: 75, height: 20),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDishThumbnail(String? imageUrl) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 46,
        height: 46,
        color: const Color(0xFFF5F6F8),
        child: imageUrl != null && imageUrl.isNotEmpty
            ? Image.network(
                imageUrl,
                width: 46,
                height: 46,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Icon(Icons.fastfood_rounded, color: Colors.grey[400], size: 22),
              )
            : Icon(Icons.fastfood_rounded, color: Colors.grey[400], size: 22),
      ),
    );
  }

  Widget _buildVegSquare(bool isVeg) {
    final Color c = isVeg ? const Color(0xFF2E7D32) : const Color(0xFFC62828);
    return Container(
      width: 13,
      height: 13,
      decoration: BoxDecoration(
        border: Border.all(color: c, width: 1.3),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Center(
        child: Container(
          width: 6.5,
          height: 6.5,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cartState = ref.watch(cartProvider);
    final savedAddresses = ref.watch(savedAddressesProvider);
    final selectedAddress = ref.watch(selectedAddressProvider);
    final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

    final quote = _pricingQuote ??
        PricingQuoteResponse(
          foodSubtotal: cartState.itemTotal,
          baseDeliveryFee: 35.0,
          deliveryFee: 35.0,
          grandTotal: cartState.itemTotal + 35.0 + 8.0 + (cartState.itemTotal * 0.05),
        );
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

    return Stack(
      children: [
        Scaffold(
          backgroundColor: Colors.grey[100],
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Checkout', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 18)),
                Text(
                  'Ordering from ${cartState.restaurantName ?? "Restaurant"} • 25-30 mins',
                  style: const TextStyle(color: Colors.grey, fontSize: 12, fontWeight: FontWeight.normal),
                ),
              ],
            ),
            backgroundColor: Colors.white,
            elevation: 0,
            iconTheme: const IconThemeData(color: Colors.black),
            actions: [
              IconButton(
                icon: const Icon(Icons.help_outline, color: Colors.black, size: 22),
                onPressed: () {},
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 112),
            child: Column(
              children: [
                // 1. Delivery Address Summary Card (FIRST in Checkout)
                Builder(
                  builder: (context) {
                    final String displayLabel = activeAddress != null ? activeAddress.label.toUpperCase() : 'HOME';
                    final String displayFullAddr = activeAddress != null ? activeAddress.fullAddress : _getFormattedFullAddress();
                    final String displayContact = activeAddress != null
                        ? '${activeAddress.receiverName} • +91 ${activeAddress.receiverPhone}'
                        : '${_nameController.text.isEmpty ? 'User' : _nameController.text} • +91 ${_phoneController.text.isEmpty ? '...' : _phoneController.text}';

                    IconData labelIcon = Icons.home_filled;
                    Color badgeBg = AppColors.lightBlueTint;
                    Color iconColor = AppColors.royalNavy;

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
                                        const Text('Deliver to ', style: TextStyle(color: Colors.grey, fontSize: 12)),
                                        Text(
                                          displayLabel,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.black),
                                        ),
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
                                child: const Text('CHANGE', style: TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold, fontSize: 13)),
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
                                const Icon(Icons.edit_outlined, size: 16, color: AppColors.royalNavy),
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
                          Text(
                            'Your Items (${cartState.items.values.fold<int>(0, (s, i) => s + i.quantity)})',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          TextButton(
                            onPressed: () {
                              ref.read(cartProvider.notifier).clearCart();
                              _fetchPricingQuote();
                            },
                            child: const Text('Clear Cart', style: TextStyle(color: Colors.red)),
                          )
                        ],
                      ),
                      const SizedBox(height: 10),
                      ...cartState.items.values.map((item) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(
                            children: [
                              _buildDishThumbnail(item.imageUrl),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        _buildVegSquare(item.isVeg),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            item.dishName,
                                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (item.variantName != null && item.variantName!.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        'Option: ${item.variantName}',
                                        style: const TextStyle(color: AppColors.royalNavy, fontSize: 11, fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                    if (item.addonNames.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        'Add-ons: ${item.addonNames.join(", ")}',
                                        style: const TextStyle(color: Colors.black54, fontSize: 11),
                                      ),
                                    ],
                                    const SizedBox(height: 2),
                                    Text('₹${item.unitPrice.toStringAsFixed(0)} each', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey[300]!),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    IconButton(
                                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(Icons.remove, size: 16, color: Colors.green),
                                      onPressed: () {
                                        ref.read(cartProvider.notifier).decrementQuantity(item.itemKey);
                                        _schedulePricingQuote();
                                      },
                                    ),
                                    AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 180),
                                      transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                                      child: Text(
                                        '${item.quantity}',
                                        key: ValueKey('${item.itemKey}-${item.quantity}'),
                                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                                      ),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(Icons.add, size: 16, color: Colors.green),
                                      onPressed: () {
                                        ref.read(cartProvider.notifier).incrementQuantity(item.itemKey);
                                        _schedulePricingQuote();
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 54,
                                child: Text(
                                  '₹${item.totalPrice.toStringAsFixed(0)}',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),

                // 3. Upsell Progress Banner / Coupon Banner
                if (_isLoadingQuote && _pricingQuote == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: ShimmerWidget.rectangular(height: 64),
                  )
                else if (_pricingQuote != null)
                  _buildUpsellProgressBanner(_pricingQuote!),

                if (_pricingQuote != null && !quote.serviceable) _buildServiceabilityWarning(_pricingQuote!),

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
                          decoration: BoxDecoration(color: AppColors.lightBlueTint, borderRadius: const BorderRadius.all(Radius.circular(8))),
                          child: Icon(Icons.local_offer, color: AppColors.royalNavy, size: 20),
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
                                    : 'Save extra with coupons and offers',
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

                // Bill Details Card (or shimmer while first quote loads)
                if (_isLoadingQuote && _pricingQuote == null)
                  _buildBillShimmerCard()
                else
                  Container(
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_isLoadingQuote)
                          const LinearProgressIndicator(
                            minHeight: 2.5,
                            color: Color(0xFFfc8019),
                            backgroundColor: Color(0xFFFFF3E0),
                          ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Bill Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                  if (_isLoadingQuote)
                                    const Text(
                                      'Updating bill...',
                                      style: TextStyle(color: Color(0xFFfc8019), fontWeight: FontWeight.w600, fontSize: 11),
                                    )
                                  else if (quote.commissionGapPercent > 0)
                                    Text(
                                      'Save ${quote.commissionGapPercent.toStringAsFixed(0)}% vs other apps',
                                      style: const TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 11),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Item Total', style: TextStyle(color: Colors.black87, fontSize: 13)),
                                  Text('₹${quote.foodSubtotal.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      const Text('Delivery Fee ', style: TextStyle(color: Colors.black87, fontSize: 13)),
                                      if (quote.distanceKm > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(color: Colors.orange[50], borderRadius: BorderRadius.circular(4)),
                                          child: Text(
                                            '${quote.distanceKm.toStringAsFixed(1)} km',
                                            style: const TextStyle(fontSize: 11, color: Color(0xFFfc8019), fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                    ],
                                  ),
                                  quote.baseDeliveryFee <= 0
                                      ? const Text('FREE', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF60b246), fontSize: 13))
                                      : Text('₹${quote.baseDeliveryFee.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500)),
                                ],
                              ),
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
                              if (quote.couponDiscount > 0) ...[
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Coupon Discount (${quote.appliedCouponCode ?? "Applied"})',
                                      style: const TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                    Text(
                                      '-₹${quote.couponDiscount.toStringAsFixed(2)}',
                                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF60b246), fontSize: 13),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 10),

                              // Collapsible Taxes & Other Charges Dropdown
                              InkWell(
                                onTap: () => setState(() => _isTaxesExpanded = !_isTaxesExpanded),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          const Text('Taxes & other charges ', style: TextStyle(color: Colors.black87, fontSize: 13)),
                                          Icon(
                                            _isTaxesExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                                            size: 18,
                                            color: Colors.black87,
                                          ),
                                        ],
                                      ),
                                      Text(
                                        '₹${(quote.gstAmount + quote.platformFee + quote.packagingCharge).toStringAsFixed(2)}',
                                        style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w500, fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              if (_isTaxesExpanded) ...[
                                const SizedBox(height: 6),
                                Padding(
                                  padding: const EdgeInsets.only(left: 12),
                                  child: Column(
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text('GST Taxes (${quote.gstRatePercent.toStringAsFixed(0)}%)', style: const TextStyle(color: Colors.black54, fontSize: 12)),
                                          Text('₹${quote.gstAmount.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text('Platform Fee', style: TextStyle(color: Colors.black54, fontSize: 12)),
                                          Text('₹${quote.platformFee.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
                                        ],
                                      ),
                                      if (quote.packagingCharge > 0) ...[
                                        const SizedBox(height: 6),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            const Text('Packaging Charge', style: TextStyle(color: Colors.black54, fontSize: 12)),
                                            Text('₹${quote.packagingCharge.toStringAsFixed(2)}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Divider(),
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('To Pay', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 200),
                                    child: Text(
                                      '₹${quote.grandTotal.toStringAsFixed(2)}',
                                      key: ValueKey(quote.grandTotal.toStringAsFixed(2)),
                                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Colors.black),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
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
                BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 10, offset: const Offset(0, -4)),
              ],
            ),
            child: SafeArea(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: _showPaymentMethodPicker,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: Text(
                            '₹${quote.grandTotal.toStringAsFixed(0)}',
                            key: ValueKey(quote.grandTotal.toStringAsFixed(0)),
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _paymentMethod == 'ONLINE' ? 'RAZORPAY PREPAID' : 'CASH ON DELIVERY',
                              style: const TextStyle(fontSize: 11, color: AppColors.royalNavy, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(width: 2),
                            const Icon(Icons.arrow_drop_down, size: 16, color: AppColors.royalNavy),
                          ],
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isUnserviceable ? Colors.grey[400] : const Color(0xFF60b246),
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_isPlacingOrder)
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
              child: Container(
                color: Colors.black.withValues(alpha: 0.35),
                child: Center(
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 36),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 18, offset: Offset(0, 8))],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF3E0),
                              shape: BoxShape.circle,
                              border: Border.all(color: const Color(0xFFfc8019).withValues(alpha: 0.3), width: 2),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.all(16),
                              child: CircularProgressIndicator(color: Color(0xFFfc8019), strokeWidth: 3),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'Placing Your Order...',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.black87),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Confirming items with ${cartState.restaurantName ?? 'restaurant'}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12.5, color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
