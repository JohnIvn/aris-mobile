import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'app_env.dart';
import 'auth_service.dart';

class LoadRow {
  LoadRow({
    required this.key,
    this.id,
    this.subjectCode = '',
    this.description = '',
    this.units = '',
    this.yearSection = '',
    this.program = '',
    this.days = '',
    this.times = '',
    this.room = '',
    this.mode = '',
  });

  final String key;
  final String? id;
  String subjectCode;
  String description;
  String units;
  String yearSection;
  String program;
  String days;
  String times;
  String room;
  String mode; // '', 'F2F', 'Hybrid', 'Online'

  LoadRow copy() => LoadRow(
    key: key,
    id: id,
    subjectCode: subjectCode,
    description: description,
    units: units,
    yearSection: yearSection,
    program: program,
    days: days,
    times: times,
    room: room,
    mode: mode,
  );
}

class RowComparison {
  const RowComparison({this.previous, this.changed = const {}});

  final LoadRow? previous;
  final Set<String> changed;
}

class RowIssue {
  const RowIssue({this.fields = const {}, this.messages = const []});

  final Set<String> fields;
  final List<String> messages;
}

class MyAllocationsResult {
  const MyAllocationsResult({
    required this.academicYear,
    required this.semester,
    required this.rows,
  });

  final String academicYear;
  final String semester;
  final List<LoadRow> rows;
}

class ScheduledClassItem {
  const ScheduledClassItem({
    required this.id,
    required this.courseCode,
    required this.courseTitle,
    required this.section,
    required this.classType,
    required this.room,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    this.termStartDate,
    this.termEndDate,
  });

  final String id;
  final String courseCode;
  final String courseTitle;
  final String section;
  final String classType;
  final String? room;
  final String dayOfWeek; // 'MON', 'TUE', etc.
  final String startTime; // '08:00' or '08:00:00'
  final String endTime;
  final String? termStartDate;
  final String? termEndDate;
}

class FacultyLoadService {
  FacultyLoadService({required this.auth});

  final AuthService auth;

  static int _idCounter = 0;
  static String nextKey() =>
      'row_${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}';

  static const Map<String, String> _headers = {
    'subjectcode': 'subjectCode',
    'coursecode': 'subjectCode',
    'description': 'description',
    'coursetitle': 'description',
    'units': 'units',
    'yrsec': 'yearSection',
    'yearsection': 'yearSection',
    'program': 'program',
    'course': 'program',
    'days': 'days',
    'day': 'days',
    'time': 'times',
    'times': 'times',
    'room': 'room',
    'mode': 'mode',
    'classtype': 'mode',
  };

  static const Map<String, String> _shortToFullDay = {
    'M': 'Monday',
    'MON': 'Monday',
    'MONDAY': 'Monday',
    'T': 'Tuesday',
    'TU': 'Tuesday',
    'TUE': 'Tuesday',
    'TUES': 'Tuesday',
    'TUESDAY': 'Tuesday',
    'W': 'Wednesday',
    'WED': 'Wednesday',
    'WEDNESDAY': 'Wednesday',
    'TH': 'Thursday',
    'THU': 'Thursday',
    'THUR': 'Thursday',
    'THURS': 'Thursday',
    'THURSDAY': 'Thursday',
    'F': 'Friday',
    'FRI': 'Friday',
    'FRIDAY': 'Friday',
    'S': 'Saturday',
    'SA': 'Saturday',
    'SAT': 'Saturday',
    'SATURDAY': 'Saturday',
    'SU': 'Sunday',
    'SUN': 'Sunday',
    'SUNDAY': 'Sunday',
  };

  static const Map<String, String> _fullToShortDay = {
    'Monday': 'M',
    'Tuesday': 'T',
    'Wednesday': 'W',
    'Thursday': 'TH',
    'Friday': 'F',
    'Saturday': 'S',
    'Sunday': 'SU',
  };

  static List<String> toDays(String v) => v
      .split(RegExp(r'[/,\n]+'))
      .map((d) => d.replaceAll('.', '').trim().toUpperCase())
      .where((d) => d.isNotEmpty)
      .toList();

  static List<String> toTimes(String v) =>
      RegExp(r'\d{1,2}:\d{2}\s*[-–]\s*\d{1,2}:\d{2}')
          .allMatches(v)
          .map(
            (m) =>
                m.group(0)!.replaceAll(RegExp(r'\s'), '').replaceAll('–', '-'),
          )
          .toList();

