import 'coupon_model.dart';

class PricingQuoteResponse {
  final double foodSubtotal;
  final double packagingCharge;
  final double baseDeliveryFee;
  final double longDistanceFee;
  final double deliveryFee;
  final double platformFee;
  final double gstAmount;
  final double gstRatePercent;
  final double couponDiscount;
  final String? appliedCouponCode;
  final double grandTotal;
  final double distanceKm;
  final bool serviceable;
  final double maxDeliveryRadiusKm;
  final String? serviceabilityMessage;
  final String? couponUpsellMessage;
  final String? nextCouponCode;
  final double nextCouponMinOrder;
  final double nextCouponDiscount;
  final double amountNeededForNextCoupon;
  final String? freeDeliveryMessage;
  final double amountNeededForFreeDelivery;
  final List<CouponModel> availableCoupons;
  final double commissionGapPercent;

  PricingQuoteResponse({
    this.foodSubtotal = 0.0,
    this.packagingCharge = 0.0,
    this.baseDeliveryFee = 0.0,
    this.longDistanceFee = 0.0,
    this.deliveryFee = 0.0,
    this.platformFee = 8.0,
    this.gstAmount = 0.0,
    this.gstRatePercent = 5.0,
    this.couponDiscount = 0.0,
    this.appliedCouponCode,
    this.grandTotal = 0.0,
    this.distanceKm = 0.0,
    this.serviceable = true,
    this.maxDeliveryRadiusKm = 8.0,
    this.serviceabilityMessage,
    this.couponUpsellMessage,
    this.nextCouponCode,
    this.nextCouponMinOrder = 0.0,
    this.nextCouponDiscount = 0.0,
    this.amountNeededForNextCoupon = 0.0,
    this.freeDeliveryMessage,
    this.amountNeededForFreeDelivery = 0.0,
    this.availableCoupons = const [],
    this.commissionGapPercent = 15.0,
  });

  factory PricingQuoteResponse.fromJson(Map<String, dynamic> json) {
    double subtotal = (json['foodSubtotal'] as num?)?.toDouble() ?? (json['subtotal'] as num?)?.toDouble() ?? 0.0;
    double pkg = (json['packagingCharge'] as num?)?.toDouble() ?? 0.0;
    double baseDel = (json['baseDeliveryFee'] as num?)?.toDouble() ?? 0.0;
    double longDel = (json['longDistanceFee'] as num?)?.toDouble() ?? 0.0;
    double totalDel = (json['totalDeliveryFee'] as num?)?.toDouble() ?? (json['deliveryFee'] as num?)?.toDouble() ?? (baseDel + longDel);
    double plat = (json['platformFee'] as num?)?.toDouble() ?? 8.0;
    double gst = (json['gstAmount'] as num?)?.toDouble() ?? (json['gst'] as num?)?.toDouble() ?? 0.0;
    double gstRate = (json['gstRatePercent'] as num?)?.toDouble() ?? 5.0;
    double cDiscount = (json['couponDiscount'] as num?)?.toDouble() ?? (json['discount'] as num?)?.toDouble() ?? 0.0;
    double total = (json['grandTotal'] as num?)?.toDouble() ?? (json['totalAmount'] as num?)?.toDouble() ?? 0.0;

    List<CouponModel> coupons = [];
    if (json['availableCoupons'] is List) {
      coupons = (json['availableCoupons'] as List).map((e) => CouponModel.fromJson(e as Map<String, dynamic>)).toList();
    }

    return PricingQuoteResponse(
      foodSubtotal: subtotal,
      packagingCharge: pkg,
      baseDeliveryFee: baseDel,
      longDistanceFee: longDel,
      deliveryFee: totalDel,
      platformFee: plat,
      gstAmount: gst,
      gstRatePercent: gstRate,
      couponDiscount: cDiscount,
      appliedCouponCode: json['appliedCouponCode']?.toString() ?? json['couponCode']?.toString(),
      grandTotal: total,
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? (json['distance'] as num?)?.toDouble() ?? 0.0,
      serviceable: json['serviceable'] as bool? ?? true,
      maxDeliveryRadiusKm: (json['maxDeliveryRadiusKm'] as num?)?.toDouble() ?? 8.0,
      serviceabilityMessage: json['serviceabilityMessage']?.toString(),
      couponUpsellMessage: json['couponUpsellMessage']?.toString(),
      nextCouponCode: json['nextCouponCode']?.toString(),
      nextCouponMinOrder: (json['nextCouponMinOrder'] as num?)?.toDouble() ?? 0.0,
      nextCouponDiscount: (json['nextCouponDiscount'] as num?)?.toDouble() ?? 0.0,
      amountNeededForNextCoupon: (json['amountNeededForNextCoupon'] as num?)?.toDouble() ?? 0.0,
      freeDeliveryMessage: json['freeDeliveryMessage']?.toString(),
      amountNeededForFreeDelivery: (json['amountNeededForFreeDelivery'] as num?)?.toDouble() ?? 0.0,
      availableCoupons: coupons,
      commissionGapPercent: (json['commissionGapPercent'] as num?)?.toDouble() ?? 15.0,
    );
  }
}
