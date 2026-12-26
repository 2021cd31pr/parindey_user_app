import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../models/auth_model.dart';
import '../models/city_model.dart';
import '../models/restaurant_model.dart';
import '../models/category_model.dart';
import '../models/dish_model.dart';
import '../models/combo_model.dart';
import '../models/cart_item_model.dart';
import '../models/order_model.dart';
import '../models/saved_address_model.dart';
import '../services/user_api_service.dart';
import '../services/storage_service.dart';

final userApiServiceProvider = Provider<UserApiService>((ref) => UserApiService());

// ---------------------------------------------------------------------------
// AUTH STATE
// ---------------------------------------------------------------------------

class AuthState {
  final bool isLoggedIn;
  final String? phone;
  final String? name;
  final String? email;
  final String? address;
  final String? userId;
  final String? token;
  final String? refreshToken;
  final String? role;

  AuthState({
    this.isLoggedIn = false,
    this.phone,
    this.name,
    this.email,
    this.address,
    this.userId,
    this.token,
    this.refreshToken,
    this.role,
  });
}

class AuthNotifier extends StateNotifier<AuthState> {
  final Ref _ref;

  AuthNotifier(this._ref) : super(AuthState()) {
    UserApiService.onUnauthenticated = () {
      logout();
    };
    checkLoginStatus();
  }

  Future<void> checkLoginStatus() async {
    final token = await StorageService.getString('accessToken');
    final refreshToken = await StorageService.getString('refreshToken');
    final userId = await StorageService.getString('userId');
    final role = await StorageService.getString('role');
    final phone = await StorageService.getString('userPhone');
    final name = await StorageService.getString('userName');
    final email = await StorageService.getString('userEmail');
    final address = await StorageService.getString('userAddress');

    if (token != null &&
        token.isNotEmpty &&
        ((userId != null && userId.isNotEmpty) || (phone != null && phone.isNotEmpty))) {
      state = AuthState(
        isLoggedIn: true,
        token: token,
        refreshToken: refreshToken,
        userId: userId,
        role: role ?? 'ROLE_CUSTOMER',
        phone: phone,
        name: name,
        email: email,
        address: address,
      );
    } else {
      state = AuthState(isLoggedIn: false);
    }
  }

  void setLoggedIn(AuthResponse auth, {String? name, String? email, String? address}) async {
    if (auth.accessToken.isNotEmpty) await StorageService.setString('accessToken', auth.accessToken);
    if (auth.refreshToken.isNotEmpty) await StorageService.setString('refreshToken', auth.refreshToken);
    if (auth.userId.isNotEmpty) await StorageService.setString('userId', auth.userId);
    if (auth.role.isNotEmpty) await StorageService.setString('role', auth.role);
    if (auth.phone.isNotEmpty) await StorageService.setString('userPhone', auth.phone);
    if (name != null && name.isNotEmpty) await StorageService.setString('userName', name);
    if (email != null && email.isNotEmpty) await StorageService.setString('userEmail', email);
    if (address != null && address.isNotEmpty) await StorageService.setString('userAddress', address);

    state = AuthState(
      isLoggedIn: true,
      token: auth.accessToken,
      refreshToken: auth.refreshToken,
      userId: auth.userId,
      role: auth.role,
      phone: auth.phone.isNotEmpty ? auth.phone : (state.phone ?? ''),
      name: name ?? auth.fullName ?? state.name,
      email: email ?? state.email,
      address: address ?? state.address,
    );
  }

  Future<void> logout() async {
    try {
      final api = _ref.read(userApiServiceProvider);
      await api.logout();
    } catch (_) {}
    state = AuthState(isLoggedIn: false);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) => AuthNotifier(ref));

// ---------------------------------------------------------------------------
// CITY & LOCATION STATE
// ---------------------------------------------------------------------------

final citiesProvider = FutureProvider<List<CityModel>>((ref) async {
  final api = ref.watch(userApiServiceProvider);
  return api.getCities();
});

class SelectedCityNotifier extends StateNotifier<CityModel?> {
  SelectedCityNotifier() : super(null);

  void selectCity(CityModel city) {
    state = city;
  }
}

final selectedCityProvider = StateNotifierProvider<SelectedCityNotifier, CityModel?>((ref) => SelectedCityNotifier());

// GPS Nearby Provider
final nearbyRestaurantsProvider = FutureProvider.family<List<RestaurantModel>, Position>((ref, pos) async {
  final api = ref.watch(userApiServiceProvider);
  return api.getNearbyRestaurants(latitude: pos.latitude, longitude: pos.longitude);
});

