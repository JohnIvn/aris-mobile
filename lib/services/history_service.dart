import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/history_record.dart';
import 'app_env.dart';
import 'auth_service.dart';

class HistoryService {
  static Future<List<HistoryRecord>> fetch(AuthService auth) async {
    final base = AppEnv.serverUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }

    final token = auth.token;
    if (token == null || token.isEmpty) {
      throw Exception('Not signed in.');
    }

    final email = auth.user?.email;
    final query = (email != null && email.trim().isNotEmpty)
        ? '?email=${Uri.encodeComponent(email.trim())}'
        : '';
    final uri = Uri.parse('$base/audit$query');

    final res = await http
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode == 401) {
      await auth.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed to load history (${res.statusCode})');
    }

    final decoded = jsonDecode(res.body);
    if (decoded is Map &&
        (decoded['ok'] == false || decoded['status'] == 'failure')) {
      throw Exception(
        decoded['error'] ?? decoded['message'] ?? 'Failed to load history',
      );
    }

    final dynamic payload =
        (decoded is Map && decoded['data'] != null) ? decoded['data'] : decoded;

    final List<dynamic> rawLogs;
    if (payload is List) {
      rawLogs = payload;
    } else if (payload is Map && payload['logs'] is List) {
      rawLogs = payload['logs'] as List<dynamic>;
    } else {
      throw const FormatException('Unexpected submission history response.');
    }

    return rawLogs
        .whereType<Map>()
        .map((m) => HistoryRecord.fromAuditJson(Map<String, dynamic>.from(m)))
        .toList();
  }
}
