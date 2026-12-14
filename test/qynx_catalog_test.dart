import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:qynx_qbank/src/data/clinical_reference.dart';
import 'package:qynx_qbank/src/data/qynx_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/domain/qynx_catalog.dart';

class _ReadingApi implements QynxApi {
  final calls = <String>[];
  @override
  Future<Uint8List> readingEntry(String key) async {
    calls.add(key);
    final entries = <String,Object>{
      'catalog': {'date':'fixture','sources':['Sample'],'paths':[],
        'articles':{'42':['Sample topic',0,[],1]}, 'counts':{'42':12}},
      'q7': [20,1,['42']],
      'a42': [['Section','Example']],
      't42': List.generate(12,(i)=>i+1),
    };
    return Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(entries[key]!))));
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('opening an article from one question loads all linked questions once', () async {
    final api = _ReadingApi();
    final book = (await BoardLibrary.open('fixture',api,7))!;
    expect(book.forItem(7)!.links,['42']);
    await book.article(book.byId['42']!);
    expect(book.forTopic('42'),List.generate(12,(i)=>i+1));
    await book.linkedIds('42');
    expect(api.calls,['catalog','q7','a42','t42']);
  });
  test('Biostatistics scopes systems to four real groups and 121 questions', () {
    final catalog = QynxCatalog({
      'systems': [
        {'id': 1011, 'name': 'Biostatistics & Epidemiology (Epidemiology and population health)', 'questionCount': 31},
        {'id': 1012, 'name': 'Biostatistics & Epidemiology (Measures and distribution of data)', 'questionCount': 11},
        {'id': 1014, 'name': 'Biostatistics & Epidemiology (Probability and principles of testing)', 'questionCount': 23},
        {'id': 1015, 'name': 'Biostatistics & Epidemiology (Study design and interpretation)', 'questionCount': 55},
        {'id': 1036, 'name': 'Endocrine, Diabetes & Metabolism (Diabetes mellitus)', 'questionCount': 80},
        {'id': 1072, 'name': 'Hematology & Oncology (Principles of oncology)', 'questionCount': 30},
        {'id': 1168, 'name': 'Social Sciences (Ethics/Legal/Professional) (System based-practice and quality improvement)', 'questionCount': 12},
        {'id': 99, 'name': 'Cardiovascular System (Coronary disease)', 'questionCount': 418},
      ],
      'subjectSystemCounts': [
        for (final row in [[1011,30],[1012,11],[1014,23],[1015,54],[1036,1],[1072,1],[1168,1]])
          {'subjectId': 4, 'systemId': row[0], 'questionCount': row[1]},
        {'subjectId': 1, 'systemId': 99, 'questionCount': 9},
        {'subjectId': 1, 'systemId': 1036, 'questionCount': 2},
      ],
    });
    expect(catalog.groups({4}).length, 4);
    expect(catalog.groups({4}).containsKey('Cardiovascular System'), false);
    expect(catalog.available({4}, {}), 121);
    expect(catalog.available({4}, {1011,1012,1014,1015}), 118);
    expect(catalog.available({1,4}, {}), 132);
    expect(catalog.systemCounts({1,4})[1036], 3);
    expect(catalog.groups({1}).containsKey('Biostatistics & Epidemiology'), false);
  });
}
