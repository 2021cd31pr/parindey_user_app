class CartItemModel {
  final String dishId;
  final String dishName;
  final int quantity;
  final double unitPrice;
  final bool isVeg;
  final String? imageUrl;
  final String restaurantId;
  final String? variantId;
  final String? variantName;
  final List<String> addonIds;
  final List<String> addonNames;
  final double addonsPrice;

  CartItemModel({
    required this.dishId,
    required this.dishName,
    required this.quantity,
    required this.unitPrice,
    this.isVeg = true,
    this.imageUrl,
    required this.restaurantId,
    this.variantId,
    this.variantName,
    this.addonIds = const [],
    this.addonNames = const [],
    this.addonsPrice = 0.0,
  });

  String get itemKey {
    final String sortedAddons = (List<String>.from(addonIds)..sort()).join('-');
    return '${dishId}_${variantId ?? ""}_$sortedAddons';
  }

  double get totalPrice => quantity * unitPrice;

  CartItemModel copyWith({int? quantity}) {
    return CartItemModel(
      dishId: dishId,
      dishName: dishName,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice,
      isVeg: isVeg,
      imageUrl: imageUrl,
      restaurantId: restaurantId,
      variantId: variantId,
      variantName: variantName,
      addonIds: addonIds,
      addonNames: addonNames,
      addonsPrice: addonsPrice,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'dishId': dishId,
      'dishName': dishName,
      'quantity': quantity,
      'unitPrice': unitPrice,
      'isVeg': isVeg,
      'imageUrl': imageUrl,
      'restaurantId': restaurantId,
      if (variantId != null) 'variantId': variantId,
      if (variantName != null) 'variantName': variantName,
      if (addonIds.isNotEmpty) 'addonIds': addonIds,
      if (addonNames.isNotEmpty) 'addonNames': addonNames,
      if (addonsPrice > 0) 'addonsPrice': addonsPrice,
    };
  }

  factory CartItemModel.fromJson(Map<String, dynamic> json) {
    List<String> aIds = [];
    if (json['addonIds'] is List) {
      aIds = (json['addonIds'] as List).map((e) => e.toString()).toList();
    }

    List<String> aNames = [];
    if (json['addonNames'] is List) {
      aNames = (json['addonNames'] as List).map((e) => e.toString()).toList();
    } else if (json['addonNames'] is String && json['addonNames'].toString().isNotEmpty) {
      aNames = (json['addonNames'] as String).split(', ').map((e) => e.trim()).toList();
    }

    return CartItemModel(
      dishId: json['dishId']?.toString() ?? '',
      dishName: json['dishName']?.toString() ?? 'Dish',
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      unitPrice: (json['unitPrice'] as num?)?.toDouble() ?? 0.0,
      isVeg: json['isVeg'] as bool? ?? true,
      imageUrl: json['imageUrl']?.toString(),
      restaurantId: json['restaurantId']?.toString() ?? '',
      variantId: json['variantId']?.toString(),
      variantName: json['variantName']?.toString(),
      addonIds: aIds,
      addonNames: aNames,
      addonsPrice: (json['addonsPrice'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toOrderItemJson() {
    return {
      'dishId': dishId,
      'dishName': dishName,
      'quantity': quantity,
      'unitPrice': unitPrice,
      if (variantId != null && variantId!.isNotEmpty) 'variantId': variantId,
      if (variantName != null && variantName!.isNotEmpty) 'variantName': variantName,
      if (addonIds.isNotEmpty) 'addonIds': addonIds,
      if (addonNames.isNotEmpty) 'addonNames': addonNames.join(', '),
      if (addonsPrice > 0) 'addonsPrice': addonsPrice,
    };
  }
}
