import 'dish_model.dart';

class HomeRecommendationResponse {
  final String? greeting;
  final List<DishModel> orderAgain;
  final List<DishModel> recommendedForYou;
  final List<DishModel> trendingNearYou;
  final List<DishModel> greatDeals;

  HomeRecommendationResponse({
    this.greeting,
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
      greeting: json['greeting']?.toString(),
      orderAgain: parseList(json['orderAgain'] ?? json['reorder']),
      recommendedForYou: parseList(json['recommendedForYou'] ?? json['recommended']),
      trendingNearYou: parseList(json['trendingNearYou'] ?? json['trending']),
      greatDeals: parseList(json['greatDeals'] ?? json['deals']),
    );
  }
}
