import 'cart_item_model.dart';

String? _parseOrderImageUrl(dynamic url) {
  if (url == null) return null;
  final str = url.toString().trim();
  if (str.isEmpty || str == 'null' || str == 'undefined') return null;
  if (str.startsWith('/')) {
    return 'https://parindey-production.up.railway.app$str';
  }
  return str;
}

class OrderItemDetail {
  final String id;
  final String? dishId;
  final String dishName;
  final String? imageUrl;
  final bool? isVeg;
  final int quantity;
  final double unitPrice;
  final double subtotal;
  final String? variantName;
  final String? addonNames;
  final double addonsPrice;

  const OrderItemDetail({
    required this.id,
    this.dishId,
    required this.dishName,
    this.imageUrl,
    this.isVeg,
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
    this.variantName,
    this.addonNames,
    this.addonsPrice = 0.0,
  });

  factory OrderItemDetail.fromDynamic(dynamic raw) {
    if (raw is OrderItemDetail) return raw;
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final rawDishId = map['dishId']?.toString();
      final qty = (map['quantity'] as num?)?.toInt() ?? 1;
      final unit = (map['unitPrice'] as num?)?.toDouble() ??
          (map['price'] as num?)?.toDouble() ??
          0.0;
      final sub = (map['subtotal'] as num?)?.toDouble() ?? (unit * qty);
      final vegVal = map.containsKey('isVeg')
          ? map['isVeg'] as bool?
          : (map.containsKey('veg') ? map['veg'] as bool? : null);

      final varName = map['variantName']?.toString() ?? map['variant']?['name']?.toString();

      final addNamesRaw = map['addonNames'] ?? map['addons'];
      String? addNamesStr;
      if (addNamesRaw is List) {
        addNamesStr = addNamesRaw.map((a) => a is Map ? (a['name']?.toString() ?? '') : a.toString()).where((s) => s.isNotEmpty).join(', ');
      } else if (addNamesRaw != null && addNamesRaw.toString().isNotEmpty) {
        addNamesStr = addNamesRaw.toString();
      }

      final addPrice = (map['addonsPrice'] as num?)?.toDouble() ?? 0.0;

      return OrderItemDetail(
        id: map['id']?.toString() ?? '',
        dishId: (rawDishId == null || rawDishId == 'null' || rawDishId.isEmpty)
            ? null
            : rawDishId,
        dishName: map['dishName']?.toString() ??
            map['name']?.toString() ??
            'Food Item',
        imageUrl: _parseOrderImageUrl(
          map['dishImageUrl'] ??
              map['imageUrl'] ??
              map['image'] ??
              map['photo'] ??
              map['picture'],
        ),
        isVeg: vegVal,
        quantity: qty,
        unitPrice: unit,
        subtotal: sub,
        variantName: (varName == 'null' || varName == '') ? null : varName,
        addonNames: (addNamesStr == 'null' || addNamesStr == '') ? null : addNamesStr,
        addonsPrice: addPrice,
      );
    }
    return const OrderItemDetail(
      id: '',
      dishName: 'Food Item',
      quantity: 1,
      unitPrice: 0.0,
      subtotal: 0.0,
    );
  }
}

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
      'paymentMethod': (paymentMethod == 'COD' || paymentMethod == 'CASH') ? 'CASH_ON_DELIVERY' : paymentMethod,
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
  final String? restaurantImageUrl;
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

  // TIMER & STATUS TRACKING FIELDS
  final int prepTimeMinutes;
  final DateTime? prepEndsAt;
  final int prepExtendedCount;
  final DateTime? acceptedAt;
  final DateTime? pickupArrivedAt;
  final DateTime? pickedUpAt;
  final int remainingPrepSeconds;

  // LIVE BILL BREAKDOWN FIELDS FROM BACKEND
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
  final double? deliveryPartnerLatitude;
  final double? deliveryPartnerLongitude;
  final bool rated;
  final int? deliveryPartnerRating;
  final int? restaurantRating;
  final String? ratingComment;

  OrderResponse({
    required this.id,
    required this.restaurantId,
    this.restaurantName,
    this.restaurantAddress,
    this.restaurantPhone,
    this.restaurantImageUrl,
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
    this.deliveryPartnerLatitude,
    this.deliveryPartnerLongitude,
    this.rated = false,
    this.deliveryPartnerRating,
    this.restaurantRating,
    this.ratingComment,
  });

  List<OrderItemDetail> get parsedItems {
    if (items == null || items!.isEmpty) return const [];
    return items!
        .map(OrderItemDetail.fromDynamic)
        .where((item) => item.dishName.trim().isNotEmpty)
        .toList();
  }

  factory OrderResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>?;
    final parsedItemSum = (rawItems ?? const [])
        .map(OrderItemDetail.fromDynamic)
        .fold<double>(0.0, (sum, item) => sum + item.subtotal);

    double total = (json['totalAmount'] as num?)?.toDouble() ??
        (json['grandTotal'] as num?)?.toDouble() ??
        0.0;
    double subtotal = (json['foodSubtotal'] as num?)?.toDouble() ??
        (json['subtotal'] as num?)?.toDouble() ??
        (parsedItemSum > 0 ? parsedItemSum : total);
    double pkg = (json['packagingCharge'] as num?)?.toDouble() ?? 0.0;
    double del = (json['deliveryFee'] as num?)?.toDouble() ??
        (json['baseDeliveryFee'] as num?)?.toDouble() ??
        0.0;
    double longDel = (json['longDistanceFee'] as num?)?.toDouble() ?? 0.0;
    double plat = (json['platformFee'] as num?)?.toDouble() ?? 0.0;
    double gst = (json['gstAmount'] as num?)?.toDouble() ??
        (json['gst'] as num?)?.toDouble() ??
        0.0;
    double cDiscount = (json['couponDiscount'] as num?)?.toDouble() ??
        (json['discount'] as num?)?.toDouble() ??
        0.0;

    final rawRestaurantName = json['restaurantName']?.toString() ??
        json['restaurant']?['name']?.toString() ??
        json['hotelName']?.toString() ??
        json['storeName']?.toString() ??
        json['partnerName']?.toString();

    final bool isRated = json['rated'] == true ||
        json['isRated'] == true ||
        (json['rating'] != null && json['rating'] is Map && (json['rating'] as Map).isNotEmpty);
    final int? riderRating = (json['deliveryPartnerRating'] as num?)?.toInt() ??
        (json['rating']?['deliveryPartnerRating'] as num?)?.toInt();
    final int? restRating = (json['restaurantRating'] as num?)?.toInt() ??
        (json['rating']?['restaurantRating'] as num?)?.toInt();
    final String? commentStr = json['ratingComment']?.toString() ??
        json['comment']?.toString() ??
        json['rating']?['comment']?.toString();

    return OrderResponse(
      id: json['id']?.toString() ?? json['orderId']?.toString() ?? '',
      restaurantId: json['restaurantId']?.toString() ?? '',
      restaurantName: rawRestaurantName == 'null' ? null : rawRestaurantName,
      restaurantAddress: json['restaurantAddress']?.toString() ??
          json['restaurant']?['address']?.toString(),
      restaurantPhone: json['restaurantPhone']?.toString(),
      restaurantImageUrl: _parseOrderImageUrl(
        json['restaurantImageUrl'] ??
            json['restaurantImage'] ??
            json['restaurant']?['imageUrl'],
      ),
      restaurantLatitude: (json['restaurantLatitude'] as num?)?.toDouble(),
      restaurantLongitude: (json['restaurantLongitude'] as num?)?.toDouble(),
      status: json['status']?.toString() ?? 'PLACED',
      totalAmount: total,
      customerName: json['customerName']?.toString() ?? '',
      customerPhone: json['customerPhone']?.toString() ?? '',
      deliveryAddress: json['deliveryAddress']?.toString() ?? '',
      deliveryLatitude: (json['deliveryLatitude'] as num?)?.toDouble() ??
          (json['latitude'] as num?)?.toDouble(),
      deliveryLongitude: (json['deliveryLongitude'] as num?)?.toDouble() ??
          (json['longitude'] as num?)?.toDouble(),
      paymentMethod: json['paymentMethod']?.toString() ?? 'ONLINE',
      paymentStatus: json['paymentStatus']?.toString() ?? 'PAID',
      assignedToAdminAt: json['assignedToAdminAt']?.toString(),
      deliveryPartnerId: json['deliveryPartnerId']?.toString(),
      deliveryPartnerName: json['deliveryPartnerName']?.toString() ??
          json['deliveryBoyName']?.toString(),
      deliveryPartnerPhone: json['deliveryPartnerPhone']?.toString() ??
          json['deliveryBoyPhone']?.toString(),
      assignedDeliveryAt: json['assignedDeliveryAt'] != null
          ? DateTime.tryParse(json['assignedDeliveryAt'].toString())
          : null,
      deliveredAt: json['deliveredAt'] != null
          ? DateTime.tryParse(json['deliveredAt'].toString())
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      items: rawItems,
      prepTimeMinutes: (json['prepTimeMinutes'] as num?)?.toInt() ?? 10,
      prepEndsAt: json['prepEndsAt'] != null
          ? DateTime.tryParse(json['prepEndsAt'].toString())
          : null,
      prepExtendedCount: (json['prepExtendedCount'] as num?)?.toInt() ?? 0,
      acceptedAt: json['acceptedAt'] != null
          ? DateTime.tryParse(json['acceptedAt'].toString())
          : null,
      pickupArrivedAt: json['pickupArrivedAt'] != null
          ? DateTime.tryParse(json['pickupArrivedAt'].toString())
          : null,
      pickedUpAt: json['pickedUpAt'] != null
          ? DateTime.tryParse(json['pickedUpAt'].toString())
          : null,
      remainingPrepSeconds:
          (json['remainingPrepSeconds'] as num?)?.toInt() ?? 0,
      foodSubtotal: subtotal,
      packagingCharge: pkg,
      deliveryFee: del,
      longDistanceFee: longDel,
      platformFee: plat,
      gstAmount: gst,
      couponDiscount: cDiscount,
      appliedCouponCode: json['appliedCouponCode']?.toString() ??
          json['couponCode']?.toString(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0.0,
      deliveryOtp: json['deliveryOtp']?.toString(),
      deliveryPartnerLatitude: (json['deliveryPartnerLatitude'] as num?)?.toDouble(),
      deliveryPartnerLongitude: (json['deliveryPartnerLongitude'] as num?)?.toDouble(),
      rated: isRated,
      deliveryPartnerRating: riderRating,
      restaurantRating: restRating,
      ratingComment: commentStr,
    );
  }

  OrderResponse copyWith({
    bool? rated,
    int? deliveryPartnerRating,
    int? restaurantRating,
    String? ratingComment,
  }) {
    return OrderResponse(
      id: id,
      restaurantId: restaurantId,
      restaurantName: restaurantName,
      restaurantAddress: restaurantAddress,
      restaurantPhone: restaurantPhone,
      restaurantImageUrl: restaurantImageUrl,
      restaurantLatitude: restaurantLatitude,
      restaurantLongitude: restaurantLongitude,
      status: status,
      totalAmount: totalAmount,
      customerName: customerName,
      customerPhone: customerPhone,
      deliveryAddress: deliveryAddress,
      deliveryLatitude: deliveryLatitude,
      deliveryLongitude: deliveryLongitude,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      assignedToAdminAt: assignedToAdminAt,
      deliveryPartnerId: deliveryPartnerId,
      deliveryPartnerName: deliveryPartnerName,
      deliveryPartnerPhone: deliveryPartnerPhone,
      assignedDeliveryAt: assignedDeliveryAt,
      deliveredAt: deliveredAt,
      createdAt: createdAt,
      items: items,
      prepTimeMinutes: prepTimeMinutes,
      prepEndsAt: prepEndsAt,
      prepExtendedCount: prepExtendedCount,
      acceptedAt: acceptedAt,
      pickupArrivedAt: pickupArrivedAt,
      pickedUpAt: pickedUpAt,
      remainingPrepSeconds: remainingPrepSeconds,
      foodSubtotal: foodSubtotal,
      packagingCharge: packagingCharge,
      deliveryFee: deliveryFee,
      longDistanceFee: longDistanceFee,
      platformFee: platformFee,
      gstAmount: gstAmount,
      couponDiscount: couponDiscount,
      appliedCouponCode: appliedCouponCode,
      distanceKm: distanceKm,
      deliveryOtp: deliveryOtp,
      deliveryPartnerLatitude: deliveryPartnerLatitude,
      deliveryPartnerLongitude: deliveryPartnerLongitude,
      rated: rated ?? this.rated,
      deliveryPartnerRating: deliveryPartnerRating ?? this.deliveryPartnerRating,
      restaurantRating: restaurantRating ?? this.restaurantRating,
      ratingComment: ratingComment ?? this.ratingComment,
    );
  }
}