final globalCategoriesProvider = FutureProvider<List<CategoryModel>>((ref) async {
  final api = ref.watch(userApiServiceProvider);
  final selectedCity = ref.watch(selectedCityProvider);
  return api.getAllCategories(cityId: selectedCity?.id);
});

final dishesByCategoryProvider = FutureProvider.family<List<DishModel>, String>((ref, categoryId) async {
  final api = ref.watch(userApiServiceProvider);
  final selectedCity = ref.watch(selectedCityProvider);
  return api.getDishesByCategory(categoryId, cityId: selectedCity?.id);
});

// ---------------------------------------------------------------------------
// RESTAURANTS & SEARCH PROVIDERS
// ---------------------------------------------------------------------------

final restaurantsProvider = FutureProvider<List<RestaurantModel>>((ref) async {
  final api = ref.watch(userApiServiceProvider);
  final selectedCity = ref.watch(selectedCityProvider);
  final selectedAddress = ref.watch(selectedAddressProvider);
  final savedAddresses = ref.watch(savedAddressesProvider);
  final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

  return api.getRestaurants(
    cityId: selectedCity?.id,
    latitude: activeAddress?.latitude,
    longitude: activeAddress?.longitude,
    addressId: activeAddress?.id,
    sortByDistance: true,
  );
});

final restaurantByIdProvider = FutureProvider.family<RestaurantModel?, String>((ref, restaurantId) async {
  final api = ref.watch(userApiServiceProvider);
  return api.getRestaurantById(restaurantId);
});

final searchDishesProvider = FutureProvider.family<List<DishModel>, String>((ref, query) async {
  if (query.trim().isEmpty) return [];
  final api = ref.watch(userApiServiceProvider);
  final selectedCity = ref.watch(selectedCityProvider);
  final selectedAddress = ref.watch(selectedAddressProvider);
  final savedAddresses = ref.watch(savedAddressesProvider);
  final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

  return api.searchDishesSmart(
    query,
    cityId: selectedCity?.id,
    latitude: activeAddress?.latitude,
    longitude: activeAddress?.longitude,
    addressId: activeAddress?.id,
  );
});

final searchRestaurantsProvider = FutureProvider.family<List<RestaurantModel>, String>((ref, query) async {
  if (query.trim().isEmpty) return [];
  final api = ref.watch(userApiServiceProvider);
  final selectedCity = ref.watch(selectedCityProvider);
  final selectedAddress = ref.watch(selectedAddressProvider);
  final savedAddresses = ref.watch(savedAddressesProvider);
  final activeAddress = selectedAddress ?? (savedAddresses.isNotEmpty ? savedAddresses.first : null);

  return api.searchRestaurants(
    query,
    cityId: selectedCity?.id,
    latitude: activeAddress?.latitude,
    longitude: activeAddress?.longitude,
    addressId: activeAddress?.id,
    sortByDistance: true,
  );
});

// ---------------------------------------------------------------------------
// MENU PROVIDERS
// ---------------------------------------------------------------------------

final categoriesProvider = FutureProvider.family<List<CategoryModel>, String>((ref, restaurantId) async {
  final api = ref.watch(userApiServiceProvider);
  return api.getCategories(restaurantId);
});

final dishesProvider = FutureProvider.family<List<DishModel>, String>((ref, restaurantId) async {
  final api = ref.watch(userApiServiceProvider);
  return api.getDishes(restaurantId);
});

final combosProvider = FutureProvider.family<List<ComboModel>, String>((ref, restaurantId) async {
  final api = ref.watch(userApiServiceProvider);
  return api.getCombos(restaurantId);
});

// ---------------------------------------------------------------------------
// CART STATE MANAGEMENT
// ---------------------------------------------------------------------------

class CartState {
  final Map<String, CartItemModel> items; // dishId -> CartItemModel
  final String? restaurantId;
  final String? restaurantName;

  CartState({
    this.items = const {},
    this.restaurantId,
    this.restaurantName,
  });

  int get totalItemCount => items.values.fold(0, (sum, item) => sum + item.quantity);

  double get itemTotal => items.values.fold(0.0, (sum, item) => sum + item.totalPrice);

  double get deliveryFee => items.isEmpty ? 0.0 : 40.0;

  double get taxes => itemTotal * 0.05;

  double get totalAmount => itemTotal + deliveryFee + taxes;

  CartState copyWith({
    Map<String, CartItemModel>? items,
    String? restaurantId,
    String? restaurantName,
  }) {
    return CartState(
      items: items ?? this.items,
      restaurantId: restaurantId ?? this.restaurantId,
      restaurantName: restaurantName ?? this.restaurantName,
    );
  }
}

enum AddItemResult {
  added,
  restaurantConflict,
}

