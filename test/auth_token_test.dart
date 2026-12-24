import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swiggy_user_app/services/storage_service.dart';
import 'package:swiggy_user_app/services/user_api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JWT Token & Session Storage Tests', () {
    tearDown(() async {
      await StorageService.remove('accessToken');
      await StorageService.remove('refreshToken');
      await StorageService.remove('userId');
      await StorageService.remove('role');
      await StorageService.remove('userPhone');
      await StorageService.remove('userName');
      UserApiService.onUnauthenticated = null;
    });

    test('Store and restore tokens, userId, and role', () async {
      await StorageService.setString('accessToken', 'mock_access_token_123');
      await StorageService.setString('refreshToken', 'mock_refresh_token_456');
      await StorageService.setString('userId', 'user_789');
      await StorageService.setString('role', 'ROLE_CUSTOMER');

      final access = await StorageService.getString('accessToken');
      final refresh = await StorageService.getString('refreshToken');
      final uid = await StorageService.getString('userId');
      final userRole = await StorageService.getString('role');

      expect(access, equals('mock_access_token_123'));
      expect(refresh, equals('mock_refresh_token_456'));
      expect(uid, equals('user_789'));
      expect(userRole, equals('ROLE_CUSTOMER'));
    });

    test('Verify Authorization: Bearer <accessToken> header is added for protected requests', () async {
      await StorageService.setString('accessToken', 'valid_bearer_token');

      final api = UserApiService();
      final headers = await api.getHeadersForTest(requireAuth: true);

      expect(headers['Authorization'], equals('Bearer valid_bearer_token'));
      expect(headers['Content-Type'], equals('application/json'));
    });

    test('Verify public requests do not include Authorization header', () async {
      await StorageService.setString('accessToken', 'some_token');

      final api = UserApiService();
      final headers = await api.getHeadersForTest(requireAuth: false);

      expect(headers.containsKey('Authorization'), isFalse);
    });

    test('Verify logout clears local tokens and session data', () async {
      await StorageService.setString('accessToken', 'token_to_clear');
      await StorageService.setString('refreshToken', 'refresh_to_clear');
      await StorageService.setString('userId', 'user_to_clear');
      await StorageService.setString('role', 'ROLE_CUSTOMER');

      final api = UserApiService();
      await api.logoutLocal();

      final access = await StorageService.getString('accessToken');
      final refresh = await StorageService.getString('refreshToken');
      final uid = await StorageService.getString('userId');
      final role = await StorageService.getString('role');

      expect(access, isNull);
      expect(refresh, isNull);
      expect(uid, isNull);
      expect(role, isNull);
    });

    test('Verify 401 response triggers refresh token call and retries request on success', () async {
      await StorageService.setString('accessToken', 'expired_access_token');
      await StorageService.setString('refreshToken', 'valid_refresh_token');

      int protectedCallCount = 0;
      bool refreshCalled = false;

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/auth/refresh')) {
          refreshCalled = true;
          final body = jsonDecode(request.body);
          expect(body['refreshToken'], equals('valid_refresh_token'));
          return http.Response(
            jsonEncode({
              'accessToken': 'new_access_token_999',
              'refreshToken': 'new_refresh_token_999',
              'userId': 'user_123',
              'role': 'ROLE_CUSTOMER',
            }),
            200,
          );
        } else if (request.url.path.contains('/auth/profile')) {
          protectedCallCount++;
          if (protectedCallCount == 1) {
            expect(request.headers['Authorization'], equals('Bearer expired_access_token'));
            return http.Response(jsonEncode({'message': 'Unauthorized'}), 401);
          } else {
            expect(request.headers['Authorization'], equals('Bearer new_access_token_999'));
            return http.Response(jsonEncode({'fullName': 'Updated Name'}), 200);
          }
        }
        return http.Response('Not Found', 404);
      });

      final api = UserApiService(client: mockClient);
      final profile = await api.getProfile();

      expect(refreshCalled, isTrue);
      expect(protectedCallCount, equals(2));
      expect(profile, isNotNull);
      expect(profile!['fullName'], equals('Updated Name'));

      final newAccess = await StorageService.getString('accessToken');
      expect(newAccess, equals('new_access_token_999'));
    });

    test('Verify failed refresh clears tokens and triggers onUnauthenticated callback', () async {
      await StorageService.setString('accessToken', 'invalid_access_token');
      await StorageService.setString('refreshToken', 'expired_refresh_token');

      bool unauthenticatedTriggered = false;
      UserApiService.onUnauthenticated = () {
        unauthenticatedTriggered = true;
      };

      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/auth/refresh')) {
          return http.Response(jsonEncode({'message': 'Invalid refresh token'}), 401);
        } else if (request.url.path.contains('/auth/profile')) {
          return http.Response(jsonEncode({'message': 'Unauthorized'}), 401);
        }
        return http.Response('Not Found', 404);
      });

      final api = UserApiService(client: mockClient);

      expect(
        () async => await api.updateProfile('Test Name'),
        throwsA(isA<UserApiException>()),
      );

      await Future.delayed(const Duration(milliseconds: 50));

      final access = await StorageService.getString('accessToken');
      expect(access, isNull);
      expect(unauthenticatedTriggered, isTrue);
    });
  });
}
