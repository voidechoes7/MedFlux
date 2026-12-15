import 'package:qynx_qbank/src/data/recall.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/presentation/error_card.dart';
import 'package:qynx_qbank/src/data/reading_cards.dart';
void main(){
 test('intervals preview server schedule and remain capped', () {
  expect(['again','hard','good','easy'].map((g) => nextReview(0,g)), ['10 min','1 d','2 d','4 d']);
  expect(nextReview(10,'easy'), '30 d');
  expect(nextReview(179,'good'), '180 d');
  expect(nextReview(180,'hard'), '180 d');
 });
 test('extractive cards retain only explanation details', () {
  final cards=errorDrafts('Choice A is an unrelated distractor. Example with a selected answer and extra context.', 'selected answer', '1');
  expect(cards.first.back,'selected answer');
  expect(cards.first.front,contains('[…]'));
  expect(cards.any((c) => c.front.contains('distractor')),isFalse);
  expect(errorDrafts('','','1'), isNotEmpty);
 });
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