class CartNotifier extends StateNotifier<CartState> {
  CartNotifier() : super(CartState()) {
    _loadCartFromStorage();
  }

  void _loadCartFromStorage() async {
    try {
      final cartStr = await StorageService.getString('local_cart_data');
      if (cartStr != null && cartStr.isNotEmpty) {
        final Map<String, dynamic> jsonMap = jsonDecode(cartStr);
        final rId = jsonMap['restaurantId']?.toString();
        final rName = jsonMap['restaurantName']?.toString();
        final Map<String, dynamic>? rawItems = jsonMap['items'] as Map<String, dynamic>?;

        if (rawItems != null && rawItems.isNotEmpty) {
          final Map<String, CartItemModel> items = {};
          rawItems.forEach((key, val) {
            items[key] = CartItemModel.fromJson(val as Map<String, dynamic>);
          });
          state = CartState(
            items: items,
            restaurantId: rId,
            restaurantName: rName,
          );
        }
      }
    } catch (e) {
      if (kDebugMode) print('Cart load error: $e');
    }
  }

  void _saveCartToStorage() async {
    try {
      if (state.items.isEmpty) {
        await StorageService.remove('local_cart_data');
      } else {
        final jsonMap = {
          'restaurantId': state.restaurantId,
          'restaurantName': state.restaurantName,
          'items': state.items.map((k, v) => MapEntry(k, v.toJson())),
        };
        await StorageService.setString('local_cart_data', jsonEncode(jsonMap));
      }
    } catch (e) {
      if (kDebugMode) print('Cart save error: $e');
    }
  }

  /// Returns AddItemResult.restaurantConflict if user tries to add item from another restaurant.
  AddItemResult addItem(
    DishModel dish,
    String restaurantId,
    String restaurantName, {
    DishVariantModel? selectedVariant,
    List<DishAddonModel>? selectedAddons,
    int quantity = 1,
    bool forceClear = false,
  }) {
    if (state.restaurantId != null &&
        state.restaurantId != restaurantId &&
        state.items.isNotEmpty &&
        !forceClear) {
      return AddItemResult.restaurantConflict;
    }

    final newItems = (state.restaurantId == restaurantId)
        ? Map<String, CartItemModel>.from(state.items)
        : <String, CartItemModel>{};

    final double baseP = selectedVariant?.effectivePrice ?? dish.price;
    final double addP = selectedAddons?.fold<double>(0.0, (sum, a) => sum + a.effectivePrice) ?? 0.0;
    final double finalUnitPrice = baseP + addP;

    final String? vId = selectedVariant?.id;
    final String? vName = selectedVariant?.name;
    final List<String> aIds = selectedAddons?.map((a) => a.id).toList() ?? [];
    final List<String> aNames = selectedAddons?.map((a) => a.name).toList() ?? [];

    final tempItem = CartItemModel(
      dishId: dish.id,
      dishName: dish.name,
      quantity: quantity,
      unitPrice: finalUnitPrice,
      isVeg: dish.isVeg,
      imageUrl: dish.imageUrl,
      restaurantId: restaurantId,
      variantId: vId,
      variantName: vName,
      addonIds: aIds,
      addonNames: aNames,
      addonsPrice: addP,
    );

    final String key = tempItem.itemKey;

    if (newItems.containsKey(key)) {
      final existing = newItems[key]!;
      newItems[key] = existing.copyWith(quantity: existing.quantity + quantity);
    } else {
      newItems[key] = tempItem;
    }

    state = CartState(
      items: newItems,
      restaurantId: restaurantId,
      restaurantName: restaurantName,
    );
    _saveCartToStorage();

    return AddItemResult.added;
  }

  void incrementQuantity(String itemKey) {
    if (!state.items.containsKey(itemKey)) return;
    final newItems = Map<String, CartItemModel>.from(state.items);
    final existing = newItems[itemKey]!;
    newItems[itemKey] = existing.copyWith(quantity: existing.quantity + 1);
    state = state.copyWith(items: newItems);
    _saveCartToStorage();
  }

  void decrementQuantity(String itemKey) {
    if (!state.items.containsKey(itemKey)) return;
    final newItems = Map<String, CartItemModel>.from(state.items);
    final existing = newItems[itemKey]!;
    if (existing.quantity > 1) {
      newItems[itemKey] = existing.copyWith(quantity: existing.quantity - 1);
    } else {
      newItems.remove(itemKey);
    }

    if (newItems.isEmpty) {
      state = CartState();
    } else {
      state = state.copyWith(items: newItems);
    }
    _saveCartToStorage();
  }

  void clearCart() {
    state = CartState();
    _saveCartToStorage();
  }
}

