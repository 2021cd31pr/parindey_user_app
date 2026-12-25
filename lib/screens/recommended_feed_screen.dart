import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/dish_model.dart';
import '../providers/app_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/dish_customization_bottom_sheet.dart';
import '../widgets/dish_details_bottom_sheet.dart';
import '../widgets/shimmer_loading.dart';

class RecommendedFeedScreen extends ConsumerStatefulWidget {
  final String? cityId;
  final double? latitude;
  final double? longitude;
  final bool vegOnly;

  const RecommendedFeedScreen({
    super.key,
    this.cityId,
    this.latitude,
    this.longitude,
    this.vegOnly = false,
  });

  @override
  ConsumerState<RecommendedFeedScreen> createState() => _RecommendedFeedScreenState();
}

class _RecommendedFeedScreenState extends ConsumerState<RecommendedFeedScreen> {
  final ScrollController _scrollController = ScrollController();
  List<DishModel> _dishes = [];
  int _currentPage = 0;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _fetchPage(0);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      if (!_isLoading && !_isLoadingMore && _hasMore) {
        _fetchPage(_currentPage + 1);
      }
    }
  }

  Future<void> _fetchPage(int page) async {
    if (page == 0) {
      setState(() => _isLoading = true);
    } else {
      setState(() => _isLoadingMore = true);
    }

    try {
      final api = ref.read(userApiServiceProvider);
      final newItems = await api.getRecommendedDishesPaginated(
        cityId: widget.cityId,
        latitude: widget.latitude,
        longitude: widget.longitude,
        vegOnly: widget.vegOnly,
        page: page,
        size: 20,
      );

      if (mounted) {
        setState(() {
          if (page == 0) {
            _dishes = newItems;
          } else {
            _dishes.addAll(newItems);
          }
          _currentPage = page;
          _hasMore = newItems.length >= 20;
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  Widget _buildVegIndicator(bool isVeg) {
    return Container(
      width: 14,
      height: 14,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        border: Border.all(
          color: isVeg ? Colors.green[700]! : Colors.red[700]!,
          width: 1.5,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: isVeg ? Colors.green[700] : Colors.red[700],
          shape: BoxShape.circle,
        ),
      ),
    );
  }

  void _onAddToCart(DishModel dish, String restaurantId, String restaurantName) {
    if (!dish.available) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This item is currently out of stock'),
          backgroundColor: Colors.redAccent,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    if (dish.hasCustomizations) {
      DishCustomizationBottomSheet.show(
        context,
        dish,
        restaurantId: restaurantId,
        restaurantName: restaurantName,
      );
      return;
    }
    ref.read(userApiServiceProvider).trackDishEvent(dish.id, 'CART_ADD');
    final result = ref.read(cartProvider.notifier).addItem(dish, restaurantId, restaurantName);
    if (result == AddItemResult.restaurantConflict) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace cart items?'),
          content: Text('Your cart contains items from another restaurant. Discard them and add items from $restaurantName?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('CANCEL'),
            ),
            TextButton(
              onPressed: () {
                ref.read(cartProvider.notifier).addItem(dish, restaurantId, restaurantName, forceClear: true);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${dish.name} added to cart')),
                );
              },
              child: const Text('REPLACE', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${dish.name} added to cart'), duration: const Duration(seconds: 1)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartState = ref.watch(cartProvider);

    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('Recommended For You ⭐', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: _isLoading
          ? ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: 4,
              itemBuilder: (_, __) => const DishCardShimmer(),
            )
          : _dishes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.restaurant_menu, size: 64, color: Colors.grey[400]),
                        const SizedBox(height: 12),
                        const Text('No recommended dishes available', style: TextStyle(color: Colors.grey, fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(16),
                  itemCount: _dishes.length + (_isLoadingMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= _dishes.length) {
                      return const DishCardShimmer();
                    }
                    final dish = _dishes[index];
                    final rId = dish.restaurantId ?? 'd4afb18f-307c-4af2-9aa3-6085bfd8e7ea';
                    final rName = dish.restaurantName ?? 'Restaurant Partner';
                    final dbImageUrl = dish.imageUrl;

                    final cartItem = cartState.items[dish.id];
                    final itemQty = cartItem?.quantity ?? 0;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 6, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: InkWell(
                        onTap: () {
                          ref.read(userApiServiceProvider).trackDishEvent(dish.id, 'VIEW');
                          DishDetailsBottomSheet.show(
                            context,
                            dish,
                            restaurantId: rId,
                            restaurantName: rName,
                          );
                        },
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      _buildVegIndicator(dish.isVeg),
                                      if (dish.reason != null && dish.reason!.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppColors.lightBlueTint,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              dish.reason!,
                                              style: const TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold, fontSize: 10),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(dish.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
                                  const SizedBox(height: 4),
                                  Text('₹${dish.price.toStringAsFixed(0)} • $rName', style: const TextStyle(color: Colors.black54, fontSize: 13)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.bottomCenter,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    width: 90,
                                    height: 90,
                                    color: Colors.grey[200],
                                    child: (dbImageUrl != null && dbImageUrl.isNotEmpty)
                                        ? Image.network(
                                            dbImageUrl,
                                            width: 90,
                                            height: 90,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => const Icon(Icons.fastfood, color: Colors.grey),
                                          )
                                        : const Icon(Icons.fastfood, color: Colors.grey),
                                  ),
                                ),
                                Positioned(
                                  bottom: -10,
                                  child: !dish.available
                                      ? InkWell(
                                          onTap: () {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(
                                                content: Text('This item is currently out of stock'),
                                                backgroundColor: Colors.redAccent,
                                                duration: Duration(seconds: 2),
                                              ),
                                            );
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: Colors.grey[200],
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: Colors.red[300]!),
                                            ),
                                            child: const Text('OUT OF STOCK', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 9)),
                                          ),
                                        )
                                      : itemQty == 0
                                          ? ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                foregroundColor: const Color(0xFF60b246),
                                                elevation: 2,
                                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                                                side: BorderSide(color: Colors.grey[300]!),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              ),
                                              onPressed: () => _onAddToCart(dish, rId, rName),
                                              child: const Text('ADD', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                            )
                                          : Container(
                                          height: 30,
                                          padding: const EdgeInsets.symmetric(horizontal: 6),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: Colors.green),
                                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              InkWell(
                                                onTap: () => ref.read(cartProvider.notifier).decrementQuantity(dish.id),
                                                child: const Icon(Icons.remove, size: 14, color: Colors.green),
                                              ),
                                              Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                                child: Text('$itemQty', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.green)),
                                              ),
                                              InkWell(
                                                onTap: () => ref.read(cartProvider.notifier).incrementQuantity(dish.id),
                                                child: const Icon(Icons.add, size: 14, color: Colors.green),
                                              ),
                                            ],
                                          ),
                                        ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
