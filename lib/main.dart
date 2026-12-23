import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/signup_profile_screen.dart';
import 'screens/splash_screen.dart';
import 'services/fcm_service.dart';
import 'widgets/no_internet_overlay.dart';

import 'theme/app_colors.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  } catch (_) {}

  runApp(const ProviderScope(child: ParindeyUserApp()));
}

class ParindeyUserApp extends ConsumerWidget {
  const ParindeyUserApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Parindey Foods',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        primaryColor: AppColors.saffronOrange,
        scaffoldBackgroundColor: AppColors.warmCream,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.saffronOrange,
          primary: AppColors.saffronOrange,
          secondary: AppColors.warmGold,
          surface: AppColors.warmCream,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.midnightSlate,
          elevation: 0,
        ),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          },
        ),
      ),
      builder: (context, child) => ConnectivityGate(
        child: child ?? const SizedBox.shrink(),
      ),
      home: const SplashScreen(),
      routes: {
        '/auth': (context) => const LoginScreen(),
        '/home': (context) => const HomeScreen(),
        '/signup-profile': (context) => const SignupProfileScreen(),
      },
    );
  }
}
