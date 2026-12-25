import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../models/category_model.dart';
import '../models/dish_model.dart';
import '../models/restaurant_model.dart';
import '../providers/app_providers.dart';
import '../services/storage_service.dart';
import '../widgets/floating_active_order_card.dart';
import '../widgets/dish_customization_bottom_sheet.dart';
import '../widgets/dish_details_bottom_sheet.dart';
import '../widgets/shimmer_loading.dart';
import '../theme/app_colors.dart';
import 'cart_screen.dart';

class MenuScreen extends ConsumerStatefulWidget {
  final String restaurantId;
  final String restaurantName;

  const MenuScreen({
    super.key,
    required this.restaurantId,
    required this.restaurantName,
  });

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

enum SortOption { relevance, priceLowToHigh, priceHighToLow, rating, vegOnly }

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _menuSearchController = TextEditingController();
  String _menuSearchQuery = '';
  SortOption _selectedSortOption = SortOption.relevance;

  List<CategoryModel> _availableCategories = [];
  CategoryModel? _selectedCategory; // null = "All"
  bool _isLoadingCategories = true;

  List<DishModel> _dishes = [];
  int _currentPage = 0;
  int _totalPages = 1;
  bool _isLoadingDishes = true;
  bool _isLoadingMoreDishes = false;

