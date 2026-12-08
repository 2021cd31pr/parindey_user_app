import 'cart_item_model.dart';

class OrderRequest {
  final String restaurantId;
  final String customerName;
  final String customerPhone;
  final String deliveryAddress;
  final String? addressId;
  final double? latitude;
  final double? longitude;
  final String paymentMethod;
  final double totalAmount;
  final List<CartItemModel> items;
  final String? couponCode;
  final bool applyCoupon;
  final bool useServerPricing;

  OrderRequest({
    required this.restaurantId,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryAddress,
    this.addressId,
    this.latitude,
    this.longitude,
    this.paymentMethod = 'ONLINE',
    required this.totalAmount,
    required this.items,
    this.couponCode,
    this.applyCoupon = true,
    this.useServerPricing = true,
  });

  Map<String, dynamic> toJson() {
    final double lat = latitude ?? 22.7196;
    final double lng = longitude ?? 75.8577;

    return {
      'restaurantId': restaurantId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'deliveryAddress': deliveryAddress,
      if (addressId != null && addressId!.isNotEmpty) 'addressId': addressId,
      'deliveryLatitude': lat,
      'deliveryLongitude': lng,
      'latitude': lat,
      'longitude': lng,
      'deliveryLocation': {'lat': lat, 'lng': lng},
      'paymentMethod': paymentMethod,
      'totalAmount': totalAmount,
      'items': items.map((item) => item.toOrderItemJson()).toList(),
      if (couponCode != null && couponCode!.isNotEmpty) 'couponCode': couponCode,
      'applyCoupon': applyCoupon,
      'useServerPricing': useServerPricing,
    };
  }
}

class OrderResponse {
  final String id;
  final String restaurantId;
  final String? restaurantName;
  final String? restaurantAddress;
  final String? restaurantPhone;
  final double? restaurantLatitude;
  final double? restaurantLongitude;
  final String status;
  final double totalAmount;
  final String customerName;
  final String customerPhone;
  final String deliveryAddress;
  final double? deliveryLatitude;
  final double? deliveryLongitude;
  final String? paymentMethod;
  final String? paymentStatus;
  final String? assignedToAdminAt;
  final String? deliveryPartnerId;
  final String? deliveryPartnerName;
  final String? deliveryPartnerPhone;
  final DateTime? assignedDeliveryAt;
  final DateTime? deliveredAt;
  final DateTime? createdAt;
  final List<dynamic>? items;

  // ⏱️ TIMER & STATUS TRACKING FIELDS
  final int prepTimeMinutes;          
  final DateTime? prepEndsAt;         
  final int prepExtendedCount;        
  final DateTime? acceptedAt;         
  final DateTime? pickupArrivedAt;    
  final DateTime? pickedUpAt;         
  final int remainingPrepSeconds;

  // 💰 LIVE BILL BREAKDOWN FIELDS FROM BACKEND
  final double foodSubtotal;
  final double packagingCharge;
  final double deliveryFee;
  final double longDistanceFee;
  final double platformFee;
  final double gstAmount;
  final double couponDiscount;
  final String? appliedCouponCode;
  final double distanceKm;
  final String? deliveryOtp;

  OrderResponse({
    required this.id,
    required this.restaurantId,
    this.restaurantName,
    this.restaurantAddress,
    this.restaurantPhone,
    this.restaurantLatitude,
    this.restaurantLongitude,
    required this.status,
    required this.totalAmount,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryAddress,
    this.deliveryLatitude,
    this.deliveryLongitude,
    this.paymentMethod,
    this.paymentStatus,
    this.assignedToAdminAt,
    this.deliveryPartnerId,
    this.deliveryPartnerName,
    this.deliveryPartnerPhone,
    this.assignedDeliveryAt,
    this.deliveredAt,
    this.createdAt,
    this.items,
    this.prepTimeMinutes = 10,
    this.prepEndsAt,
    this.prepExtendedCount = 0,
    this.acceptedAt,
    this.pickupArrivedAt,
    this.pickedUpAt,
    this.remainingPrepSeconds = 0,
    this.foodSubtotal = 0.0,
    this.packagingCharge = 0.0,
    this.deliveryFee = 0.0,
    this.longDistanceFee = 0.0,
    this.platformFee = 8.0,
    this.gstAmount = 0.0,
    this.couponDiscount = 0.0,
    this.appliedCouponCode,
    this.distanceKm = 0.0,
    this.deliveryOtp,
  });

