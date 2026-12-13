import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';
import '../services/connectivity_service.dart';

class ConnectivityGate extends ConsumerStatefulWidget {
  final Widget child;

  const ConnectivityGate({
    super.key,
    required this.child,
  });

  @override
  ConsumerState<ConnectivityGate> createState() => _ConnectivityGateState();
}

class _ConnectivityGateState extends ConsumerState<ConnectivityGate>
    with WidgetsBindingObserver {
  StreamSubscription<void>? _reconnectedSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ConnectivityService.instance.startMonitoring();

    _reconnectedSub =
        ConnectivityService.instance.onReconnectedStream.listen((_) {
      if (!mounted) return;
      // Refresh primary cached providers automatically when internet returns
      ref.invalidate(citiesProvider);
      ref.invalidate(restaurantsProvider);
      ref.invalidate(globalCategoriesProvider);
      ref.invalidate(customerOrdersProvider);
      ref.read(savedAddressesProvider.notifier).loadSavedAddresses();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reconnectedSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ConnectivityService.instance.setAppInForeground(true);
    } else if (state == AppLifecycleState.paused) {
      ConnectivityService.instance.setAppInForeground(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectivityProvider);

    return Column(
      children: [
        _TopConnectivityStrip(conn: conn),
        Expanded(
          child: Stack(
            children: [
              widget.child,
              if (!conn.isOnline) _NoInternetFullOverlay(conn: conn),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopConnectivityStrip extends StatelessWidget {
  final ConnectivityState conn;

  const _TopConnectivityStrip({required this.conn});

  @override
  Widget build(BuildContext context) {
    final bool visible = conn.isOnline && conn.justReconnected;

    return Material(
      color: Colors.transparent,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        child: visible
            ? Container(
                width: double.infinity,
                color: const Color(0xFF16A34A),
                child: const SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.wifi_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Back online • Refreshing data',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : const SizedBox(width: double.infinity, height: 0),
      ),
    );
  }
}

class _NoInternetFullOverlay extends StatefulWidget {
  final ConnectivityState conn;

  const _NoInternetFullOverlay({required this.conn});

  @override
  State<_NoInternetFullOverlay> createState() =>
      _NoInternetFullOverlayState();
}

class _NoInternetFullOverlayState extends State<_NoInternetFullOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFFfc8019);

    return Positioned.fill(
      child: Material(
        color: Colors.white,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 132,
                    height: 132,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedBuilder(
                          animation: _pulseController,
                          builder: (context, _) {
                            final t = _pulseController.value;
                            return Transform.scale(
                              scale: 0.8 + (t * 0.55),
                              child: Container(
                                width: 112,
                                height: 112,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: primaryColor.withValues(
                                    alpha: ((1.0 - t) * 0.18).clamp(0.0, 0.2),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: primaryColor.withValues(alpha: 0.25),
                              width: 1.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.wifi_off_rounded,
                            size: 42,
                            color: primaryColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'No Internet Connection',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1F2937),
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Please check your Wi-Fi or mobile data and tap Refresh.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: widget.conn.isChecking
                          ? null
                          : () => ConnectivityService.instance
                              .checkConnection(userTriggered: true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        disabledBackgroundColor:
                            primaryColor.withValues(alpha: 0.65),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: widget.conn.isChecking
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 20),
                      label: Text(
                        widget.conn.isChecking ? 'CHECKING...' : 'REFRESH',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
