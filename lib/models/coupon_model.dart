class CouponModel {
  final String code;
  final double discountAmount;
  final double minOrderAmount;
  final bool unlocked;
  final double amountToAdd;
  final String title;
  final String description;

  CouponModel({
    required this.code,
    required this.discountAmount,
    required this.minOrderAmount,
    this.unlocked = false,
    this.amountToAdd = 0.0,
    required this.title,
    required this.description,
  });

  factory CouponModel.fromJson(Map<String, dynamic> json) {
    double discount = (json['discountAmount'] as num?)?.toDouble() ??
        (json['discount'] as num?)?.toDouble() ??
        0.0;
    double minOrder = (json['minOrderAmount'] as num?)?.toDouble() ??
        (json['minOrder'] as num?)?.toDouble() ??
        0.0;
    double toAdd = (json['amountToAdd'] as num?)?.toDouble() ??
        (json['amountNeeded'] as num?)?.toDouble() ??
        0.0;

    return CouponModel(
      code: json['code']?.toString() ?? json['couponCode']?.toString() ?? '',
      discountAmount: discount,
      minOrderAmount: minOrder,
      unlocked: json['unlocked'] == true || json['isUnlocked'] == true,
      amountToAdd: toAdd,
      title: json['title']?.toString() ?? '₹${discount.toStringAsFixed(0)} OFF',
      description: json['description']?.toString() ?? '',
    );
  }
}
