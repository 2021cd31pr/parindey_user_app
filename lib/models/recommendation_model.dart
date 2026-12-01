import 'dish_model.dart';

class HomeRecommendationResponse {
  final String? mealSlot;
  final String? greeting;
  final bool personalized;
  final bool serviceAvailable;
  final bool comingSoon;
  final String? statusMessage;
  final List<DishModel> orderAgain;
  final List<DishModel> recommendedForYou;
  final List<DishModel> trendingNearYou;
  final List<DishModel> greatDeals;

  HomeRecommendationResponse({
    this.mealSlot,
    this.greeting,
    this.personalized = false,
    this.serviceAvailable = true,
    this.comingSoon = false,
    this.statusMessage,
    this.orderAgain = const [],
    this.recommendedForYou = const [],
    this.trendingNearYou = const [],
    this.greatDeals = const [],
  });

  bool get isEmpty =>
      orderAgain.isEmpty &&
      recommendedForYou.isEmpty &&
      trendingNearYou.isEmpty &&
      greatDeals.isEmpty;

  factory HomeRecommendationResponse.fromJson(Map<String, dynamic> json) {
    List<DishModel> parseList(dynamic listJson) {
      if (listJson is List) {
        return listJson.map((e) => DishModel.fromJson(e as Map<String, dynamic>)).toList();
      }
      return [];
    }

    return HomeRecommendationResponse(
      mealSlot: json['mealSlot']?.toString(),
      greeting: json['greeting']?.toString(),
      personalized: json['personalized'] == true,
      serviceAvailable: json['serviceAvailable'] as bool? ?? true,
      comingSoon: json['comingSoon'] == true,
      statusMessage: json['statusMessage']?.toString(),
      orderAgain: parseList(json['orderAgain'] ?? json['reorder']),
      recommendedForYou: parseList(json['recommendedForYou'] ?? json['recommended']),
      trendingNearYou: parseList(json['trendingNearYou'] ?? json['trending']),
      greatDeals: parseList(json['greatDeals'] ?? json['deals']),
    );
  }
}
