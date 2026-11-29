import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almojib/features/sharia_inquiries/services/sharia_hybrid_search_service.dart';
import 'package:almojib/features/sharia_inquiries/services/sharia_intent_classifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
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

  late ShariaHybridSearchService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = ShariaHybridSearchService();
  });

  group('Mandatory Questions Verification', () {
    test('1. ما هو حكم الجنابة؟', () async {
      final res = await service.askAssistant('ما هو حكم الجنابة؟', mode: ShariaSearchMode.offline);
      expect(res.results, isNotEmpty);
      print('Q1 Response: ${res.assistantText.substring(0, 150)}...');
      expect(res.detectedIntent?.primaryDomain, equals('taharah_janabah'));
    });

    test('2. ما كيفية غسل الجنابة؟', () async {
      final res = await service.askAssistant('ما كيفية غسل الجنابة؟', mode: ShariaSearchMode.offline);
      expect(res.results, isNotEmpty);
      print('Q2 Response: ${res.assistantText.substring(0, 150)}...');
      expect(res.detectedIntent?.primaryDomain, equals('taharah_ghusl'));
      expect(res.results.first.title, contains('كيفية الغسل'));
    });

    test('3. بخاخ الربو في الصيام.', () async {
      final res = await service.askAssistant('بخاخ الربو في الصيام.', mode: ShariaSearchMode.offline);
      expect(res.results, isNotEmpty);
      print('Q3 Response: ${res.assistantText.substring(0, 150)}...');
      expect(res.detectedIntent?.primaryDomain, equals('sawm'));
      expect(res.results.first.title, contains('الربو'));
    });

    test('4. ما حكم الصلاة قبل دخول وقتها؟', () async {
      final res = await service.askAssistant('ما حكم الصلاة قبل دخول وقتها؟', mode: ShariaSearchMode.offline);
      expect(res.results, isNotEmpty);
      print('Q4 Response: ${res.assistantText.substring(0, 150)}...');
      expect(res.detectedIntent?.primaryDomain, equals('salah_time'));
      expect(res.results.first.reference, contains('508'));
    });

    test('5. ما حكم الشك بين الركعة الثانية والثالثة؟', () async {
      final res = await service.askAssistant('ما حكم الشك بين الركعة الثانية والثالثة؟', mode: ShariaSearchMode.offline);
      expect(res.results, isNotEmpty);
      print('Q5 Response: ${res.assistantText.substring(0, 150)}...');
      expect(res.detectedIntent?.primaryDomain, equals('salah_doubts'));
      expect(res.results.first.title, contains('الثانية والثالثة'));
    });

    test('6. ما حكم الوضوء بالماء المضاف؟', () async {
      final res = await service.askAssistant('ما حكم الوضوء بالماء المضاف؟', mode: ShariaSearchMode.offline);
      expect(res.results, isNotEmpty);
      print('Q6 Response: ${res.assistantText.substring(0, 150)}...');
      expect(res.detectedIntent?.primaryDomain, equals('taharah_water'));
      expect(res.results.first.title, contains('المضاف'));
    });

    test('7. شلون أحسب الخمس؟ (Iraqi dialect)', () async {
      final res = await service.askAssistant('شلون أحسب الخمس؟', mode: ShariaSearchMode.offline);
      expect(res.results, isNotEmpty);
      print('Q7 Response: ${res.assistantText.substring(0, 150)}...');
      expect(res.detectedIntent?.primaryDomain, equals('khums'));
      expect(res.results.first.title, contains('الخمس'));
    });

    test('8. Out of Domain Query Rejection', () async {
      final res = await service.askAssistant('كيف أصلح محرك السيارة؟', mode: ShariaSearchMode.offline);
      print('Q8 Response: ${res.assistantText}');
      expect(res.rejectionReason, isNotNull);
      expect(res.results, isEmpty);
      expect(res.detectedIntent?.primaryDomain, equals('out_of_domain'));
    });
  });
}
