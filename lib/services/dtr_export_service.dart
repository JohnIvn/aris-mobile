import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../models/attendance_transaction.dart';
import 'app_env.dart';
import 'auth_service.dart';

class DtrExportResult {
  final Uint8List bytes;
  final Map<String, String> templateFields;

  const DtrExportResult({required this.bytes, required this.templateFields});
}

class DtrExportService {
  static const _wordNamespace =
      'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  static const _scheduleTags = {'regulardays', 'saturdayhours'};

  static String _norm(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static Future<DtrExportResult> build({
    required AuthService auth,
    required String period,
    required String periodStart,
    required String facultyName,
    required String facultyNumber,
    required String college,
    required String campus,
    required List<AttendanceTransaction> punches,
  }) async {
    final token = auth.token;
    final base = AppEnv.serverUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) throw StateError('SERVER_URL is not set in .env');
    if (token == null || token.isEmpty) throw Exception('Not signed in.');

    final templateResponse = await _getJson(
      Uri.parse('$base/reports/formats/dtr/main'),
      auth,
      token,
    );
    final content = templateResponse is Map
        ? templateResponse['content']?.toString()
        : null;
    if (content == null || content.isEmpty) {
      throw Exception('The main DTR format is empty or unavailable.');
    }

    final archive = ZipDecoder().decodeBytes(base64Decode(content));
    final documentFile = archive.findFile('word/document.xml');
    if (documentFile == null) {
      throw Exception('Invalid DTR format: missing word/document.xml');
    }
    final document = XmlDocument.parse(utf8.decode(documentFile.content));

    final tags = <String>{};
    for (final paragraph in document.findAllElements('w:p')) {
      final text = paragraph
          .findAllElements('w:t')
          .map((node) => node.innerText)
          .join();
      tags.addAll(
        RegExp(r'\{([^{}\n]+)\}')
            .allMatches(text)
            .map((match) => match.group(1)!.trim()),
      );
    }

    final values = <String, String>{};
    for (final tag in tags) {
      final key = _norm(tag);
      if (key == 'verifyingofficer' || _scheduleTags.contains(key)) continue;
      values[tag] = _fieldValue(
        key,
        period: period,
        facultyName: facultyName,
        facultyNumber: facultyNumber,
        college: college,
        campus: campus,
      );
    }

    final scheduleTags = tags
        .where((tag) => _scheduleTags.contains(_norm(tag)))
        .toList();
    if (scheduleTags.isNotEmpty) {
      final scheduleResponse = await _getJson(
        Uri.parse('$base/professor-allocations/me/schedule')
            .replace(queryParameters: {'date': periodStart}),
        auth,
        token,
      );
      final schedules = scheduleResponse is List
          ? scheduleResponse
          : scheduleResponse is Map && scheduleResponse['data'] is List
          ? scheduleResponse['data'] as List
          : const [];
      final hours = _scheduleHours(
        schedules
            .whereType<Map>()
            .map((slot) => Map<String, dynamic>.from(slot))
            .toList(),
      );
      for (final tag in scheduleTags) {
        values[tag] = _norm(tag) == 'regulardays' ? hours.$1 : hours.$2;
      }
    }

    for (final paragraph in document.findAllElements('w:p')) {
      _replaceParagraphTags(paragraph, values);
    }
    final hasTimeGrid = _fillTimeGrid(document, punches);
    var documentXml = document.toXmlString();
    if (!hasTimeGrid) {
      documentXml = _appendPunchPage(
        documentXml,
        period: period,
        facultyName: facultyName,
        facultyNumber: facultyNumber,
        college: college,
        punches: punches,
      );
    }

    archive.addFile(ArchiveFile.string('word/document.xml', documentXml));
    final bytes = ZipEncoder().encode(archive);
    return DtrExportResult(
      bytes: Uint8List.fromList(bytes),
      templateFields: values,
    );
  }