  static String toMode(String v) {
    final lower = v.toLowerCase();
    if (lower.contains('online')) return 'Online';
    if (lower.contains('hybrid')) return 'Hybrid';
    if (lower.contains('f2f') || lower.contains('face')) return 'F2F';
    return '';
  }

  static String _flat(Object? v) =>
      (v?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  static ({int year, String section})? parseYearSection(String value) {
    final match = RegExp(r'([1-4])\s*[-– ]?\s*([A-Da-d])\b')
        .firstMatch(value.trim());
    if (match == null) return null;
    return (
      year: int.parse(match.group(1)!),
      section: match.group(2)!.toUpperCase(),
    );
  }

  static String to24HourTime(String clock) {
    final parts = clock.trim().split(':');
    if (parts.length != 2) return clock.trim();
    var h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return clock.trim();
    if (h < 7) h += 12;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  static String normalize24Range(String range) {
    final parts = range.split('-');
    final start = to24HourTime(parts.isNotEmpty ? parts[0] : '');
    var end = to24HourTime(parts.length > 1 ? parts[1] : '');
    if (end.compareTo(start) <= 0) {
      final endParts = end.split(':');
      final h = int.tryParse(endParts.first);
      if (h != null) {
        final mStr = endParts.length > 1 ? endParts[1] : '00';
        end = '${(h + 12).toString().padLeft(2, '0')}:$mStr';
      }
    }
    return '$start-$end';
  }

  /// Extracts schedule rows from a `.docx` file's `word/document.xml` tables.
  static List<LoadRow> parseDocxBytes(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? docXml;
    for (final file in archive) {
      if (file.name == 'word/document.xml') {
        docXml = file;
        break;
      }
    }
    if (docXml == null) {
      throw FormatException('Invalid DOCX file (missing word/document.xml).');
    }

    final xmlStr = utf8.decode(docXml.content as List<int>);
    final document = XmlDocument.parse(xmlStr);
    final rows = <LoadRow>[];

    for (final table in document.findAllElements('w:tbl')) {
      List<String?>? columns;
      for (final tr in table.childElements.where(
        (e) => e.name.qualified == 'w:tr',
      )) {
        final cells = tr.childElements
            .where((e) => e.name.qualified == 'w:tc')
            .map(_cellText)
            .toList();

        if (columns == null) {
          final mapped = cells
              .map(
                (c) =>
                    _headers[c.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '')],
              )
              .toList();
          if (mapped.contains('subjectCode') &&
              mapped.contains('description')) {
            columns = mapped;
          }
          continue;
        }

        final data = <String, String>{};
        for (var i = 0; i < columns.length && i < cells.length; i++) {
          final field = columns[i];
          if (field != null) data[field] = cells[i];
        }
        final subjectCode = _flat(data['subjectCode']);
        if (subjectCode.isEmpty || subjectCode.toUpperCase() == 'TOTAL') {
          continue;
        }

        final unitsRaw = _flat(data['units']);
        final unitsNum = num.tryParse(unitsRaw);
        rows.add(
          LoadRow(
            key: nextKey(),
            subjectCode: subjectCode,
            description: _flat(data['description']),
            units: unitsNum != null ? unitsNum.toInt().toString() : unitsRaw,
            yearSection: _flat(data['yearSection']),
            program: _flat(data['program']),
            days: toDays(data['days'] ?? '').join(' / '),
            times: toTimes(data['times'] ?? '').join(', '),
            room: _flat(data['room']),
            mode: toMode(_flat(data['mode'])),
          ),
        );
      }
    }

    if (rows.isEmpty) {
      throw FormatException(
        'No schedule table found. It needs "Subject code" and "Description" headers.',
      );
    }
    return rows;
  }

  static String _cellText(XmlElement cell) {
    final paragraphs = cell.childElements
        .where((e) => e.name.qualified == 'w:p')
        .toList();
    if (paragraphs.isEmpty) {
      return cell.findAllElements('w:t').map((t) => t.innerText).join().trim();
    }
    final lines = <String>[];
    for (final p in paragraphs) {
      final buf = StringBuffer();
      for (final node in p.descendants) {
        if (node is XmlElement) {
          if (node.name.qualified == 'w:t') {
            buf.write(node.innerText);
          } else if (node.name.qualified == 'w:br' ||
              node.name.qualified == 'w:cr') {
            buf.write('\n');
          }
        }
      }
      final line = buf.toString().trim();
      if (line.isNotEmpty) lines.add(line);
    }
    return lines.join('\n').trim();
  }

  static String _comparable(String field, String value, [String? mode]) {
    switch (field) {
      case 'days':
        return toDays(value).map((d) => _shortToFullDay[d] ?? d).join('/');
      case 'times':
        return toTimes(value).map(normalize24Range).join(',');
      case 'room':
        return mode == 'Online'
            ? ''
            : value.replaceAll(RegExp(r'\s+'), '').toUpperCase();
      case 'units':
        return (int.tryParse(value.trim()) ?? value.trim()).toString();
      case 'yearSection':
        final parsed = parseYearSection(value);
        return parsed != null
            ? '${parsed.year}-${parsed.section}'
            : value.trim().toUpperCase();
      default:
        return value.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    }
  }

  static String _courseId(LoadRow r) =>
      '${_comparable('subjectCode', r.subjectCode)}|${_comparable('yearSection', r.yearSection)}';

  static Map<String, RowComparison> compareLoads(
    List<LoadRow> current,
    List<LoadRow> next,
  ) {
    final unmatched = List<LoadRow>.from(current);
    final result = <String, RowComparison>{};
    const fields = [
      'subjectCode',
      'description',
      'units',
      'yearSection',
      'program',
      'days',
      'times',
      'room',
      'mode',
    ];

    String fieldVal(LoadRow r, String f) {
      switch (f) {
        case 'subjectCode':
          return r.subjectCode;
        case 'description':
          return r.description;
        case 'units':
          return r.units;
        case 'yearSection':
          return r.yearSection;
        case 'program':
          return r.program;
        case 'days':
          return r.days;
        case 'times':
          return r.times;
        case 'room':
          return r.room;
        case 'mode':
          return r.mode;
        default:
          return '';
      }
    }

    for (final row in next) {
      final id = _courseId(row);
      final candidates = unmatched
          .where((old) => _courseId(old) == id)
          .toList();
      if (candidates.isEmpty) {
        result[row.key] = const RowComparison();
        continue;
      }
      LoadRow? bestPrev;
      Set<String>? bestDiff;
      for (final prev in candidates) {
        final diff = {
          for (final f in fields)
            if (_comparable(f, fieldVal(row, f), row.mode) !=
                _comparable(f, fieldVal(prev, f), prev.mode))
              f,
        };
        if (bestDiff == null || diff.length < bestDiff.length) {
          bestPrev = prev;
          bestDiff = diff;
        }
      }
      unmatched.remove(bestPrev);
      result[row.key] = RowComparison(previous: bestPrev, changed: bestDiff!);
    }
    return result;
  }

  static int? _parseMinutes(String hhmm) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
    if (match == null) return null;
    return int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
  }

