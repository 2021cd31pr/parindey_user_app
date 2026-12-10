import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/order_model.dart';
import '../models/restaurant_model.dart';
import '../models/dish_model.dart';
import '../providers/app_providers.dart';
import 'cart_screen.dart';
import 'order_tracking_screen.dart';

class OrderHistoryScreen extends ConsumerWidget {
  const OrderHistoryScreen({super.key});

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
    return 'Main Market, Indore';
  }

  String? _getDishImageUrl(OrderResponse order) {
    if (order.items == null || order.items!.isEmpty) return null;
    for (final rawItem in order.items!) {
      if (rawItem is Map) {
        final itemMap = Map<String, dynamic>.from(rawItem);
        final img = itemMap['imageUrl']?.toString() ??
            itemMap['image']?.toString() ??
            itemMap['dishImageUrl']?.toString() ??
            itemMap['photo']?.toString();
        if (img != null && img.trim().isNotEmpty && img != 'null') {
          return img.trim();
        }
      }
    }
    return null;
  }

  void _reorderItems(BuildContext context, WidgetRef ref, OrderResponse order, String restaurantName) {
    final rawItems = order.items;
    final rId = order.restaurantId.isNotEmpty ? order.restaurantId : 'd4afb18f-307c-4af2-9aa3-6085bfd8e7ea';

    if (rawItems == null || rawItems.isEmpty) {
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

    for (final rawItem in rawItems) {
      if (rawItem is Map) {
        final itemMap = Map<String, dynamic>.from(rawItem);
        final dishId = itemMap['dishId']?.toString() ?? itemMap['id']?.toString() ?? 'dish-${DateTime.now().millisecondsSinceEpoch}';
        final dishName = itemMap['dishName']?.toString() ?? itemMap['name']?.toString() ?? 'Food Item';
        final qty = (itemMap['quantity'] as num?)?.toInt() ?? 1;
        final price = (itemMap['unitPrice'] as num?)?.toDouble() ?? (itemMap['price'] as num?)?.toDouble() ?? 100.0;
        final isVeg = itemMap['isVeg'] as bool? ?? itemMap['veg'] as bool? ?? true;

        final dummyDish = DishModel(
          id: dishId,
          name: dishName,
          price: price,
          isVeg: isVeg,
          restaurantId: rId,
          restaurantName: restaurantName,
        );

        for (int i = 0; i < qty; i++) {
          ref.read(cartProvider.notifier).addItem(
                dummyDish,
                rId,
                restaurantName,
                forceClear: (addedCount == 0 && i == 0),
              );
        }
        addedCount++;
      }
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
    Color bg = Colors.orange[50]!;
    Color text = const Color(0xFFe65100);
    String label = status.replaceAll('_', ' ');

    if (s == 'DELIVERED') {
      bg = Colors.green[50]!;
      text = Colors.green[800]!;
      label = 'Delivered 🟢';
    } else if (s == 'CANCELLED') {
      bg = Colors.red[50]!;
      text = Colors.red[800]!;
      label = 'Cancelled 🔴';
    } else if (s == 'OUT_FOR_DELIVERY') {
      label = 'Out for Delivery 🛵';
    } else if (s == 'PREPARING') {
      label = 'Cooking 👨‍🍳';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(color: text, fontWeight: FontWeight.bold, fontSize: 11),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(customerOrdersProvider);
    final restaurantsAsync = ref.watch(restaurantsProvider);
    final restaurants = restaurantsAsync.value ?? [];

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('My Orders', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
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
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.receipt_long, size: 80, color: Colors.grey[400]),
                    const SizedBox(height: 16),
                    const Text('No past orders yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                    const SizedBox(height: 8),
                    const Text('Your completed and active orders will appear here', style: TextStyle(color: Colors.grey), textAlign: TextAlign.center),
                  ],
                ),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: orders.length,
            itemBuilder: (context, index) {
              final order = orders[index];
              final orderId = order.id.length > 8 ? order.id.substring(0, 8) : order.id;
              final rName = _getRestaurantName(order, restaurants);
              final rAddress = _getRestaurantAddress(order, restaurants);
              final isCancelled = order.status.toUpperCase() == 'CANCELLED';

              final String? dishImg = _getDishImageUrl(order);

              return Card(
                margin: const EdgeInsets.only(bottom: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 1,
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Row
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 50,
                              height: 50,
                              child: dishImg != null && dishImg.isNotEmpty
                                  ? Image.network(
                                      dishImg,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        color: const Color(0xFFFFF3E0),
                                        child: const Icon(Icons.storefront, color: Color(0xFFfc8019), size: 24),
                                      ),
                                    )
                                  : Container(
                                      color: const Color(0xFFFFF3E0),
                                      child: const Icon(Icons.storefront, color: Color(0xFFfc8019), size: 24),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rName,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Colors.black),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(rAddress, style: const TextStyle(color: Colors.grey, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                                const SizedBox(height: 2),
                                Text('Order #$orderId', style: const TextStyle(color: Colors.black54, fontSize: 12, fontWeight: FontWeight.w500)),
                              ],
                            ),
                          ),
                          _buildStatusBadge(order.status),
                        ],
                      ),

                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1),
                      ),

                      // Delivery Address
                      Row(
                        children: [
                          const Icon(Icons.location_on_outlined, size: 16, color: Colors.grey),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Delivered to: ${order.deliveryAddress}',
                              style: const TextStyle(color: Colors.black87, fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),

                      if (order.couponDiscount > 0) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.local_offer, size: 14, color: Color(0xFF60b246)),
                            const SizedBox(width: 6),
                            Text(
                              'Saved ₹${order.couponDiscount.toStringAsFixed(0)} with ${order.appliedCouponCode ?? "Coupon"}',
                              style: const TextStyle(color: Color(0xFF60b246), fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 14),

                      // Bottom Action Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Total Amount', style: TextStyle(fontSize: 11, color: Colors.grey)),
                              Text(
                                '₹${order.totalAmount.toStringAsFixed(0)}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.black),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFfc8019),
                                  side: const BorderSide(color: Color(0xFFfc8019)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                                icon: const Icon(Icons.navigation_outlined, size: 16),
                                label: const Text('TRACK', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                onPressed: () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => OrderTrackingScreen(orderId: order.id, order: order),
                                    ),
                                  );
                                  // Refresh the orders list when returning from the tracking screen
                                  ref.invalidate(customerOrdersProvider);
                                },
                              ),
                              if (!isCancelled) ...[
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF60b246),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  ),
                                  icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                                  label: const Text('REORDER', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
                                  onPressed: () => _reorderItems(context, ref, order, rName),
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
        error: (err, stack) {
          final isNetworkError = err.toString().toLowerCase().contains('socket') ||
              err.toString().toLowerCase().contains('network') ||
              err.toString().toLowerCase().contains('connection') ||
              err.toString().toLowerCase().contains('failed');

          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isNetworkError ? Icons.wifi_off_rounded : Icons.error_outline,
                    size: 80,
                    color: isNetworkError ? Colors.orange[800] : Colors.red[400],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isNetworkError ? 'No Internet Connection' : 'Something went wrong',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isNetworkError
                        ? 'Please check your network connection and try again.'
                        : err.toString(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFfc8019),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    ),
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    label: const Text('RETRY', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    onPressed: () => ref.invalidate(customerOrdersProvider),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
}
