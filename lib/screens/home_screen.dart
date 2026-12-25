import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../models/city_model.dart';
import '../models/restaurant_model.dart';
import '../models/dish_model.dart';
import '../models/recommendation_model.dart';
import '../providers/app_providers.dart';
import 'menu_screen.dart';
import 'cart_screen.dart';
import 'profile_screen.dart';
import 'category_dishes_screen.dart';
import 'recommended_feed_screen.dart';
import '../widgets/floating_active_order_card.dart';
import '../widgets/dish_details_bottom_sheet.dart';
import '../widgets/shimmer_loading.dart';
import '../services/location_service.dart';
import '../services/fcm_service.dart';
import '../widgets/swiggy_voice_search_modal.dart';
import '../models/order_model.dart';
import '../theme/app_colors.dart';
import '../widgets/dish_customization_bottom_sheet.dart';
import '../widgets/rate_order_bottom_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  List<RestaurantModel>? gpsNearbyRestaurants;
  bool isGpsLoading = false;

  final List<String> bannerImages = [
    'https://images.unsplash.com/photo-1504674900247-0877df9cc836?ixlib=rb-4.0.3&auto=format&fit=crop&w=600&q=80',
    'https://images.unsplash.com/photo-1493770348161-369560ae357d?ixlib=rb-4.0.3&auto=format&fit=crop&w=600&q=80',
    'https://images.unsplash.com/photo-1476224203421-9ac39bcb3327?ixlib=rb-4.0.3&auto=format&fit=crop&w=600&q=80',
  ];

  Position? _userGpsPos;

  Map<String, String> _calculateRealDistanceAndDeliveryTime(RestaurantModel restaurant) {
    double distanceKm;

    if (restaurant.distanceKm != null && restaurant.distanceKm! > 0) {
      distanceKm = restaurant.distanceKm!;
    } else {
      final selectedAddress = ref.watch(selectedAddressProvider);
      final savedAddresses = ref.watch(savedAddressesProvider);
      final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

      double userLat = activeAddress?.latitude ?? _userGpsPos?.latitude ?? 22.7196;
      double userLng = activeAddress?.longitude ?? _userGpsPos?.longitude ?? 75.8577;

      final double shopLat = restaurant.latitude ?? (22.7196 + ((restaurant.id.hashCode.abs() % 40) - 20) * 0.0015);
      final double shopLng = restaurant.longitude ?? (75.8577 + ((restaurant.id.hashCode.abs() % 40) - 20) * 0.0015);

      final meters = Geolocator.distanceBetween(userLat, userLng, shopLat, shopLng);
      distanceKm = meters / 1000.0;
      if (distanceKm < 0.5) distanceKm = 0.8;
    }

    // Driving time @ ~24 km/h (2.5 mins per km) + 10 mins kitchen food preparation
    final int drivingMinutes = (distanceKm * 2.5).ceil();
    final int totalMinutes = 10 + drivingMinutes;
    final int minTime = (totalMinutes / 5).floor() * 5;
    final int maxTime = minTime + 5;

    return {
      'distance': '${distanceKm.toStringAsFixed(1)} km',
      'time': '$minTime-$maxTime mins',
    };
  }

  bool _isInitializing = true;
  bool _isServiceAvailable = true;
  String _detectedCity = '';
  final ScrollController _scrollController = ScrollController();
  int _visibleRestaurantCount = 10;

  HomeRecommendationResponse? _homeRecommendations;
  bool _isLoadingRecommendations = false;
  int _recommendationRequestToken = 0;

  OrderResponse? _recentUnratedOrder;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initLocationAndCity();
      _fetchHomeRecommendations();
      _checkRecentUnratedOrder();
      FcmService().initialize(context, apiService: ref.read(userApiServiceProvider));
    });
  }

  Future<void> _checkRecentUnratedOrder() async {
    try {
      final api = ref.read(userApiServiceProvider);
      final orders = await api.getCustomerOrders();
      final deliveredUnrated = orders.where((o) => o.status.toUpperCase() == 'DELIVERED' && !o.rated).firstOrNull;
      if (mounted) {
        setState(() {
          _recentUnratedOrder = deliveredUnrated;
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchHomeRecommendations({bool forceRefresh = false}) async {
    if (_isLoadingRecommendations && !forceRefresh) return;
    final int requestToken = ++_recommendationRequestToken;
    if (mounted) setState(() => _isLoadingRecommendations = true);

    try {
      final api = ref.read(userApiServiceProvider);
      final selectedCity = ref.read(selectedCityProvider);
      final selectedAddress = ref.read(selectedAddressProvider);
      final savedAddresses = ref.read(savedAddressesProvider);
      final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

      final double targetLat = activeAddress?.latitude ?? _userGpsPos?.latitude ?? 22.7196;
      final double targetLng = activeAddress?.longitude ?? _userGpsPos?.longitude ?? 75.8577;

      var recs = await api.getHomeRecommendations(
        cityId: selectedCity?.id,
        latitude: targetLat,
        longitude: targetLng,
        addressId: activeAddress?.id,
        radiusInKm: 15.0,
      );

      if (recs.recommendedForYou.isEmpty && recs.trendingNearYou.isEmpty) {
        final fallbackDishes = await api.getRecommendedDishesPaginated(
          cityId: selectedCity?.id,
          latitude: targetLat,
          longitude: targetLng,
          addressId: activeAddress?.id,
          page: 0,
          size: 20,
        );

        if (fallbackDishes.isNotEmpty) {
          recs = HomeRecommendationResponse(
            mealSlot: recs.mealSlot ?? 'TODAY',
            greeting: recs.greeting ?? 'Recommended For You',
            personalized: recs.personalized,
            serviceAvailable: recs.serviceAvailable,
            comingSoon: recs.comingSoon,
            statusMessage: recs.statusMessage,
            orderAgain: recs.orderAgain,
            recommendedForYou: fallbackDishes,
            trendingNearYou: recs.trendingNearYou,
            greatDeals: recs.greatDeals,
          );
        }
      }

      if (mounted && requestToken == _recommendationRequestToken) {
        setState(() {
          _homeRecommendations = recs;
          _isLoadingRecommendations = false;
        });
      }
    } catch (_) {
      if (mounted && requestToken == _recommendationRequestToken) {
        setState(() => _isLoadingRecommendations = false);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 300) {
      setState(() {
        _visibleRestaurantCount += 10;
      });
    }
  }

  Future<void> _initLocationAndCity() async {
    final currentCity = ref.read(selectedCityProvider);
    if (currentCity != null) {
      // City already loaded during splash screen — do NOT fetch location again!
      if (mounted) {
        setState(() {
          _isServiceAvailable = true;
          _isInitializing = false;
        });
      }
      return;
    }

    setState(() => _isInitializing = true);
    final pos = await LocationService.getCurrentLocation();

    if (pos == null) {
      if (mounted) setState(() => _isInitializing = false);
      return;
    }

    _userGpsPos = pos;
    final address = await LocationService.reverseGeocode(pos.latitude, pos.longitude);
    final userCity = address.city.trim();
    _detectedCity = userCity;

    try {
      final api = ref.read(userApiServiceProvider);
      final dbCities = await api.getCities();

      final match = userCity.isNotEmpty
          ? dbCities.where((c) => c.name.toLowerCase() == userCity.toLowerCase()).firstOrNull
          : dbCities.firstOrNull;

      if (mounted) {
        if (match != null) {
          ref.read(selectedCityProvider.notifier).selectCity(match);
          setState(() {
            gpsNearbyRestaurants = null;
            _isServiceAvailable = true;
            _isInitializing = false;
          });
          _fetchHomeRecommendations(forceRefresh: true);
        } else {
          setState(() {
            _isServiceAvailable = false;
            _isInitializing = false;
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isInitializing = false);
    }
  }

  Future<void> _detectLocationAndFetchNearby() async {
    setState(() => isGpsLoading = true);
    final position = await LocationService.getCurrentLocation(
      onError: (message) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      },
    );

    if (position == null) {
      setState(() => isGpsLoading = false);
      return;
    }

    try {
      final address = await LocationService.reverseGeocode(position.latitude, position.longitude);
      final userCity = address.city.trim();

      final api = ref.read(userApiServiceProvider);
      final dbCities = await api.getCities();
      final match = userCity.isNotEmpty
          ? dbCities.where((c) => c.name.toLowerCase() == userCity.toLowerCase()).firstOrNull
          : null;

      if (match != null) {
        ref.read(selectedCityProvider.notifier).selectCity(match);
      }

      final nearby = await api.getNearbyRestaurants(
        latitude: position.latitude,
        longitude: position.longitude,
        radiusInKm: 15.0,
      );

      if (!mounted) return;
      setState(() {
        _userGpsPos = position;
        gpsNearbyRestaurants = nearby;
        _isServiceAvailable = true;
        isGpsLoading = false;
      });
      _fetchHomeRecommendations(forceRefresh: true);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Found ${nearby.length} nearby restaurants via GPS'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => isGpsLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Location error: $e')),
        );
      }
    }
  }

  Widget _buildRecommendationDishCard(DishModel dish, {bool isLarge = false}) {
    final cartState = ref.watch(cartProvider);
    final cartItem = cartState.items[dish.id];
    final itemQty = cartItem?.quantity ?? 0;
    final rId = dish.restaurantId ?? 'd4afb18f-307c-4af2-9aa3-6085bfd8e7ea';
    final rName = dish.restaurantName ?? 'Restaurant Partner';

    return Container(
      width: isLarge ? 210 : 170,
      margin: const EdgeInsets.only(right: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey[200]!),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          ref.read(userApiServiceProvider).trackDishEvent(dish.id, 'VIEW');
          DishDetailsBottomSheet.show(
            context,
            dish,
            restaurantId: rId,
            restaurantName: rName,
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(10.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      height: 95,
                      width: double.infinity,
                      color: Colors.grey[100],
                      child: (dish.imageUrl != null && dish.imageUrl!.isNotEmpty)
                          ? Image.network(
                              dish.imageUrl!,
                              height: 95,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: Colors.grey[200],
                                child: const Icon(Icons.fastfood, color: Colors.grey),
                              ),
                            )
                          : Container(
                              color: Colors.grey[200],
                              child: const Icon(Icons.fastfood, color: Colors.grey),
                            ),
                    ),
                  ),
                  if (dish.reason != null && dish.reason!.isNotEmpty)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.royalNavy,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          dish.reason!,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 9),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        shape: BoxShape.circle,
                      ),
                      child: _buildVegIndicator(dish.isVeg),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                dish.name,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      rName,
                      style: const TextStyle(color: Colors.grey, fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (dish.rating != null && dish.rating! > 0) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.star, size: 12, color: Color(0xFF60b246)),
                    Text(
                      dish.rating!.toStringAsFixed(1),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.black87),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '₹${dish.price.toStringAsFixed(0)}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.black),
                  ),
                  !dish.available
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
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.grey[200],
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.red[300]!),
                            ),
                            child: const Text('OUT OF STOCK', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 9)),
                          ),
                        )
                      : itemQty == 0
                          ? InkWell(
                              onTap: () {
                                ref.read(userApiServiceProvider).trackDishEvent(dish.id, 'CART_ADD');
                                _onAddToCart(dish, rId, rName);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFF60b246)),
                                ),
                                child: const Text('ADD', style: TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 11)),
                              ),
                            )
                          : Container(
                          height: 24,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.green),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => ref.read(cartProvider.notifier).decrementQuantity(dish.id),
                                child: const Icon(Icons.remove, size: 12, color: Colors.green),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Text('$itemQty', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.green)),
                              ),
                              InkWell(
                                onTap: () => ref.read(cartProvider.notifier).incrementQuantity(dish.id),
                                child: const Icon(Icons.add, size: 12, color: Colors.green),
                              ),
                            ],
                          ),
                        ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecommendationRail(String title, List<DishModel> dishes, {String? actionText, VoidCallback? onActionTap, bool isLarge = false}) {
    if (dishes.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.black87),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (actionText != null && onActionTap != null)
                InkWell(
                  onTap: onActionTap,
                  child: Text(
                    actionText,
                    style: const TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 215,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: dishes.length,
            itemBuilder: (context, index) {
              return _buildRecommendationDishCard(dishes[index], isLarge: isLarge);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildComingSoonWidget(HomeRecommendationResponse? recs) {
    final citiesAsync = ref.watch(citiesProvider);
    final selectedCity = ref.watch(selectedCityProvider);

    final String message = recs?.statusMessage ?? "No restaurants are live in this location yet. We are expanding fast!";

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.orange[100]!),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: AppColors.lightBlueTint,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.rocket_launch_rounded, size: 52, color: AppColors.royalNavy),
          ),
          const SizedBox(height: 20),
          const Text(
            'Coming Soon to Your Area! 🚀',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.black87),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.royalNavy,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.location_city, color: Colors.white),
              label: const Text('CHANGE CITY / LOCATION', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
              onPressed: () {
                citiesAsync.whenData((cities) {
                  _showCitySelectionDialog(cities, selectedCity);
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecommendationsSection() {
    final recs = _homeRecommendations;
    final selectedCity = ref.watch(selectedCityProvider);

    if (_isLoadingRecommendations) {
      return const HomeRecommendationShimmer();
    }

    if (recs != null && (recs.comingSoon == true || recs.serviceAvailable == false)) {
      return _buildComingSoonWidget(recs);
    }

    if (recs == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isLoadingRecommendations && _homeRecommendations == null) {
          _fetchHomeRecommendations();
        }
      });
      return const HomeRecommendationShimmer();
    }

    if (recs.recommendedForYou.isEmpty && recs.trendingNearYou.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (recs.recommendedForYou.isNotEmpty)
          _buildRecommendationRail(
            'Recommended For You ⭐',
            recs.recommendedForYou,
            actionText: 'See All',
            onActionTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RecommendedFeedScreen(
                    cityId: selectedCity?.id,
                    latitude: gpsNearbyRestaurants != null ? _userGpsPos?.latitude : null,
                    longitude: gpsNearbyRestaurants != null ? _userGpsPos?.longitude : null,
                  ),
                ),
              );
            },
            isLarge: true,
          ),
        if (recs.trendingNearYou.isNotEmpty)
          _buildRecommendationRail('Trending Near You 🔥', recs.trendingNearYou),
        const SizedBox(height: 12),
        Divider(thickness: 8, color: Colors.grey[100]),
      ],
    );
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

  void _showCitySelectionDialog(List<CityModel> cities, CityModel? selectedCity) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Select Your City', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.my_location, color: AppColors.royalNavy),
                title: const Text('Auto-Detect by GPS (Nearby)', style: TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold)),
                subtitle: const Text('Fetch restaurants within 15 km radius'),
                onTap: () {
                  Navigator.pop(context);
                  _detectLocationAndFetchNearby();
                },
              ),
              const Divider(),
              const Text('ACTIVE CITIES', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold, fontSize: 12)),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: cities.length,
                  itemBuilder: (context, index) {
                    final city = cities[index];
                    final isSelected = selectedCity?.id == city.id;
                    return ListTile(
                      title: Text(city.name, style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                      subtitle: Text(city.state),
                      trailing: isSelected ? const Icon(Icons.check_circle, color: AppColors.royalNavy) : null,
                      onTap: () {
                        final wasGpsMode = gpsNearbyRestaurants != null;
                        final isSameCity = selectedCity?.id == city.id;
                        ref.read(selectedCityProvider.notifier).selectCity(city);
                        setState(() {
                          gpsNearbyRestaurants = null;
                          _isServiceAvailable = true; // FORCE AVAILABLE FOR MANUALLY SELECTED CITY!
                        });
                        Navigator.pop(context);
                        if (isSameCity && wasGpsMode) {
                          _fetchHomeRecommendations(forceRefresh: true);
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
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
    final result = ref.read(cartProvider.notifier).addItem(dish, restaurantId, restaurantName);
    if (result == AddItemResult.restaurantConflict) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace cart items?'),
          content: Text('Your cart contains items from another restaurant. Do you want to discard them and add items from $restaurantName?'),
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

  Widget _buildRateRecentOrderCard() {
    final order = _recentUnratedOrder;
    if (order == null || order.rated) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderAmberTint),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 1))],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: AppColors.lightAmberTint,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.star_rounded, color: AppColors.warmGold, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Rate Your Recent Order ⭐', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.midnightSlate)),
                  Text(order.restaurantName ?? 'How was your meal?', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.royalNavy,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                RateOrderBottomSheet.show(
                  context,
                  order,
                  onRatingSubmitted: (updated) {
                    setState(() {
                      _recentUnratedOrder = null;
                    });
                    _fetchHomeRecommendations(forceRefresh: true);
                  },
                );
              },
              child: const Text('RATE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedAddressProvider, (previous, next) {
      if (previous?.id != next?.id) {
        _fetchHomeRecommendations(forceRefresh: true);
        ref.invalidate(restaurantsProvider);
      }
    });

    ref.listen(selectedCityProvider, (previous, next) {
      if (previous?.id != next?.id) {
        setState(() {
          _visibleRestaurantCount = 10;
          _homeRecommendations = null;
          gpsNearbyRestaurants = null;
          _isServiceAvailable = true;
        });
        _fetchHomeRecommendations(forceRefresh: true);
      }
    });

    final citiesAsync = ref.watch(citiesProvider);
    final selectedCity = ref.watch(selectedCityProvider);
    final restaurantsAsync = ref.watch(restaurantsProvider);
    final globalCategoriesAsync = ref.watch(globalCategoriesProvider);
    final cartState = ref.watch(cartProvider);
    final activeOrder = ref.watch(activeOrderProvider);
    final searchDishesAsync = searchQuery.isNotEmpty ? ref.watch(searchDishesProvider(searchQuery)) : null;

    final currentCityName = selectedCity?.name ?? (_detectedCity.isNotEmpty ? _detectedCity : 'Select City');

    if (_isInitializing) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppColors.royalNavy),
              const SizedBox(height: 16),
              const Text('Locating your city...', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87)),
            ],
          ),
        ),
      );
    }

    if (!_isServiceAvailable) {
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          title: Text(
            'Location: $_detectedCity',
            style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16),
          ),
          actions: [
            TextButton(
              onPressed: () {
                citiesAsync.whenData((cities) {
                  _showCitySelectionDialog(cities, selectedCity);
                });
              },
              child: const Text('CHANGE', style: TextStyle(color: AppColors.royalNavy, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.location_off, size: 80, color: Colors.grey[400]),
                const SizedBox(height: 24),
                Text(
                  'We are not in $_detectedCity yet!',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.black87),
                ),
                const SizedBox(height: 12),
                const Text(
                  'We are expanding rapidly and will be flying to your city very soon. Thank you for your patience!',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 32),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.royalNavy,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  ),
                  onPressed: () {
                    citiesAsync.whenData((cities) {
                      _showCitySelectionDialog(cities, selectedCity);
                    });
                  },
                  child: const Text('SELECT ANOTHER CITY', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: SafeArea(
        child: CustomScrollView(
          controller: _scrollController,
          slivers: [
            // App Bar / Location Header
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: () {
                        citiesAsync.whenData((cities) {
                          _showCitySelectionDialog(cities, selectedCity);
                        });
                      },
                      child: Row(
                        children: [
                          const Icon(Icons.location_on, color: AppColors.royalNavy),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    currentCityName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                      color: Colors.black,
                                    ),
                                  ),
                                  const Icon(Icons.keyboard_arrow_down, color: Colors.black),
                                ],
                              ),
                              Text(
                                gpsNearbyRestaurants != null
                                    ? 'Using GPS (Nearby)'
                                    : (selectedCity?.state.isNotEmpty == true
                                        ? '${selectedCity!.state} • Tap to change'
                                        : 'Tap to change city'),
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()));
                      },
                      child: const CircleAvatar(
                        backgroundColor: AppColors.royalNavy,
                        child: Icon(Icons.person, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Swiggy Search Bar
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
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
                    controller: _searchController,
                    onChanged: (value) {
                      setState(() {
                        searchQuery = value.trim();
                      });
                    },
                    decoration: InputDecoration(
                      icon: const Icon(Icons.search, color: AppColors.royalNavy, size: 22),
                      hintText: "Search for 'Biryani', 'Pizza', 'Paneer' or restaurants",
                      hintStyle: TextStyle(color: Colors.grey[400], fontSize: 14),
                      border: InputBorder.none,
                      suffixIcon: searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, color: Colors.grey, size: 20),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => searchQuery = '');
                              },
                            )
                          : IconButton(
                              icon: const Icon(Icons.mic_none_outlined, color: AppColors.royalNavy, size: 20),
                              onPressed: () async {
                                final spoken = await SwiggyVoiceSearchModal.show(context);
                                if (spoken != null && spoken.isNotEmpty && mounted) {
                                  _searchController.text = spoken;
                                  setState(() {
                                    searchQuery = spoken;
                                  });
                                }
                              },
                            ),
                    ),
                  ),
                ),
              ),
            ),

            // Rate Recent Delivered Order Card
            if (searchQuery.isEmpty)
              SliverToBoxAdapter(
                child: _buildRateRecentOrderCard(),
              ),

            // Banner Section
            if (searchQuery.isEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 160,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: bannerImages.length,
                    itemBuilder: (context, index) {
                      return Container(
                        width: 280,
                        margin: const EdgeInsets.only(right: 16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          image: DecorationImage(
                            image: NetworkImage(bannerImages[index]),
                            fit: BoxFit.cover,
                            colorFilter: ColorFilter.mode(Colors.black.withOpacity(0.3), BlendMode.darken),
                          ),
                        ),
                        child: Stack(
                          children: const [
                            Positioned(
                              top: 16,
                              left: 16,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('50% OFF', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white)),
                                  Text('UPTO ₹100 ON FIRST ORDER', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white70)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),

            // What's on your mind? (Global Categories Carousel)
            if (searchQuery.isEmpty)
              SliverToBoxAdapter(
                child: globalCategoriesAsync.when(
                  data: (categories) {
                    if (categories.isEmpty) return const SizedBox.shrink();

                    final List<String> defaultImages = [
                      'https://images.unsplash.com/photo-1589302168068-964664d93cb0?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80',
                      'https://images.unsplash.com/photo-1513104890138-7c749659a591?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80',
                      'https://images.unsplash.com/photo-1568901346375-23c9450c58cd?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80',
                      'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80',
                    ];

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "What's on your mind?",
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black),
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                height: 110,
                                child: ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: categories.length,
                                  itemBuilder: (context, index) {
                                    final cat = categories[index];
                                    final fallbackImg = defaultImages[index % defaultImages.length];
                                    final catImg = (cat.imageUrl != null && cat.imageUrl!.isNotEmpty)
                                        ? cat.imageUrl!
                                        : fallbackImg;

                                    return Padding(
                                      padding: const EdgeInsets.only(right: 20),
                                      child: InkWell(
                                        onTap: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => CategoryDishesScreen(
                                                categoryId: cat.id,
                                                categoryName: cat.name,
                                              ),
                                            ),
                                          );
                                        },
                                        child: Column(
                                          children: [
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(36),
                                              child: SizedBox(
                                                width: 72,
                                                height: 72,
                                                child: Image.network(
                                                  catImg,
                                                  width: 72,
                                                  height: 72,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (context, error, stackTrace) {
                                                    return Image.network(
                                                      fallbackImg,
                                                      width: 72,
                                                      height: 72,
                                                      fit: BoxFit.cover,
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              cat.name,
                                              style: const TextStyle(fontWeight: FontWeight.w500, color: Colors.black87, fontSize: 13),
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
                        ),
                        Divider(thickness: 8, color: Colors.grey[100]),
                      ],
                    );
                  },
                  loading: () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "What's on your mind?",
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black),
                            ),
                            SizedBox(height: 16),
                            CategoryCarouselShimmer(),
                          ],
                        ),
                      ),
                      Divider(thickness: 8, color: Colors.grey[100]),
                    ],
                  ),
                  error: (_, __) => const SizedBox.shrink(),
                ),
              ),

            // Global Search Results View for Dishes (Swiggy UI)
            if (searchQuery.isNotEmpty && searchDishesAsync != null) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                  child: Text(
                    'Dishes matching "$searchQuery"',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                ),
              ),
              searchDishesAsync.when(
                data: (dishes) {
                  if (dishes.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(Icons.search_off, size: 64, color: Colors.grey[400]),
                              const SizedBox(height: 12),
                              Text(
                                'No dishes found matching "$searchQuery"',
                                style: const TextStyle(color: Colors.grey, fontSize: 15, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }
                  return SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final dish = dishes[index];
                        final rId = dish.restaurantId ?? 'd4afb18f-307c-4af2-9aa3-6085bfd8e7ea';
                        final rName = dish.restaurantName ?? 'Restaurant Partner';
                        final dbImageUrl = dish.imageUrl;

                        final cartItem = cartState.items[dish.id];
                        final itemQty = cartItem?.quantity ?? 0;

                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey[200]!),
                            boxShadow: [
                              BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 6, offset: const Offset(0, 2)),
                            ],
                          ),
                          child: InkWell(
                            onTap: () {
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
                                          if (dish.discountBadge != null) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.pink[50],
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                dish.discountBadge!,
                                                style: TextStyle(color: Colors.pink[800], fontWeight: FontWeight.bold, fontSize: 10),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        dish.name,
                                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Text(
                                            '₹${dish.price.toStringAsFixed(0)}',
                                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black),
                                          ),
                                          if (dish.originalPrice != null && dish.originalPrice! > dish.price) ...[
                                            const SizedBox(width: 8),
                                            Text(
                                              '₹${dish.originalPrice!.toStringAsFixed(0)}',
                                              style: const TextStyle(fontSize: 12, color: Colors.grey, decoration: TextDecoration.lineThrough),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          const Icon(Icons.storefront, size: 14, color: Colors.grey),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              rName,
                                              style: const TextStyle(color: Colors.black54, fontSize: 12, fontWeight: FontWeight.w500),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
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
                                        width: 100,
                                        height: 100,
                                        color: Colors.grey[200],
                                        child: (dbImageUrl != null && dbImageUrl.isNotEmpty)
                                            ? Image.network(
                                                dbImageUrl,
                                                width: 100,
                                                height: 100,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) => Container(
                                                  color: Colors.grey[300],
                                                  child: const Icon(Icons.fastfood, color: Colors.grey, size: 28),
                                                ),
                                              )
                                            : Container(
                                                color: Colors.grey[300],
                                                child: const Icon(Icons.fastfood, color: Colors.grey, size: 28),
                                              ),
                                      ),
                                    ),
                                    Positioned(
                                      bottom: -10,
                                      child: itemQty == 0
                                          ? ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.white,
                                                foregroundColor: const Color(0xFF60b246),
                                                elevation: 2,
                                                side: BorderSide(color: Colors.grey[300]!),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                                              ),
                                              onPressed: () => _onAddToCart(dish, rId, rName),
                                              child: const Text('ADD', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                            )
                                          : Container(
                                              height: 32,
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
                                                    child: const Padding(
                                                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                                      child: Icon(Icons.remove, size: 14, color: Colors.green),
                                                    ),
                                                  ),
                                                  Text(
                                                    '$itemQty',
                                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.green),
                                                  ),
                                                  InkWell(
                                                    onTap: () => ref.read(cartProvider.notifier).incrementQuantity(dish.id),
                                                    child: const Padding(
                                                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                                      child: Icon(Icons.add, size: 14, color: Colors.green),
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
                      childCount: dishes.length,
                    ),
                  );
                },
                loading: () => SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, __) => const DishCardShimmer(),
                    childCount: 3,
                  ),
                ),
                error: (err, stack) => SliverToBoxAdapter(
                  child: Padding(padding: const EdgeInsets.all(16), child: Text('Search error: $err')),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 12)),
            ],

            // Search Results Section for Matching Restaurants
            if (searchQuery.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
                  child: Text(
                    'Restaurants matching "$searchQuery"',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                ),
              ),
              ref.watch(searchRestaurantsProvider(searchQuery)).when(
                data: (searchRestaurants) {
                  if (searchRestaurants.isEmpty) {
                    return const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                        child: Text('No matching restaurants found', style: TextStyle(color: Colors.grey)),
                      ),
                    );
                  }
                  return _buildRestaurantSliverList(searchRestaurants);
                },
                loading: () => const SliverToBoxAdapter(child: RestaurantCardShimmer()),
                error: (_, __) => const SliverToBoxAdapter(child: SizedBox.shrink()),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],

            // Home Food Recommendation Engine Section (Placed JUST ABOVE Restaurants Section)
            if (searchQuery.isEmpty)
              SliverToBoxAdapter(
                child: _buildRecommendationsSection(),
              ),

            // Restaurants Section Header
            if (searchQuery.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          gpsNearbyRestaurants != null
                              ? 'Nearby Restaurants (GPS)'
                              : 'Restaurants in $currentCityName',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.black),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (gpsNearbyRestaurants != null)
                        TextButton(
                          onPressed: () {
                            setState(() => gpsNearbyRestaurants = null);
                            _fetchHomeRecommendations(forceRefresh: true);
                          },
                          child: const Text('Show All', style: TextStyle(color: Color(0xFFfc8019))),
                        ),
                    ],
                  ),
                ),
              ),

            // Restaurant List Rendering
            if (gpsNearbyRestaurants != null)
              _buildRestaurantSliverList(gpsNearbyRestaurants!)
            else
              restaurantsAsync.when(
                data: (restaurants) {
                  final filtered = restaurants.where((r) {
                    if (searchQuery.isEmpty) return true;
                    return r.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
                           r.address.toLowerCase().contains(searchQuery.toLowerCase());
                  }).toList();

                  if (filtered.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32.0),
                          child: Column(
                            children: [
                              Icon(Icons.search_off, size: 64, color: Colors.grey[400]),
                              const SizedBox(height: 16),
                              Text('No restaurants found in $currentCityName', style: const TextStyle(color: Colors.grey, fontSize: 16)),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return _buildRestaurantSliverList(filtered);
                },
                loading: () => SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, __) => const RestaurantCardShimmer(),
                    childCount: 3,
                  ),
                ),
                error: (e, st) => SliverToBoxAdapter(
                  child: Center(child: Padding(
                    padding: const EdgeInsets.all(32.0),
                    child: Text('Error loading restaurants: $e', style: const TextStyle(color: Colors.red)),
                  )),
                ),
              ),

            // Bottom Spacing
            const SliverToBoxAdapter(
              child: SizedBox(height: 80),
            ),
          ],
        ),
      ),
      bottomNavigationBar: (activeOrder != null || cartState.totalItemCount > 0)
          ? SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (activeOrder != null) const FloatingActiveOrderCard(),
                  if (cartState.totalItemCount > 0)
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: InkWell(
                        onTap: () {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen()));
                        },
                        child: Container(
                          height: 52,
                          decoration: BoxDecoration(
                            color: const Color(0xFF60b246),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 16, right: 8),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${cartState.totalItemCount} ITEM${cartState.totalItemCount > 1 ? 'S' : ''}',
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11),
                                      ),
                                      Text(
                                        '${cartState.restaurantName ?? "Cart"} • ₹${cartState.totalAmount.toStringAsFixed(0)}',
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.only(right: 16),
                                child: Row(
                                  children: [
                                    Text('VIEW CART', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                                    SizedBox(width: 4),
                                    Icon(Icons.shopping_bag_outlined, color: Colors.white, size: 18),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            )
          : null,
    );
  }

  void _openRestaurantMenu(RestaurantModel restaurant) {
    Navigator.push(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 350),
        reverseTransitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (context, animation, secondaryAnimation) => MenuScreen(
          restaurantId: restaurant.id,
          restaurantName: restaurant.name,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final slideAnimation = Tween<Offset>(
            begin: const Offset(0.0, 0.08),
            end: Offset.zero,
          ).animate(CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          ));

          return SlideTransition(
            position: slideAnimation,
            child: FadeTransition(
              opacity: animation,
              child: child,
            ),
          );
        },
      ),
    );
  }

  Widget _buildRestaurantSliverList(List<RestaurantModel> restaurants) {
    final paginated = restaurants.take(_visibleRestaurantCount).toList();
    final bool hasMore = paginated.length < restaurants.length;

    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          if (index >= paginated.length) {
            return const RestaurantCardShimmer();
          }

          final restaurant = paginated[index];
          final dbImageUrl = restaurant.imageUrl;

          return InkWell(
            onTap: () => _openRestaurantMenu(restaurant),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Restaurant Image from DB ONLY
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          height: 180,
                          width: double.infinity,
                          color: Colors.grey[200],
                          child: (dbImageUrl != null && dbImageUrl.isNotEmpty)
                              ? Image.network(
                                  dbImageUrl,
                                  height: 180,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) {
                                    return Container(
                                      color: Colors.grey[300],
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          const Icon(Icons.restaurant, size: 48, color: Colors.grey),
                                          const SizedBox(height: 8),
                                          Text(restaurant.name, style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                    );
                                  },
                                )
                              : Container(
                                  color: Colors.grey[300],
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.restaurant, size: 48, color: Colors.grey),
                                      const SizedBox(height: 8),
                                      Text(restaurant.name, style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.only(
                              bottomLeft: Radius.circular(16),
                              bottomRight: Radius.circular(16),
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withOpacity(0.8),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (restaurant.discountLabel != null || (restaurant.discountPercent ?? 0) > 0)
                        Positioned(
                          bottom: 12,
                          left: 16,
                          child: Text(
                            restaurant.discountLabel ?? '${restaurant.discountPercent!.toStringAsFixed(0)}% OFF',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Details
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          restaurant.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Row(
                        children: [
                          const Icon(Icons.stars, color: Colors.green, size: 20),
                          const SizedBox(width: 4),
                          Text(
                            restaurant.rating.toStringAsFixed(1),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (restaurant.cuisine != null && restaurant.cuisine!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      restaurant.cuisine!,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    restaurant.address,
                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (restaurant.distanceKm != null && restaurant.distanceKm! > 0) ...[
                        const Icon(Icons.location_on, size: 14, color: Colors.grey),
                        const SizedBox(width: 4),
                        Text(
                          '${restaurant.distanceKm!.toStringAsFixed(1)} km',
                          style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (restaurant.discountLabel != null || (restaurant.discountPercent ?? 0) > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.green[50], borderRadius: BorderRadius.circular(4)),
                          child: Text(
                            'Save ${restaurant.discountLabel ?? "${restaurant.discountPercent!.toStringAsFixed(0)}% OFF"} vs other apps',
                            style: const TextStyle(color: Color(0xFF60b246), fontWeight: FontWeight.bold, fontSize: 11),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          );
        },
        childCount: paginated.length + (hasMore ? 1 : 0),
      ),
    );
  }
}