  static List<({String day, int start, int end, String range})> _rowSlots(
    LoadRow r,
  ) {
    final days = toDays(r.days);
    final times = toTimes(r.times);
    final units = int.tryParse(r.units.trim()) ?? 0;
    final out = <({String day, int start, int end, String range})>[];
    for (var i = 0; i < days.length; i++) {
      final day = _shortToFullDay[days[i]];
      final range = i < times.length
          ? times[i]
          : (times.isNotEmpty ? times[0] : '');
      if (day == null || range.isEmpty) continue;
      final norm = normalize24Range(range);
      final parts = norm.split('-');
      final start = _parseMinutes(parts[0]);
      var end = _parseMinutes(parts.length > 1 ? parts[1] : '');
      if (start == null || end == null) continue;
      if (end <= start && units > 0) end = start + units * 60;
      out.add((day: day, start: start, end: end, range: norm));
    }
    return out;
  }

  static Map<String, RowIssue> validateRowsLive(
    List<LoadRow> rows,
    List<LoadRow> current,
  ) {
    final fieldsMap = <String, Set<String>>{};
    final msgsMap = <String, List<String>>{};

    void add(String key, List<String> fields, String msg) {
      final fSet = fieldsMap.putIfAbsent(key, () => <String>{});
      fSet.addAll(fields);
      final mList = msgsMap.putIfAbsent(key, () => <String>[]);
      if (!mList.contains(msg)) mList.add(msg);
    }

    for (final r in rows) {
      if (r.subjectCode.trim().isEmpty) {
        add(r.key, ['subjectCode'], 'Enter subject code.');
      }
      if (r.description.trim().isEmpty) {
        add(r.key, ['description'], 'Enter description.');
      }
      if (r.program.trim().isEmpty) {
        add(r.key, ['program'], 'Enter program.');
      }
      if (r.mode.trim().isEmpty) {
        add(r.key, ['mode'], 'Select mode.');
      }
      final units = int.tryParse(r.units.trim());
      if (units == null || units < 1 || units > 6) {
        add(r.key, ['units'], 'Units must be 1–6.');
      }
      if (parseYearSection(r.yearSection) == null) {
        add(r.key, ['yearSection'], 'Use Yr / section like 1-A.');
      }
      if ((r.mode == 'F2F' || r.mode == 'Hybrid') && r.room.trim().isEmpty) {
        add(r.key, ['room'], 'Room is required for F2F/Hybrid.');
      }
      final days = toDays(r.days);
      final times = toTimes(r.times);
      if (days.isEmpty || days.any((d) => !_shortToFullDay.containsKey(d))) {
        add(r.key, ['days'], 'Enter valid day(s) (e.g. M, T, W, TH, F, S).');
      }
      if (times.isEmpty || times.length != days.length) {
        add(r.key, ['times'], 'Provide one time range per day.');
      }
    }

    for (var i = 0; i < rows.length; i++) {
      final a = rows[i];
      final aSlots = _rowSlots(a);
      for (var j = i + 1; j < rows.length; j++) {
        final b = rows[j];
        final bSlots = _rowSlots(b);
        for (final sa in aSlots) {
          for (final sb in bSlots) {
            if (sa.day != sb.day) continue;
            if (sa.start < sb.end && sa.end > sb.start) {
              add(
                a.key,
                ['days', 'times'],
                'Time overlaps with Row ${j + 1} (${b.subjectCode.isEmpty ? 'row' : b.subjectCode}, ${sa.day}).',
              );
              add(
                b.key,
                ['days', 'times'],
                'Time overlaps with Row ${i + 1} (${a.subjectCode.isEmpty ? 'row' : a.subjectCode}, ${sa.day}).',
              );
            }
          }
        }
      }
    }

    for (final r in rows) {
      final rId = _courseId(r);
      final rSlots = _rowSlots(r);
      for (final saved in current) {
        if (_courseId(saved) == rId) continue;
        for (final sr in rSlots) {
          for (final ss in _rowSlots(saved)) {
            if (sr.day == ss.day && sr.start < ss.end && sr.end > ss.start) {
              add(
                r.key,
                ['days', 'times'],
                'Time overlaps with saved ${saved.subjectCode} ${saved.yearSection} (${sr.day} ${ss.range}).',
              );
            }
          }
        }
      }
    }

    return {
      for (final key in fieldsMap.keys)
        key: RowIssue(fields: fieldsMap[key]!, messages: msgsMap[key]!),
    };
  }

