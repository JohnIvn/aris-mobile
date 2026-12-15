import 'dart:convert';

import 'package:aris_mobile/services/auth_service.dart';
import 'package:aris_mobile/stores/report_stores.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Session extends AuthService {
  @override
  String get token => 'test-token';

  @override
  AuthUser get user => AuthUser.fromJson({
    'id': 'faculty',
    'employee_id': 'P1',
    'username': 'faculty',
    'role': 'professor',
    'email': 'faculty@example.test',
  });
}

void main() {
  test('checks History before posting when the active-periods route is missing', () async {
    dotenv.loadFromString(envString: 'SERVER_URL=https://example.test');
    final store = ReportsStore()..auth = _Session();
    addTearDown(() => store.auth = null);
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      if (request.url.path.endsWith('/active-periods')) return http.Response('', 404);
      expect(request.url.path, '/audit');
      expect(request.url.queryParameters['email'], 'faculty@example.test');
      return http.Response(jsonEncode({
        'logs': [
          for (final (type, period, result) in [
            ('AR', 'December 2026 I', 'Approved'),
            ('DTR', 'December 2026 II', 'Pending'),
            ('AR', 'December 2026 II', 'Rejected'),
            ('AR', 'January 2027 II', 'Pending'),
          ])
            {'type': type, 'result': result, 'record': {'period': period}},
        ],
      }), 200);
    });
    await http.runWithClient(() async {
      expect(await store.activeArPeriods(), {'2026-12-01', '2027-01-16'});
      await expectLater(store.submitArPayload({
        'periodStart': '2026-12-01', 'period': 'December 2026 I',
      }), throwsA(isA<ArPeriodAlreadySubmitted>()));
    }, () => client);
  });
}
