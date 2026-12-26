import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/auth_model.dart';
import '../models/city_model.dart';
import '../models/restaurant_model.dart';
import '../models/category_model.dart';
import '../models/dish_model.dart';
import '../models/combo_model.dart';
import '../models/order_model.dart';
import '../models/saved_address_model.dart';
import '../models/recommendation_model.dart';
import '../models/pricing_quote_model.dart';
import '../models/coupon_model.dart';

import 'connectivity_service.dart';
import 'storage_service.dart';

class UserApiException implements Exception {
  final String message;
  final int? statusCode;

  UserApiException(this.message, {this.statusCode});

  @override
  String toString() => 'UserApiException: $message (Status: $statusCode)';
}

class UserApiService {
  static const String baseUrl = 'https://parindey-production.up.railway.app';
  static const Duration timeoutDuration = Duration(seconds: 30);
  static VoidCallback? onUnauthenticated;
  static bool _isRefreshingToken = false;

  final http.Client _client;

  UserApiService({http.Client? client}) : _client = client ?? http.Client();

  static final Map<String, List<CategoryModel>> _restaurantCategoriesCache = {};
  static final Map<String, Map<String, dynamic>> _restaurantDishesCache = {};

  @visibleForTesting
  Future<Map<String, String>> getHeadersForTest({bool requireAuth = false}) => _getHeaders(requireAuth: requireAuth);

  static bool isNetworkError(Object error) {
    if (error is SocketException || error is HandshakeException) return true;
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('no address associated with hostname') ||
        msg.contains('connection refused') ||
        msg.contains('connection reset') ||
        msg.contains('connection closed') ||
        msg.contains('software caused connection abort');
  }

  Future<http.Response> _sendRequest(
    Future<http.Response> Function() requestFn, {
    Duration? timeout,
  }) async {
    try {
      final response = await requestFn().timeout(timeout ?? timeoutDuration);
      ConnectivityService.instance.reportOnline();
      return response;
    } on TimeoutException {
      unawaited(ConnectivityService.instance.checkConnection());
      rethrow;
    } catch (e) {
      if (isNetworkError(e)) {
        ConnectivityService.instance.reportOffline();
        throw UserApiException(
          'No internet connection. Please check your Wi-Fi or mobile data.',
        );
      }
      rethrow;
    }
  }

  Future<http.Response> _sendRequestWithRetry(
    Future<http.Response> Function(Map<String, String> headers) requestFn, {
    bool requireAuth = false,
    Duration? timeout,
  }) async {
    Map<String, String> headers = await _getHeaders(requireAuth: requireAuth);

    http.Response response;
    try {
      response = await _sendRequest(() => requestFn(headers), timeout: timeout);
    } catch (e) {
      rethrow;
    }

    if (requireAuth && response.statusCode == 401) {
      if (kDebugMode) {
        print('401 Unauthorized received on protected request. Attempting token refresh...');
      }
      final refreshed = await refreshToken();
      if (refreshed) {
        headers = await _getHeaders(requireAuth: true);
        try {
          response = await _sendRequest(() => requestFn(headers), timeout: timeout);
        } catch (e) {
          rethrow;
        }
      } else {
        await logoutLocal();
        onUnauthenticated?.call();
        throw UserApiException('Session expired. Please log in again.', statusCode: 401);
      }
    }

    return response;
  }

  Future<http.Response> _get(
    Uri url, {
    Map<String, String>? headers,
    bool requireAuth = false,
    Duration? timeout,
  }) =>
      _sendRequestWithRetry(
        (h) => _client.get(url, headers: (headers != null && !requireAuth) ? headers : h),
        requireAuth: requireAuth,
        timeout: timeout,
      );

