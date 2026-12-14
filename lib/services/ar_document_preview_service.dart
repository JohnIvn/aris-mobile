import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../models/history_record.dart';
import 'app_env.dart';
import 'auth_service.dart';

sealed class DocxBlock {
  const DocxBlock();
}

class DocxParagraphBlock extends DocxBlock {
  final String text;
  final bool bold;
  final String align; // 'left' | 'center' | 'right'
  final double fontSize;

  const DocxParagraphBlock({
    required this.text,
    this.bold = false,
    this.align = 'left',
    this.fontSize = 12,
  });
}

class DocxTableCell {
  final String text;
  final bool bold;
  final String align;
  final bool shaded;

  const DocxTableCell({
    required this.text,
    this.bold = false,
    this.align = 'left',
    this.shaded = false,
  });
}

class DocxTableBlock extends DocxBlock {
  final List<List<DocxTableCell>> rows;

  const DocxTableBlock(this.rows);
}

class DocxImageBlock extends DocxBlock {
  final Uint8List bytes;

  const DocxImageBlock(this.bytes);
}

class DocxPageBreakBlock extends DocxBlock {
  const DocxPageBreakBlock();
}

class ArDocumentPreviewResult {
  final String fileName;
  final bool generatedFromTemplate;
  final List<DocxBlock> blocks;

  const ArDocumentPreviewResult({
    required this.fileName,
    required this.generatedFromTemplate,
    required this.blocks,
  });
}

class ArDocumentPreviewService {
  static String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static String _prefillValue(String tag, HistoryRecord r) {
    switch (_norm(tag)) {
      case 'period':
      case 'reportingperiod':
        return r.period;
      case 'name':
      case 'facultyname':
      case 'submittedby':
        return r.facultyName;
      case 'facultynumber':
      case 'facultyno':
      case 'facultyid':
      case 'employeeid':
        return r.facultyNumber;
      case 'college':
      case 'department':
      case 'office':
      case 'officedepartment':
      case 'collegedepartment':
      case 'school':
        return r.college;
      case 'notes':
      case 'remarks':
      case 'remarksnotes':
        return r.notes ?? '';
      default:
        return '';
    }
  }

  static String _replaceTags(String text, HistoryRecord record) {
    return text.replaceAllMapped(RegExp(r'\{([^{}\n]+)\}'), (m) {
      final tag = m.group(1)?.trim() ?? '';
      if (tag.isEmpty || '#/^@&!'.contains(tag[0])) return '';
      return _prefillValue(tag, record);
    });
  }

