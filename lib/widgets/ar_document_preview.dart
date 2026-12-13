import 'package:flutter/material.dart';

import '../models/history_record.dart';
import '../services/ar_document_preview_service.dart';
import '../services/auth_scope.dart';
import '../theme/app_colors.dart';
import '../theme/theme_scope.dart';
import 'section_card.dart';

enum _PreviewMode { mobile, printed }

class ArDocumentPreview extends StatefulWidget {
  final HistoryRecord record;

  const ArDocumentPreview({super.key, required this.record});

  @override
  State<ArDocumentPreview> createState() => _ArDocumentPreviewState();
}

class _ArDocumentPreviewState extends State<ArDocumentPreview> {
  Future<ArDocumentPreviewResult>? _future;
  bool _initialized = false;
  _PreviewMode _mode = _PreviewMode.mobile;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final auth = AuthScope.of(context);
      _future = ArDocumentPreviewService.loadPreview(widget.record, auth);
    }
  }

  void _reload() {
    final auth = AuthScope.of(context);
    setState(() {
      _future = ArDocumentPreviewService.loadPreview(widget.record, auth);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Document Preview',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              FutureBuilder<ArDocumentPreviewResult>(
                future: _future,
                builder: (context, snap) {
                  if (!snap.hasData) return const SizedBox.shrink();
                  return TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _FullScreenDocxPreview(
                            result: snap.data!,
                            initialMode: _mode,
                          ),
                        ),
                      );
                    },
                    icon: Icon(
                      Icons.fullscreen_rounded,
                      size: 18,
                      color: colors.accentActive,
                    ),
                    label: Text(
                      'Full Screen',
                      style: TextStyle(
                        color: colors.accentActive,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          FutureBuilder<ArDocumentPreviewResult>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.border.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: colors.accentActive,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Loading document preview...',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                );
              }

              if (snap.hasError) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: colors.error.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        snap.error.toString().replaceFirst('Exception: ', ''),
                        style: TextStyle(color: colors.error, fontSize: 12.5),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: _reload,
                        child: Text(
                          'Retry',
                          style: TextStyle(color: colors.accentActive),
                        ),
                      ),
                    ],
                  ),
                );
              }

              final result = snap.data!;
              final previewMaxHeight = (MediaQuery.sizeOf(context).height * 0.48)
                  .clamp(260.0, 440.0);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          result.generatedFromTemplate
                              ? '${result.fileName} · Generated from main AR template'
                              : result.fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      _ViewModeToggle(
                        mode: _mode,
                        colors: colors,
                        onChanged: (m) => setState(() => _mode = m),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    constraints: BoxConstraints(maxHeight: previewMaxHeight),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5E9E6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colors.border.withValues(alpha: 0.6),
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(10),
                      child: _mode == _PreviewMode.printed
                          ? _PrintedDocumentBody(blocks: result.blocks)
                          : _PaperDocumentBody(blocks: result.blocks),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _FullScreenDocxPreview extends StatefulWidget {
  final ArDocumentPreviewResult result;
  final _PreviewMode initialMode;

  const _FullScreenDocxPreview({
    required this.result,
    required this.initialMode,
  });

  @override
  State<_FullScreenDocxPreview> createState() => _FullScreenDocxPreviewState();
}

class _FullScreenDocxPreviewState extends State<_FullScreenDocxPreview> {
  late _PreviewMode _mode = widget.initialMode;

  @override
  Widget build(BuildContext context) {
    final colors = ThemeScope.colorsOf(context);
    return Scaffold(
      backgroundColor: const Color(0xFFE5E9E6),
      appBar: AppBar(
        backgroundColor: colors.canvas,
        elevation: 0,
        title: Text(
          widget.result.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.text,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: _ViewModeToggle(
                mode: _mode,
                colors: colors,
                onChanged: (m) => setState(() => _mode = m),
              ),
            ),
          ),
        ],
      ),
      body: InteractiveViewer(
        minScale: 0.7,
        maxScale: 4.0,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: _mode == _PreviewMode.printed
              ? _PrintedDocumentBody(blocks: widget.result.blocks)
              : _PaperDocumentBody(blocks: widget.result.blocks),
        ),
      ),
    );
  }
}

class _ViewModeToggle extends StatelessWidget {
  final _PreviewMode mode;
  final AppColors colors;
  final ValueChanged<_PreviewMode> onChanged;

