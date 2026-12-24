import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swiggy_user_app/main.dart';
import 'package:swiggy_user_app/services/connectivity_service.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: ParindeyUserApp()));
    await tester.pump(const Duration(milliseconds: 500));
    ConnectivityService.instance.setAppInForeground(false);
  });
}
