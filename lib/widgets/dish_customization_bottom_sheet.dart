import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/dish_model.dart';
import '../providers/app_providers.dart';
import '../theme/app_colors.dart';

class DishCustomizationBottomSheet extends ConsumerStatefulWidget {
  final DishModel dish;
  final String restaurantId;
  final String restaurantName;

  const DishCustomizationBottomSheet({
    super.key,
    required this.dish,
    required this.restaurantId,
    required this.restaurantName,
  });

  static Future<void> show(
    BuildContext context,
    DishModel dish, {
    required String restaurantId,
    required String restaurantName,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DishCustomizationBottomSheet(
        dish: dish,
        restaurantId: restaurantId,
        restaurantName: restaurantName,
      ),
    );
  }

  @override
  ConsumerState<DishCustomizationBottomSheet> createState() => _DishCustomizationBottomSheetState();
}

class _DishCustomizationBottomSheetState extends ConsumerState<DishCustomizationBottomSheet> {
  DishVariantModel? _selectedVariant;
  final Set<DishAddonModel> _selectedAddons = {};
  int _quantity = 1;

  @override
  void initState() {
    super.initState();
    // Auto-select first available variant if variants exist
    if (widget.dish.variants.isNotEmpty) {
      final availableVars = widget.dish.variants.where((v) => v.available).toList();
      if (availableVars.isNotEmpty) {
        _selectedVariant = availableVars.first;
      } else {
        _selectedVariant = widget.dish.variants.first;
      }
    }
  }

  double get _basePrice => _selectedVariant?.effectivePrice ?? widget.dish.price;
  double get _addonsTotalPrice => _selectedAddons.fold<double>(0.0, (sum, a) => sum + a.effectivePrice);
  double get _unitPrice => _basePrice + _addonsTotalPrice;
  double get _totalPrice => _unitPrice * _quantity;

  void _onAddToCart() {
    if (!widget.dish.available) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This item is currently out of stock'),
          backgroundColor: Colors.redAccent,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final selectedAddonsList = _selectedAddons.toList();

    final result = ref.read(cartProvider.notifier).addItem(
          widget.dish,
          widget.restaurantId,
          widget.restaurantName,
          selectedVariant: _selectedVariant,
          selectedAddons: selectedAddonsList,
          quantity: _quantity,
        );

    if (result == AddItemResult.restaurantConflict) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace cart items?'),
          content: Text('Your cart contains items from another restaurant. Do you want to discard them and add items from ${widget.restaurantName}?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('CANCEL'),
            ),
            TextButton(
              onPressed: () {
                ref.read(cartProvider.notifier).addItem(
                      widget.dish,
                      widget.restaurantId,
                      widget.restaurantName,
                      selectedVariant: _selectedVariant,
                      selectedAddons: selectedAddonsList,
                      quantity: _quantity,
                      forceClear: true,
                    );
                Navigator.pop(ctx); // Close dialog
                Navigator.pop(context); // Close customization sheet
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Added customized ${widget.dish.name} to cart!'),
                    backgroundColor: const Color(0xFF60b246),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
              child: const Text('REPLACE', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      return;
    }

    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added customized ${widget.dish.name} to cart!'),
        backgroundColor: const Color(0xFF60b246),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = AppColors.royalNavy;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              _buildVegSquare(widget.dish.isVeg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Customize ${widget.dish.name}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
                  // 1. Variants Selection (Single Choice Radio)
                  if (widget.dish.variants.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Select Quantity / Portion *',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black87),
                      ),
                    ),
                    ...widget.dish.variants.map((variant) {
                      final isSelected = _selectedVariant?.id == variant.id;
                      final isAvailable = variant.available;

                      return InkWell(
                        onTap: isAvailable ? () => setState(() => _selectedVariant = variant) : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Radio<String>(
                                value: variant.id,
                                groupValue: _selectedVariant?.id,
                                activeColor: primaryColor,
                                onChanged: isAvailable ? (_) => setState(() => _selectedVariant = variant) : null,
                              ),
                              Expanded(
                                child: Text(
                                  variant.name,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                    color: isAvailable ? Colors.black87 : Colors.grey,
                                  ),
                                ),
                              ),
                              Text(
                                '₹${variant.effectivePrice.toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: isAvailable ? Colors.black87 : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (widget.dish.addons.isNotEmpty) const Divider(height: 24),
                  ],

                  // 2. Add-ons Selection (Multi Choice Checkbox)
                  if (widget.dish.addons.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Add-ons (Optional)',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black87),
                      ),
                    ),
                    ...widget.dish.addons.map((addon) {
                      final isSelected = _selectedAddons.contains(addon);
                      final isAvailable = addon.available;

                      return InkWell(
                        onTap: isAvailable
                            ? () {
                                setState(() {
                                  if (isSelected) {
                                    _selectedAddons.remove(addon);
                                  } else {
                                    _selectedAddons.add(addon);
                                  }
                                });
                              }
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Checkbox(
                                value: isSelected,
                                activeColor: primaryColor,
                                onChanged: isAvailable
                                    ? (_) {
                                        setState(() {
                                          if (isSelected) {
                                            _selectedAddons.remove(addon);
                                          } else {
                                            _selectedAddons.add(addon);
                                          }
                                        });
                                      }
                                    : null,
                              ),
                              _buildVegSquare(addon.isVeg),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  addon.name,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                    color: isAvailable ? Colors.black87 : Colors.grey,
                                  ),
                                ),
                              ),
                              Text(
                                '+₹${addon.effectivePrice.toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: isAvailable ? const Color(0xFF60b246) : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),

          const Divider(),
          const SizedBox(height: 8),

          // Bottom Bar: Quantity Selector + Add Button
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey[300]!),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove, color: Colors.green, size: 18),
                      onPressed: _quantity > 1 ? () => setState(() => _quantity--) : null,
                    ),
                    Text('$_quantity', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    IconButton(
                      icon: const Icon(Icons.add, color: Colors.green, size: 18),
                      onPressed: () => setState(() => _quantity++),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: widget.dish.available ? const Color(0xFF60b246) : Colors.grey[400],
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _onAddToCart,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(widget.dish.available ? 'ADD ITEM' : 'OUT OF STOCK', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                        Text('₹${_totalPrice.toStringAsFixed(0)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVegSquare(bool isVeg) {
    final Color c = isVeg ? const Color(0xFF2E7D32) : const Color(0xFFC62828);
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        border: Border.all(color: c, width: 1.5),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Center(
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
      ),
    );
  }
}