  static Future<Object?> _getJson(
    Uri uri,
    AuthService auth,
    String token,
  ) async {
    final response = await http
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) {
      await auth.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Unable to load the DTR format (${response.statusCode}).',
      );
    }
    return jsonDecode(response.body);
  }

  static String _fieldValue(
    String key, {
    required String period,
    required String facultyName,
    required String facultyNumber,
    required String college,
    required String campus,
  }) {
    if (const {
      'universitybranch',
      'universitycampus',
      'campus',
      'branch',
    }.contains(key)) {
      return campus;
    }
    if (const {'period', 'reportingperiod'}.contains(key)) return period;
    if (const {'name', 'facultyname', 'submittedby'}.contains(key)) {
      return facultyName;
    }
    if (const {
      'facultynumber',
      'facultyno',
      'facultyid',
      'employeeid',
    }.contains(key)) {
      return facultyNumber;
    }
    if (const {
      'college',
      'department',
      'office',
      'officedepartment',
      'collegedepartment',
      'school',
    }.contains(key)) {
      return college;
    }
    return '';
  }

  static void _replaceParagraphTags(
    XmlElement paragraph,
    Map<String, String> values,
  ) {
    final nodes = paragraph.findAllElements('w:t').toList();
    if (nodes.isEmpty) return;
    final chunks = nodes.map((node) => node.innerText).toList();
    final offsets = <int>[];
    var totalLength = 0;
    for (final chunk in chunks) {
      offsets.add(totalLength);
      totalLength += chunk.length;
    }
    final combined = chunks.join();
    final output = List<StringBuffer>.generate(
      chunks.length,
      (_) => StringBuffer(),
    );
    var position = 0;
    while (position < combined.length) {
      final placeholder = combined.startsWith('{', position)
          ? RegExp(r'^\{([^{}\n]+)\}').firstMatch(combined.substring(position))
          : null;
      if (placeholder != null) {
        final nodeIndex = _nodeIndexAt(offsets, position);
        final tag = placeholder.group(1)!.trim();
        final key = _norm(tag);
        output[nodeIndex].write(
          key == 'verifyingofficer'
              ? 'ATTY. JESSAMINE JARED S. NAS'
              : values[tag] ?? '',
        );
        position += placeholder.group(0)!.length;
        continue;
      }
      final nodeIndex = _nodeIndexAt(offsets, position);
      output[nodeIndex].write(combined[position]);
      position++;
    }
    for (var i = 0; i < nodes.length; i++) {
      nodes[i].children
        ..clear()
        ..add(XmlText(output[i].toString()));
    }
  }

  static int _nodeIndexAt(List<int> offsets, int position) {
    for (var i = offsets.length - 1; i >= 0; i--) {
      if (position >= offsets[i]) return i;
    }
    return 0;
  }

  static (String, String) _scheduleHours(List<Map<String, dynamic>> slots) {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
    ];
    final grouped = <String, List<String>>{};
    var saturday = '';
    String clock(String value) {
      final parts = value.split(':');
      if (parts.length < 2) return value;
      final hour = int.tryParse(parts[0]) ?? 0;
      return '${hour % 12 == 0 ? 12 : hour % 12}:${parts[1]} '
          '${hour < 12 ? 'AM' : 'PM'}';
    }

    for (final day in days) {
      final ranges = slots.where((slot) => slot['day_of_week'] == day).toList()
        ..sort((a, b) => '${a['start_time']}'.compareTo('${b['start_time']}'));
      final hours = ranges
          .map(
            (slot) =>
                '${clock('${slot['start_time']}')}–${clock('${slot['end_time']}')}',
          )
          .toSet()
          .join(', ');
      if (hours.isEmpty) continue;
      if (day == 'Saturday') {
        saturday = hours;
      } else {
        grouped.putIfAbsent(hours, () => []).add(day.substring(0, 3));
      }
    }
    final regular = grouped.entries
        .map((entry) => '${entry.value.join('/')} ${entry.key}')
        .join('\n');
    return (regular, saturday);
  }

  static bool _fillTimeGrid(
    XmlDocument document,
    List<AttendanceTransaction> punches,
  ) {
    final days = <int, List<List<XmlElement>>>{};
    for (final table in document.findAllElements('w:tbl')) {
      var starts = <int>[];
      final rows = table.childElements.where(
        (element) => element.name.qualified == 'w:tr',
      );
      for (final row in rows) {
        final cells = row.childElements
            .where((element) => element.name.qualified == 'w:tc')
            .toList();
        final labels = cells.map((cell) => _norm(cell.innerText)).toList();
        if (labels.contains('arrival') && labels.contains('departure')) {
          starts = [];
          for (var i = 1; i + 3 < labels.length; i++) {
            if (labels.sublist(i, i + 4).join('/') ==
                'arrival/departure/arrival/departure') {
              starts.add(i);
            }
          }
          continue;
        }
        for (final start in starts) {
          if (start <= 0 || cells.length < start + 4) continue;
          final label = cells[start - 1].innerText.trim();
          final day = int.tryParse(label);
          if (day == null || day < 1 || day > 31) {
            continue;
          }
          days.putIfAbsent(day, () => []).add(cells.sublist(start, start + 4));
        }
      }
    }
    if (days.isEmpty) return false;

    final gridPunches = <_GridPunch>[];
    for (final punch in punches) {
      final state = _norm(punch.punchStateDisplay ?? punch.punchState);
      final arrival = const {
        'checkin',
        'timein',
        'in',
        'breakin',
        'overtimein',
      }.contains(state);
      final departure = const {
        'checkout',
        'timeout',
        'out',
        'breakout',
        'overtimeout',
      }.contains(state);
      final time = _formatTime(punch.punchTime);
      final match = RegExp(
        r'^(1[0-2]|0?[1-9]):([0-5]\d):?([0-5]\d)?\s*(AM|PM)$',
        caseSensitive: false,
      ).firstMatch(time);
      final day = punch.punchTime.day;
      if (!days.containsKey(day) || match == null || (!arrival && !departure)) {
        throw Exception(
          'Cannot place DTR punch in the template: '
          '${_dateKey(punch.punchTime)}, $time, '
          '${punch.punchStateDisplay ?? punch.punchState}.',
        );
      }
      final pm = match.group(4)!.toUpperCase() == 'PM';
      final seconds =
          ((int.parse(match.group(1)!) % 12) * 60 +
                  int.parse(match.group(2)!)) *
              60 +
          int.tryParse(match.group(3) ?? '0')!;
      gridPunches.add(
        _GridPunch(day, (pm ? 2 : 0) + (departure ? 1 : 0), seconds, time),
      );
    }
    gridPunches.sort((a, b) => a.seconds.compareTo(b.seconds));

    for (final entry in days.entries) {
      final slots = List.generate(4, (_) => <_GridPunch>[]);
      for (final punch in gridPunches.where((p) => p.day == entry.key)) {
        slots[punch.column].add(punch);
      }
      for (final start in [0, 2]) {
        final arrivals = slots[start];
        final departures = slots[start + 1];
        if (departures.isEmpty &&
            arrivals.length == 2 &&
            arrivals[0].seconds < arrivals[1].seconds) {
          departures.add(arrivals.removeAt(1));
        }
      }
      for (var column = 0; column < 4; column++) {
        final times = slots[column].map((punch) => punch.time).toList();
        if (times.isEmpty) continue;
        for (final cells in entry.value) {
          _setCellText(cells[column], times.join(', '));
        }
      }
    }
    return true;
  }

  static void _setCellText(XmlElement cell, String value) {
    final texts = cell.findAllElements('w:t').toList();
    if (texts.isEmpty) {
      final paragraph = cell.findAllElements('w:p').firstOrNull;
      if (paragraph == null) return;
      final run = paragraph.findAllElements('w:r').firstOrNull;
      final text = XmlElement.tag(
        'w:t',
        namespaceUri: _wordNamespace,
        children: [XmlText(value)],
        isSelfClosing: false,
      );
      if (run != null) {
        run.children.add(text);
      } else {
        paragraph.children.add(
          XmlElement.tag(
            'w:r',
            namespaceUri: _wordNamespace,
            children: [text],
            isSelfClosing: false,
          ),
        );
      }
      return;
    }
    texts.first.children
      ..clear()
      ..add(XmlText(value));
    for (final node in texts.skip(1)) {
      node.children.clear();
    }
  }

  static String _appendPunchPage(
    String xml, {
    required String period,
    required String facultyName,
    required String facultyNumber,
    required String college,
    required List<AttendanceTransaction> punches,
  }) {
    const grid = [2059, 1685, 2616, 3000];
    String escape(String value) => value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
    String cell(String text, int width, {bool bold = false}) =>
        '<w:tc><w:tcPr><w:tcW w:w="$width" w:type="dxa"/></w:tcPr>'
        '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r>'
        '${bold ? '<w:rPr><w:b/></w:rPr>' : ''}'
        '<w:t xml:space="preserve">${escape(text)}</w:t></w:r></w:p></w:tc>';
    String row(List<String> values, {bool bold = false}) =>
        '<w:tr>${List.generate(values.length, (i) => cell(values[i], grid[i], bold: bold)).join()}</w:tr>';
    final punchRows = punches
        .map(
          (punch) => row([
            _dateKey(punch.punchTime),
            _formatTime(punch.punchTime),
            punch.punchStateDisplay ?? '—',
            punch.areaAlias ?? '—',
          ]),
        )
        .join();
    final page =
        '<w:p><w:pPr><w:pageBreakBefore/><w:jc w:val="center"/></w:pPr>'
        '<w:r><w:rPr><w:b/><w:sz w:val="28"/></w:rPr>'
        '<w:t>DAILY TIME RECORD</w:t></w:r></w:p>'
        '<w:p><w:pPr><w:jc w:val="center"/></w:pPr>'
        '<w:r><w:rPr><w:b/></w:rPr><w:t>${escape(period)}</w:t></w:r></w:p>'
        '<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Faculty Name: </w:t></w:r>'
        '<w:r><w:t>${escape(facultyName)}</w:t></w:r></w:p>'
        '<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Faculty #: </w:t></w:r>'
        '<w:r><w:t>${escape(facultyNumber)}</w:t></w:r></w:p>'
        '<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>College / Department: </w:t></w:r>'
        '<w:r><w:t>${escape(college)}</w:t></w:r></w:p>'
        '<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Total Punch Records: </w:t></w:r>'
        '<w:r><w:t>${punches.length}</w:t></w:r></w:p>'
        '<w:tbl><w:tblPr><w:tblW w:w="9360" w:type="dxa"/>'
        '<w:tblBorders><w:top w:val="single" w:sz="8"/>'
        '<w:left w:val="single" w:sz="8"/><w:bottom w:val="single" w:sz="8"/>'
        '<w:right w:val="single" w:sz="8"/><w:insideH w:val="single" w:sz="8"/>'
        '<w:insideV w:val="single" w:sz="8"/></w:tblBorders></w:tblPr>'
        '<w:tblGrid>${grid.map((w) => '<w:gridCol w:w="$w"/>').join()}</w:tblGrid>'
        '${row(const ['Date', 'Time', 'State', 'Area'], bold: true)}'
        '${punchRows.isEmpty ? row(const ['No punch records for this period.', '', '', '']) : punchRows}'
        '</w:tbl>';
    final bodyEnd = xml.lastIndexOf('</w:body>');
    if (bodyEnd < 0) throw Exception('The DTR format has no document body.');
    var insertAt = xml.lastIndexOf('<w:sectPr', bodyEnd);
    if (insertAt < 0 || xml.substring(insertAt, bodyEnd).contains('</w:p>')) {
      insertAt = bodyEnd;
    }
    return '${xml.substring(0, insertAt)}$page${xml.substring(insertAt)}';
  }

  static List<List<String>> punchRows(List<AttendanceTransaction> punches) =>
      punches
          .map(
            (punch) => [
              _dateKey(punch.punchTime),
              _formatTime(punch.punchTime),
              punch.punchStateDisplay ?? '—',
              punch.areaAlias ?? '—',
            ],
          )
          .toList();

  static String fileName(
    String facultyName,
    String period, {
    bool includeTimestamp = false,
  }) {
    final safe = 'DTR_${facultyName}_$period'
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final base = safe.isEmpty ? 'DTR_Submission' : safe;
    if (!includeTimestamp) return '$base.docx';
    final now = DateTime.now();
    final stamp =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}';
    return '${base}_$stamp.docx';
  }

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _formatTime(DateTime date) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    return '$hour:${date.minute.toString().padLeft(2, '0')}:'
        '${date.second.toString().padLeft(2, '0')} '
        '${date.hour < 12 ? 'AM' : 'PM'}';
  }
}

class _GridPunch {
  final int day;
  final int column;
  final int seconds;
  final String time;

  const _GridPunch(this.day, this.column, this.seconds, this.time);
}