final cartProvider = StateNotifierProvider<CartNotifier, CartState>((ref) => CartNotifier());

// ---------------------------------------------------------------------------
// ACTIVE ORDER PROVIDER
// ---------------------------------------------------------------------------

class ActiveOrderNotifier extends StateNotifier<OrderResponse?> {
  ActiveOrderNotifier() : super(null) {
    _loadActiveOrderFromStorage();
  }

  void _loadActiveOrderFromStorage() async {
    try {
      final jsonStr = await StorageService.getString('active_order_data');
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final decoded = jsonDecode(jsonStr);
        state = OrderResponse.fromJson(decoded as Map<String, dynamic>);
      }
    } catch (_) {}
  }

  void setActiveOrder(OrderResponse order) async {
    state = order;
    try {
      final jsonMap = {
        'id': order.id,
        'restaurantId': order.restaurantId,
        'status': order.status,
        'totalAmount': order.totalAmount,
        'customerName': order.customerName,
        'customerPhone': order.customerPhone,
        'deliveryAddress': order.deliveryAddress,
        'createdAt': order.createdAt,
      };
      await StorageService.setString('active_order_data', jsonEncode(jsonMap));
    } catch (_) {}
  }

  void clearActiveOrder() async {
    state = null;
    await StorageService.remove('active_order_data');
  }
}

final activeOrderProvider = StateNotifierProvider<ActiveOrderNotifier, OrderResponse?>((ref) => ActiveOrderNotifier());

// ---------------------------------------------------------------------------
// SAVED ADDRESSES & SELECTION PROVIDERS
// ---------------------------------------------------------------------------

class SavedAddressesNotifier extends StateNotifier<List<SavedAddressModel>> {
  final UserApiService api;
  final Ref ref;

  SavedAddressesNotifier(this.api, this.ref) : super([]) {
    loadSavedAddresses();
  }

  void _autoSelectAddress(List<SavedAddressModel> addresses) {
    if (addresses.isEmpty) {
      ref.read(selectedAddressProvider.notifier).selectAddress(null);
      return;
    }
    
    // Check if currently selected address still exists
    final currentSelected = ref.read(selectedAddressProvider);
    if (currentSelected != null && addresses.any((a) => a.id == currentSelected.id)) {
      return;
    }
    
    // Auto-select rule
    SavedAddressModel? toSelect;
    if (addresses.length == 1) {
      toSelect = addresses.first;
      if (!toSelect.isDefault) {
        api.setDefaultAddress(toSelect.id).catchError((_) {});
      }
    } else {
      toSelect = addresses.firstWhere((a) => a.isDefault, orElse: () => addresses.first);
    }
    
    Future.microtask(() {
      ref.read(selectedAddressProvider.notifier).selectAddress(toSelect);
    });
  }

  Future<void> loadSavedAddresses() async {
    try {
      final addresses = await api.getSavedAddresses();
      state = addresses;
      _autoSelectAddress(addresses);
    } catch (_) {}
  }

  Future<SavedAddressModel?> addAddress(SavedAddressModel address) async {
    try {
      final newAddr = await api.addSavedAddress(address);
      await loadSavedAddresses();
      return newAddr;
    } catch (_) {
      return null;
    }
  }

  Future<void> updateAddress(String addressId, SavedAddressModel address) async {
    try {
      await api.updateSavedAddress(addressId, address);
      await loadSavedAddresses();
    } catch (_) {}
  }

  Future<void> removeAddress(String addressId) async {
    try {
      await api.deleteSavedAddress(addressId);
      await loadSavedAddresses();
    } catch (_) {}
  }

  Future<void> setAsDefault(String addressId) async {
    try {
      await api.setDefaultAddress(addressId);
      await loadSavedAddresses();
    } catch (_) {}
  }
}

final savedAddressesProvider = StateNotifierProvider<SavedAddressesNotifier, List<SavedAddressModel>>((ref) {
  final api = ref.watch(userApiServiceProvider);
  return SavedAddressesNotifier(api, ref);
});

class SelectedAddressNotifier extends StateNotifier<SavedAddressModel?> {
  SelectedAddressNotifier() : super(null);

  void selectAddress(SavedAddressModel? address) {
    state = address;
    if (address != null) {
      StorageService.setString('selected_address_id', address.id);
    } else {
      StorageService.remove('selected_address_id');
    }
  }
}

final selectedAddressProvider = StateNotifierProvider<SelectedAddressNotifier, SavedAddressModel?>(
  (ref) => SelectedAddressNotifier(),
);

final customerOrdersProvider = FutureProvider<List<OrderResponse>>((ref) async {
  final api = ref.watch(userApiServiceProvider);
  return api.getCustomerOrders();
});