  static Future<Uint8List> _fetchMainArTemplate(AuthService auth) async {
    final base = AppEnv.serverUrl.replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) {
      throw StateError('SERVER_URL is not set in .env');
    }
    final headers = <String, String>{'Accept': 'application/json'};
    final token = auth.token;
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final uri = Uri.parse('$base/reports/formats/ar/main');
    final res = await http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('No main AR template available (${res.statusCode})');
    }
    final decoded = jsonDecode(res.body);
    final content = (decoded is Map) ? decoded['content']?.toString() : null;
    if (content == null || content.isEmpty) {
      throw Exception('Main AR template is empty');
    }
    return base64Decode(content);
  }

  static Future<ArDocumentPreviewResult> loadPreview(
    HistoryRecord record,
    AuthService auth,
  ) async {
    final fileName =
        (record.exportFileName != null && record.exportFileName!.isNotEmpty)
        ? record.exportFileName!
        : '${record.reference}.docx';

    final attached = record.exportFileContent;
    if (attached != null && attached.isNotEmpty) {
      final bytes = base64Decode(attached);
      final blocks = _parseDocx(bytes, record, replacePlaceholders: false);
      return ArDocumentPreviewResult(
        fileName: fileName,
        generatedFromTemplate: false,
        blocks: blocks,
      );
    }

    if (record.type == 'DTR') {
      throw Exception(
        'No generated DTR document is attached to this submission.',
      );
    }

    final templateBytes = await _fetchMainArTemplate(auth);
    final templateBlocks = _parseDocx(
      templateBytes,
      record,
      replacePlaceholders: true,
    );
    final appended = _buildArPageBlocks(record);

    return ArDocumentPreviewResult(
      fileName: fileName,
      generatedFromTemplate: true,
      blocks: [
        ...templateBlocks,
        if (templateBlocks.isNotEmpty) const DocxPageBreakBlock(),
        ...appended,
      ],
    );
  }

  static List<DocxBlock> _parseDocx(
    Uint8List bytes,
    HistoryRecord record, {
    required bool replacePlaceholders,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final docFile = archive.findFile('word/document.xml');
    if (docFile == null) {
      throw Exception('Invalid .docx file: missing word/document.xml');
    }

    // Map relationship IDs to media bytes for inline images
    final relImages = <String, Uint8List>{};
    final relsFile = archive.findFile('word/_rels/document.xml.rels');
    if (relsFile != null) {
      try {
        final relsXml = XmlDocument.parse(
          utf8.decode(relsFile.content as List<int>),
        );
        for (final rel in relsXml.findAllElements('Relationship')) {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null) {
            final normalized = target.startsWith('/')
                ? target.substring(1)
                : 'word/${target.replaceFirst(RegExp(r'^\./'), '')}';
            final media = archive.findFile(normalized);
            if (media != null) {
              relImages[id] = Uint8List.fromList(media.content as List<int>);
            }
          }
        }
      } catch (_) {}
    }

    final xmlDoc = XmlDocument.parse(utf8.decode(docFile.content as List<int>));
    final body = xmlDoc.findAllElements('w:body').firstOrNull;
    if (body == null) return const [];

    final blocks = <DocxBlock>[];
    for (final node in body.children.whereType<XmlElement>()) {
      if (node.name.qualified == 'w:p') {
        _parseParagraphNode(
          node,
          record,
          relImages,
          blocks,
          replacePlaceholders: replacePlaceholders,
        );
      } else if (node.name.qualified == 'w:tbl') {
        blocks.add(
          _parseTableNode(
            node,
            record,
            replacePlaceholders: replacePlaceholders,
          ),
        );
      }
    }
    return blocks;
  }

  static void _parseParagraphNode(
    XmlElement p,
    HistoryRecord record,
    Map<String, Uint8List> relImages,
    List<DocxBlock> out, {
    required bool replacePlaceholders,
  }) {
    final hasPageBreak =
        p.findAllElements('w:pageBreakBefore').isNotEmpty ||
        p
            .findAllElements('w:br')
            .any((br) => br.getAttribute('w:type') == 'page');
    if (hasPageBreak && out.isNotEmpty) {
      out.add(const DocxPageBreakBlock());
    }

    for (final blip in p.findAllElements('a:blip')) {
      final rId = blip.getAttribute('r:embed');
      if (rId != null && relImages.containsKey(rId)) {
        out.add(DocxImageBlock(relImages[rId]!));
      }
    }

    final rawText = p.findAllElements('w:t').map((t) => t.innerText).join();
    final text = replacePlaceholders ? _replaceTags(rawText, record) : rawText;
    if (text.trim().isEmpty) return;

    final jc = p.findAllElements('w:jc').firstOrNull?.getAttribute('w:val');
    final align = jc == 'center'
        ? 'center'
        : jc == 'right'
        ? 'right'
        : 'left';
    final bold = p.findAllElements('w:b').isNotEmpty;
    final szVal = p.findAllElements('w:sz').firstOrNull?.getAttribute('w:val');
    final pt = szVal != null ? (double.tryParse(szVal) ?? 22) / 2.0 : 11.0;

    out.add(
      DocxParagraphBlock(
        text: text.trim(),
        bold: bold,
        align: align,
        fontSize: pt.clamp(9.5, 16.0),
      ),
    );
  }

  static DocxTableBlock _parseTableNode(
    XmlElement tbl,
    HistoryRecord record, {
    required bool replacePlaceholders,
  }) {
    final rows = <List<DocxTableCell>>[];
    for (final tr in tbl.childElements.where(
      (e) => e.name.qualified == 'w:tr',
    )) {
      final cells = <DocxTableCell>[];
      for (final tc in tr.childElements.where(
        (e) => e.name.qualified == 'w:tc',
      )) {
        final paragraphs = tc.childElements
            .where((e) => e.name.qualified == 'w:p')
            .map((p) => p.findAllElements('w:t').map((t) => t.innerText).join())
            .where((t) => t.trim().isNotEmpty)
            .join('\n');
        final text = replacePlaceholders
            ? _replaceTags(paragraphs, record)
            : paragraphs;
        final bold = tc.findAllElements('w:b').isNotEmpty;
        final shd = tc
            .findAllElements('w:shd')
            .firstOrNull
            ?.getAttribute('w:fill');
        final shaded =
            shd != null && shd.isNotEmpty && shd != 'auto' && shd != 'FFFFFF';
        final jc = tc
            .findAllElements('w:jc')
            .firstOrNull
            ?.getAttribute('w:val');
        final align = jc == 'center'
            ? 'center'
            : jc == 'right'
            ? 'right'
            : 'left';

        cells.add(
          DocxTableCell(
            text: text.trim().isEmpty ? ' ' : text.trim(),
            bold: bold,
            align: align,
            shaded: shaded,
          ),
        );
      }
      if (cells.isNotEmpty) rows.add(cells);
    }
    return DocxTableBlock(rows);
  }

  static String _formatHeldDates(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '—';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final formatted = raw
        .split(',')
        .map((d) => d.trim())
        .where((d) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d))
        .map((d) {
          final p = d.split('-').map(int.parse).toList();
          return '${months[p[1] - 1]} ${p[2]}, ${p[0]}';
        })
        .toList();
    return formatted.isNotEmpty ? formatted.join('; ') : raw;
  }

  static List<DocxBlock> _buildArPageBlocks(HistoryRecord r) {
    final out = <DocxBlock>[
      const DocxParagraphBlock(
        text: 'ACCOMPLISHMENT REPORT',
        bold: true,
        align: 'center',
        fontSize: 14,
      ),
      DocxParagraphBlock(
        text: r.period,
        bold: true,
        align: 'center',
        fontSize: 11,
      ),
      DocxParagraphBlock(
        text: 'Faculty Name: ${r.facultyName}',
        bold: false,
        fontSize: 11,
      ),
      DocxParagraphBlock(
        text: 'Faculty #: ${r.facultyNumber}',
        bold: false,
        fontSize: 11,
      ),
      DocxParagraphBlock(
        text: 'College / Department: ${r.college}',
        bold: false,
        fontSize: 11,
      ),
    ];

    for (var i = 0; i < r.tables.length; i++) {
      final tbl = r.tables[i];
      final held = _formatHeldDates(tbl.datesHeld ?? tbl.meta);
      final scheduleRows = <List<DocxTableCell>>[
        [
          DocxTableCell(
            text: 'COURSE ${i + 1}',
            bold: true,
            align: 'center',
            shaded: true,
          ),
          DocxTableCell(text: tbl.title.toUpperCase(), bold: true),
        ],
        const [
          DocxTableCell(
            text: 'Code',
            bold: true,
            align: 'center',
            shaded: true,
          ),
          DocxTableCell(
            text: 'Program, Year & Section',
            bold: true,
            align: 'center',
            shaded: true,
          ),
          DocxTableCell(
            text: 'Units',
            bold: true,
            align: 'center',
            shaded: true,
          ),
          DocxTableCell(
            text: 'Days',
            bold: true,
            align: 'center',
            shaded: true,
          ),
          DocxTableCell(
            text: 'Time',
            bold: true,
            align: 'center',
            shaded: true,
          ),
          DocxTableCell(
            text: 'Campus',
            bold: true,
            align: 'center',
            shaded: true,
          ),
        ],
        ...tbl.rows.map(
          (row) => row
              .take(6)
              .map((c) => DocxTableCell(text: c, align: 'center'))
              .toList(),
        ),
        [DocxTableCell(text: 'Classes held: $held', shaded: true)],
      ];
      out.add(DocxTableBlock(scheduleRows));

      out.add(
        DocxTableBlock([
          [
            const DocxTableCell(
              text: 'Topics Discussed',
              bold: true,
              shaded: true,
            ),
            DocxTableCell(text: tbl.topics ?? r.topics ?? '—'),
          ],
          [
            const DocxTableCell(
              text: 'Task/Activity Description',
              bold: true,
              shaded: true,
            ),
            DocxTableCell(text: tbl.tasks ?? r.tasks ?? '—'),
          ],
        ]),
      );
    }

    if (r.notes != null && r.notes!.trim().isNotEmpty) {
      out.add(
        DocxParagraphBlock(
          text: 'Remarks & Notes: ${r.notes!.trim()}',
          fontSize: 11,
        ),
      );
    }
    return out;
  }
}