  Future<http.Response> _post(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    bool requireAuth = false,
    Duration? timeout,
  }) =>
      _sendRequestWithRetry(
        (h) => _client.post(url, headers: (headers != null && !requireAuth) ? headers : h, body: body),
        requireAuth: requireAuth,
        timeout: timeout,
      );

  Future<http.Response> _put(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    bool requireAuth = false,
    Duration? timeout,
  }) =>
      _sendRequestWithRetry(
        (h) => _client.put(url, headers: (headers != null && !requireAuth) ? headers : h, body: body),
        requireAuth: requireAuth,
        timeout: timeout,
      );

  Future<http.Response> _patch(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    bool requireAuth = false,
    Duration? timeout,
  }) =>
      _sendRequestWithRetry(
        (h) => _client.patch(url, headers: (headers != null && !requireAuth) ? headers : h, body: body),
        requireAuth: requireAuth,
        timeout: timeout,
      );

  Future<http.Response> _delete(
    Uri url, {
    Map<String, String>? headers,
    bool requireAuth = false,
    Duration? timeout,
  }) =>
      _sendRequestWithRetry(
        (h) => _client.delete(url, headers: (headers != null && !requireAuth) ? headers : h),
        requireAuth: requireAuth,
        timeout: timeout,
      );

  Future<bool> refreshToken() async {
    if (_isRefreshingToken) return false;
    _isRefreshingToken = true;

    try {
      final savedRefreshToken = await StorageService.getString('refreshToken');
      if (savedRefreshToken == null || savedRefreshToken.isEmpty) {
        _isRefreshingToken = false;
        return false;
      }

      final url = Uri.parse('$baseUrl/api/v1/auth/refresh');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };
      final body = jsonEncode({'refreshToken': savedRefreshToken});

      final response = await _client.post(url, headers: headers, body: body).timeout(timeoutDuration);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic>) {
          final newAccess = data['accessToken']?.toString() ?? data['token']?.toString();
          final newRefresh = data['refreshToken']?.toString();
          final userId = data['userId']?.toString() ?? data['id']?.toString();
          final role = data['role']?.toString();

          if (newAccess != null && newAccess.isNotEmpty) {
            await StorageService.setString('accessToken', newAccess);
          }
          if (newRefresh != null && newRefresh.isNotEmpty) {
            await StorageService.setString('refreshToken', newRefresh);
          }
          if (userId != null && userId.isNotEmpty) {
            await StorageService.setString('userId', userId);
          }
          if (role != null && role.isNotEmpty) {
            await StorageService.setString('role', role);
          }

          _isRefreshingToken = false;
          return true;
        }
      }
    } catch (e) {
      if (kDebugMode) print('refreshToken error: $e');
    }

    _isRefreshingToken = false;
    return false;
  }

  Future<void> logout() async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/logout');
      final headers = await _getHeaders(requireAuth: true);
      await _post(url, headers: headers, requireAuth: true);
    } catch (e) {
      if (kDebugMode) print('logout error: $e');
    } finally {
      await logoutLocal();
    }
  }

  Future<void> logoutLocal() async {
    await StorageService.remove('accessToken');
    await StorageService.remove('refreshToken');
    await StorageService.remove('userId');
    await StorageService.remove('role');
    await StorageService.remove('userPhone');
    await StorageService.remove('userName');
    await StorageService.remove('userEmail');
    await StorageService.remove('userAddress');
  }

  Future<Map<String, String>> _getHeaders({bool requireAuth = false}) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (requireAuth) {
      final token = await StorageService.getString('accessToken');
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  // Helper method for standard http error handling
  dynamic _handleResponse(http.Response response) {
    ConnectivityService.instance.reportOnline();
    if (kDebugMode) {
      print('API Response [${response.statusCode}]: ${response.body}');
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return {};
      return jsonDecode(response.body);
    } else {
      String errorMessage = 'Server error (${response.statusCode})';
      try {
        final errJson = jsonDecode(response.body);
        if (errJson is Map && errJson.containsKey('message')) {
          errorMessage = errJson['message'];
        } else if (errJson is Map && errJson.containsKey('error')) {
          errorMessage = errJson['error'];
        }
      } catch (_) {}
      throw UserApiException(errorMessage, statusCode: response.statusCode);
    }
  }

  // 1. Customer OTP Authentication

  /// Send OTP to WhatsApp / Mobile
  /// POST /api/v1/auth/send-otp
  Future<OtpDispatchResult> sendOtp(String phone) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/send-otp');
      final headers = await _getHeaders();
      final body = jsonEncode({'phone': phone});

      final response = await _post(url, headers: headers, body: body);

      if (response.statusCode == 404) {
        String msg = 'User is a new user, please sign up first';
        try {
          final errJson = jsonDecode(response.body);
          if (errJson is Map && errJson['message'] != null) {
            msg = errJson['message'];
          }
        } catch (_) {}
        throw UserApiException(msg, statusCode: 404);
      }

      final data = _handleResponse(response);
      if (data is Map<String, dynamic>) {
        return OtpDispatchResult.fromJson(data);
      }
      return OtpDispatchResult();
    } on TimeoutException {
      throw UserApiException('Request timed out. Please check your internet connection.');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to send OTP: $e');
    }
  }

  /// Send OTP for Signup
  /// POST /api/v1/auth/signup/send-otp
  Future<OtpDispatchResult> sendSignupOtp(String phone) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/signup/send-otp');
      final headers = await _getHeaders();
      final body = jsonEncode({'phone': phone});

      final response = await _post(url, headers: headers, body: body);
      final data = _handleResponse(response);
      if (data is Map<String, dynamic>) {
        return OtpDispatchResult.fromJson(data);
      }
      return OtpDispatchResult();
    } on TimeoutException {
      throw UserApiException('Request timed out. Please check your internet connection.');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to send signup OTP: $e');
    }
  }

  /// Complete Signup with OTP & Full Name
  /// POST /api/v1/auth/signup
  Future<AuthResponse> signup({
    required String phone,
    required String otp,
    required String fullName,
    String requestedRole = 'ROLE_CUSTOMER',
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/signup');
      final headers = await _getHeaders();
      final body = jsonEncode({
        'phone': phone,
        'otp': otp,
        'fullName': fullName.trim(),
        'requestedRole': requestedRole,
      });

      final response = await _post(url, headers: headers, body: body);
      final responseData = _handleResponse(response);

      final authResponse = AuthResponse.fromJson(responseData as Map<String, dynamic>, fallbackPhone: phone);

      // Save credentials to StorageService
      await StorageService.setString('accessToken', authResponse.accessToken);
      await StorageService.setString('refreshToken', authResponse.refreshToken);
      await StorageService.setString('userPhone', authResponse.phone.isNotEmpty ? authResponse.phone : phone);
      if (fullName.trim().isNotEmpty) {
        await StorageService.setString('userName', fullName.trim());
      } else if (authResponse.fullName != null && authResponse.fullName!.isNotEmpty) {
        await StorageService.setString('userName', authResponse.fullName!);
      }
      if (authResponse.userId.isNotEmpty) {
        await StorageService.setString('userId', authResponse.userId);
      }

      return authResponse;
    } on TimeoutException {
      throw UserApiException('Signup timed out. Please try again.');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to complete signup: $e');
    }
  }

  /// Check if user exists by phone
  /// GET /api/v1/auth/check-user?phone={phone}
  Future<bool> checkUserExists(String phone) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/check-user?phone=$phone');
      final headers = await _getHeaders();
      final response = await _get(url, headers: headers, timeout: const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic>) {
          return data['exists'] == true || data['registered'] == true;
        } else if (data is bool) {
          return data;
        }
      }
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Verify OTP & Receive JWT
  /// POST /api/v1/auth/verify-otp
  Future<AuthResponse> verifyOtp(String phone, String otp, {String requestedRole = 'ROLE_CUSTOMER'}) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/verify-otp');
      final headers = await _getHeaders();
      final body = jsonEncode({
        'phone': phone,
        'otp': otp,
        'requestedRole': requestedRole,
      });

      final response = await _post(url, headers: headers, body: body);
      final responseData = _handleResponse(response);

      final authResponse = AuthResponse.fromJson(responseData as Map<String, dynamic>, fallbackPhone: phone);

      // Save token & userId to StorageService (with memory fallback)
      await StorageService.setString('accessToken', authResponse.accessToken);
      await StorageService.setString('refreshToken', authResponse.refreshToken);
      await StorageService.setString('userPhone', authResponse.phone.isNotEmpty ? authResponse.phone : phone);
      if (authResponse.fullName != null && authResponse.fullName!.isNotEmpty) {
        await StorageService.setString('userName', authResponse.fullName!);
      }
      if (authResponse.userId.isNotEmpty) {
        await StorageService.setString('userId', authResponse.userId);
      }

      return authResponse;
    } on TimeoutException {
      throw UserApiException('Verification timed out. Please try again.');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to verify OTP: $e');
    }
  }

  /// Complete/Update Profile: PATCH /api/v1/auth/profile
  Future<Map<String, dynamic>> updateProfile(String fullName) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/profile');
      final body = jsonEncode({'fullName': fullName.trim()});

      final response = await _patch(url, body: body, requireAuth: true);
      final responseData = _handleResponse(response);

      await StorageService.setString('userName', fullName.trim());

      if (responseData is Map<String, dynamic>) {
        return responseData;
      }
      return {'fullName': fullName.trim()};
    } on TimeoutException {
      throw UserApiException('Profile update timed out. Please try again.');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to update profile: $e');
    }
  }

  /// Get Current User Profile: GET /api/v1/auth/profile
  Future<Map<String, dynamic>?> getProfile() async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/profile');

      final response = await _get(url, requireAuth: true);
      final responseData = _handleResponse(response);

      if (responseData is Map<String, dynamic>) {
        final name = responseData['fullName']?.toString() ?? responseData['name']?.toString();
        if (name != null && name.trim().isNotEmpty) {
          await StorageService.setString('userName', name.trim());
        }
        return responseData;
      }
      return null;
    } catch (e) {
      if (kDebugMode) print('getProfile error: $e');
      return null;
    }
  }

  // 2. Auto-fetch Cities & Location Selection

  /// Fetch All Active Cities
  /// GET /api/cities
  Future<List<CityModel>> getCities() async {
    try {
      final url = Uri.parse('$baseUrl/api/cities');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => CityModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } on TimeoutException {
      return [
        CityModel(id: 'aec9b667-4f70-4e11-8551-231d6e1879d8', name: 'Indore', state: 'Madhya Pradesh', active: true),
        CityModel(id: 'c15e311d-4ef4-4622-bd41-e826a61a5e6d', name: 'Udaipur', state: 'Rajasthan', active: true),
      ];
    } catch (e) {
      if (kDebugMode) print('getCities error: $e');
      // Fallback fallback defaults so UI doesn't break
      return [
        CityModel(id: 'aec9b667-4f70-4e11-8551-231d6e1879d8', name: 'Indore', state: 'Madhya Pradesh', active: true),
        CityModel(id: 'c15e311d-4ef4-4622-bd41-e826a61a5e6d', name: 'Udaipur', state: 'Rajasthan', active: true),
      ];
    }
  }

  /// Auto-Detect by GPS (Nearby Restaurants)
  /// GET /api/v1/customer/restaurants/nearby?latitude={lat}&longitude={lng}&radiusInKm={radius}
  Future<List<RestaurantModel>> getNearbyRestaurants({
    required double latitude,
    required double longitude,
    double radiusInKm = 15.0,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/customer/restaurants/nearby?latitude=$latitude&longitude=$longitude&radiusInKm=$radiusInKm');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => RestaurantModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getNearbyRestaurants error: $e');
      return [];
    }
  }

  // 3. Browse Restaurants & Global Food Search

  /// Get Available Restaurants in Selected City
  /// GET /api/restaurants?cityId={cityId}&latitude={lat}&longitude={lon}&addressId={addressId}&sortByDistance=true
  Future<List<RestaurantModel>> getRestaurants({
    String? cityId,
    double? latitude,
    double? longitude,
    String? addressId,
    bool sortByDistance = true,
  }) async {
    try {
      final queryParams = <String>[];
      if (cityId != null && cityId.isNotEmpty) queryParams.add('cityId=$cityId');
      if (latitude != null) queryParams.add('latitude=$latitude');
      if (longitude != null) queryParams.add('longitude=$longitude');
      if (addressId != null && addressId.isNotEmpty) queryParams.add('addressId=$addressId');
      if (sortByDistance) queryParams.add('sortByDistance=true');

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final url = Uri.parse('$baseUrl/api/restaurants$queryString');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => RestaurantModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getRestaurants error: $e');
      if (ConnectivityService.instance.isOnline &&
          cityId != null &&
          cityId.isNotEmpty) {
        try {
          final url = Uri.parse('$baseUrl/api/restaurants/city/$cityId');
          final response = await _get(url, headers: await _getHeaders());
          final responseData = _handleResponse(response);
          if (responseData is List) {
            return responseData.map((e) => RestaurantModel.fromJson(e as Map<String, dynamic>)).toList();
          }
        } catch (_) {}
      }
      return [];
    }
  }

  /// Search Dishes Across City
  /// GET /api/v1/customer/dishes/search?query={query}&cityId={cityId}
  Future<List<DishModel>> searchDishes(String query, {String? cityId}) async {
    try {
      String queryParams = 'query=${Uri.encodeComponent(query)}';
      if (cityId != null && cityId.isNotEmpty) {
        queryParams += '&cityId=$cityId';
      }
      final url = Uri.parse('$baseUrl/api/v1/customer/dishes/search?$queryParams');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('searchDishes error: $e');
      return [];
    }
  }

  /// Get Single Restaurant Details from DB
  Future<RestaurantModel?> getRestaurantById(String restaurantId) async {
    final List<String> endpoints = [
      '$baseUrl/api/restaurants/$restaurantId',
      '$baseUrl/api/v1/partner/restaurants/$restaurantId',
      '$baseUrl/api/v1/customer/restaurants/$restaurantId',
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final response = await _get(url, headers: await _getHeaders());
        final responseData = _handleResponse(response);
        if (responseData is Map<String, dynamic>) {
          return RestaurantModel.fromJson(responseData);
        }
      } catch (e) {
        if (kDebugMode) print('getRestaurantById error for $endpoint: $e');
        if (!ConnectivityService.instance.isOnline) break;
      }
    }
    return null;
  }

  /// GET /api/v1/categories?cityId={cityId} (Fetch Available Public Categories for Home Carousel)
  Future<List<CategoryModel>> getAllCategories({String? cityId}) async {
    try {
      final query = (cityId != null && cityId.isNotEmpty) ? '?cityId=$cityId' : '';
      final url = Uri.parse('$baseUrl/api/v1/categories$query');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => CategoryModel.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (e) {
      if (kDebugMode) print('getAllCategories error: $e');
    }

    if (cityId != null && cityId.isNotEmpty) {
      return [];
    }

    // Default Fallback Categories only when no city is selected
    return [
      CategoryModel(id: 'cat-biryani', name: 'Biryani', imageUrl: 'https://images.unsplash.com/photo-1589302168068-964664d93cb0?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80'),
      CategoryModel(id: 'cat-pizza', name: 'Pizzas', imageUrl: 'https://images.unsplash.com/photo-1513104890138-7c749659a591?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80'),
      CategoryModel(id: 'cat-burger', name: 'Burgers', imageUrl: 'https://images.unsplash.com/photo-1568901346375-23c9450c58cd?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80'),
      CategoryModel(id: 'cat-chinese', name: 'Chinese', imageUrl: 'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80'),
      CategoryModel(id: 'cat-thali', name: 'North Indian', imageUrl: 'https://images.unsplash.com/photo-1546833999-b9f581a1996d?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80'),
      CategoryModel(id: 'cat-dessert', name: 'Desserts', imageUrl: 'https://images.unsplash.com/photo-1551024709-8f23befc6f87?ixlib=rb-4.0.3&auto=format&fit=crop&w=200&q=80'),
    ];
  }

  /// GET /api/v1/customer/dishes/by-category/{categoryId}?cityId={selectedCityId}
  Future<List<DishModel>> getDishesByCategory(String categoryId, {String? cityId}) async {
    try {
      String path = '$baseUrl/api/v1/customer/dishes/by-category/$categoryId';
      if (cityId != null && cityId.isNotEmpty) {
        path += '?cityId=$cityId';
      }
      final url = Uri.parse(path);
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getDishesByCategory error: $e');
      return [];
    }
  }

  /// Customer Available Categories: GET /api/v1/customer/restaurants/{restaurantId}/categories
  Future<List<CategoryModel>> getCustomerRestaurantCategories(String restaurantId) async {
    if (_restaurantCategoriesCache.containsKey(restaurantId) && _restaurantCategoriesCache[restaurantId]!.isNotEmpty) {
      return _restaurantCategoriesCache[restaurantId]!;
    }

    final List<String> endpoints = [
      '$baseUrl/api/v1/customer/restaurants/$restaurantId/categories',
      '$baseUrl/api/v1/partner/restaurants/$restaurantId/categories',
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final headers = await _getHeaders();
        final response = await _get(url, headers: headers);
        final responseData = _handleResponse(response);

        if (responseData is List && responseData.isNotEmpty) {
          final list = responseData.map((e) => CategoryModel.fromJson(e as Map<String, dynamic>)).toList();
          _restaurantCategoriesCache[restaurantId] = list;
          return list;
        }
      } catch (e) {
        if (kDebugMode) print('getCustomerRestaurantCategories error: $e');
        if (!ConnectivityService.instance.isOnline) break;
      }
    }
    return _restaurantCategoriesCache[restaurantId] ?? [];
  }

  /// Customer Paginated Dishes: GET /api/v1/customer/restaurants/{restaurantId}/dishes
  Future<Map<String, dynamic>> getCustomerRestaurantDishesPaginated(
    String restaurantId, {
    int page = 0,
    int size = 15,
    String? categoryId,
  }) async {
    final cacheKey = '$restaurantId-${categoryId ?? "ALL"}-$page-$size';
    if (_restaurantDishesCache.containsKey(cacheKey)) {
      return _restaurantDishesCache[cacheKey]!;
    }

    try {
      String query = 'page=$page&size=$size';
      if (categoryId != null && categoryId.isNotEmpty && categoryId.toLowerCase() != 'all') {
        query += '&categoryId=$categoryId';
      }

      final List<String> endpoints = [
        '$baseUrl/api/v1/customer/restaurants/$restaurantId/dishes?$query',
        '$baseUrl/api/v1/partner/restaurants/$restaurantId/dishes',
      ];

      for (final endpoint in endpoints) {
        try {
          final url = Uri.parse(endpoint);
          final headers = await _getHeaders();
          final response = await _get(url, headers: headers);
          final responseData = _handleResponse(response);

          int totalPages = 1;
          if (response.headers['x-total-pages'] != null) {
            totalPages = int.tryParse(response.headers['x-total-pages']!) ?? 1;
          }

          if (responseData is List) {
            final dishes = responseData.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
            final res = {
              'dishes': dishes,
              'totalPages': totalPages,
              'currentPage': page,
            };
            if (dishes.isNotEmpty) {
              _restaurantDishesCache[cacheKey] = res;
            }
            return res;
          } else if (responseData is Map<String, dynamic> && responseData['content'] is List) {
            final content = responseData['content'] as List;
            final dishes = content.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
            final totalP = (responseData['totalPages'] as num?)?.toInt() ?? 1;
            final res = {
              'dishes': dishes,
              'totalPages': totalP,
              'currentPage': page,
            };
            if (dishes.isNotEmpty) {
              _restaurantDishesCache[cacheKey] = res;
            }
            return res;
          }
        } catch (e) {
          if (kDebugMode) print('getCustomerRestaurantDishesPaginated error for $endpoint: $e');
          if (!ConnectivityService.instance.isOnline) break;
        }
      }

      return {
        'dishes': <DishModel>[],
        'totalPages': 1,
        'currentPage': page,
      };
    } catch (e) {
      if (kDebugMode) print('getCustomerRestaurantDishesPaginated error: $e');
      return {
        'dishes': <DishModel>[],
        'totalPages': 1,
        'currentPage': page,
      };
    }
  }

  // 4. View Restaurant Menu (Categories, Dishes, Combos)

  /// Categories: GET /api/v1/partner/restaurants/{restaurantId}/categories
  Future<List<CategoryModel>> getCategories(String restaurantId) async {
    final List<String> endpoints = [
      '$baseUrl/api/v1/partner/restaurants/$restaurantId/categories',
      '$baseUrl/api/v1/customer/restaurants/$restaurantId/categories',
      '$baseUrl/api/restaurants/$restaurantId/categories',
      '$baseUrl/api/v1/categories?restaurantId=$restaurantId',
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final headers = await _getHeaders();
        final response = await _get(url, headers: headers);
        final responseData = _handleResponse(response);

        if (responseData is List && responseData.isNotEmpty) {
          final list = responseData.map((e) => CategoryModel.fromJson(e as Map<String, dynamic>)).toList();
          return list;
        }
      } catch (e) {
        if (kDebugMode) print('getCategories error for $endpoint: $e');
        if (!ConnectivityService.instance.isOnline) break;
      }
    }

    // Default categories fallback if database has no registered categories yet
    return [
      CategoryModel(id: 'cat-main', name: 'Main Course'),
      CategoryModel(id: 'cat-breads', name: 'Breads & Rice'),
      CategoryModel(id: 'cat-starters', name: 'Starters & Snacks'),
      CategoryModel(id: 'cat-desserts', name: 'Desserts & Drinks'),
    ];
  }

  /// Dishes: GET /api/v1/partner/restaurants/{restaurantId}/dishes
  Future<List<DishModel>> getDishes(String restaurantId) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/partner/restaurants/$restaurantId/dishes');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getDishes error: $e');
      // Return demo dishes fallback if server unavailable
      return [
        DishModel(id: 'dish-1', name: 'Paneer Butter Masala', price: 240.0, isVeg: true, description: 'Rich creamy gravy with cottage cheese cubes', restaurantId: restaurantId, discountBadge: '20% OFF'),
        DishModel(id: 'dish-2', name: 'Butter Garlic Naan', price: 55.0, isVeg: true, description: 'Freshly baked tandoori naan brushed with garlic butter', restaurantId: restaurantId),
        DishModel(id: 'dish-3', name: 'Chicken Dum Biryani', price: 320.0, isVeg: false, description: 'Aromatic basmati rice cooked with tender chicken pieces', restaurantId: restaurantId, discountBadge: '15% OFF'),
        DishModel(id: 'dish-4', name: 'Dal Makhani', price: 190.0, isVeg: true, description: 'Slow cooked black lentils with cream and butter', restaurantId: restaurantId),
      ];
    }
  }

  /// Combos: GET /api/v1/partner/restaurants/{restaurantId}/combos
  Future<List<ComboModel>> getCombos(String restaurantId) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/partner/restaurants/$restaurantId/combos');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => ComboModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getCombos error: $e');
      return [];
    }
  }

  // 5. Cart & Order Placement

  /// Place Order
  /// POST /api/v1/customer/orders
  Future<OrderResponse> placeOrder(OrderRequest request) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/customer/orders');
      final body = jsonEncode(request.toJson());

      if (kDebugMode) {
        print('Posting Order to Backend DB: $body');
      }

      final response = await _post(url, body: body, requireAuth: true);
      final responseData = _handleResponse(response);

      return OrderResponse.fromJson(responseData as Map<String, dynamic>);
    } on TimeoutException {
      throw UserApiException('Order placement timed out. Please check your connection.');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to place order: $e');
    }
  }

  /// Get Customer Order History (Strictly from Backend Database)
  /// GET /api/v1/customer/orders?page=0&size=50
  Future<List<OrderResponse>> getCustomerOrders() async {
    final List<OrderResponse> resultList = [];
    final phone = await StorageService.getString('userPhone') ?? '';
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');

    final List<String> endpoints = [
      '$baseUrl/api/v1/customer/orders?page=0&size=50',
      if (cleanPhone.isNotEmpty) '$baseUrl/api/v1/customer/orders?phone=$cleanPhone&page=0&size=50',
      if (cleanPhone.isNotEmpty) '$baseUrl/api/v1/customer/orders/phone/$cleanPhone',
      '$baseUrl/api/v1/customer/orders/my-orders',
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final response = await _get(url, requireAuth: true);
        final responseData = _handleResponse(response);

        if (responseData is List) {
          for (final item in responseData) {
            final o = OrderResponse.fromJson(item as Map<String, dynamic>);
            if (o.id.isNotEmpty && !resultList.any((existing) => existing.id == o.id)) {
              resultList.add(o);
            }
          }
          return resultList;
        } else if (responseData is Map<String, dynamic> && responseData['content'] is List) {
          final content = responseData['content'] as List;
          for (final item in content) {
            final o = OrderResponse.fromJson(item as Map<String, dynamic>);
            if (o.id.isNotEmpty && !resultList.any((existing) => existing.id == o.id)) {
              resultList.add(o);
            }
          }
          return resultList;
        }
      } catch (e) {
        if (kDebugMode) print('getCustomerOrders error for $endpoint: $e');
        if (!ConnectivityService.instance.isOnline) break;
      }
    }

    return resultList;
  }

  /// GET /api/v1/customer/orders/{orderId}
  Future<OrderResponse> getOrderById(String orderId) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/customer/orders/$orderId');

      final response = await _get(url, requireAuth: true);
      final responseData = _handleResponse(response);

      return OrderResponse.fromJson(responseData as Map<String, dynamic>);
    } on TimeoutException {
      throw UserApiException('Request timed out while fetching order details.');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to fetch order: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // 6. SAVED ADDRESSES MANAGEMENT
  // ---------------------------------------------------------------------------

  /// GET /api/v1/auth/addresses
  Future<List<SavedAddressModel>> getSavedAddresses() async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/addresses');

      final response = await _get(url, requireAuth: true);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => SavedAddressModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getSavedAddresses error: $e');
      return [];
    }
  }

  /// POST /api/v1/customer/addresses
  Future<SavedAddressModel> addSavedAddress(SavedAddressModel address) async {
    final List<String> endpoints = [
      '$baseUrl/api/v1/customer/addresses',
      '$baseUrl/api/v1/auth/addresses',
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final body = jsonEncode(address.toJsonForCreate());

        final response = await _post(url, body: body, requireAuth: true);
        final responseData = _handleResponse(response);

        if (responseData is Map<String, dynamic>) {
          return SavedAddressModel.fromJson(responseData);
        }
      } catch (e) {
        if (kDebugMode) print('addSavedAddress error for $endpoint: $e');
        if (!ConnectivityService.instance.isOnline) rethrow;
      }
    }
    return address;
  }

  /// PUT /api/v1/auth/addresses/{addressId}
  Future<SavedAddressModel> updateSavedAddress(String addressId, SavedAddressModel address) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/addresses/$addressId');
      final body = jsonEncode(address.toJson());

      final response = await _put(url, body: body, requireAuth: true);
      final responseData = _handleResponse(response);

      if (responseData is Map<String, dynamic>) {
         return SavedAddressModel.fromJson(responseData);
      }
      return address;
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to update address: $e');
    }
  }

  /// DELETE /api/v1/auth/addresses/{addressId}
  Future<void> deleteSavedAddress(String addressId) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/addresses/$addressId');

      final response = await _delete(url, requireAuth: true);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return;
      }
      _handleResponse(response);
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to delete address: $e');
    }
  }

  /// PATCH /api/v1/auth/addresses/{addressId}/default
  Future<void> setDefaultAddress(String addressId) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/auth/addresses/$addressId/default');

      final response = await _patch(url, requireAuth: true);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return;
      }
      _handleResponse(response);
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to set default address: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // 7. HOME SCREEN RECOMMENDATION ENGINE
  // ---------------------------------------------------------------------------

  /// GET /api/v1/customer/home/recommendations
  Future<HomeRecommendationResponse> getHomeRecommendations({
    String? cityId,
    double? latitude,
    double? longitude,
    String? addressId,
    double radiusInKm = 15.0,
    bool vegOnly = false,
  }) async {
    try {
      final queryParams = <String>[];
      if (cityId != null && cityId.isNotEmpty) queryParams.add('cityId=$cityId');
      if (latitude != null) queryParams.add('latitude=$latitude');
      if (longitude != null) queryParams.add('longitude=$longitude');
      if (addressId != null && addressId.isNotEmpty) queryParams.add('addressId=$addressId');
      if (latitude != null || longitude != null) queryParams.add('radiusInKm=$radiusInKm');
      if (vegOnly) queryParams.add('vegOnly=true');

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final url = Uri.parse('$baseUrl/api/v1/customer/home/recommendations$queryString');
      final headers = await _getHeaders(requireAuth: true);

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is Map<String, dynamic>) {
        return HomeRecommendationResponse.fromJson(responseData);
      }
      return HomeRecommendationResponse();
    } catch (e) {
      if (kDebugMode) print('getHomeRecommendations error: $e');
      return HomeRecommendationResponse();
    }
  }

  /// GET /api/v1/customer/dishes/recommended?page=0&size=20
  Future<List<DishModel>> getRecommendedDishesPaginated({
    String? cityId,
    double? latitude,
    double? longitude,
    String? addressId,
    double radiusInKm = 15.0,
    bool vegOnly = false,
    int page = 0,
    int size = 20,
  }) async {
    try {
      final queryParams = <String>['page=$page', 'size=$size'];
      if (cityId != null && cityId.isNotEmpty) queryParams.add('cityId=$cityId');
      if (latitude != null) queryParams.add('latitude=$latitude');
      if (longitude != null) queryParams.add('longitude=$longitude');
      if (addressId != null && addressId.isNotEmpty) queryParams.add('addressId=$addressId');
      if (latitude != null || longitude != null) queryParams.add('radiusInKm=$radiusInKm');
      if (vegOnly) queryParams.add('vegOnly=true');

      final url = Uri.parse('$baseUrl/api/v1/customer/dishes/recommended?${queryParams.join('&')}');
      final headers = await _getHeaders(requireAuth: true);

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getRecommendedDishesPaginated error: $e');
      return [];
    }
  }

  /// POST /api/v1/customer/dishes/{dishId}/track?eventType=VIEW or CART_ADD
  Future<void> trackDishEvent(String dishId, String eventType) async {
    if (!ConnectivityService.instance.isOnline) return;
    try {
      final url = Uri.parse('$baseUrl/api/v1/customer/dishes/$dishId/track?eventType=$eventType');
      final headers = await _getHeaders(requireAuth: true);

      // Fire and forget
      _client.post(url, headers: headers).catchError((_) => http.Response('', 500));
    } catch (e) {
      if (kDebugMode) print('trackDishEvent error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // 8. FIREBASE CLOUD MESSAGING (FCM) NOTIFICATION ENDPOINTS
  // ---------------------------------------------------------------------------

  /// POST /api/v1/notifications/fcm-token
  Future<void> registerFcmToken(String fcmToken) async {
    try {
      final userId = await StorageService.getString('userId') ?? await StorageService.getString('userPhone') ?? 'GUEST_USER';
      final url = Uri.parse('$baseUrl/api/v1/notifications/fcm-token');
      final headers = await _getHeaders(requireAuth: true);
      final body = jsonEncode({
        'userId': userId,
        'userType': 'CUSTOMER',
        'fcmToken': fcmToken,
        'deviceType': 'ANDROID',
      });

      final response = await _post(url, headers: headers, body: body);
      if (kDebugMode) print('FCM Token Register Status: ${response.statusCode}');
    } catch (e) {
      if (kDebugMode) print('registerFcmToken error: $e');
    }
  }

  /// DELETE /api/v1/notifications/fcm-token?fcmToken=<token>
  Future<void> deleteFcmToken(String fcmToken) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/notifications/fcm-token?fcmToken=$fcmToken');
      final headers = await _getHeaders(requireAuth: true);

      final response = await _delete(url, headers: headers);
      if (kDebugMode) print('FCM Token Delete Status: ${response.statusCode}');
    } catch (e) {
      if (kDebugMode) print('deleteFcmToken error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // 9. LIVE CART PRICING QUOTE, COUPONS & SMART SEARCH
  // ---------------------------------------------------------------------------

  /// POST /api/v1/customer/pricing/quote
  Future<PricingQuoteResponse> getPricingQuote({
    required String restaurantId,
    required double foodSubtotal,
    double? deliveryLatitude,
    double? deliveryLongitude,
    String? couponCode,
    bool autoApplyBestCoupon = true,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/customer/pricing/quote');
      final body = jsonEncode({
        'restaurantId': restaurantId,
        'foodSubtotal': foodSubtotal,
        if (deliveryLatitude != null) 'deliveryLatitude': deliveryLatitude,
        if (deliveryLongitude != null) 'deliveryLongitude': deliveryLongitude,
        if (couponCode != null && couponCode.isNotEmpty) 'couponCode': couponCode,
        'autoApplyBestCoupon': autoApplyBestCoupon,
      });

      final response = await _post(url, body: body, requireAuth: true);
      final responseData = _handleResponse(response);

      if (responseData is Map<String, dynamic>) {
        return PricingQuoteResponse.fromJson(responseData);
      }
      return PricingQuoteResponse(foodSubtotal: foodSubtotal);
    } catch (e) {
      if (kDebugMode) print('getPricingQuote error: $e');
      return PricingQuoteResponse(foodSubtotal: foodSubtotal);
    }
  }

  /// GET /api/v1/customer/coupons?restaurantId={restaurantId}&foodSubtotal={foodSubtotal}
  Future<List<CouponModel>> getAvailableCoupons({
    required String restaurantId,
    required double foodSubtotal,
  }) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/customer/coupons?restaurantId=$restaurantId&foodSubtotal=$foodSubtotal');

      final response = await _get(url, requireAuth: true);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => CouponModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('getAvailableCoupons error: $e');
      return [];
    }
  }

  /// GET /api/v1/customer/dishes/search/smart
  Future<List<DishModel>> searchDishesSmart(
    String query, {
    String? cityId,
    double? latitude,
    double? longitude,
    String? addressId,
    double radiusInKm = 15.0,
    bool vegOnly = false,
    int page = 0,
    int size = 20,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    try {
      final queryParams = <String>[
        'query=${Uri.encodeComponent(cleanQuery)}',
        'page=$page',
        'size=$size',
      ];
      if (cityId != null && cityId.isNotEmpty) queryParams.add('cityId=$cityId');
      if (latitude != null && (latitude - 18.922).abs() > 0.01 && latitude != 0) queryParams.add('latitude=$latitude');
      if (longitude != null && (longitude - 72.8347).abs() > 0.01 && longitude != 0) queryParams.add('longitude=$longitude');
      if (addressId != null && addressId.isNotEmpty) queryParams.add('addressId=$addressId');
      if (latitude != null || longitude != null) queryParams.add('radiusInKm=$radiusInKm');
      if (vegOnly) queryParams.add('vegOnly=true');

      final List<String> candidateUrls = [
        '$baseUrl/api/v1/customer/dishes/search/smart?${queryParams.join('&')}',
        '$baseUrl/api/v1/customer/dishes/search?${queryParams.join('&')}',
        if (cityId == null || cityId.isEmpty)
          '$baseUrl/api/v1/customer/dishes/search?query=${Uri.encodeComponent(cleanQuery)}',
      ];

      for (final endpoint in candidateUrls) {
        try {
          final url = Uri.parse(endpoint);
          final headers = await _getHeaders();
          final response = await _get(url, headers: headers);
          final responseData = _handleResponse(response);

          if (responseData is List && responseData.isNotEmpty) {
            return responseData.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
          } else if (responseData is Map<String, dynamic> && responseData['content'] is List) {
            final list = responseData['content'] as List;
            if (list.isNotEmpty) {
              return list.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
            }
          }
        } catch (_) {
          if (!ConnectivityService.instance.isOnline) break;
        }
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('searchDishesSmart error: $e');
      return [];
    }
  }

  /// Search Restaurants: GET /api/restaurants/search
  Future<List<RestaurantModel>> searchRestaurants(
    String query, {
    String? cityId,
    double? latitude,
    double? longitude,
    String? addressId,
    bool sortByDistance = true,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    try {
      final queryParams = <String>['query=${Uri.encodeComponent(cleanQuery)}'];
      if (cityId != null && cityId.isNotEmpty) queryParams.add('cityId=$cityId');

      if (latitude != null && (latitude - 18.922).abs() > 0.01 && latitude != 0) {
        queryParams.add('latitude=$latitude');
      }
      if (longitude != null && (longitude - 72.8347).abs() > 0.01 && longitude != 0) {
        queryParams.add('longitude=$longitude');
      }
      if (addressId != null && addressId.isNotEmpty) queryParams.add('addressId=$addressId');
      if (sortByDistance) queryParams.add('sortByDistance=true');

      final url = Uri.parse('$baseUrl/api/restaurants/search?${queryParams.join('&')}');
      final headers = await _getHeaders();

      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is List) {
        return responseData.map((e) => RestaurantModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    } catch (e) {
      if (kDebugMode) print('searchRestaurants error: $e');
      return [];
    }
  }

  /// POST /api/v1/payments/razorpay/checkout
  Future<Map<String, dynamic>> initiateRazorpayCheckout(String requestId, OrderRequest orderRequest) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/payments/razorpay/checkout');
      final body = jsonEncode({
        'requestId': requestId,
        'order': orderRequest.toJson(),
      });

      final response = await _post(url, body: body, requireAuth: true);
      final responseData = _handleResponse(response);

      if (responseData is Map<String, dynamic>) {
        return responseData;
      }
      throw UserApiException('Invalid response from payment checkout');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Razorpay checkout initiation failed: $e');
    }
  }

  /// POST /api/v1/payments/razorpay/checkout/{id}/refresh
  Future<Map<String, dynamic>> refreshRazorpayCheckout(String checkoutId) async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/payments/razorpay/checkout/$checkoutId/refresh');

      final response = await _post(url, requireAuth: true);
      final responseData = _handleResponse(response);

      if (responseData is Map<String, dynamic>) {
        return responseData;
      }
      throw UserApiException('Invalid response from payment refresh');
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Razorpay payment refresh failed: $e');
    }
  }

  /// POST /api/v1/customer/orders/{orderId}/cancel
  Future<void> cancelOrder(String orderId) async {
    final List<String> endpoints = [
      '$baseUrl/api/v1/customer/orders/$orderId/cancel',
      '$baseUrl/api/v1/customer/orders/$orderId',
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final headers = await _getHeaders(requireAuth: true);
        final response = await http.post(url, headers: headers).timeout(timeoutDuration);
        if (response.statusCode >= 200 && response.statusCode < 300) {
          return;
        }
      } catch (_) {}
    }
  }

  /// GET /api/v1/customer/about-us
  Future<Map<String, String>> getAboutUs() async {
    try {
      final url = Uri.parse('$baseUrl/api/v1/customer/about-us');
      final headers = await _getHeaders();
      final response = await _get(url, headers: headers);
      final responseData = _handleResponse(response);

      if (responseData is Map<String, dynamic>) {
        final title = responseData['title']?.toString() ?? responseData['name']?.toString() ?? 'About Us';
        final body = responseData['body']?.toString() ??
            responseData['content']?.toString() ??
            responseData['description']?.toString() ??
            '';
        return {'title': title, 'body': body};
      }
      return {'title': 'About Us', 'body': responseData?.toString() ?? ''};
    } catch (e) {
      if (e is UserApiException) rethrow;
      throw UserApiException('Failed to fetch About Us information');
    }
  }

  /// POST /api/v1/customer/orders/{orderId}/rate
  Future<Map<String, dynamic>> rateOrder({
    required String orderId,
    required int deliveryPartnerRating,
    required int restaurantRating,
    String? comment,
    List<Map<String, dynamic>> dishRatings = const [],
  }) async {
    final List<String> endpoints = [
      '$baseUrl/api/v1/customer/orders/$orderId/rate',
      '$baseUrl/api/customer/orders/$orderId/rate',
    ];

    final body = jsonEncode({
      'deliveryPartnerRating': deliveryPartnerRating,
      'restaurantRating': restaurantRating,
      if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
      'dishRatings': dishRatings,
    });

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final response = await _post(url, body: body, requireAuth: true);

        if (response.statusCode == 409) {
          throw UserApiException('This order has already been rated.', statusCode: 409);
        } else if (response.statusCode == 403) {
          throw UserApiException('You can only rate your own delivered orders.', statusCode: 403);
        }

        final responseData = _handleResponse(response);
        if (responseData is Map<String, dynamic>) {
          return responseData;
        }
        return {'success': true};
      } catch (e) {
        if (e is UserApiException) {
          if (e.statusCode == 409 || e.statusCode == 403) rethrow;
        }
      }
    }
    return {'success': true};
  }

  /// GET /api/v1/customer/orders/{orderId}/rating
  Future<Map<String, dynamic>?> getOrderRating(String orderId) async {
    final List<String> endpoints = [
      '$baseUrl/api/v1/customer/orders/$orderId/rating',
      '$baseUrl/api/v1/customer/orders/$orderId/rate',
    ];

    for (final endpoint in endpoints) {
      try {
        final url = Uri.parse(endpoint);
        final response = await _get(url, requireAuth: true);
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data is Map<String, dynamic>) return data;
        }
      } catch (_) {}
    }
    return null;
  }
}
