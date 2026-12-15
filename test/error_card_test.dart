import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/error_card.dart';
import 'package:qynx_qbank/src/data/reading_cards.dart';
void main(){
 test('topics round trip and older cards remain visible',(){
  expect(topicOf('[Review: Renal]\nanswer'), 'Renal');
  expect(topicOf('older card'),'Other');
  expect(inferTopic('glomerular injury'),'Renal');
 });
 test('draft masks a selected answer',(){
  final d=readingCards('<p>Example with a selected answer and extra context.</p>', 'selected answer','Example').first;
  expect(d.front, isNot(contains('selected answer')));
  expect(d.back,'selected answer');
 });
}
