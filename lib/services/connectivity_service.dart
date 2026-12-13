import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ConnectivityState {
  final bool isOnline;
  final bool isChecking;
  final bool justReconnected;
  final DateTime? lastCheckedAt;

  const ConnectivityState({
    this.isOnline = true,
    this.isChecking = false,
    this.justReconnected = false,
    this.lastCheckedAt,
  });

  ConnectivityState copyWith({
    bool? isOnline,
    bool? isChecking,
    bool? justReconnected,
    DateTime? lastCheckedAt,
  }) {
    return ConnectivityState(
      isOnline: isOnline ?? this.isOnline,
      isChecking: isChecking ?? this.isChecking,
      justReconnected: justReconnected ?? this.justReconnected,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    );
  }
}

class ConnectivityNotifier extends StateNotifier<ConnectivityState> {
  ConnectivityNotifier(ConnectivityState initial) : super(initial);

  void syncState(ConnectivityState next) {
    if (mounted) {
      state = next;
    }
  }
}

class ConnectivityService {
  ConnectivityService._internal();

  static final ConnectivityService instance = ConnectivityService._internal();

  static const Duration _onlinePollInterval = Duration(seconds: 12);
  static const Duration _offlinePollInterval = Duration(seconds: 4);
  static const String _backendHost = 'parindey-production.up.railway.app';

  final StreamController<void> _reconnectedController =
      StreamController<void>.broadcast();

  Stream<void> get onReconnectedStream => _reconnectedController.stream;

  ConnectivityState _state = const ConnectivityState();
  ConnectivityNotifier? _notifier;
  Timer? _pollTimer;
  Timer? _reconnectedBannerTimer;
  Future<bool>? _inFlightCheck;
  bool _monitoringStarted = false;
  bool _appInForeground = true;

  ConnectivityState get currentState => _state;
  bool get isOnline => _state.isOnline;

  ConnectivityNotifier createNotifier() {
    final notifier = ConnectivityNotifier(_state);
    _notifier = notifier;
    return notifier;
  }

  void _emit(ConnectivityState next) {
    _state = next;
    _notifier?.syncState(next);
  }

  void startMonitoring() {
    if (_monitoringStarted) return;
    _monitoringStarted = true;
    unawaited(checkConnection());
    _schedulePollTimer();
  }

  void setAppInForeground(bool inForeground) {
    _appInForeground = inForeground;
    if (inForeground) {
      _schedulePollTimer();
      unawaited(checkConnection());
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  void _schedulePollTimer() {
    _pollTimer?.cancel();
    if (!_appInForeground) return;
    final interval =
        _state.isOnline ? _onlinePollInterval : _offlinePollInterval;
    _pollTimer = Timer.periodic(interval, (_) {
      if (_appInForeground) {
        unawaited(checkConnection());
      }
    });
  }

  Future<bool> checkConnection({bool userTriggered = false}) {
    if (_inFlightCheck != null) {
      return _inFlightCheck!;
    }

    if (userTriggered || !_state.isOnline) {
      _emit(_state.copyWith(isChecking: true));
    }

    final future = _performCheck();
    _inFlightCheck = future;
    future.whenComplete(() {
      if (identical(_inFlightCheck, future)) {
        _inFlightCheck = null;
      }
    });
    return future;
  }

  Future<bool> _performCheck() async {
    final online = await _probeInternet();
    if (online) {
      reportOnline();
    } else {
      reportOffline();
    }
    return online;
  }

  Future<bool> _probeInternet() async {
    if (kIsWeb) return true;

    // 1. Fast TCP reachability checks against public DNS resolvers (defeats stale OS DNS cache)
    final dnsSocketResults = await Future.wait([
      _trySocketConnect('8.8.8.8', 53, const Duration(milliseconds: 1600)),
      _trySocketConnect('1.1.1.1', 53, const Duration(milliseconds: 1600)),
    ]);
    if (dnsSocketResults.any((ok) => ok)) {
      return true;
    }

    // 2. Fallback for restricted networks blocking port 53: resolve & TCP connect to backend HTTPS port
    try {
      final resolved = await InternetAddress.lookup(_backendHost)
          .timeout(const Duration(seconds: 2));
      if (resolved.isNotEmpty) {
        final ok = await _trySocketConnect(
          resolved.first.address,
          443,
          const Duration(milliseconds: 1800),
        );
        if (ok) return true;
      }
    } catch (_) {}

    return false;
  }

  Future<bool> _trySocketConnect(
      String host, int port, Duration timeout) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      socket.destroy();
      return true;
    } catch (_) {
      try {
        socket?.destroy();
      } catch (_) {}
      return false;
    }
  }

  void reportOffline() {
    final wasOnline = _state.isOnline;
    _reconnectedBannerTimer?.cancel();
    _reconnectedBannerTimer = null;

    _emit(
      _state.copyWith(
        isOnline: false,
        isChecking: false,
        justReconnected: false,
        lastCheckedAt: DateTime.now(),
      ),
    );

    if (wasOnline) {
      _schedulePollTimer();
    }
  }

  void reportOnline() {
    final wasOffline = !_state.isOnline;
    if (!wasOffline && !_state.isChecking) {
      _state = _state.copyWith(lastCheckedAt: DateTime.now());
      return;
    }

    if (wasOffline) {
      _reconnectedBannerTimer?.cancel();
      _emit(
        _state.copyWith(
          isOnline: true,
          isChecking: false,
          justReconnected: true,
          lastCheckedAt: DateTime.now(),
        ),
      );
      _schedulePollTimer();
      _reconnectedController.add(null);

      _reconnectedBannerTimer = Timer(const Duration(milliseconds: 2600), () {
        _emit(_state.copyWith(justReconnected: false));
      });
    } else {
      _emit(
        _state.copyWith(
          isOnline: true,
          isChecking: false,
          lastCheckedAt: DateTime.now(),
        ),
      );
    }
  }
}

final connectivityProvider =
    StateNotifierProvider<ConnectivityNotifier, ConnectivityState>((ref) {
  return ConnectivityService.instance.createNotifier();
});
