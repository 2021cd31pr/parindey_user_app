import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../models/order_model.dart';
import '../providers/app_providers.dart';
import 'cart_screen.dart';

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

class _OrderTrackingScreenState extends ConsumerState<OrderTrackingScreen> with SingleTickerProviderStateMixin {
  Timer? _pollingTimer;
  Timer? _countdownTimer;
  OrderResponse? _currentOrder;
  bool _isLoadingOrder = true;
  bool _isRefreshing = false;
  String? _apiErrorMessage;
  int _remainingSeconds = 0;

  final MapController _mapController = MapController();
  List<LatLng> _routePoints = [];
  LatLng? _restaurantLatLng;
  LatLng? _customerLatLng;
  LatLng? _riderLatLng;

  @override
  void initState() {
    super.initState();
    _startCountdownTimer();
    _startPolling();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchLiveOrderFromApi();
    });
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _updateRemainingTime() {
    if (_currentOrder == null) return;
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
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _currentOrder == null) return;
      if (_remainingSeconds > 0 &&
          (_currentOrder!.status == 'PLACED' || _currentOrder!.status == 'ACCEPTED' || _currentOrder!.status == 'PREPARING')) {
        setState(() {
          _remainingSeconds--;
        });
      }
    });
  }

  void _startPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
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

    if (!silent) {
      setState(() {
        _isRefreshing = true;
        _apiErrorMessage = null;
      });
    }

    try {
      final api = ref.read(userApiServiceProvider);
      final liveOrder = await api.getOrderById(targetId);

      if (mounted) {
        setState(() {
          _currentOrder = liveOrder;
          _updateRemainingTime();
          _isLoadingOrder = false;
          _isRefreshing = false;
          _apiErrorMessage = null;
        });
        _updateMapLocations(liveOrder);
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
    if (order.deliveryLatitude != null && order.deliveryLongitude != null) {
      _riderLatLng = LatLng(order.deliveryLatitude! - 0.003, order.deliveryLongitude! - 0.003);
    }

    _fetchRoute();
  }

  Future<void> _fetchRoute() async {
    if (_restaurantLatLng == null || _customerLatLng == null) return;
    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/${_restaurantLatLng!.longitude},${_restaurantLatLng!.latitude};${_customerLatLng!.longitude},${_customerLatLng!.latitude}?overview=full&geometries=geojson',
      );
      final response = await http.get(url);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'] != null && data['routes'].isNotEmpty) {
          final coordinates = data['routes'][0]['geometry']['coordinates'] as List;
          if (mounted) {
            setState(() {
              _routePoints = coordinates.map((c) => LatLng(c[1] as double, c[0] as double)).toList();
            });
            try {
              _mapController.fitCamera(
                CameraFit.bounds(
                  bounds: LatLngBounds.fromPoints([_restaurantLatLng!, _customerLatLng!, if (_riderLatLng != null) _riderLatLng!]),
                  padding: const EdgeInsets.all(50.0),
                ),
              );
            } catch (_) {}
          }
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _routePoints = [_restaurantLatLng!, _customerLatLng!];
        });
      }
    }
  }

  Future<void> _callPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\D'), '');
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

  @override
  Widget build(BuildContext context) {
    if (_isLoadingOrder || _currentOrder == null) {
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('Track Order', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          backgroundColor: Colors.white,
          elevation: 0,
        ),
        body: const Center(child: CircularProgressIndicator(color: Color(0xFFfc8019))),
      );
    }

    final order = _currentOrder!;
    final orderId = order.id.length > 8 ? order.id.substring(0, 8).toUpperCase() : order.id.toUpperCase();
    final status = order.status;
    final total = order.totalAmount;
    final currentStep = _getStepIndex(status);

    final rName = (order.restaurantName != null && order.restaurantName!.trim().isNotEmpty && order.restaurantName != 'null')
        ? order.restaurantName!.trim()
        : 'Restaurant Partner';
    final rAddress = order.restaurantAddress ?? 'Main Market, Indore';
    final dAddress = order.deliveryAddress;

    final restLat = _restaurantLatLng ?? const LatLng(22.7196, 75.8577);
    final custLat = _customerLatLng ?? const LatLng(22.7343, 75.8841);

    return Scaffold(
      backgroundColor: Colors.grey[100],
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
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Order ID copied to clipboard')));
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
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFfc8019)))
                : const Icon(Icons.refresh, color: Color(0xFFfc8019)),
            onPressed: _isRefreshing ? null : () => _fetchLiveOrderFromApi(),
          ),
          TextButton(
            onPressed: () => _callPhone(order.restaurantPhone ?? '9876543210'),
            child: const Text('Help', style: TextStyle(color: Color(0xFFfc8019), fontWeight: FontWeight.bold)),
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
                      initialZoom: 15.0,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.parindey.userapp',
                      ),
                      if (_routePoints.isNotEmpty)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: _routePoints,
                              strokeWidth: 4.0,
                              color: const Color(0xFFfc8019),
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: restLat,
                            width: 80,
                            height: 80,
                            child: Column(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)]),
                                  child: Text(rName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10), maxLines: 1),
                                ),
                                const Icon(Icons.location_pin, color: Color(0xFFfc8019), size: 36),
                              ],
                            ),
                          ),
                          Marker(
                            point: custLat,
                            width: 40,
                            height: 40,
                            child: const Icon(Icons.home, color: Colors.blueGrey, size: 36),
                          ),
                          if (_riderLatLng != null && status != 'DELIVERED' && status != 'CANCELLED')
                            Marker(
                              point: _riderLatLng!,
                              width: 40,
                              height: 40,
                              child: const CircleAvatar(backgroundColor: Color(0xFF60b246), child: Icon(Icons.two_wheeler, color: Colors.white, size: 20)),
                            ),
                        ],
                      ),
                    ],
                  ),
                  Positioned(
                    bottom: 16,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2))],
                        ),
                        child: Text(
                          'ETA: ${(_remainingSeconds / 60).ceil()} mins • ${status.replaceAll('_', ' ')}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 2. Restaurant Summary Card
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                      color: Colors.orange[50],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.restaurant_menu, color: Color(0xFFfc8019), size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(rName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text('₹${total.toStringAsFixed(0)} • ${order.items?.length ?? 1} item(s) ', style: const TextStyle(color: Colors.grey, fontSize: 13)),
                            const Icon(Icons.keyboard_arrow_down, size: 16, color: Colors.grey),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.green[50],
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      status == 'DELIVERED' ? 'Delivered' : 'Order Confirmed',
                      style: const TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),

            if (status == 'DELIVERED')
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.green[50],
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.green[200]!),
                ),
                child: Column(
                  children: [
                    const CircleAvatar(
                      backgroundColor: Color(0xFF60b246),
                      radius: 32,
                      child: Icon(Icons.check, color: Colors.white, size: 36),
                    ),
                    const SizedBox(height: 16),
                    const Text('Order Delivered Successfully! 🎉', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Colors.black87)),
                    const SizedBox(height: 6),
                    Text('Thank you for ordering from $rName. Hope you enjoyed your meal!', textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 13)),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF60b246),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CartScreen()));
                        },
                        child: const Text('REORDER AGAIN', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                    ),
                  ],
                ),
              )
            else if (status == 'CANCELLED')
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.red[50],
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.red[200]!),
                ),
                child: Column(
                  children: const [
                    CircleAvatar(
                      backgroundColor: Colors.red,
                      radius: 32,
                      child: Icon(Icons.close, color: Colors.white, size: 36),
                    ),
                    SizedBox(height: 16),
                    Text('Order Cancelled 🔴', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Colors.black87)),
                    SizedBox(height: 6),
                    Text('This order has been cancelled.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 13)),
                  ],
                ),
              )
            else ...[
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
                      Row(
                        children: [
                          const Icon(Icons.restaurant, color: Colors.grey, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            currentStep < 3 ? 'Food is being prepared' : 'Order is on the way',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ],
                      ),
                      Text(
                        'Est: ${(_remainingSeconds / 60).ceil()}-${(_remainingSeconds / 60).ceil() + 5} mins',
                        style: const TextStyle(color: Color(0xFFfc8019), fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildHorizontalStep('Placed', currentStep >= 0),
                      _buildHorizontalLine(currentStep >= 1),
                      _buildHorizontalStep('Preparing', currentStep >= 1),
                      _buildHorizontalLine(currentStep >= 4),
                      _buildHorizontalStep('Out for Delivery', currentStep >= 4),
                      _buildHorizontalLine(currentStep >= 5),
                      _buildHorizontalStep('Arrived', currentStep >= 5),
                    ],
                  ),
                ],
              ),
            ),

            // 4. Delivery PIN / OTP Card
            if (order.deliveryOtp != null && order.deliveryOtp!.length == 4 && currentStep < 5 && status != 'DELIVERED')
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E7),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.orange[200]!),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        Icon(Icons.vpn_key_outlined, color: Color(0xFFfc8019), size: 20),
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
                            border: Border.all(color: Colors.orange[300]!),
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
                  _buildVerticalStatusStep('Out for Delivery', 'Rider will deliver to your doorstep', currentStep >= 4, currentStep == 4, isLast: true, time: order.pickedUpAt),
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
                      const Icon(Icons.storefront, color: Color(0xFFfc8019), size: 22),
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
                          onPressed: () {},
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
            ],
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildHorizontalStep(String title, bool isCompleted) {
    return Column(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isCompleted ? const Color(0xFF60b246) : Colors.grey[300],
          ),
          child: isCompleted ? const Icon(Icons.check, size: 14, color: Colors.white) : null,
        ),
        const SizedBox(height: 4),
        Text(title, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: isCompleted ? Colors.black87 : Colors.grey)),
      ],
    );
  }

  Widget _buildHorizontalLine(bool isCompleted) {
    return Expanded(
      child: Container(
        height: 3,
        color: isCompleted ? const Color(0xFF60b246) : Colors.grey[300],
        margin: const EdgeInsets.symmetric(horizontal: 4),
      ),
    );
  }

  Widget _buildVerticalStatusStep(String title, String subtitle, bool isCompleted, bool isActive, {bool isLast = false, DateTime? time}) {
    final timeStr = time != null ? '${time.hour > 12 ? time.hour - 12 : time.hour}:${time.minute.toString().padLeft(2, '0')} ${time.hour >= 12 ? 'PM' : 'AM'}' : '';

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
                color: isCompleted ? const Color(0xFF60b246) : (isActive ? const Color(0xFFfc8019) : Colors.grey[300]),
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
              Text(subtitle, style: TextStyle(color: isActive || isCompleted ? Colors.black87 : Colors.grey[400], fontSize: 13)),
              const SizedBox(height: 18),
            ],
          ),
        ),
      ],
    );
  }
}
