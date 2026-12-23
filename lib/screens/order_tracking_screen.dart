import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/order_model.dart';
import '../providers/app_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/shimmer_loading.dart';

class OrderTrackingScreen extends ConsumerStatefulWidget {
  final OrderResponse? order;
  final String? orderId;

  const OrderTrackingScreen({
    super.key,
    this.order,
    this.orderId,
  });

  @override
  ConsumerState<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends ConsumerState<OrderTrackingScreen>
    with SingleTickerProviderStateMixin {
  static final http.Client _routeHttpClient = http.Client();

  Timer? _pollingTimer;
  Timer? _countdownTimer;
  late AnimationController _pulseController;

  OrderResponse? _currentOrder;
  bool _isLoadingOrder = true;
  bool _isRefreshing = false;
  bool _showOrderSummaryDetails = false;
  String? _apiErrorMessage;
  int _remainingSeconds = 0;

  final MapController _mapController = MapController();
  List<LatLng> _routePoints = [];
  LatLng? _restaurantLatLng;
  LatLng? _customerLatLng;
  LatLng? _riderLatLng;
  String? _lastRouteKey;
  bool _hasFittedCamera = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    if (widget.order != null) {
      _currentOrder = widget.order;
      _isLoadingOrder = false;
      _updateRemainingTime();
      _updateMapLocations(widget.order!);
    }

    _startCountdownTimer();
    if (!_isTerminalStatus(_currentOrder?.status)) {
      _startPolling();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchLiveOrderFromApi(silent: _currentOrder != null);
    });
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _countdownTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  bool _isTerminalStatus(String? status) {
    if (status == null) return false;
    final s = status.toUpperCase();
    return s == 'DELIVERED' || s == 'CANCELLED';
  }

  void _updateRemainingTime() {
    if (_currentOrder == null) return;
    if (_isTerminalStatus(_currentOrder!.status)) {
      _remainingSeconds = 0;
      return;
    }
    if (_currentOrder!.prepEndsAt != null) {
      final diff = _currentOrder!.prepEndsAt!.difference(DateTime.now()).inSeconds;
      _remainingSeconds = diff > 0 ? diff : 0;
    } else {
      _remainingSeconds = _currentOrder!.remainingPrepSeconds > 0
          ? _currentOrder!.remainingPrepSeconds
          : (_currentOrder!.prepTimeMinutes * 60);
    }
  }

