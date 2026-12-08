import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../screens/order_tracking_screen.dart';
import 'user_api_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  final FlutterLocalNotificationsPlugin localNotifications = FlutterLocalNotificationsPlugin();
  const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
  const InitializationSettings initSettings = InitializationSettings(android: androidSettings);

  await localNotifications.initialize(initSettings);

  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'orders_channel',
    'Order Updates',
    description: 'Live status updates for your food orders',
    importance: Importance.max,
    playSound: true,
  );

  await localNotifications
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);

  String title = message.notification?.title ?? message.data['title'] ?? 'Parindey Order Update';
  String body = message.notification?.body ?? message.data['body'] ?? message.data['message'] ?? 'Your order status has been updated';
  final orderId = message.data['orderId']?.toString();
  final status = message.data['status']?.toString().toUpperCase() ?? '';

  int progress = 0;
  bool isOngoing = false;
  if (status.isNotEmpty) {
    if (status == 'PLACED') progress = 1;
    else if (status == 'ACCEPTED') progress = 2;
    else if (status == 'PREPARING') progress = 3;
    else if (status == 'READY') progress = 4;
    else if (status == 'OUT_FOR_DELIVERY') progress = 5;
    else if (status == 'DELIVERED') progress = 6;

    if (progress > 0 && progress < 6) {
      isOngoing = true; // Pin notification while order is active
    }
  }

  await localNotifications.show(
    message.hashCode,
    title,
    body,
    NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        importance: Importance.max,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
        largeIcon: const DrawableResourceAndroidBitmap('@mipmap/launcher_icon'),
        showProgress: progress > 0,
        maxProgress: 6,
        progress: progress,
        indeterminate: false,
        ongoing: isOngoing,
        autoCancel: !isOngoing,
        color: const Color(0xFF60b246),
        colorized: true,
      ),
    ),
    payload: orderId,
  );
}

class FcmService {
  static final FcmService _instance = FcmService._internal();
  factory FcmService() => _instance;
  FcmService._internal();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

  Future<void> initialize(BuildContext context, {UserApiService? apiService}) async {
    // 1. Request Notification Permissions
    try {
      await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
    } catch (e) {
      if (kDebugMode) print('FCM requestPermission error: $e');
    }

    // 2. Setup Android Notification Channel
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'orders_channel',
      'Order Updates',
      description: 'Live status updates for your food orders',
      importance: Importance.max,
      playSound: true,
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    // 3. Initialize Local Notifications Settings
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const InitializationSettings initSettings = InitializationSettings(android: androidSettings);

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty && context.mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => OrderTrackingScreen(orderId: payload)),
          );
        }
      },
    );

    // 4. Token Registration & Refresh
    try {
      final token = await _messaging.getToken();
      if (token != null && apiService != null) {
        await apiService.registerFcmToken(token);
      }
    } catch (e) {
      if (kDebugMode) print('FCM getToken error: $e');
    }

    _messaging.onTokenRefresh.listen((newToken) {
      if (apiService != null) {
        apiService.registerFcmToken(newToken);
      }
    });

    // 5. Foreground Message Listener
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      RemoteNotification? notification = message.notification;
      AndroidNotification? android = message.notification?.android;
      final orderId = message.data['orderId']?.toString();
      final status = message.data['status']?.toString().toUpperCase() ?? '';

      if (notification != null) {
        int progress = 0;
        bool isOngoing = false;
        if (status.isNotEmpty) {
          if (status == 'PLACED') progress = 1;
          else if (status == 'ACCEPTED') progress = 2;
          else if (status == 'PREPARING') progress = 3;
          else if (status == 'READY') progress = 4;
          else if (status == 'OUT_FOR_DELIVERY') progress = 5;
          else if (status == 'DELIVERED') progress = 6;

          if (progress > 0 && progress < 6) {
            isOngoing = true; // Pin notification while order is active
          }
        }

        _localNotifications.show(
          notification.hashCode,
          notification.title,
          notification.body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              channel.id,
              channel.name,
              channelDescription: channel.description,
              importance: Importance.max,
              priority: Priority.high,
              icon: android?.smallIcon ?? '@mipmap/ic_launcher',
              largeIcon: const DrawableResourceAndroidBitmap('@mipmap/launcher_icon'),
              showProgress: progress > 0,
              maxProgress: 6,
              progress: progress,
              indeterminate: false,
              ongoing: isOngoing,
              autoCancel: !isOngoing,
              color: const Color(0xFF60b246),
              colorized: true,
            ),
          ),
          payload: orderId,
        );
      }

      // Show top SnackBar Banner if foreground
      if (context.mounted && notification != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${notification.title}: ${notification.body}'),
            backgroundColor: const Color(0xFF60b246),
            duration: const Duration(seconds: 4),
            action: orderId != null && orderId.isNotEmpty
                ? SnackBarAction(
                    label: 'TRACK',
                    textColor: Colors.white,
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => OrderTrackingScreen(orderId: orderId)),
                      );
                    },
                  )
                : null,
          ),
        );
      }
    });

    // 6. Tap Notification When App is in Background
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      final orderId = message.data['orderId']?.toString();
      if (orderId != null && orderId.isNotEmpty && context.mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => OrderTrackingScreen(orderId: orderId)),
        );
      }
    });

    // 7. Tap Notification When App Was Terminated
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      final orderId = initialMessage.data['orderId']?.toString();
      if (orderId != null && orderId.isNotEmpty && context.mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => OrderTrackingScreen(orderId: orderId)),
        );
      }
    }
  }

  Future<void> unregisterToken(UserApiService apiService) async {
    try {
      final token = await _messaging.getToken();
      if (token != null) {
        await apiService.deleteFcmToken(token);
      }
    } catch (_) {}
  }
}
