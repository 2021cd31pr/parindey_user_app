class DishVariantModel {
  final String id;
  final String name;
  final double price;
  final double? partnerPrice;
  final double? sellingPrice;
  final double? originalPrice;
  final bool available;
  final int? sortOrder;

  DishVariantModel({
    required this.id,
    required this.name,
    required this.price,
    this.partnerPrice,
    this.sellingPrice,
    this.originalPrice,
    this.available = true,
    this.sortOrder,
  });

  double get effectivePrice => sellingPrice ?? price;

  factory DishVariantModel.fromJson(Map<String, dynamic> json) {
    return DishVariantModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Variant',
      price: (json['price'] as num?)?.toDouble() ?? (json['sellingPrice'] as num?)?.toDouble() ?? 0.0,
      partnerPrice: (json['partnerPrice'] as num?)?.toDouble(),
      sellingPrice: (json['sellingPrice'] as num?)?.toDouble(),
      originalPrice: (json['originalPrice'] as num?)?.toDouble(),
      available: json['available'] as bool? ?? true,
      sortOrder: (json['sortOrder'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'price': price,
      'partnerPrice': partnerPrice,
      'sellingPrice': sellingPrice,
      'originalPrice': originalPrice,
      'available': available,
      'sortOrder': sortOrder,
    };
  }
}

class DishAddonModel {
  final String id;
  final String name;
  final double price;
  final double? partnerPrice;
  final double? sellingPrice;
  final bool isVeg;
  final bool available;
  final int? sortOrder;

  DishAddonModel({
    required this.id,
    required this.name,
    required this.price,
    this.partnerPrice,
    this.sellingPrice,
    this.isVeg = true,
    this.available = true,
    this.sortOrder,
  });

  double get effectivePrice => sellingPrice ?? price;

  factory DishAddonModel.fromJson(Map<String, dynamic> json) {
    bool isVegVal = true;
    if (json.containsKey('isVeg')) {
      isVegVal = json['isVeg'] as bool? ?? true;
    } else if (json.containsKey('veg')) {
      isVegVal = json['veg'] as bool? ?? true;
    }

    return DishAddonModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Addon',
      price: (json['price'] as num?)?.toDouble() ?? (json['sellingPrice'] as num?)?.toDouble() ?? 0.0,
      partnerPrice: (json['partnerPrice'] as num?)?.toDouble(),
      sellingPrice: (json['sellingPrice'] as num?)?.toDouble(),
      isVeg: isVegVal,
      available: json['available'] as bool? ?? true,
      sortOrder: (json['sortOrder'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'price': price,
      'partnerPrice': partnerPrice,
      'sellingPrice': sellingPrice,
      'isVeg': isVeg,
      'available': available,
      'sortOrder': sortOrder,
    };
  }
}

class DishModel {
  final String id;
  final String name;
  final double price;
  final double? originalPrice;
  final double? discountPercentage;
  final bool isVeg;
  final String? description;
  final String? imageUrl;
  final String? categoryName;
  final String? categoryId;
  final String? restaurantId;
  final String? restaurantName;
  final String? discountBadge;
  final bool available;
  final int? ordersCount;
  final String? reason;
  final double? rating;
  final double? distanceKm;
  final List<DishVariantModel> variants;
  final List<DishAddonModel> addons;

  DishModel({
    required this.id,
    required this.name,
    required this.price,
    this.originalPrice,
    this.discountPercentage,
    this.isVeg = true,
    this.description,
    this.imageUrl,
    this.categoryName,
    this.categoryId,
    this.restaurantId,
    this.restaurantName,
    this.discountBadge,
    this.available = true,
    this.ordersCount,
    this.reason,
    this.rating,
    this.distanceKm,
    this.variants = const [],
    this.addons = const [],
  });

  bool get hasCustomizations => variants.isNotEmpty || addons.isNotEmpty;

  static String? _parseImageUrl(dynamic url) {
    if (url == null) return null;
    final str = url.toString().trim();
    if (str.isEmpty || str == 'null' || str == 'undefined') return null;
    if (str.startsWith('/')) {
      return 'https://parindey-production.up.railway.app$str';
    }
    return str;
  }

  factory DishModel.fromJson(Map<String, dynamic> json) {
    double priceVal = (json['price'] as num?)?.toDouble() ??
        (json['unitPrice'] as num?)?.toDouble() ??
        (json['basePrice'] as num?)?.toDouble() ??
        (json['sellingPrice'] as num?)?.toDouble() ??
        0.0;

    double? origPrice = (json['originalPrice'] as num?)?.toDouble();
    double? discPct = (json['discountPercentage'] as num?)?.toDouble();

    bool isVegVal = true;
    if (json.containsKey('isVeg')) {
      isVegVal = json['isVeg'] as bool? ?? true;
    } else if (json.containsKey('veg')) {
      isVegVal = json['veg'] as bool? ?? true;
    } else if (json.containsKey('foodType')) {
      isVegVal = json['foodType']?.toString().toUpperCase() == 'VEG';
    } else if (json.containsKey('type')) {
      isVegVal = json['type']?.toString().toUpperCase() == 'VEG';
    }

    String? badge;
    if (discPct != null && discPct > 0) {
      badge = '${discPct.toStringAsFixed(0)}% OFF';
    } else if (json['discount'] != null) {
      badge = '${json['discount']}';
    }

    final List<DishVariantModel> variantList = [];
    if (json['variants'] is List) {
      for (final v in json['variants'] as List) {
        if (v is Map<String, dynamic>) {
          variantList.add(DishVariantModel.fromJson(v));
        } else if (v is Map) {
          variantList.add(DishVariantModel.fromJson(Map<String, dynamic>.from(v)));
        }
      }
    }

    final List<DishAddonModel> addonList = [];
    if (json['addons'] is List) {
      for (final a in json['addons'] as List) {
        if (a is Map<String, dynamic>) {
          addonList.add(DishAddonModel.fromJson(a));
        } else if (a is Map) {
          addonList.add(DishAddonModel.fromJson(Map<String, dynamic>.from(a)));
        }
      }
    }

    return DishModel(
      id: json['id']?.toString() ?? json['dishId']?.toString() ?? '',
      name: json['name']?.toString() ?? json['dishName']?.toString() ?? '',
      price: priceVal,
      originalPrice: origPrice,
      discountPercentage: discPct,
      isVeg: isVegVal,
      description: json['description']?.toString(),
      imageUrl: _parseImageUrl(json['imageUrl'] ?? json['image'] ?? json['photo'] ?? json['picture']),
      categoryName: json['categoryName']?.toString() ?? json['category']?.toString(),
      categoryId: json['categoryId']?.toString(),
      restaurantId: json['restaurantId']?.toString(),
      restaurantName: json['restaurantName']?.toString(),
      discountBadge: badge,
      available: json['available'] as bool? ?? true,
      ordersCount: (json['ordersCount'] as num?)?.toInt(),
      reason: json['reason']?.toString(),
      rating: (json['rating'] as num?)?.toDouble() ?? (json['restaurantRating'] as num?)?.toDouble(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? (json['distance'] as num?)?.toDouble(),
      variants: variantList,
      addons: addonList,
    );
  }
}
