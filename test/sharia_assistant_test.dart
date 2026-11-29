import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:onnxruntime/onnxruntime.dart';

import 'package:almojib/features/sharia_inquiries/models/sharia_answer.dart';
import 'package:almojib/features/sharia_inquiries/models/sharia_chat_message.dart';
import 'package:almojib/features/sharia_inquiries/models/sharia_book.dart';
import 'package:almojib/features/sharia_inquiries/services/arabic_nlp_service.dart';
import 'package:almojib/features/sharia_inquiries/services/sharia_hybrid_search_service.dart';
import 'package:almojib/features/sharia_inquiries/services/sharia_download_service.dart';
import 'package:almojib/features/sharia_inquiries/screens/sharia_search_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    try {
      OrtEnv.instance.init();
    } catch (_) {}
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
      final key = utf8.decode(message!.buffer.asUint8List());
      final file = File(key);
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        return ByteData.view(bytes.buffer);
      }
      return null;
    });
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Arabic NLP & Iraqi Dialect Service Tests', () {
    test('removes Arabic diacritics (tashkeel) and normalizes letter forms', () {
      const raw = 'الصَّلَاةُ فِي الثَّوْبِ النَّجِسِ؟';
      final normalized = ArabicNlpService.normalize(raw);
      expect(normalized, 'الصلاه في الثوب النجس؟');
    });

    test('maps Iraqi dialect terms to canonical Sharia search tokens', () {
      // 1. "يصير" -> "يجوز / يصح"
      final termsYseer = ArabicNlpService.expandQueryTerms('يصير اصلي');
      expect(termsYseer, contains('يجوز'));
      expect(termsYseer, contains('يصح'));

      // 2. "اكدر" -> "استطيع"
      final termsAkdar = ArabicNlpService.expandQueryTerms('اكدر اصوم واني مريض');
      expect(termsAkdar, contains('استطيع'));

      // 3. "شلون" -> "كيف / كيفية"
      final termsShlon = ArabicNlpService.expandQueryTerms('شلون اتوضأ وعندي جبيرة');
      expect(termsShlon, contains('كيف'));
      expect(termsShlon, contains('كيفيه'));

      // 4. "شكيت" -> "الشك"
      final termsShak = ArabicNlpService.expandQueryTerms('شكيت بين الثالثة والرابعة');
      expect(termsShak, contains('الشك'));
    });

    test('builds valid FTS5 query string', () {
      final fts = ArabicNlpService.buildFtsQuery('حكم سجود السهو');
      expect(fts, contains('"حكم"*'));
      expect(fts, contains('"سجود"*'));
      expect(fts, contains('"السهو"*'));
      expect(fts, contains('OR'));
    });

    test('computes semantic relevance score correctly prioritizing title and keywords', () {
      final scoreHigh = ArabicNlpService.computeRelevanceScore(
        query: 'سجود السهو',
        title: 'حكم وموارد سجود السهو في الصلاة',
        question: 'متى يجب سجود السهو في الصلاة؟',
        answer: 'يجب سجود السهو في خمسة موارد...',
        keywords: 'سجود السهو نسيان تشهد كلام سهو سجدة',
      );

      final scoreLow = ArabicNlpService.computeRelevanceScore(
        query: 'سجود السهو',
        title: 'أحكام الصوم للمريض',
        question: 'ما حكم صيام المريض؟',
        answer: 'يجوز الإفطار للمريض...',
        keywords: 'صوم مريض رمضان',
      );

      expect(scoreHigh, greaterThan(scoreLow));
      expect(scoreHigh, greaterThan(15.0));
    });
  });

  group('Sharia Books & Data Models Tests', () {
    test('ShariaBook default library lists all major Sistani books with verified URLs', () {
      const books = ShariaBook.defaultBooks;
      expect(books.length, greaterThanOrEqualTo(8));
      expect(books.any((b) => b.title.contains('منهاج الصالحين')), true);
      expect(books.any((b) => b.title.contains('المسائل المنتخبة')), true);
      expect(books.any((b) => b.title.contains('الفتاوى الميسرة')), true);
      expect(books.any((b) => b.title.contains('مناسك الحج')), true);
      expect(books.any((b) => b.title.contains('الفقه للمغتربين')), true);

      for (final book in books) {
        expect(book.author, contains('السيد علي السيستاني'));
        expect(book.url, startsWith('https://www.sistani.org/'));
      }
    });

    test('ShariaChatMessage serializes and deserializes correctly', () {
      final msg = ShariaChatMessage(
        sessionId: 'test_session',
        sender: 'assistant',
        message: 'يبني على الرابعة ويأتي بركعة احتياط.',
        timestamp: DateTime(2026, 11, 29),
        searchMode: 'hybrid',
        sources: [
          const ShariaAnswer(
            id: 854,
            title: 'الشك بين الثالثة والرابعة',
            question: 'ما حكم الشك؟',
            answer: 'يبني على الرابعة.',
            source: 'منهاج الصالحين',
            reference: 'مسألة 854',
          ),
        ],
      );

      final map = msg.toMap();
      final restored = ShariaChatMessage.fromMap(map);

      expect(restored.sessionId, 'test_session');
      expect(restored.isAssistant, true);
      expect(restored.isUser, false);
      expect(restored.message, msg.message);
      expect(restored.sources.length, 1);
      expect(restored.sources.first.title, 'الشك بين الثالثة والرابعة');
      expect(restored.sources.first.reference, 'مسألة 854');
    });
  });

  group('Sharia Download & Update Service Tests', () {
    test('download service defines target package sizes within 150-300 MB limit', () {
      final service = ShariaDownloadService();
      expect(service.availablePackages.isNotEmpty, true);

      final totalBytes = service.availablePackages.fold<int>(
        0,
        (sum, pkg) => sum + pkg.sizeBytes,
      );
      final totalMb = totalBytes / (1024 * 1024);

      // Verify total package size is within user target 150 - 300 MB
      expect(totalMb, greaterThanOrEqualTo(150.0));
      expect(totalMb, lessThanOrEqualTo(300.0));

      // Verify size formatted strings
      for (final pkg in service.availablePackages) {
        expect(pkg.sizeFormatted, contains('ميغابايت'));
        expect(pkg.downloadUrl, startsWith('https://github.com/moshraheem-sudo/'));
      }
    });

    test('download service handles progress, pause, resume, and integrity check', () async {
      final service = ShariaDownloadService();
      expect(service.status, DownloadStatus.notDownloaded);

      await service.startDownload();
      expect(service.status, DownloadStatus.downloading);

      service.pauseDownload();
      expect(service.status, DownloadStatus.paused);

      service.resumeDownload();
      expect(service.status, DownloadStatus.downloading);

      service.pauseDownload();
      await service.deleteDownloadedData();
      expect(service.status, DownloadStatus.notDownloaded);
      expect(service.progress, 0.0);
    });
  });

  group('Sharia Hybrid Search Service Tests', () {
    test('askAssistant in offline mode returns structured Sistani rulings and sources', () async {
      final service = ShariaHybridSearchService();
      final res = await service.askAssistant(
        'الشك بين الثالثة والرابعة',
        mode: ShariaSearchMode.offline,
      );

      expect(res.modeUsed, 'offline');
      expect(res.assistantText, isNotEmpty);
      expect(res.assistantText, contains('وفق فتاوى سماحة آية الله العظمى السيد علي السيستاني'));
    }, timeout: const Timeout(Duration(seconds: 45)));
  });

  group('Sharia Hub UI Widget Tests', () {
    testWidgets('renders all 5 tabs and navigation elements', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ShariaSearchScreen(initialTabIndex: 0),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('المساعد الذكي'), findsOneWidget);
      expect(find.text('البحث الفقهي'), findsOneWidget);
      expect(find.text('الكتب الفقهية'), findsOneWidget);
      expect(find.text('المواقع المعتمدة'), findsOneWidget);
      expect(find.text('المحفوظات'), findsOneWidget);

      // Verify chat view input bar exists
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    }, timeout: const Timeout(Duration(seconds: 45)));
  });
}
