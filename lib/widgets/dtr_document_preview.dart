import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/history_record.dart';
import 'ar_document_preview.dart';

class DtrDocumentPreview extends StatelessWidget {
  final HistoryRecord record;
  final bool fullScreen;

  const DtrDocumentPreview({
    super.key,
    required this.record,
    this.fullScreen = false,
  });

  @override
  Widget build(BuildContext context) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      final preview = ArDocumentPreview(record: record);
      return fullScreen ? ListView(children: [preview]) : preview;
    }

    final content = record.exportFileContent;
    if (content == null || content.isEmpty) {
      return const Center(
        child: Text('No generated DTR document is attached.'),
      );
    }
    final viewer = _DtrPages(key: ValueKey(content), content: content);
    if (fullScreen) return viewer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Document Preview')),
            TextButton.icon(
              icon: const Icon(Icons.fullscreen),
              label: const Text('Full Screen'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(record.exportFileName ?? 'DTR')),
                    body: SafeArea(
                      child: DtrDocumentPreview(
                        record: record,
                        fullScreen: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.48,
          child: viewer,
        ),
      ],
    );
  }
}

class _DtrPages extends StatefulWidget {
  final String content;

  const _DtrPages({super.key, required this.content});

  @override
  State<_DtrPages> createState() => _DtrPagesState();
}

class _DtrPagesState extends State<_DtrPages> {
  final _controller = WebViewController();
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              request.url.endsWith('/assets/dtr_preview/index.html') &&
                  Uri.tryParse(request.url)?.scheme == 'file'
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (_) async {
            if (!mounted) return;
            try {
              await _controller.runJavaScript(
                'void renderDocument(${jsonEncode(widget.content)})',
              );
            } catch (_) {
              if (mounted) setState(() => _failed = true);
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() => _failed = true);
            }
          },
        ),
      );
      await _controller.loadFlutterAsset('assets/dtr_preview/index.html');
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => _failed
      ? const Center(child: Text('Unable to display this DTR document.'))
      : WebViewWidget(controller: _controller);
}