  double? _userLat;
  double? _userLng;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadUserCoords();
    _loadCategoriesAndInitialDishes();
  }

  @override
  void dispose() {
    _menuSearchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUserCoords() async {
    final latStr = await StorageService.getString('userLat');
    final lngStr = await StorageService.getString('userLng');
    if (latStr != null && lngStr != null) {
      if (mounted) {
        setState(() {
          _userLat = double.tryParse(latStr);
          _userLng = double.tryParse(lngStr);
        });
      }
    }
  }

  Future<void> _loadCategoriesAndInitialDishes() async {
    final api = ref.read(userApiServiceProvider);

    // Fetch categories and initial dishes in parallel for maximum speed
    final categoriesFuture = api.getCustomerRestaurantCategories(widget.restaurantId).then((cats) {
      if (mounted) {
        setState(() {
          _availableCategories = cats;
          _isLoadingCategories = false;
        });
      }
    }).catchError((_) {
      if (mounted) setState(() => _isLoadingCategories = false);
    });

    final dishesFuture = _fetchDishes(page: 0, reset: true);

    await Future.wait([categoriesFuture, dishesFuture]);
  }

  Future<void> _fetchDishes({required int page, bool reset = false}) async {
    if (reset) {
      setState(() {
        _isLoadingDishes = true;
        _currentPage = 0;
        _dishes = [];
      });
    } else {
      if (_isLoadingMoreDishes || _currentPage >= _totalPages - 1) return;
      setState(() => _isLoadingMoreDishes = true);
    }

    try {
      final api = ref.read(userApiServiceProvider);
      final result = await api.getCustomerRestaurantDishesPaginated(
        widget.restaurantId,
        page: page,
        size: 15,
        categoryId: _selectedCategory?.id,
      );

      final List<DishModel> newDishes = (result['dishes'] as List<DishModel>?) ?? [];
      final int totalP = (result['totalPages'] as num?)?.toInt() ?? 1;

      if (mounted) {
        setState(() {
          if (reset) {
            _dishes = newDishes;
          } else {
            _dishes.addAll(newDishes);
          }
          _currentPage = page;
          _totalPages = totalP;
          _isLoadingDishes = false;
          _isLoadingMoreDishes = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingDishes = false;
          _isLoadingMoreDishes = false;
        });
      }
    }
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      if (!_isLoadingDishes && !_isLoadingMoreDishes && _currentPage < _totalPages - 1) {
        _fetchDishes(page: _currentPage + 1, reset: false);
      }
    }
  }

  void _onCategorySelected(CategoryModel? category) {
    if (_selectedCategory?.id == category?.id) return;
    setState(() {
      _selectedCategory = category;
    });
    _fetchDishes(page: 0, reset: true);
  }

  String _getSortLabel(SortOption option) {
    switch (option) {
      case SortOption.priceLowToHigh:
        return 'Price: Low';
      case SortOption.priceHighToLow:
        return 'Price: High';
      case SortOption.rating:
        return 'Top Rated';
      case SortOption.vegOnly:
        return 'Veg Only';
      case SortOption.relevance:
        return 'Sort';
    }
  }

  void _showSortModalBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Container(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Sort Food Items By', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const Divider(),
                  _buildSortTile(SortOption.relevance, 'Relevance / Default', Icons.auto_awesome, ctx, setModalState),
                  _buildSortTile(SortOption.priceLowToHigh, 'Price: Low to High', Icons.arrow_upward, ctx, setModalState),
                  _buildSortTile(SortOption.priceHighToLow, 'Price: High to Low', Icons.arrow_downward, ctx, setModalState),
                  _buildSortTile(SortOption.rating, 'Top Rated ⭐', Icons.star_rate_rounded, ctx, setModalState),
                  _buildSortTile(SortOption.vegOnly, 'Veg Only 🌱', Icons.eco, ctx, setModalState),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSortTile(SortOption option, String title, IconData icon, BuildContext ctx, StateSetter setModalState) {
    final isSelected = _selectedSortOption == option;
    return ListTile(
      leading: Icon(icon, color: isSelected ? const Color(0xFFfc8019) : Colors.grey),
      title: Text(title, style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.normal, color: isSelected ? const Color(0xFFfc8019) : Colors.black87)),
      trailing: isSelected ? const Icon(Icons.check_circle, color: Color(0xFFfc8019)) : null,
      onTap: () {
        setState(() => _selectedSortOption = option);
        setModalState(() {});
        Navigator.pop(ctx);
      },
    );
  }

  void _onAddToCart(DishModel dish) {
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
        restaurantId: widget.restaurantId,
        restaurantName: widget.restaurantName,
      );
      return;
    }

    final result = ref.read(cartProvider.notifier).addItem(
          dish,
          widget.restaurantId,
          widget.restaurantName,
        );

    if (result == AddItemResult.restaurantConflict) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace cart items?'),
          content: Text('Your cart contains items from another restaurant. Do you want to discard them and add items from ${widget.restaurantName}?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('CANCEL'),
            ),
            TextButton(
              onPressed: () {
                ref.read(cartProvider.notifier).addItem(
                      dish,
                      widget.restaurantId,
                      widget.restaurantName,
                      forceClear: true,
                    );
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
        SnackBar(
          content: Text('${dish.name} added to cart'),
          duration: const Duration(seconds: 1),
        ),
      );
    }
  }

  Widget _buildVegIndicator(bool isVeg) {
    return Container(
      width: 16,
      height: 16,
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

  Widget _buildBlurredHeader(RestaurantModel? rest) {
    final rName = rest?.name ?? widget.restaurantName;
    final rRating = (rest?.rating != null && rest!.rating > 0)
        ? rest.rating.toStringAsFixed(1)
        : '4.3';
    final rCost = rest?.costForTwo != null
        ? '₹${rest!.costForTwo!.toStringAsFixed(0)} for two'
        : null;
    final rCuisine = rest?.cuisine;

    double uLat = _userLat ?? 22.7196;
    double uLng = _userLng ?? 75.8577;

    final shopLat = rest?.latitude ?? (22.7196 + ((widget.restaurantId.hashCode.abs() % 40) - 20) * 0.0015);
    final shopLng = rest?.longitude ?? (75.8577 + ((widget.restaurantId.hashCode.abs() % 40) - 20) * 0.0015);

    final meters = Geolocator.distanceBetween(uLat, uLng, shopLat, shopLng);
    double distanceKm = meters / 1000.0;
    if (distanceKm < 0.8) distanceKm = 1.2;

    final drivingMinutes = (distanceKm * 2.5).ceil();
    final totalMinutes = 10 + drivingMinutes;
    final minTime = (totalMinutes / 5).floor() * 5;
    final maxTime = minTime + 5;

    final realDelivery = '$minTime-$maxTime mins | ${distanceKm.toStringAsFixed(1)} km';

    final String? bgImage = (rest?.imageUrl != null && rest!.imageUrl!.isNotEmpty)
        ? rest.imageUrl
        : null;

    return ClipRect(
      child: SizedBox(
        width: double.infinity,
        child: Stack(
          children: [
            // Background Image
            Positioned.fill(
              child: bgImage != null
                  ? Image.network(
                      bgImage,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(color: const Color(0xFF282c3f)),
                    )
                  : Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF282c3f), Color(0xFF1c1e2d)],
                        ),
                      ),
                    ),
            ),
            if (bgImage != null)
              Positioned.fill(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.40),
                          Colors.black.withValues(alpha: 0.80),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.30),
                        Colors.black.withValues(alpha: 0.70),
                      ],
                    ),
                  ),
                ),
              ),

            // Floating Circular Action Buttons (Back)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 14,
              child: CircleAvatar(
                backgroundColor: Colors.black.withValues(alpha: 0.5),
                radius: 18,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ),

            // Restaurant Details Content Overlay
            Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 56,
                bottom: 20.0,
                left: 20.0,
                right: 20.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rName,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF60b246),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.star, color: Colors.white, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              rRating,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (rCost != null) ...[
                        const SizedBox(width: 10),
                        Text(
                          '• $rCost',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (rCuisine != null && rCuisine.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      rCuisine,
                      style: const TextStyle(
                        color: Color(0xFFffab40),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.access_time_filled, size: 16, color: Colors.white70),
                      const SizedBox(width: 4),
                      Text(
                        realDelivery,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  if (rest?.description != null && rest!.description!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      rest.description!,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                  ],
                  if (rest?.licenseNumber != null && rest!.licenseNumber!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'FSSAI Lic. No: ${rest.licenseNumber}',
                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final restaurantDetailsAsync = ref.watch(restaurantByIdProvider(widget.restaurantId));
    final combosAsync = ref.watch(combosProvider(widget.restaurantId));
    final cartState = ref.watch(cartProvider);
    final activeOrder = ref.watch(activeOrderProvider);

    return Scaffold(
      backgroundColor: Colors.grey[50],
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          // 1. Restaurant Header (Loads via Shimmer while fetching details)
          SliverToBoxAdapter(
            child: restaurantDetailsAsync.when(
              data: (rest) => _buildBlurredHeader(rest),
              loading: () => const RestaurantHeaderShimmer(),
              error: (_, __) => _buildBlurredHeader(null),
            ),
          ),

          // In-Restaurant Menu Search Bar & Sort Button
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16.0, 12.0, 16.0, 4.0),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 2.0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey[300]!),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: TextField(
                        controller: _menuSearchController,
                        onChanged: (value) {
                          setState(() {
                            _menuSearchQuery = value.trim().toLowerCase();
                          });
                        },
                        decoration: InputDecoration(
                          icon: const Icon(Icons.search, color: AppColors.royalNavy, size: 22),
                          hintText: "Search in ${widget.restaurantName}...",
                          hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                          border: InputBorder.none,
                          suffixIcon: _menuSearchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, color: Colors.grey, size: 20),
                                  onPressed: () {
                                    _menuSearchController.clear();
                                    setState(() => _menuSearchQuery = '');
                                  },
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Sort Button Right Beside Search Box
                  InkWell(
                    onTap: () => _showSortModalBottomSheet(context),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: _selectedSortOption != SortOption.relevance ? AppColors.lightBlueTint : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _selectedSortOption != SortOption.relevance ? AppColors.royalNavy : Colors.grey[300]!),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.swap_vert_rounded, color: _selectedSortOption != SortOption.relevance ? AppColors.royalNavy : Colors.black87, size: 20),
                          const SizedBox(width: 4),
                          Text(
                            _getSortLabel(_selectedSortOption),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: _selectedSortOption != SortOption.relevance ? AppColors.royalNavy : Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 2. Available Categories Horizontal Tab Chips Bar
          SliverToBoxAdapter(
            child: Container(
              height: 50,
              color: Colors.white,
              margin: const EdgeInsets.symmetric(vertical: 8),
              child: _isLoadingCategories
                  ? const CategoryChipShimmer()
                  : ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _availableCategories.length + 1, // +1 for "All"
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          final isSelected = _selectedCategory == null;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              selected: isSelected,
                              label: const Text('All'),
                              labelStyle: TextStyle(
                                color: isSelected ? Colors.white : Colors.black87,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                              ),
                              backgroundColor: Colors.grey[100],
                              selectedColor: AppColors.royalNavy,
                              onSelected: (_) => _onCategorySelected(null),
                            ),
                          );
                        }

                        final category = _availableCategories[index - 1];
                        final isSelected = _selectedCategory?.id == category.id;

                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: isSelected,
                            label: Text(category.name),
                            labelStyle: TextStyle(
                              color: isSelected ? Colors.white : Colors.black87,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            ),
                            backgroundColor: Colors.grey[100],
                            selectedColor: AppColors.royalNavy,
                            onSelected: (_) => _onCategorySelected(category),
                          ),
                        );
                      },
                    ),
            ),
          ),

          // 3. Combos Carousel Section
          combosAsync.when(
            data: (combos) {
              if (combos.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());

              return SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text(
                        'Best Combo Offers 🔥',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(
                      height: 140,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: combos.length,
                        itemBuilder: (context, index) {
                          final combo = combos[index];
                          return Card(
                            margin: const EdgeInsets.only(right: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            color: Colors.orange[50],
                            child: Container(
                              width: 220,
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(combo.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                  Text(combo.description ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.black54)),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('₹${combo.price.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFFfc8019))),
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFFfc8019),
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                        ),
                                        onPressed: () {
                                          final dummyDish = DishModel(
                                            id: combo.id,
                                            name: combo.name,
                                            price: combo.price,
                                            description: combo.description,
                                            imageUrl: combo.imageUrl,
                                          );
                                          _onAddToCart(dummyDish);
                                        },
                                        child: const Text('ADD', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
            loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
            error: (_, __) => const SliverToBoxAdapter(child: SizedBox.shrink()),
          ),

          // 4. Paginated Food Items (Dishes) List
          Builder(
            builder: (context) {
              var displayedDishes = _menuSearchQuery.isEmpty
                  ? List<DishModel>.from(_dishes)
                  : _dishes.where((d) {
                      final nameMatch = d.name.toLowerCase().contains(_menuSearchQuery);
                      final catMatch = (d.categoryName ?? '').toLowerCase().contains(_menuSearchQuery);
                      final descMatch = (d.description ?? '').toLowerCase().contains(_menuSearchQuery);
                      return nameMatch || catMatch || descMatch;
                    }).toList();

              if (_selectedSortOption == SortOption.priceLowToHigh) {
                displayedDishes.sort((a, b) => a.price.compareTo(b.price));
              } else if (_selectedSortOption == SortOption.priceHighToLow) {
                displayedDishes.sort((a, b) => b.price.compareTo(a.price));
              } else if (_selectedSortOption == SortOption.rating) {
                displayedDishes.sort((a, b) => (b.rating ?? 0.0).compareTo(a.rating ?? 0.0));
              } else if (_selectedSortOption == SortOption.vegOnly) {
                displayedDishes = displayedDishes.where((d) => d.isVeg).toList();
              }

              if (_isLoadingDishes) {
                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, __) => const DishCardShimmer(),
                    childCount: 4,
                  ),
                );
              }

              if (displayedDishes.isEmpty) {
                return SliverToBoxAdapter(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: Text(
                        _menuSearchQuery.isNotEmpty
                            ? 'No items matching "$_menuSearchQuery" in ${widget.restaurantName}'
                            : 'No food items available in ${_selectedCategory?.name ?? "All"}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.grey, fontSize: 14),
                      ),
                    ),
                  ),
                );
              }

              return SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final dish = displayedDishes[index];
                    final cartItem = cartState.items[dish.id];
                    final itemQty = cartItem?.quantity ?? 0;
                    final dbImageUrl = dish.imageUrl;

                  return InkWell(
                    onTap: () {
                      DishDetailsBottomSheet.show(
                        context,
                        dish,
                        restaurantId: widget.restaurantId,
                        restaurantName: widget.restaurantName,
                      );
                    },
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                      margin: const EdgeInsets.only(bottom: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Details
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _buildVegIndicator(dish.isVeg),
                                    const SizedBox(width: 8),
                                    if (!dish.available)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.red[50],
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: Colors.red[300]!),
                                        ),
                                        child: const Text(
                                          'OUT OF STOCK',
                                          style: TextStyle(
                                            color: Colors.red,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 10,
                                          ),
                                        ),
                                      )
                                    else if (dish.discountBadge != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.pink[50],
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          dish.discountBadge!,
                                          style: TextStyle(
                                            color: Colors.pink[800],
                                            fontWeight: FontWeight.bold,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  dish.name,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.black87,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Text(
                                      '₹${dish.price.toStringAsFixed(0)}',
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black,
                                      ),
                                    ),
                                    if (dish.originalPrice != null && dish.originalPrice! > dish.price) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        '₹${dish.originalPrice!.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Colors.grey,
                                          decoration: TextDecoration.lineThrough,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (dish.description != null && dish.description!.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    dish.description!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),

                          // Image & ADD Button
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: 110,
                                  height: 110,
                                  color: Colors.grey[200],
                                  child: (dbImageUrl != null && dbImageUrl.isNotEmpty)
                                      ? Image.network(
                                          dbImageUrl,
                                          width: 110,
                                          height: 110,
                                          fit: BoxFit.cover,
                                          errorBuilder: (context, error, stackTrace) {
                                            return Container(
                                              color: Colors.grey[300],
                                              child: const Column(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(Icons.fastfood, size: 32, color: Colors.grey),
                                                  SizedBox(height: 4),
                                                  Text('No Image', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                                ],
                                              ),
                                            );
                                          },
                                        )
                                      : Container(
                                          color: Colors.grey[300],
                                          child: const Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Icon(Icons.fastfood, size: 32, color: Colors.grey),
                                              SizedBox(height: 4),
                                              Text('No Image', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                            ],
                                          ),
                                        ),
                                ),
                              ),
                              Positioned(
                                bottom: -12,
                                left: 5,
                                right: 5,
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
                                          padding: const EdgeInsets.symmetric(vertical: 8),
                                          decoration: BoxDecoration(
                                            color: Colors.grey[200],
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: Colors.red[300]!),
                                          ),
                                          child: const Text(
                                            'OUT OF STOCK',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: Colors.red,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 9,
                                            ),
                                          ),
                                        ),
                                      )
                                    : itemQty == 0
                                        ? ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.white,
                                              foregroundColor: const Color(0xFF60b246),
                                              elevation: 2,
                                              side: BorderSide(color: Colors.grey[300]!),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              padding: const EdgeInsets.symmetric(vertical: 4),
                                            ),
                                            onPressed: () => _onAddToCart(dish),
                                            child: const Text('ADD', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                          )
                                        : Container(
                                            height: 36,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: Colors.grey[300]!),
                                              boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                                            ),
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                              children: [
                                                InkWell(
                                                  onTap: () => ref.read(cartProvider.notifier).decrementQuantity(dish.id),
                                                  child: const Padding(
                                                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                                    child: Icon(Icons.remove, size: 16, color: Colors.green),
                                                  ),
                                                ),
                                                Text(
                                                  '$itemQty',
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.green),
                                                ),
                                                InkWell(
                                                  onTap: () => ref.read(cartProvider.notifier).incrementQuantity(dish.id),
                                                  child: const Padding(
                                                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                                    child: Icon(Icons.add, size: 16, color: Colors.green),
                                                  ),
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
                childCount: displayedDishes.length,
              ),
            );
          },
        ),

          // Bottom Pagination Shimmer Cards
          if (_isLoadingMoreDishes)
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, __) => const DishCardShimmer(),
                childCount: 2,
              ),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 100)),
        ],
      ),
      bottomSheet: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (activeOrder != null) const FloatingActiveOrderCard(),
          if (cartState.items.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF60b246),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8, offset: const Offset(0, -2))
                ],
              ),
              child: SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${cartState.totalItemCount} ${cartState.totalItemCount == 1 ? "ITEM" : "ITEMS"}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                        Text(
                          '₹${cartState.itemTotal.toStringAsFixed(0)}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                        ),
                      ],
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF60b246),
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.shopping_bag_outlined),
                      label: const Text('VIEW CART', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const CartScreen()),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
