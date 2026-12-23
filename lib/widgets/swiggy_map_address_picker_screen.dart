import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../models/saved_address_model.dart';
import '../providers/app_providers.dart';
import '../theme/app_colors.dart';

class SwiggyMapAddressPickerScreen extends ConsumerStatefulWidget {
  const SwiggyMapAddressPickerScreen({super.key});

  static Future<SavedAddressModel?> show(BuildContext context) {
    return Navigator.push<SavedAddressModel>(
      context,
      MaterialPageRoute(builder: (_) => const SwiggyMapAddressPickerScreen()),
    );
  }

  @override
  ConsumerState<SwiggyMapAddressPickerScreen> createState() => _SwiggyMapAddressPickerScreenState();
}

class _SwiggyMapAddressPickerScreenState extends ConsumerState<SwiggyMapAddressPickerScreen> {
  final MapController _mapController = MapController();
  LatLng _centerLatLng = const LatLng(22.7196, 75.8577); // Default Indore center
  String _fullAddress = 'Fetching address...';
  bool _isLoadingAddress = false;
  bool _isSaving = false;

  final TextEditingController _searchController = TextEditingController();
  List<dynamic> _searchResults = [];
  bool _isSearching = false;
  Timer? _debounceTimer;

  // Form Controllers
  String _selectedLabel = 'HOME';
  final TextEditingController _houseNoController = TextEditingController();
  final TextEditingController _landmarkController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _getCurrentGpsLocation();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _houseNoController.dispose();
    _landmarkController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  Future<void> _getCurrentGpsLocation() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return;
      }

      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      final latLng = LatLng(pos.latitude, pos.longitude);
      setState(() => _centerLatLng = latLng);
      _mapController.move(latLng, 16.0);
      _reverseGeocode(latLng);
    } catch (_) {}
  }

  Future<void> _reverseGeocode(LatLng latLng) async {
    setState(() => _isLoadingAddress = true);
    try {
      final url = Uri.parse('https://nominatim.openstreetmap.org/reverse?lat=${latLng.latitude}&lon=${latLng.longitude}&format=json');
      final response = await http.get(url, headers: {'User-Agent': 'ParindeyUserApp/1.0'});
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final displayName = data['display_name']?.toString() ?? 'Selected Location';
        if (mounted) {
          setState(() {
            _fullAddress = displayName;
            _isLoadingAddress = false;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _fullAddress = 'Lat: ${latLng.latitude.toStringAsFixed(4)}, Lng: ${latLng.longitude.toStringAsFixed(4)}';
          _isLoadingAddress = false;
        });
      }
    }
  }

  Future<void> _searchPlaces(String query) async {
    if (query.trim().length < 3) {
      setState(() => _searchResults = []);
      return;
    }

    setState(() => _isSearching = true);
    try {
      final url = Uri.parse('https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=5&countrycodes=in');
      final response = await http.get(url, headers: {'User-Agent': 'ParindeyUserApp/1.0'});
      if (response.statusCode == 200) {
        final List data = json.decode(response.body);
        if (mounted) {
          setState(() {
            _searchResults = data;
            _isSearching = false;
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _showAddressFormBottomSheet() {
    final authState = ref.read(authProvider);
    if (_nameController.text.isEmpty && authState.name != null) {
      _nameController.text = authState.name!;
    }
    if (_phoneController.text.isEmpty && authState.phone != null) {
      _phoneController.text = authState.phone!;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                top: 24,
                left: 20,
                right: 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Enter Address Details', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.grey[100], borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        children: [
                          const Icon(Icons.location_pin, color: Color(0xFFfc8019)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _fullAddress,
                              style: const TextStyle(fontSize: 12, color: Colors.black87),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('Save Address As', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.grey)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _buildLabelChip('HOME', Icons.home_outlined, setModalState),
                        const SizedBox(width: 8),
                        _buildLabelChip('WORK', Icons.work_outline, setModalState),
                        const SizedBox(width: 8),
                        _buildLabelChip('OTHER', Icons.location_on_outlined, setModalState),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _houseNoController,
                      decoration: InputDecoration(
                        labelText: 'House / Flat / Block No. *',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _landmarkController,
                      decoration: InputDecoration(
                        labelText: 'Landmark (Optional)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _nameController,
                      decoration: InputDecoration(
                        labelText: 'Receiver Name *',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Receiver Phone *',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFfc8019),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _isSaving ? null : () => _saveAndProceed(context),
                        child: _isSaving
                            ? const CircularProgressIndicator(color: Colors.white)
                            : const Text('SAVE & DELIVER HERE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildLabelChip(String label, IconData icon, StateSetter setModalState) {
    final isSelected = _selectedLabel == label;
    return ChoiceChip(
      selected: isSelected,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: isSelected ? Colors.white : Colors.black87),
          const SizedBox(width: 6),
          Text(label),
        ],
      ),
      selectedColor: const Color(0xFFfc8019),
      backgroundColor: Colors.grey[100],
      labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black87, fontWeight: FontWeight.bold),
      onSelected: (val) {
        setModalState(() => _selectedLabel = label);
      },
    );
  }

  Future<void> _saveAndProceed(BuildContext modalContext) async {
    final houseNo = _houseNoController.text.trim();
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();

    if (houseNo.isEmpty || name.isEmpty || phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill out house/flat no, receiver name, and phone'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final newAddress = SavedAddressModel(
        id: '',
        label: _selectedLabel,
        houseFlatNo: houseNo,
        landmark: _landmarkController.text.trim(),
        fullAddress: _fullAddress,
        latitude: _centerLatLng.latitude,
        longitude: _centerLatLng.longitude,
        receiverName: name,
        receiverPhone: phone,
        isDefault: true,
      );

      await ref.read(savedAddressesProvider.notifier).addAddress(newAddress);
      ref.read(selectedAddressProvider.notifier).selectAddress(newAddress);

      if (modalContext.mounted) Navigator.pop(modalContext);
      if (mounted) Navigator.pop(context, newAddress);
    } catch (e) {
      setState(() => _isSaving = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save address: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = AppColors.royalNavy;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Delivery Location', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: Stack(
        children: [
          // OpenStreetMap Widget
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _centerLatLng,
              initialZoom: 16.0,
              onPositionChanged: (position, hasGesture) {
                if (hasGesture && position.center != null) {
                  setState(() {
                    _centerLatLng = position.center!;
                  });
                  _debounceTimer?.cancel();
                  _debounceTimer = Timer(const Duration(milliseconds: 500), () {
                    _reverseGeocode(position.center!);
                  });
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png',
                subdomains: const ['a', 'b', 'c'],
                userAgentPackageName: 'com.parindey.userapp',
              ),
            ],
          ),

          // Center Fixed Pin Marker
          const Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 36),
              child: Icon(Icons.location_pin, color: primaryColor, size: 48),
            ),
          ),

          // Top Search Bar & Suggestions
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
                  ),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) {
                      _debounceTimer?.cancel();
                      _debounceTimer = Timer(const Duration(milliseconds: 400), () {
                        _searchPlaces(val);
                      });
                    },
                    decoration: InputDecoration(
                      hintText: 'Search area, street, or landmark...',
                      prefixIcon: const Icon(Icons.search, color: primaryColor),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchResults = []);
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                  ),
                ),
                if (_searchResults.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _searchResults.length,
                      itemBuilder: (context, index) {
                        final place = _searchResults[index];
                        final name = place['display_name']?.toString() ?? '';
                        final lat = double.tryParse(place['lat'].toString()) ?? 22.7196;
                        final lon = double.tryParse(place['lon'].toString()) ?? 75.8577;

                        return ListTile(
                          title: Text(name, style: const TextStyle(fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () {
                            final latLng = LatLng(lat, lon);
                            setState(() {
                              _centerLatLng = latLng;
                              _searchResults = [];
                              _searchController.text = name;
                            });
                            _mapController.move(latLng, 17.0);
                            _reverseGeocode(latLng);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // GPS Current Location Floating Button
          Positioned(
            bottom: 110,
            right: 16,
            child: FloatingActionButton(
              backgroundColor: Colors.white,
              foregroundColor: primaryColor,
              elevation: 4,
              onPressed: _getCurrentGpsLocation,
              child: const Icon(Icons.my_location),
            ),
          ),

          // Bottom Address Card & Confirm Button
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, -4))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('SELECT DELIVERY LOCATION', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryColor, letterSpacing: 1.0)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.location_pin, color: primaryColor, size: 24),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _fullAddress,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.black87),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _isLoadingAddress ? null : _showAddressFormBottomSheet,
                      child: const Text('CONFIRM & PROCEED', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
