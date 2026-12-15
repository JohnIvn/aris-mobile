import 'dart:convert';

import 'package:aris_mobile/screens/dtr_submit_screen.dart';
import 'package:aris_mobile/services/auth_scope.dart';
import 'package:aris_mobile/services/auth_service.dart';
import 'package:aris_mobile/services/dtr_service.dart';
import 'package:aris_mobile/stores/report_stores.dart';
import 'package:aris_mobile/theme/theme_scope.dart';
import 'package:aris_mobile/theme/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Session extends AuthService {
  @override
  String get token => 'test-token';
  @override
  AuthUser get user => AuthUser.fromJson({
    'id': 'faculty', 'role': 'professor', 'email': 'faculty@example.test',
    'employee_id': 'P1', 'username': 'faculty',
  });
}

void main() {
  testWidgets('marks a submitted DTR before a tap and updates when switching halves', (tester) async {
    dotenv.loadFromString(envString: 'SERVER_URL=https://example.test');
    final session = _Session();
    ReportsStore().auth = session;
    DtrService().auth = session;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day <= 15 ? 1 : 16)
        .toIso8601String().substring(0, 10);
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      if (request.url.path == '/audit') {
        return http.Response(jsonEncode({'data': {'logs': [
          {'type': 'DTR', 'result': 'Pending', 'record': {'periodStart': start}},
        ]}}), 200);
      }
      return http.Response(jsonEncode({'data': [
        {'id': '1', 'punch_time': now.toIso8601String()},
      ]}), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: ThemeScope(
        themeService: ThemeService(), child: AuthScope(authService: session, child: const DtrSubmitScreen()),
      )));
      await tester.pumpAndSettle();
      final submitted = find.widgetWithText(FilledButton, 'Already submitted');
      expect(tester.widget<FilledButton>(submitted).onPressed, isNull);
      await tester.tap(find.textContaining(now.day <= 15 ? '2nd Half' : '1st Half').first);
      await tester.pumpAndSettle();
      final available = find.widgetWithText(FilledButton, 'Submit DTR');
      expect(tester.widget<FilledButton>(available).onPressed, isNotNull);
    }, () => client);
  });
}
