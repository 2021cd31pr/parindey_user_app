import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/order_model.dart';
import '../providers/app_providers.dart';
import '../services/user_api_service.dart';
import '../theme/app_colors.dart';

class RateOrderBottomSheet extends ConsumerStatefulWidget {
  final OrderResponse order;
  final Function(OrderResponse updatedOrder)? onRatingSubmitted;

  const RateOrderBottomSheet({
    super.key,
    required this.order,
    this.onRatingSubmitted,
  });

  static Future<void> show(
    BuildContext context,
    OrderResponse order, {
    Function(OrderResponse updatedOrder)? onRatingSubmitted,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => RateOrderBottomSheet(
        order: order,
        onRatingSubmitted: onRatingSubmitted,
      ),
    );
  }

  @override
  ConsumerState<RateOrderBottomSheet> createState() => _RateOrderBottomSheetState();
}

class _RateOrderBottomSheetState extends ConsumerState<RateOrderBottomSheet> {
  int _restaurantRating = 5;
  int _deliveryPartnerRating = 5;
  final Map<String, int> _dishRatings = {};
  final TextEditingController _commentController = TextEditingController();
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // Default 5 stars for all items
    for (final item in widget.order.parsedItems) {
      final key = item.dishId ?? item.id;
      if (key.isNotEmpty) {
        _dishRatings[key] = 5;
      }
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submitRating() async {
    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final api = ref.read(userApiServiceProvider);
      final List<Map<String, dynamic>> dishRatingsList = [];

      _dishRatings.forEach((dishId, rating) {
        dishRatingsList.add({
          'dishId': dishId,
          'rating': rating,
        });
      });

      await api.rateOrder(
        orderId: widget.order.id,
        deliveryPartnerRating: _deliveryPartnerRating,
        restaurantRating: _restaurantRating,
        comment: _commentController.text.trim(),
        dishRatings: dishRatingsList,
      );

      final updatedOrder = widget.order.copyWith(
        rated: true,
        restaurantRating: _restaurantRating,
        deliveryPartnerRating: _deliveryPartnerRating,
        ratingComment: _commentController.text.trim(),
      );

      if (widget.onRatingSubmitted != null) {
        widget.onRatingSubmitted!(updatedOrder);
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thanks for rating your order!'),
            backgroundColor: AppColors.successGreen,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } on UserApiException catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          if (e.statusCode == 409) {
            _errorMessage = 'This order has already been rated.';
          } else if (e.statusCode == 403) {
            _errorMessage = 'You can only rate your own delivered orders.';
          } else {
            _errorMessage = e.message;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = 'Failed to submit rating. Tap to retry.';
        });
      }
    }
  }

  Widget _buildStarSelector({
    required int currentRating,
    required Function(int rating) onRatingChanged,
    double starSize = 22,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(5, (index) {
          final starValue = index + 1;
          final isFilled = starValue <= currentRating;
          return InkWell(
            onTap: () => onRatingChanged(starValue),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.0, vertical: 2.0),
              child: Icon(
                isFilled ? Icons.star_rounded : Icons.star_outline_rounded,
                color: isFilled ? AppColors.warmGold : Colors.grey[300],
                size: starSize,
              ),
            ),
          );
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final parsedItems = order.parsedItems;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        top: 20,
        left: 20,
        right: 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Rate Your Order ⭐', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.midnightSlate)),
                    Text(
                      order.restaurantName ?? 'Restaurant Partner',
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const Divider(),

          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.red[50],
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red[200]!),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline, color: Colors.red, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 1. Restaurant / Food Rating
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.lightBlueTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Food & Restaurant',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.midnightSlate),
                              ),
                              Text(
                                _getRatingLabel(_restaurantRating),
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.royalNavy),
                              ),
                            ],
                          ),
                        ),
                        _buildStarSelector(
                          currentRating: _restaurantRating,
                          starSize: 22,
                          onRatingChanged: (r) => setState(() => _restaurantRating = r),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 8),

                  // 2. Rider Rating
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.lightAmberTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Rider (${order.deliveryPartnerName ?? "Partner"})',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.midnightSlate),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                _getRatingLabel(_deliveryPartnerRating),
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.warmGold),
                              ),
                            ],
                          ),
                        ),
                        _buildStarSelector(
                          currentRating: _deliveryPartnerRating,
                          starSize: 22,
                          onRatingChanged: (r) => setState(() => _deliveryPartnerRating = r),
                        ),
                      ],
                    ),
                  ),

                  // 3. Individual Dish Ratings
                  if (parsedItems.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text('Rate Dishes', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.midnightSlate)),
                    const SizedBox(height: 8),
                    ...parsedItems.map((item) {
                      final key = item.dishId ?? item.id;
                      final currentDishRating = _dishRatings[key] ?? 5;

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                item.dishName,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            _buildStarSelector(
                              currentRating: currentDishRating,
                              starSize: 22,
                              onRatingChanged: (r) => setState(() => _dishRatings[key] = r),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],

                  const SizedBox(height: 16),

                  // 4. Optional Comment Input
                  TextField(
                    controller: _commentController,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'Write a review or comment (optional)...',
                      hintStyle: const TextStyle(color: Colors.grey, fontSize: 13),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),

          // Submit Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.royalNavy,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _isSubmitting ? null : _submitRating,
              child: _isSubmitting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('SUBMIT RATING', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
            ),
          ),
        ],
      ),
    );
  }

  String _getRatingLabel(int rating) {
    switch (rating) {
      case 1:
        return 'Terrible 😞';
      case 2:
        return 'Poor 😕';
      case 3:
        return 'Average 😐';
      case 4:
        return 'Good 🙂';
      case 5:
      default:
        return 'Excellent! 😊';
    }
  }
}
