import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

String encodeAnkiFlashcards(Iterable<Map<String, dynamic>> cards) {
  String field(String text) {
    final escaped = const HtmlEscape().convert(
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceAll('\t', ' '),
    );
    final lines = escaped.replaceAll('\n', '<br>');
    return '<span>$lines</span>';
  }

  final output = StringBuffer('#separator:tab\n#html:true\n#columns:Front\tBack\n');
  for (final card in cards) {
    final front = card['front'];
    final back = card['back'];
    if (front is! String || back is! String || front.trim().isEmpty ||
        back.trim().isEmpty) {
      throw const FormatException('A flashcard is missing its front or back.');
    }
    output.writeln([field(front), field(back)].join('\t'));
  }
  return output.toString();
}

Future<bool> saveAnkiFlashcards(String exam, List<Map<String, dynamic>> cards) async {
  final text = encodeAnkiFlashcards(cards);
  final filename = 'medflux-$exam-flashcards.tsv';
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    const picker = MethodChannel('qynx/recovery_file');
    final saved = await picker.invokeMethod<bool>('saveAnki', {
      'filename': filename,
      'data': text,
    });
    return saved == true;
  }
  final file = XFile.fromData(
    utf8.encode(text), name: filename, mimeType: 'text/tab-separated-values',
  );
  if (kIsWeb) {
    await file.saveTo(filename);
    return true;
  }
  final location = await getSaveLocation(suggestedName: filename);
  if (location == null) return false;
  await file.saveTo(location.path);
  return true;
}
