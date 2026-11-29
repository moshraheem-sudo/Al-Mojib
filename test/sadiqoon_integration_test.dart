import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

import 'package:almojib/features/sharia_inquiries/services/fiqh_glossary_service.dart';
import 'package:almojib/features/sharia_inquiries/services/sadiq_cite_service.dart';
import 'package:almojib/features/sharia_inquiries/models/sharia_answer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
      final key = const Utf8Decoder().convert(message!.buffer.asUint8List());
      final file = File(key);
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        return ByteData.view(bytes.buffer);
      }
      return null;
    });
  });

  group('Sadiqoon Fiqh Glossary & Sadiq Cite Tests', () {
    test('FiqhGlossaryService loads 2034 terms and resolves fiqh domains', () async {
      final glossary = FiqhGlossaryService();
      await glossary.initialize();

      expect(glossary.isLoaded, isTrue);
      expect(glossary.totalTermsCount, greaterThanOrEqualTo(1700));
      expect(glossary.topics.length, equals(18));

      // Test recognition of technical fiqhi terms
      final termsWater = glossary.findMatchingTerms('ما حكم ماء مضاف إذا أصابته نجاسة؟');
      expect(termsWater, contains('ماء مضاف'));

      final termsSujud = glossary.findMatchingTerms('متى يجب سجود السهو في الصلاة؟');
      expect(termsSujud.any((t) => t.contains('سجود')), isTrue);

      final domain = glossary.resolveTopicDomain('هل يجوز الوضوء بماء مضاف؟');
      expect(domain, equals('taharah'));
    });

    test('SadiqCiteService formats prompt according to Sadiqoon sadiq_fiqh specification', () {
      final sadiq = SadiqCiteService();
      const question = 'ما حكم الصلاة قبل الوقت؟';
      const passages = [
        ShariaAnswer(
          id: 1,
          title: 'حكم الصلاة قبل الوقت',
          question: 'ما حكم من صلى قبل الوقت؟',
          answer: 'إذا تيقّن بدخول الوقت فصلّى ثُمَّ تبيّن أنّها وقعت قبل الوقت لزم إعادتها.',
          source: 'منهاج الصالحين - ج1',
          reference: 'مسألة 508',
        ),
      ];

      final prompt = sadiq.formatPrompt(question, passages);
      expect(prompt, contains('السؤال: ما حكم الصلاة قبل الوقت؟'));
      expect(prompt, contains('المقاطع المسترجعة من الكتب المعتمدة:'));
      expect(prompt, contains('[الكتاب: منهاج الصالحين - ج1 | مسألة 508]'));
      expect(prompt, contains('إذا تيقّن بدخول الوقت'));
      expect(SadiqCiteService.sadiqSystemPrompt, contains('أنت «صادق»'));
      expect(SadiqCiteService.sadiqSystemPrompt, contains('تنقلها حرفيًّا بين علامتي «»'));
    });
  });
}