  String _baseUrl() {
    final base = AppEnv.serverUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) throw StateError('SERVER_URL is not set in .env');
    return '$base/professor-allocations/me';
  }

  Map<String, String> _headersAuth() {
    final token = auth.token;
    if (token == null || token.isEmpty) {
      throw StateError('Not signed in');
    }
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Future<({String academicYear, String semester})> getCurrentTerm() async {
    final res = await http
        .get(Uri.parse('${_baseUrl()}/options'), headers: _headersAuth())
        .timeout(const Duration(seconds: 20));
    await _checkStatus(res);
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final term = data['current_term'] as Map<String, dynamic>? ?? const {};
    return (
      academicYear: (term['academic_year'] ?? '').toString(),
      semester: (term['semester'] ?? '1st').toString(),
    );
  }

  Future<MyAllocationsResult> getMyAllocations({
    String? academicYear,
    String? semester,
  }) async {
    final params = <String, String>{
      if (academicYear != null && academicYear.isNotEmpty)
        'academic_year': academicYear,
      if (semester != null && semester.isNotEmpty) 'semester': semester,
    };
    final uri = Uri.parse(_baseUrl())
        .replace(queryParameters: params.isEmpty ? null : params);
    final res = await http
        .get(uri, headers: _headersAuth())
        .timeout(const Duration(seconds: 20));
    await _checkStatus(res);
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (data['items'] as List? ?? const [])
        .map((e) => _allocationToRow(Map<String, dynamic>.from(e as Map)))
        .toList();
    return MyAllocationsResult(
      academicYear: (data['academic_year'] ?? '').toString(),
      semester: (data['semester'] ?? '1st').toString(),
      rows: items,
    );
  }

  /// Returns raw schedule entries from `/professor-allocations/me` for the
  /// attendance calendar, mirroring `fetchAllocatedProfessorCourses` in aris-app.
  Future<List<ScheduledClassItem>> getMyScheduleClasses() async {
    final uri = Uri.parse(_baseUrl()).replace(queryParameters: {'all': 'true'});
    final res = await http
        .get(uri, headers: _headersAuth())
        .timeout(const Duration(seconds: 20));
    await _checkStatus(res);
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final defaultTermStart = data['term_start_date']?.toString().trim();
    final defaultTermEnd = data['term_end_date']?.toString().trim();
    final rawItems = data['items'] as List? ?? const [];
    final result = <ScheduledClassItem>[];

    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final rawItemStart = item['term_start_date']?.toString().trim();
      final rawItemEnd = item['term_end_date']?.toString().trim();
      final termStartDate = (rawItemStart != null && rawItemStart.isNotEmpty)
          ? rawItemStart
          : (defaultTermStart != null && defaultTermStart.isNotEmpty)
          ? defaultTermStart
          : null;
      final termEndDate = (rawItemEnd != null && rawItemEnd.isNotEmpty)
          ? rawItemEnd
          : (defaultTermEnd != null && defaultTermEnd.isNotEmpty)
          ? defaultTermEnd
          : null;
      final courseCode = (item['course_code'] ?? '').toString().toUpperCase();
      final courseTitle = (item['course_title'] ?? '').toString();
      final allocId = (item['id'] ?? '').toString();
      final prog = (item['program_code'] ?? '').toString().toUpperCase();
      final yearLevel = (item['year_level'] ?? '').toString();
      final section = (item['section'] ?? '').toString().toUpperCase();
      final sectionLabel = '$prog $yearLevel-$section'.trim();
      final classType = (item['class_type'] ?? '').toString();
      final roomRaw = item['room']?.toString().trim();
      final room = (roomRaw == null || roomRaw.isEmpty) ? null : roomRaw;

      final schedules = item['schedules'] as List? ?? const [];
      for (final rawSched in schedules) {
        if (rawSched is! Map) continue;
        final sched = Map<String, dynamic>.from(rawSched);
        final rawDay = (sched['day_of_week'] ?? '').toString().trim();
        if (rawDay.isEmpty) continue;
        final fullDay = _shortToFullDay[rawDay.toUpperCase()] ?? rawDay;
        final shortDay =
            (fullDay.length >= 3 ? fullDay.substring(0, 3) : fullDay)
                .toUpperCase();
        final startTime = (sched['start_time'] ?? '').toString();
        final endTime = (sched['end_time'] ?? '').toString();

        result.add(
          ScheduledClassItem(
            id: '$courseCode-$allocId-$shortDay-$startTime',
            courseCode: courseCode,
            courseTitle: courseTitle,
            section: sectionLabel,
            classType: classType,
            room: room,
            dayOfWeek: shortDay,
            startTime: startTime,
            endTime: endTime,
            termStartDate: termStartDate,
            termEndDate: termEndDate,
          ),
        );
      }
    }
    return result;
  }

  Future<({int inserted, int updated})> saveAllocations(
    List<LoadRow> rows,
    String academicYear,
    String semester,
  ) async {
    final payload = {
      'rows': rows.map((r) {
        final ys = parseYearSection(r.yearSection);
        final days = toDays(r.days);
        final times = toTimes(r.times);
        return {
          'program': r.program.trim(),
          'course': r.subjectCode.trim(),
          'course_title': r.description.trim(),
          'course_units': int.tryParse(r.units.trim()) ?? 3,
          'year_level': ys?.year ?? r.yearSection,
          'section': ys?.section ?? r.yearSection,
          'academic_year': academicYear,
          'semester': semester,
          'class_type': r.mode.isEmpty ? 'F2F' : r.mode,
          'room': r.room.trim().isEmpty ? null : r.room.trim(),
          'schedules': [
            for (var i = 0; i < days.length; i++)
              {
                'day_of_week': _shortToFullDay[days[i]] ?? days[i],
                'start_time': to24HourTime(
                  (i < times.length
                          ? times[i]
                          : (times.isNotEmpty ? times[0] : ''))
                      .split('-')
                      .first,
                ),
              },
          ],
        };
      }).toList(),
      'import_only_valid': false,
    };

    final res = await http
        .post(
          Uri.parse('${_baseUrl()}/import'),
          headers: _headersAuth(),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 30));
    await _checkStatus(res);
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return (
      inserted: (data['inserted'] as num?)?.toInt() ?? 0,
      updated: (data['updated'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> deleteAllocation(String id) async {
    final res = await http
        .delete(Uri.parse('${_baseUrl()}/$id'), headers: _headersAuth())
        .timeout(const Duration(seconds: 20));
    await _checkStatus(res);
  }

  LoadRow _allocationToRow(Map<String, dynamic> item) {
    final schedules = (item['schedules'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return LoadRow(
      key: nextKey(),
      id: item['id']?.toString(),
      subjectCode: (item['course_code'] ?? '').toString(),
      description: (item['course_title'] ?? '').toString(),
      units: (item['course_units'] ?? '').toString(),
      yearSection: '${item['year_level'] ?? ''}-${item['section'] ?? ''}',
      program: (item['program_code'] ?? '').toString(),
      days: schedules
          .map((s) {
            final d = (s['day_of_week'] ?? '').toString();
            return _fullToShortDay[d] ?? d;
          })
          .join(' / '),
      times: schedules
          .map((s) => '${s['start_time'] ?? ''}-${s['end_time'] ?? ''}')
          .join(', '),
      room: (item['room'] ?? '').toString(),
      mode: (item['class_type'] ?? '').toString(),
    );
  }

  Future<void> _checkStatus(http.Response res) async {
    if (res.statusCode == 401) {
      await auth.signOut();
      throw Exception('Session expired. Please sign in again.');
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw Exception(_formatErrorBody(res.body, res.statusCode));
  }

  static String _simplifyMessage(String msg) {
    final m = msg.trim();
    final overlapRow = RegExp(
      r'^Professor .+ has an overlapping class (.+?) on (\w+) in submitted row (\d+)\.?$',
      caseSensitive: false,
    ).firstMatch(m);
    if (overlapRow != null) {
      return 'Time overlaps with Row ${overlapRow.group(3)} (${overlapRow.group(1)}, ${overlapRow.group(2)}).';
    }
    final alreadyTeaches = RegExp(
      r'^Professor .+ already teaches (.+?) on (\w+) (.+?)\.?$',
      caseSensitive: false,
    ).firstMatch(m);
    if (alreadyTeaches != null) {
      return 'Time overlaps with saved schedule (${alreadyTeaches.group(1)}, ${alreadyTeaches.group(2)} ${alreadyTeaches.group(3)}).';
    }
    final roomDb = RegExp(
      r'^Room (.+?) is already booked for (.+?) on (\w+) (.+?)\.?$',
      caseSensitive: false,
    ).firstMatch(m);
    if (roomDb != null) {
      return 'Room ${roomDb.group(1)} is already used by ${roomDb.group(2)} (${roomDb.group(3)} ${roomDb.group(4)}).';
    }
    final roomRow = RegExp(
      r'^Room (.+?) conflicts with (.+?) in submitted row (\d+) on (\w+) (.+?)\.?$',
      caseSensitive: false,
    ).firstMatch(m);
    if (roomRow != null) {
      return 'Room ${roomRow.group(1)} conflicts with Row ${roomRow.group(3)} (${roomRow.group(2)}, ${roomRow.group(4)} ${roomRow.group(5)}).';
    }
    return m;
  }

  static String _formatErrorBody(String body, int statusCode) {
    try {
      final data = jsonDecode(body);
      if (data is Map<String, dynamic>) {
        final errors = data['errors'];
        if (errors is List && errors.isNotEmpty) {
          final lines = <String>[];
          for (final raw in errors) {
            if (raw is! Map) continue;
            final rowIndex = raw['index'];
            final msgs = <String>[];
            final fieldErrors = raw['errors'];
            if (fieldErrors is Map) {
              for (final v in fieldErrors.values) {
                if (v is List) {
                  msgs.addAll(v.map((e) => e.toString()));
                }
              }
            }
            for (final key in const ['schedule_conflicts', 'room_conflicts']) {
              final list = raw[key];
              if (list is List) {
                for (final c in list) {
                  if (c is Map && c['message'] != null) {
                    msgs.add(c['message'].toString());
                  }
                }
              }
            }
            final unique = <String>{
              for (final m in msgs)
                if (_simplifyMessage(m).isNotEmpty) _simplifyMessage(m),
            };
            if (unique.isNotEmpty) {
              lines.add('Row $rowIndex: ${unique.join(' ')}');
            }
          }
          if (lines.isNotEmpty) return lines.join('\n');
        }
        final msg = data['message'];
        if (msg is List) return msg.join(', ');
        if (msg != null) return msg.toString();
      }
    } catch (_) {
      // Fallback to status code below.
    }
    return 'Request failed ($statusCode).';
  }
}