  factory OrderResponse.fromJson(Map<String, dynamic> json) {
    double total = (json['totalAmount'] as num?)?.toDouble() ?? (json['grandTotal'] as num?)?.toDouble() ?? 0.0;
    double subtotal = (json['foodSubtotal'] as num?)?.toDouble() ?? (json['subtotal'] as num?)?.toDouble() ?? total;
    double pkg = (json['packagingCharge'] as num?)?.toDouble() ?? 0.0;
    double del = (json['deliveryFee'] as num?)?.toDouble() ?? (json['baseDeliveryFee'] as num?)?.toDouble() ?? 0.0;
    double longDel = (json['longDistanceFee'] as num?)?.toDouble() ?? 0.0;
    double plat = (json['platformFee'] as num?)?.toDouble() ?? 8.0;
    double gst = (json['gstAmount'] as num?)?.toDouble() ?? (json['gst'] as num?)?.toDouble() ?? 0.0;
    double cDiscount = (json['couponDiscount'] as num?)?.toDouble() ?? (json['discount'] as num?)?.toDouble() ?? 0.0;

    return OrderResponse(
      id: json['id']?.toString() ?? json['orderId']?.toString() ?? '',
      restaurantId: json['restaurantId']?.toString() ?? '',
      restaurantName: (json['restaurantName']?.toString() ?? json['restaurant']?['name']?.toString() ?? json['hotelName']?.toString() ?? json['storeName']?.toString() ?? json['partnerName']?.toString()) == 'null' ? null : (json['restaurantName']?.toString() ?? json['restaurant']?['name']?.toString() ?? json['hotelName']?.toString() ?? json['storeName']?.toString() ?? json['partnerName']?.toString()),
      restaurantAddress: json['restaurantAddress']?.toString() ?? json['restaurant']?['address']?.toString(),
      restaurantPhone: json['restaurantPhone']?.toString(),
      restaurantLatitude: (json['restaurantLatitude'] as num?)?.toDouble(),
      restaurantLongitude: (json['restaurantLongitude'] as num?)?.toDouble(),
      status: json['status']?.toString() ?? 'PLACED',
      totalAmount: total,
      customerName: json['customerName']?.toString() ?? '',
      customerPhone: json['customerPhone']?.toString() ?? '',
      deliveryAddress: json['deliveryAddress']?.toString() ?? '',
      deliveryLatitude: (json['deliveryLatitude'] as num?)?.toDouble() ?? (json['latitude'] as num?)?.toDouble(),
      deliveryLongitude: (json['deliveryLongitude'] as num?)?.toDouble() ?? (json['longitude'] as num?)?.toDouble(),
      paymentMethod: json['paymentMethod']?.toString() ?? 'ONLINE',
      paymentStatus: json['paymentStatus']?.toString() ?? 'PAID',
      assignedToAdminAt: json['assignedToAdminAt']?.toString(),
      deliveryPartnerId: json['deliveryPartnerId']?.toString(),
      deliveryPartnerName: json['deliveryPartnerName']?.toString() ?? json['deliveryBoyName']?.toString(),
      deliveryPartnerPhone: json['deliveryPartnerPhone']?.toString() ?? json['deliveryBoyPhone']?.toString(),
      assignedDeliveryAt: json['assignedDeliveryAt'] != null ? DateTime.tryParse(json['assignedDeliveryAt']) : null,
      deliveredAt: json['deliveredAt'] != null ? DateTime.tryParse(json['deliveredAt']) : null,
      createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt']) : null,
      items: json['items'] as List<dynamic>?,
      prepTimeMinutes: (json['prepTimeMinutes'] as num?)?.toInt() ?? 10,
      prepEndsAt: json['prepEndsAt'] != null ? DateTime.tryParse(json['prepEndsAt']) : null,
      prepExtendedCount: (json['prepExtendedCount'] as num?)?.toInt() ?? 0,
      acceptedAt: json['acceptedAt'] != null ? DateTime.tryParse(json['acceptedAt']) : null,
      pickupArrivedAt: json['pickupArrivedAt'] != null ? DateTime.tryParse(json['pickupArrivedAt']) : null,
      pickedUpAt: json['pickedUpAt'] != null ? DateTime.tryParse(json['pickedUpAt']) : null,
      remainingPrepSeconds: (json['remainingPrepSeconds'] as num?)?.toInt() ?? 0,
      foodSubtotal: subtotal,
      packagingCharge: pkg,
      deliveryFee: del,
      longDistanceFee: longDel,
      platformFee: plat,
      gstAmount: gst,
      couponDiscount: cDiscount,
      appliedCouponCode: json['appliedCouponCode']?.toString() ?? json['couponCode']?.toString(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0.0,
      deliveryOtp: json['deliveryOtp']?.toString(),
    );
  }
}
