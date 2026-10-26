import 'package:flutter/material.dart';
import 'package:html/parser.dart' as parser;

/// The HTML package interprets percentage table/cell widths as pixel lengths.
/// Drop only those layout hints; keep every cell, span, image and text intact.
String normalizeStudyTables(String source) {
  if (!source.toLowerCase().contains('<table')) return source;
  final document = parser.parseFragment(source);
  for (final element in document.querySelectorAll('table,td,th')) {
    final width = element.attributes['width'];
    if (width != null && width.contains('%')) element.attributes.remove('width');
    final style = element.attributes['style'];
    if (style != null) {
      element.attributes['style'] = style.split(';').where((declaration) {
        final colon = declaration.indexOf(':');
        if (colon < 0) return true;
        return !(declaration.substring(0,colon).trim().toLowerCase() == 'width' &&
            declaration.substring(colon+1).contains('%'));
      }).join(';');
    }
  }
  return document.outerHtml;
}

class StudyTableViewport extends StatelessWidget {
  const StudyTableViewport({required this.child,super.key});
  final Widget child;
  @override Widget build(BuildContext context) => LayoutBuilder(builder:(context,constraints) {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : MediaQuery.sizeOf(context).width;
    return SingleChildScrollView(scrollDirection:Axis.horizontal,
      child:ConstrainedBox(constraints:BoxConstraints(minWidth:width),child:child));
  });
}