  void _startCountdownTimer() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _currentOrder == null) return;
      final s = _currentOrder!.status.toUpperCase();
      if (_remainingSeconds > 0 &&
          (s == 'PLACED' || s == 'CONFIRMED' || s == 'ACCEPTED' || s == 'PREPARING')) {
        setState(() {
          _remainingSeconds--;
        });
      }
    });
  }

  void _startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_isTerminalStatus(_currentOrder?.status)) {
        _pollingTimer?.cancel();
        return;
      }
      _fetchLiveOrderFromApi(silent: true);
    });
  }

  Future<void> _fetchLiveOrderFromApi({bool silent = false}) async {
    final String targetId = (widget.orderId != null && widget.orderId!.isNotEmpty)
        ? widget.orderId!
        : (widget.order?.id ?? (_currentOrder?.id ?? ''));

    if (targetId.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoadingOrder = false;
          _apiErrorMessage = 'No Order ID provided for tracking.';
        });
      }
      return;
    }

    if (!silent && mounted) {
      setState(() {
        _isRefreshing = true;
        _apiErrorMessage = null;
      });
    }

    try {
      final api = ref.read(userApiServiceProvider);
      final liveOrder = await api.getOrderById(targetId);

      if (!mounted) return;
      setState(() {
        _currentOrder = liveOrder;
        _updateRemainingTime();
        _isLoadingOrder = false;
        _isRefreshing = false;
        _apiErrorMessage = null;
      });
      _updateMapLocations(liveOrder);

      if (_isTerminalStatus(liveOrder.status)) {
        _pollingTimer?.cancel();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
          if (_currentOrder == null) {
            _isLoadingOrder = false;
            _apiErrorMessage = e.toString().replaceAll('UserApiException: ', '');
          }
        });
      }
    }
  }

  void _updateMapLocations(OrderResponse order) {
    if (order.restaurantLatitude != null && order.restaurantLongitude != null) {
      _restaurantLatLng = LatLng(order.restaurantLatitude!, order.restaurantLongitude!);
    }
    if (order.deliveryLatitude != null && order.deliveryLongitude != null) {
      _customerLatLng = LatLng(order.deliveryLatitude!, order.deliveryLongitude!);
    }
    if (!_isTerminalStatus(order.status) &&
        order.deliveryPartnerLatitude != null &&
        order.deliveryPartnerLongitude != null) {
      _riderLatLng = LatLng(order.deliveryPartnerLatitude!, order.deliveryPartnerLongitude!);
    } else {
      _riderLatLng = null;
    }

    _fetchRouteIfNeeded();
  }

  Future<void> _fetchRouteIfNeeded() async {
    if (_restaurantLatLng == null || _customerLatLng == null) return;
    final routeKey =
        '${_restaurantLatLng!.latitude.toStringAsFixed(4)},${_restaurantLatLng!.longitude.toStringAsFixed(4)}->'
        '${_customerLatLng!.latitude.toStringAsFixed(4)},${_customerLatLng!.longitude.toStringAsFixed(4)}';
    if (_lastRouteKey == routeKey && _routePoints.isNotEmpty) {
      return;
    }
    _lastRouteKey = routeKey;

    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${_restaurantLatLng!.longitude},${_restaurantLatLng!.latitude};'
        '${_customerLatLng!.longitude},${_customerLatLng!.latitude}'
        '?overview=full&geometries=geojson',
      );
      final response = await _routeHttpClient.get(url).timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
          final coordinates = data['routes'][0]['geometry']['coordinates'] as List;
          if (mounted) {
            setState(() {
              _routePoints = coordinates
                  .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
                  .toList();
            });
            if (!_hasFittedCamera) {
              _hasFittedCamera = true;
              _fitMapBounds();
            }
          }
          return;
        }
      }
    } catch (_) {}

    if (mounted && _routePoints.isEmpty) {
      setState(() {
        _routePoints = [_restaurantLatLng!, _customerLatLng!];
      });
      if (!_hasFittedCamera) {
        _hasFittedCamera = true;
        _fitMapBounds();
      }
    }
  }

  void _fitMapBounds() {
    final points = <LatLng>[
      if (_restaurantLatLng != null) _restaurantLatLng!,
      if (_customerLatLng != null) _customerLatLng!,
      if (_riderLatLng != null) _riderLatLng!,
    ];
    if (points.length < 2) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(points),
            padding: const EdgeInsets.all(46.0),
          ),
        );
      } catch (_) {}
    });
  }

  Future<void> _callPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\D'), '');
    if (clean.isEmpty) return;
    final url = Uri.parse('tel:$clean');
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url);
      }
    } catch (_) {}
  }

  int _getStepIndex(String status) {
    switch (status.toUpperCase()) {
      case 'PLACED':
        return 0;
      case 'CONFIRMED':
      case 'ACCEPTED':
        return 1;
      case 'PREPARING':
        return 2;
      case 'READY_FOR_PICKUP':
      case 'RIDER_ASSIGNED':
      case 'OUT_FOR_PICKUP':
      case 'REACHED_RESTAURANT':
        return 3;
      case 'OUT_FOR_DELIVERY':
        return 4;
      case 'ARRIVED_AT_CUSTOMER':
      case 'DELIVERED':
        return 5;
      default:
        return 0;
    }
  }

  String _formatRupee(double value) {
    final rounded = (value * 100).round() / 100;
    if ((rounded - rounded.roundToDouble()).abs() < 0.005) {
      return '₹${rounded.round()}';
    }
    return '₹${rounded.toStringAsFixed(2)}';
  }

  Widget _buildTrackingShimmerScaffold() {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('Track Order', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            const ShimmerWidget.rectangular(
              height: 220,
              shapeBorder: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: const [
                  ShimmerWidget.rectangular(height: 82),
                  SizedBox(height: 12),
                  ShimmerWidget.rectangular(height: 118),
                  SizedBox(height: 12),
                  ShimmerWidget.rectangular(height: 220),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPulsingDot(Color color) {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (_, __) {
        final scale = 0.85 + (_pulseController.value * 0.45);
        return Stack(
          alignment: Alignment.center,
          children: [
            Transform.scale(
              scale: scale,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.25),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildExpandableOrderSummary(OrderResponse order) {
    final parsedItems = order.parsedItems;
    final double baseDelivery = (order.deliveryFee - order.longDistanceFee) < 0
        ? order.deliveryFee
        : (order.deliveryFee - order.longDistanceFee);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1),
          const SizedBox(height: 12),
          if (parsedItems.isNotEmpty) ...[
            const Text(
              'ORDERED ITEMS',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.black54, letterSpacing: 0.6),
            ),
            const SizedBox(height: 8),
            ...parsedItems.map((item) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 40,
                        height: 40,
                        color: const Color(0xFFF5F6F8),
                        child: item.imageUrl != null && item.imageUrl!.isNotEmpty
                            ? Image.network(
                                item.imageUrl!,
                                width: 40,
                                height: 40,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Icon(Icons.fastfood_rounded, size: 18, color: Colors.grey[400]),
                              )
                            : Icon(Icons.fastfood_rounded, size: 18, color: Colors.grey[400]),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.dishName,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (item.variantName != null && item.variantName!.isNotEmpty)
                            Text('Option: ${item.variantName}', style: const TextStyle(fontSize: 11, color: Color(0xFFfc8019), fontWeight: FontWeight.bold)),
                          if (item.addonNames != null && item.addonNames!.isNotEmpty)
                            Text('Add-ons: ${item.addonNames}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                          Text(
                            '${item.quantity} × ${_formatRupee(item.unitPrice)}',
                            style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _formatRupee(item.subtotal),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              );
            }),
            const Divider(height: 16),
          ],
          _buildSummaryRow('Item Total', _formatRupee(order.foodSubtotal)),
          if (order.packagingCharge > 0)
            _buildSummaryRow('Packaging Charges', _formatRupee(order.packagingCharge)),
          _buildSummaryRow(
            'Delivery Fee',
            baseDelivery <= 0 ? 'FREE' : _formatRupee(baseDelivery),
            valueColor: baseDelivery <= 0 ? const Color(0xFF2E7D32) : null,
          ),
          if (order.longDistanceFee > 0)
            _buildSummaryRow('Long Distance Fee', _formatRupee(order.longDistanceFee)),
          if (order.platformFee > 0)
            _buildSummaryRow('Platform Fee', _formatRupee(order.platformFee)),
          if (order.gstAmount > 0)
            _buildSummaryRow('GST & Taxes', _formatRupee(order.gstAmount)),
          if (order.couponDiscount > 0)
            _buildSummaryRow(
              order.appliedCouponCode != null && order.appliedCouponCode!.isNotEmpty
                  ? 'Coupon (${order.appliedCouponCode})'
                  : 'Coupon Discount',
              '- ${_formatRupee(order.couponDiscount)}',
              valueColor: const Color(0xFF2E7D32),
            ),
          const Divider(height: 14),
          _buildSummaryRow(
            'Total Paid (${(order.paymentMethod ?? 'ONLINE').toUpperCase()})',
            _formatRupee(order.totalAmount),
            isBold: true,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isBold = false, Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isBold ? 13 : 12,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: isBold ? Colors.black : Colors.black54,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isBold ? 13.5 : 12,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? (isBold ? Colors.black : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingOrder && _currentOrder == null) {
      return _buildTrackingShimmerScaffold();
    }

    if (_currentOrder == null) {
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('Track Order', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          backgroundColor: Colors.white,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.black),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.receipt_long_outlined, size: 64, color: Colors.grey[400]),
                const SizedBox(height: 14),
                Text(
                  _apiErrorMessage ?? 'Unable to load order details right now.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, color: Colors.black87),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFfc8019)),
                  onPressed: () {
                    setState(() => _isLoadingOrder = true);
                    _fetchLiveOrderFromApi();
                  },
                  icon: const Icon(Icons.refresh, color: Colors.white, size: 18),
                  label: const Text('RETRY', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final order = _currentOrder!;
    final orderId = order.id.length > 8 ? order.id.substring(0, 8).toUpperCase() : order.id.toUpperCase();
    final status = order.status;
    final statusUpper = status.toUpperCase();
    final isDelivered = statusUpper == 'DELIVERED';
    final isCancelled = statusUpper == 'CANCELLED';
    final isTerminal = isDelivered || isCancelled;
    final total = order.totalAmount;
    final currentStep = _getStepIndex(status);

    final rName = (order.restaurantName != null && order.restaurantName!.trim().isNotEmpty && order.restaurantName != 'null')
        ? order.restaurantName!.trim()
        : 'Restaurant Partner';
    final rAddress = order.restaurantAddress ?? 'Indore';
    final dAddress = order.deliveryAddress;

    final restLat = _restaurantLatLng ?? const LatLng(22.7196, 75.8577);
    final custLat = _customerLatLng ?? const LatLng(22.7343, 75.8841);

    final int etaMinsLow = (_remainingSeconds / 60).ceil().clamp(1, 90);
    final int etaMinsHigh = etaMinsLow + 5;

    final String stageTitle;
    if (isDelivered) {
      stageTitle = 'Order Delivered 🎉';
    } else if (isCancelled) {
      stageTitle = 'Order Cancelled';
    } else if (currentStep < 3) {
      stageTitle = 'Food is being prepared';
    } else if (currentStep == 3) {
      stageTitle = 'Rider assigned • Heading to restaurant';
    } else if (currentStep == 4) {
      stageTitle = 'Order is on the way';
    } else {
      stageTitle = 'Rider arrived at your location';
    }

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        title: Row(
          children: [
            Expanded(
              child: Text(
                'Track Order #$orderId',
                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 15),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: order.id));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Order ID copied to clipboard'), duration: Duration(seconds: 2)),
                  );
                }
              },
              child: const Padding(
                padding: EdgeInsets.all(4.0),
                child: Icon(Icons.copy, size: 16, color: Colors.grey),
              ),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        actions: [
          IconButton(
            icon: _isRefreshing
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.royalNavy))
                : const Icon(Icons.refresh, color: AppColors.royalNavy),
            onPressed: _isRefreshing ? null : () => _fetchLiveOrderFromApi(),
          ),
          TextButton(
            onPressed: () => _callPhone(order.restaurantPhone ?? '9876543210'),
            child: const Text('Help', style: TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Interactive OpenStreetMap Header Card
            SizedBox(
              height: 220,
              width: double.infinity,
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: restLat,
                      initialZoom: 14.5,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: 'https://a.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.parindey.userapp',
                        maxZoom: 19,
                      ),
                      if (_routePoints.isNotEmpty)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: _routePoints,
                              strokeWidth: 4.0,
                              color: AppColors.royalNavy,
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: restLat,
                            width: 90,
                            height: 75,
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                                  ),
                                  child: Text(rName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                                const Icon(Icons.location_pin, color: AppColors.royalNavy, size: 36),
                              ],
                            ),
                          ),
                          Marker(
                            point: custLat,
                            width: 40,
                            height: 40,
                            child: const Icon(Icons.home_rounded, color: Colors.blueGrey, size: 34),
                          ),
                          if (_riderLatLng != null)
                            Marker(
                              point: _riderLatLng!,
                              width: 42,
                              height: 42,
                              child: const CircleAvatar(
                                backgroundColor: Color(0xFF60b246),
                                child: Icon(Icons.two_wheeler, color: Colors.white, size: 22),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Material(
                      color: Colors.white,
                      elevation: 3,
                      shape: const CircleBorder(),
                      child: IconButton(
                        icon: const Icon(Icons.my_location_rounded, color: AppColors.royalNavy, size: 20),
                        tooltip: 'Recenter Map',
                        onPressed: _fitMapBounds,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 14,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2))],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!isTerminal) ...[
                              _buildPulsingDot(const Color(0xFF60b246)),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              isTerminal
                                  ? status.replaceAll('_', ' ')
                                  : 'ETA: $etaMinsLow-$etaMinsHigh mins • ${status.replaceAll('_', ' ')}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Colors.black87),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 2. Expandable Restaurant + Items + Bill Summary Card
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: Column(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => setState(() => _showOrderSummaryDetails = !_showOrderSummaryDetails),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 48,
                              height: 48,
                              color: AppColors.lightBlueTint,
                              child: order.restaurantImageUrl != null && order.restaurantImageUrl!.isNotEmpty
                                  ? Image.network(
                                      order.restaurantImageUrl!,
                                      width: 48,
                                      height: 48,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const Icon(Icons.restaurant_menu, color: AppColors.royalNavy, size: 26),
                                    )
                                  : const Icon(Icons.restaurant_menu, color: AppColors.royalNavy, size: 26),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(rName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '${_formatRupee(total)} • ${order.items?.length ?? 1} item(s) ',
                                        style: const TextStyle(color: Colors.grey, fontSize: 13),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Icon(
                                      _showOrderSummaryDetails ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                                      size: 18,
                                      color: AppColors.royalNavy,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: isCancelled ? Colors.red[50] : Colors.green[50],
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              isDelivered
                                  ? 'Delivered'
                                  : (isCancelled ? 'Cancelled' : 'Order Confirmed'),
                              style: TextStyle(
                                color: isCancelled ? Colors.red[700] : const Color(0xFF60b246),
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AnimatedCrossFade(
                    duration: const Duration(milliseconds: 220),
                    crossFadeState: _showOrderSummaryDetails
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    firstChild: const SizedBox.shrink(),
                    secondChild: _buildExpandableOrderSummary(order),
                  ),
                ],
              ),
            ),

            // 3. 4-Step Horizontal Progress Card
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            if (!isTerminal) ...[
                              _buildPulsingDot(AppColors.royalNavy),
                              const SizedBox(width: 8),
                            ] else ...[
                              Icon(
                                isDelivered ? Icons.check_circle : Icons.cancel,
                                color: isDelivered ? const Color(0xFF60b246) : Colors.red,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                stageTitle,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!isTerminal)
                        Text(
                          'Est: $etaMinsLow-$etaMinsHigh mins',
                          style: const TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildHorizontalStep('Placed', currentStep >= 0),
                      _buildHorizontalLine(currentStep >= 1),
                      _buildHorizontalStep('Preparing', currentStep >= 1),
                      _buildHorizontalLine(currentStep >= 4),
                      _buildHorizontalStep('On the Way', currentStep >= 4),
                      _buildHorizontalLine(currentStep >= 5),
                      _buildHorizontalStep(isDelivered ? 'Delivered' : 'Arrived', currentStep >= 5),
                    ],
                  ),
                ],
              ),
            ),

            // 3b. Assigned Rider Card
            if (order.deliveryPartnerName != null &&
                order.deliveryPartnerName!.trim().isNotEmpty &&
                order.deliveryPartnerName != 'null')
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.delivery_dining_rounded, color: Color(0xFF2E7D32), size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.deliveryPartnerName!,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          Text(
                            isDelivered ? 'Delivered your order' : 'Your Delivery Partner',
                            style: const TextStyle(fontSize: 12, color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                    if (!isTerminal &&
                        order.deliveryPartnerPhone != null &&
                        order.deliveryPartnerPhone!.trim().isNotEmpty)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF60b246),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => _callPhone(order.deliveryPartnerPhone!),
                        icon: const Icon(Icons.call, color: Colors.white, size: 16),
                        label: const Text('Call', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                  ],
                ),
              ),

            // 4. Delivery PIN / OTP Card
            if (order.deliveryOtp != null && order.deliveryOtp!.length == 4 && !isTerminal && currentStep < 5)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.lightAmberTint,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.borderAmberTint),
                ),
                child: Column(
                  children: [
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.vpn_key_outlined, color: AppColors.royalNavy, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Delivery PIN / OTP',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: order.deliveryOtp!.split('').map((digit) {
                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.borderAmberTint),
                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2, offset: Offset(0, 1))],
                          ),
                          child: Text(
                            digit,
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.black87),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Share this 4-digit OTP with your delivery partner only after receiving your food.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54, fontSize: 12, height: 1.4),
                    ),
                  ],
                ),
              ),

            // 5. Vertical Timeline Card
            Container(
              padding: const EdgeInsets.all(20),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildVerticalStatusStep('Order Placed', 'Waiting for restaurant confirmation', currentStep >= 0, currentStep == 0, time: order.createdAt),
                  _buildVerticalStatusStep('Order Accepted • Preparing', 'Kitchen has started preparing your food', currentStep >= 1, currentStep == 1 || currentStep == 2, time: order.acceptedAt),
                  _buildVerticalStatusStep('Rider Assigned', order.deliveryPartnerName != null ? '${order.deliveryPartnerName} is assigned' : 'Finding nearest delivery partner', currentStep >= 3, currentStep == 3, time: order.assignedDeliveryAt),
                  _buildVerticalStatusStep(
                    isDelivered ? 'Delivered' : 'Out for Delivery',
                    isDelivered ? 'Enjoy your meal!' : 'Rider will deliver to your doorstep',
                    currentStep >= 4,
                    currentStep == 4,
                    isLast: true,
                    time: isDelivered ? order.deliveredAt : order.pickedUpAt,
                  ),
                ],
              ),
            ),

            // 6. Delivery Route Details Card
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Delivery Route Details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.storefront, color: AppColors.royalNavy, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$rName • Restaurant', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                            Text(rAddress, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 10, top: 4, bottom: 4),
                    child: SizedBox(
                      height: 20,
                      child: VerticalDivider(thickness: 2, color: Colors.grey),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.home, color: Colors.blueGrey, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Your Delivery Address', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                            Text(dAddress, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _callPhone(order.restaurantPhone ?? '9876543210'),
                          icon: const Icon(Icons.phone, size: 16),
                          label: const Text('Call Restaurant'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.black87,
                            side: BorderSide(color: Colors.grey[300]!),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _callPhone(order.restaurantPhone ?? '9876543210'),
                          icon: const Icon(Icons.chat_bubble_outline, size: 16),
                          label: const Text('Need Help?'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.black87,
                            side: BorderSide(color: Colors.grey[300]!),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildHorizontalStep(String title, bool isCompleted) {
    return Column(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isCompleted ? const Color(0xFF60b246) : Colors.grey[300],
          ),
          child: isCompleted ? const Icon(Icons.check, size: 14, color: Colors.white) : null,
        ),
        const SizedBox(height: 4),
        Text(
          title,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: isCompleted ? Colors.black87 : Colors.grey,
          ),
        ),
      ],
    );
  }

  Widget _buildHorizontalLine(bool isCompleted) {
    return Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        height: 3,
        color: isCompleted ? const Color(0xFF60b246) : Colors.grey[300],
        margin: const EdgeInsets.symmetric(horizontal: 4),
      ),
    );
  }

  Widget _buildVerticalStatusStep(
    String title,
    String subtitle,
    bool isCompleted,
    bool isActive, {
    bool isLast = false,
    DateTime? time,
  }) {
    final local = time?.toLocal();
    final hour12 = local != null ? (local.hour % 12 == 0 ? 12 : local.hour % 12) : 0;
    final timeStr = local != null
        ? '$hour12:${local.minute.toString().padLeft(2, '0')} ${local.hour >= 12 ? 'PM' : 'AM'}'
        : '';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isCompleted
                    ? const Color(0xFF60b246)
                    : (isActive ? AppColors.royalNavy : Colors.grey[300]),
              ),
              child: isCompleted ? const Icon(Icons.check, size: 12, color: Colors.white) : null,
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 44,
                color: isCompleted ? const Color(0xFF60b246) : Colors.grey[300],
              ),
          ],
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: isActive || isCompleted ? Colors.black : Colors.grey[400],
                      ),
                    ),
                  ),
                  if (timeStr.isNotEmpty)
                    Text(timeStr, style: const TextStyle(color: Colors.grey, fontSize: 12, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: isActive || isCompleted ? Colors.black87 : Colors.grey[400],
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 18),
            ],
          ),
        ),
      ],
    );
  }
}