  const _ViewModeToggle({
    required this.mode,
    required this.colors,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.bgSecondary,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _option(
            label: 'Mobile',
            icon: Icons.smartphone_rounded,
            selected: mode == _PreviewMode.mobile,
            onTap: () => onChanged(_PreviewMode.mobile),
          ),
          _option(
            label: 'Printed',
            icon: Icons.description_outlined,
            selected: mode == _PreviewMode.printed,
            onTap: () => onChanged(_PreviewMode.printed),
          ),
        ],
      ),
    );
  }

  Widget _option({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? colors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? colors.accentActive : colors.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: selected ? colors.text : colors.textSecondary,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

TextAlign _docxTextAlign(String align) {
  switch (align) {
    case 'center':
      return TextAlign.center;
    case 'right':
      return TextAlign.right;
    default:
      return TextAlign.left;
  }
}

Widget _buildDocxImage(DocxImageBlock block, {double? maxHeight}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Center(
      child: Image.memory(
        block.bytes,
        height: maxHeight,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    ),
  );
}

Widget _buildDocxParagraph(DocxParagraphBlock block) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      block.text,
      textAlign: _docxTextAlign(block.align),
      style: TextStyle(
        color: const Color(0xFF111C14),
        fontSize: block.fontSize,
        fontWeight: block.bold ? FontWeight.w700 : FontWeight.w400,
        height: 1.35,
      ),
    ),
  );
}

Widget _buildDocxCell(
  DocxTableCell cell, {
  BoxConstraints? constraints,
  double fontSize = 10.5,
}) {
  return Container(
    constraints: constraints,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(
      color: cell.shaded ? const Color(0xFFF2F4F3) : Colors.white,
      border: Border.all(color: const Color(0xFF222222), width: 0.6),
    ),
    child: Text(
      cell.text,
      textAlign: _docxTextAlign(cell.align),
      style: TextStyle(
        color: const Color(0xFF111C14),
        fontSize: fontSize,
        fontWeight: cell.bold ? FontWeight.w700 : FontWeight.w400,
      ),
    ),
  );
}

class _PaperDocumentBody extends StatelessWidget {
  final List<DocxBlock> blocks;

  const _PaperDocumentBody({required this.blocks});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: blocks.map(_renderBlock).toList(),
      ),
    );
  }

  Widget _renderBlock(DocxBlock block) {
    switch (block) {
      case DocxPageBreakBlock():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              const Expanded(child: Divider(color: Color(0xFFD7E0D9))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'PAGE BREAK',
                  style: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: Color(0xFFD7E0D9))),
            ],
          ),
        );
      case DocxImageBlock():
        return _buildDocxImage(block);
      case DocxParagraphBlock():
        return _buildDocxParagraph(block);
      case DocxTableBlock():
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: block.rows.map((row) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: row
                      .map(
                        (cell) => _buildDocxCell(
                          cell,
                          constraints: const BoxConstraints(
                            minWidth: 72,
                            maxWidth: 220,
                          ),
                        ),
                      )
                      .toList(),
                );
              }).toList(),
            ),
          ),
        );
    }
  }
}

/// Renders the document as fixed-width print sheets (A4/Letter proportions)
/// split at page breaks and scaled proportionally to fit the mobile viewport.
class _PrintedDocumentBody extends StatelessWidget {
  static const double _pageWidth = 680;
  static const double _pageMinHeight = 880;

  final List<DocxBlock> blocks;

  const _PrintedDocumentBody({required this.blocks});

  List<List<DocxBlock>> _splitIntoPages() {
    final pages = <List<DocxBlock>>[];
    var current = <DocxBlock>[];
    for (final block in blocks) {
      if (block is DocxPageBreakBlock) {
        if (current.isNotEmpty) {
          pages.add(current);
          current = <DocxBlock>[];
        }
      } else {
        current.add(block);
      }
    }
    if (current.isNotEmpty) pages.add(current);
    if (pages.isEmpty) pages.add(const []);
    return pages;
  }

  @override
  Widget build(BuildContext context) {
    final pages = _splitIntoPages();
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: _pageWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < pages.length; i++) ...[
                _buildSheet(
                  pages[i],
                  pageNumber: i + 1,
                  totalPages: pages.length,
                ),
                if (i < pages.length - 1) const SizedBox(height: 18),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSheet(
    List<DocxBlock> pageBlocks, {
    required int pageNumber,
    required int totalPages,
  }) {
    return Container(
      width: _pageWidth,
      constraints: const BoxConstraints(minHeight: _pageMinHeight),
      padding: const EdgeInsets.fromLTRB(44, 48, 44, 36),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2),
        border: Border.all(color: const Color(0xFFD0D7D2), width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: pageBlocks.map(_renderPrintedBlock).toList(),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Page $pageNumber of $totalPages',
                style: TextStyle(
                  color: Colors.grey.shade500,
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _renderPrintedBlock(DocxBlock block) {
    switch (block) {
      case DocxPageBreakBlock():
        return const SizedBox.shrink();
      case DocxImageBlock():
        return _buildDocxImage(block, maxHeight: 160);
      case DocxParagraphBlock():
        return _buildDocxParagraph(block);
      case DocxTableBlock():
        return Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: block.rows.map((row) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: row
                      .map(
                        (cell) => Expanded(
                          child: _buildDocxCell(cell, fontSize: 10),
                        ),
                      )
                      .toList(),
                ),
              );
            }).toList(),
          ),
        );
    }
  }
}
