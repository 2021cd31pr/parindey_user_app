import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/dish_model.dart';
import '../models/order_model.dart';
import '../models/restaurant_model.dart';
import '../providers/app_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/rate_order_bottom_sheet.dart';
import 'cart_screen.dart';
import 'order_tracking_screen.dart';

class OrderHistoryScreen extends ConsumerStatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  ConsumerState<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends ConsumerState<OrderHistoryScreen> {
  final Set<String> _expandedMoreDetails = <String>{};
  final Set<String> _expandedAllItems = <String>{};

  String _formatRupee(double value) {
    final rounded = (value * 100).round() / 100;
    if ((rounded - rounded.roundToDouble()).abs() < 0.005) {
      return '₹${rounded.round()}';
    }
    return '₹${rounded.toStringAsFixed(2)}';
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final now = DateTime.now();
    final isToday = local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final amPm = local.hour >= 12 ? 'PM' : 'AM';
    final timeStr = '$hour12:$minute $amPm';
    if (isToday) {
      return 'Today, $timeStr';
    }
    return '${local.day} ${months[local.month - 1]} ${local.year}, $timeStr';
  }

  String _getRestaurantName(OrderResponse order, List<RestaurantModel> restaurants) {
    if (order.restaurantName != null &&
        order.restaurantName!.trim().isNotEmpty &&
        order.restaurantName != 'null') {
      return order.restaurantName!.trim();
    }
    if (order.restaurantId.isNotEmpty) {
      final match = restaurants.where((r) => r.id == order.restaurantId).firstOrNull;
      if (match != null && match.name.trim().isNotEmpty) {
        return match.name.trim();
      }
    }
    return 'Restaurant Partner';
  }

  String _getRestaurantAddress(OrderResponse order, List<RestaurantModel> restaurants) {
    if (order.restaurantAddress != null &&
        order.restaurantAddress!.trim().isNotEmpty &&
        order.restaurantAddress != 'null') {
      return order.restaurantAddress!.trim();
    }
    if (order.restaurantId.isNotEmpty) {
      final match = restaurants.where((r) => r.id == order.restaurantId).firstOrNull;
      if (match != null && match.address.trim().isNotEmpty) {
        return match.address.trim();
      }
    }
    return 'Indore';
  }

  String? _getRestaurantImageUrl(OrderResponse order, List<RestaurantModel> restaurants) {
    if (order.restaurantImageUrl != null && order.restaurantImageUrl!.trim().isNotEmpty) {
      return order.restaurantImageUrl!.trim();
    }
    if (order.restaurantId.isNotEmpty) {
      final match = restaurants.where((r) => r.id == order.restaurantId).firstOrNull;
      if (match != null && match.imageUrl != null && match.imageUrl!.trim().isNotEmpty) {
        return match.imageUrl!.trim();
      }
    }
    return null;
  }

