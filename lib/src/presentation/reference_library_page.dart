import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_html_table/flutter_html_table.dart';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/presentation/widgets/study_table_viewport.dart';

class BoardSection extends StatelessWidget {
  const BoardSection({required this.book, required this.markup, required this.size,
    required this.spacing, required this.ink, super.key});
  final BoardLibrary book;
  final String markup;
  final double size, spacing;
  final Color ink;

  @override
  Widget build(BuildContext context) => Html(
    data: markup,
    style: {
      'body': Style(fontSize: FontSize(16 * size), color: ink,
        lineHeight: LineHeight(spacing)),
      'th': Style(backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        color: Theme.of(context).colorScheme.onPrimaryContainer),
      'td': Style(padding: HtmlPaddings.all(6)),
    },
    extensions: [
      TagWrapExtension(tagsToWrap: {'table'}, builder: (child) => StudyTableViewport(child: child)),
      TableHtmlExtension(),
      TagExtension(tagsToExtend: {'img'}, builder: (node) {
        final src = node.attributes['src'] ?? '';
        if (!src.startsWith('board:')) return const SizedBox.shrink();
        return _BoardImage(key: ValueKey(src), book: book,
          imageId: src.substring(6), label: node.attributes['alt'] ?? 'Article image');
      }),
    ],
  );
}

class _BoardImage extends StatefulWidget {
  const _BoardImage({required this.book, required this.imageId, required this.label, super.key});
  final BoardLibrary book;
  final String imageId, label;
  @override
  State<_BoardImage> createState() => _BoardImageState();
}

class _BoardImageState extends State<_BoardImage> {
  late final _bytes = widget.book.image(widget.imageId);
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) {
      final bytes = snapshot.data;
      final fallback = Text('Image unavailable · ${widget.label}');
      if (snapshot.hasError) return fallback;
      if (bytes == null) return const LinearProgressIndicator();
      final image = Image.memory(bytes, semanticLabel: widget.label,
        fit: BoxFit.contain, errorBuilder: (_, _, _) => fallback);
      return InkWell(
        onTap: () => showDialog<void>(context: context, builder: (dialog) =>
          Dialog.fullscreen(child: Scaffold(appBar: AppBar(
            leading: CloseButton(onPressed: () => Navigator.pop(dialog))),
            body: Center(child: InteractiveViewer(maxScale: 6, child: image))))),
        child: image,
      );
    },
  );
}