  Future<void> _callPhone(String phone) async {
    final cleaned = phone.trim();
    if (cleaned.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: cleaned);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } catch (_) {}
  }

  void _reorderItems(BuildContext context, OrderResponse order, String restaurantName) {
    final parsed = order.parsedItems;
    final rId = order.restaurantId.isNotEmpty
        ? order.restaurantId
        : 'd4afb18f-307c-4af2-9aa3-6085bfd8e7ea';

    if (parsed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Reordering from $restaurantName...'),
          backgroundColor: const Color(0xFF60b246),
        ),
      );
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CartScreen()),
      );
      return;
    }

    int addedCount = 0;

    for (final item in parsed) {
      final dishId = (item.dishId != null && item.dishId!.isNotEmpty)
          ? item.dishId!
          : (item.id.isNotEmpty
              ? item.id
              : 'dish-${DateTime.now().millisecondsSinceEpoch}-$addedCount');

      final dummyDish = DishModel(
        id: dishId,
        name: item.dishName,
        price: item.unitPrice > 0 ? item.unitPrice : 100.0,
        isVeg: item.isVeg ?? true,
        imageUrl: item.imageUrl,
        restaurantId: rId,
        restaurantName: restaurantName,
      );

      for (int i = 0; i < item.quantity; i++) {
        ref.read(cartProvider.notifier).addItem(
              dummyDish,
              rId,
              restaurantName,
              forceClear: (addedCount == 0 && i == 0),
            );
      }
      addedCount++;
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Reordered items from $restaurantName added to cart!'),
          backgroundColor: const Color(0xFF60b246),
        ),
      );
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const CartScreen()),
      );
    }
  }

  Widget _buildStatusBadge(String status) {
    final s = status.toUpperCase();
    Color bg = AppColors.lightBlueTint;
    Color text = AppColors.royalNavy;
    String label = status.replaceAll('_', ' ');

    if (s == 'DELIVERED') {
      bg = const Color(0xFFE8F5E9);
      text = const Color(0xFF2E7D32);
      label = 'Delivered';
    } else if (s == 'CANCELLED') {
      bg = const Color(0xFFFFEBEE);
      text = const Color(0xFFC62828);
      label = 'Cancelled';
    } else if (s == 'OUT_FOR_DELIVERY') {
      bg = AppColors.lightBlueTint;
      text = AppColors.royalBlue;
      label = 'Out for Delivery';
    } else if (s == 'ARRIVED_AT_CUSTOMER') {
      bg = const Color(0xFFE8F5E9);
      text = const Color(0xFF2E7D32);
      label = 'Rider Arrived';
    } else if (s == 'READY_FOR_PICKUP') {
      bg = AppColors.lightAmberTint;
      text = AppColors.midnightSlate;
      label = 'Ready for Pickup';
    } else if (s == 'PREPARING' || s == 'CONFIRMED') {
      bg = AppColors.lightAmberTint;
      text = AppColors.midnightSlate;
      label = s == 'PREPARING' ? 'Cooking' : 'Confirmed';
    } else if (s == 'PLACED') {
      bg = AppColors.lightBlueTint;
      text = AppColors.royalNavy;
      label = 'Placed';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(color: text, fontWeight: FontWeight.w700, fontSize: 11),
      ),
    );
  }

  Widget _buildRestaurantThumbnail(String? imageUrl) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 52,
        height: 52,
        color: const Color(0xFFFFF3E0),
        child: imageUrl != null && imageUrl.isNotEmpty
            ? Image.network(
                imageUrl,
                width: 52,
                height: 52,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.storefront_rounded,
                  color: Color(0xFFfc8019),
                  size: 26,
                ),
              )
            : const Icon(
                Icons.storefront_rounded,
                color: Color(0xFFfc8019),
                size: 26,
              ),
      ),
    );
  }

  Widget _buildVegBadge(bool? isVeg) {
    final bool veg = isVeg ?? true;
    final Color color = veg ? const Color(0xFF2E7D32) : const Color(0xFFC62828);
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 1.4),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Center(
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }

  Widget _buildDishThumbnail(String? imageUrl) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: const Color(0xFFF5F6F8),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFECEFF1)),
        ),
        child: imageUrl != null && imageUrl.isNotEmpty
            ? Image.network(
                imageUrl,
                width: 54,
                height: 54,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return const Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFFfc8019),
                      ),
                    ),
                  );
                },
                errorBuilder: (_, __, ___) => Icon(
                  Icons.fastfood_rounded,
                  color: Colors.grey[400],
                  size: 24,
                ),
              )
            : Icon(
                Icons.fastfood_rounded,
                color: Colors.grey[400],
                size: 24,
              ),
      ),
    );
  }

  Widget _buildDishItemsSection(OrderResponse order, List<OrderItemDetail> items) {
    if (items.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFAFAFA),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFEEEEEE)),
        ),
        child: Row(
          children: [
            Icon(Icons.restaurant_menu_rounded, size: 18, color: Colors.grey[500]),
            const SizedBox(width: 8),
            const Text(
              'Order items summary unavailable',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      );
    }

    final showAll = _expandedAllItems.contains(order.id);
    final visibleItems = (showAll || items.length <= 3) ? items : items.take(3).toList();
    final totalQty = items.fold<int>(0, (sum, i) => sum + i.quantity);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'ORDERED ITEMS ($totalQty)',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: Colors.black54,
              ),
            ),
            if (items.length > 3)
              InkWell(
                onTap: () {
                  setState(() {
                    if (showAll) {
                      _expandedAllItems.remove(order.id);
                    } else {
                      _expandedAllItems.add(order.id);
                    }
                  });
                },
                child: Text(
                  showAll ? 'Show less' : '+${items.length - 3} more',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFfc8019),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ...visibleItems.map((item) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildDishThumbnail(item.imageUrl),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _buildVegBadge(item.isVeg),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.dishName,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.black87,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${item.quantity} × ${_formatRupee(item.unitPrice)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatRupee(item.subtotal),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildBillRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
    Color? labelColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: isBold ? 13.5 : 12,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
                color: labelColor ?? (isBold ? Colors.black : Colors.black54),
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isBold ? 14 : 12.5,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? (isBold ? Colors.black : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBillingCard(OrderResponse order) {
    final paymentMethod = (order.paymentMethod ?? 'ONLINE').toUpperCase();
    final paymentStatus = (order.paymentStatus ?? 'PAID').toUpperCase();
    final double baseDelivery = (order.deliveryFee - order.longDistanceFee) < 0
        ? order.deliveryFee
        : (order.deliveryFee - order.longDistanceFee);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8ECF0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.receipt_long_rounded, size: 15, color: Color(0xFFfc8019)),
                  SizedBox(width: 6),
                  Text(
                    'BILL DETAILS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: paymentStatus == 'PAID'
                      ? const Color(0xFFE8F5E9)
                      : const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$paymentMethod • $paymentStatus',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: paymentStatus == 'PAID'
                        ? const Color(0xFF2E7D32)
                        : const Color(0xFFEF6C00),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildBillRow('Item Total', _formatRupee(order.foodSubtotal)),
          if (order.packagingCharge > 0)
            _buildBillRow('Packaging Charges', _formatRupee(order.packagingCharge)),
          _buildBillRow(
            'Delivery Fee',
            baseDelivery <= 0 ? 'FREE' : _formatRupee(baseDelivery),
            valueColor: baseDelivery <= 0 ? const Color(0xFF2E7D32) : null,
          ),
          if (order.longDistanceFee > 0)
            _buildBillRow('Long Distance Fee', _formatRupee(order.longDistanceFee)),
          if (order.platformFee > 0)
            _buildBillRow('Platform Fee', _formatRupee(order.platformFee)),
          if (order.gstAmount > 0)
            _buildBillRow('GST & Restaurant Taxes', _formatRupee(order.gstAmount)),
          if (order.couponDiscount > 0)
            _buildBillRow(
              order.appliedCouponCode != null && order.appliedCouponCode!.isNotEmpty
                  ? 'Coupon Discount (${order.appliedCouponCode})'
                  : 'Coupon Discount',
              '- ${_formatRupee(order.couponDiscount)}',
              labelColor: const Color(0xFF2E7D32),
              valueColor: const Color(0xFF2E7D32),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Divider(height: 1, color: Color(0xFFE0E4E8)),
          ),
          _buildBillRow(
            'Grand Total Paid',
            _formatRupee(order.totalAmount),
            isBold: true,
          ),
        ],
      ),
    );
  }

  Widget _buildOtherDetailsSection(OrderResponse order) {
    final statusUpper = order.status.toUpperCase();
    final bool isActive = statusUpper != 'DELIVERED' && statusUpper != 'CANCELLED';
    final bool showOtp = isActive &&
        order.deliveryOtp != null &&
        order.deliveryOtp!.trim().isNotEmpty &&
        order.deliveryOtp != 'null';
    final bool isExpanded = _expandedMoreDetails.contains(order.id);
    final bool hasRider = order.deliveryPartnerName != null &&
        order.deliveryPartnerName!.trim().isNotEmpty &&
        order.deliveryPartnerName != 'null';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showOtp) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.lightAmberTint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderAmberTint),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 16, color: AppColors.royalNavy),
                    SizedBox(width: 6),
                    Text(
                      'Delivery Handover OTP',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.royalNavy,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppColors.royalNavy),
                  ),
                  child: Text(
                    order.deliveryOtp!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                      color: AppColors.royalNavy,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.location_on_outlined, size: 16, color: Colors.black54),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${statusUpper == 'DELIVERED' ? 'Delivered to' : 'Delivering to'}: ${order.deliveryAddress}',
                style: const TextStyle(color: Colors.black87, fontSize: 12),
                maxLines: isExpanded ? 4 : 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (order.distanceKm > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F3F6),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${order.distanceKm.toStringAsFixed(1)} km',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
              ),
            ],
          ],
        ),

        if (hasRider) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.delivery_dining_rounded, size: 16, color: AppColors.royalNavy),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  statusUpper == 'DELIVERED'
                      ? 'Delivered by ${order.deliveryPartnerName}'
                      : 'Delivery Partner: ${order.deliveryPartnerName}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
              ),
              if (isActive &&
                  order.deliveryPartnerPhone != null &&
                  order.deliveryPartnerPhone!.trim().isNotEmpty)
                InkWell(
                  onTap: () => _callPhone(order.deliveryPartnerPhone!),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.call, size: 13, color: Color(0xFF2E7D32)),
                        SizedBox(width: 4),
                        Text(
                          'Call Rider',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2E7D32),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],

        const SizedBox(height: 6),
        InkWell(
          onTap: () {
            setState(() {
              if (isExpanded) {
                _expandedMoreDetails.remove(order.id);
              } else {
                _expandedMoreDetails.add(order.id);
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isExpanded ? 'Hide order timeline & info' : 'View order timeline & info',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.royalNavy,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                  size: 16,
                  color: AppColors.royalNavy,
                ),
              ],
            ),
          ),
        ),

        if (isExpanded) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFEEEEEE)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildInfoLine('Full Order ID', order.id),
                if (order.customerName.trim().isNotEmpty)
                  _buildInfoLine(
                    'Ordered For',
                    order.customerPhone.trim().isNotEmpty && order.customerPhone != 'N/A'
                        ? '${order.customerName} (${order.customerPhone})'
                        : order.customerName,
                  ),
                if (order.createdAt != null)
                  _buildInfoLine('Placed At', _formatDateTime(order.createdAt)),
                if (order.acceptedAt != null)
                  _buildInfoLine('Kitchen Accepted', _formatDateTime(order.acceptedAt)),
                if (order.pickedUpAt != null)
                  _buildInfoLine('Picked Up', _formatDateTime(order.pickedUpAt)),
                if (order.deliveredAt != null)
                  _buildInfoLine('Delivered At', _formatDateTime(order.deliveredAt)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildInfoLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ordersAsync = ref.watch(customerOrdersProvider);
    final restaurantsAsync = ref.watch(restaurantsProvider);
    final restaurants = restaurantsAsync.value ?? [];

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text(
          'My Orders',
          style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: RefreshIndicator(
        color: const Color(0xFFfc8019),
        onRefresh: () async {
          ref.invalidate(customerOrdersProvider);
        },
        child: ordersAsync.when(
          data: (orders) {
            if (orders.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: MediaQuery.of(context).size.height * 0.7,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.receipt_long, size: 80, color: Colors.grey[400]),
                            const SizedBox(height: 16),
                            const Text(
                              'No past orders yet',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Your completed and active orders will appear here',
                              style: TextStyle(color: Colors.grey),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }

            return ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final order = orders[index];
                final orderId = order.id.length > 8
                    ? order.id.substring(0, 8).toUpperCase()
                    : order.id.toUpperCase();
                final rName = _getRestaurantName(order, restaurants);
                final rAddress = _getRestaurantAddress(order, restaurants);
                final rImage = _getRestaurantImageUrl(order, restaurants);
                final statusUpper = order.status.toUpperCase();
                final isCancelled = statusUpper == 'CANCELLED';
                final isDelivered = statusUpper == 'DELIVERED';
                final parsedItems = order.parsedItems;
                final placedLabel = _formatDateTime(order.createdAt);

                return Card(
                  margin: const EdgeInsets.only(bottom: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  elevation: 1.5,
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(15.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header Row with Restaurant Image, Name, Address, Date & Status
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildRestaurantThumbnail(rImage),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    rName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: Colors.black,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    rAddress,
                                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    placedLabel.isNotEmpty
                                        ? 'Order #$orderId • $placedLabel'
                                        : 'Order #$orderId',
                                    style: const TextStyle(
                                      color: Colors.black54,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _buildStatusBadge(order.status),
                          ],
                        ),

                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(height: 1),
                        ),

                        // Ordered Dish Items with Dish Images & Veg/Non-Veg Indicator
                        _buildDishItemsSection(order, parsedItems),

                        const SizedBox(height: 6),

                        // Itemized Billing Breakdown
                        _buildBillingCard(order),

                        const SizedBox(height: 10),

                        // Other Order Details (OTP, Address, Distance, Rider, Timeline)
                        _buildOtherDetailsSection(order),

                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(height: 1),
                        ),

                        // Bottom Action Row
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isCancelled ? 'Order Amount' : 'Total Paid',
                                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                                ),
                                Text(
                                  _formatRupee(order.totalAmount),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                    color: Colors.black,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.royalNavy,
                                    side: const BorderSide(color: AppColors.royalNavy),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                  ),
                                  icon: Icon(
                                    isDelivered || isCancelled
                                        ? Icons.receipt_outlined
                                        : Icons.navigation_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    isDelivered || isCancelled ? 'DETAILS' : 'TRACK',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                  onPressed: () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => OrderTrackingScreen(
                                          orderId: order.id,
                                          order: order,
                                        ),
                                      ),
                                    );
                                    ref.invalidate(customerOrdersProvider);
                                  },
                                ),
                                if (!isCancelled) ...[
                                  const SizedBox(width: 8),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF60b246),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                    ),
                                    icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                                    label: const Text(
                                      'REORDER',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                    onPressed: () => _reorderItems(context, order, rName),
                                  ),
                                ],
                                if (isDelivered) ...[
                                  const SizedBox(width: 8),
                                  if (!order.rated)
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.royalNavy,
                                        side: const BorderSide(color: AppColors.royalNavy),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      ),
                                      icon: const Icon(Icons.star_outline_rounded, size: 16),
                                      label: const Text('RATE ORDER', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                      onPressed: () {
                                        RateOrderBottomSheet.show(
                                          context,
                                          order,
                                          onRatingSubmitted: (updated) {
                                            ref.invalidate(customerOrdersProvider);
                                            if (context.mounted) setState(() {});
                                          },
                                        );
                                      },
                                    )
                                  else
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: AppColors.lightBlueTint,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: AppColors.borderBlueTint),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.star_rounded, size: 14, color: AppColors.warmGold),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Rated ★${order.restaurantRating ?? 5}',
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.royalNavy),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
          loading: () => const Center(
            child: CircularProgressIndicator(color: Color(0xFFfc8019)),
          ),
          error: (err, stack) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Text(
                'Error loading orders: $err',
                style: const TextStyle(color: Colors.red),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
