import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:almojib/features/sharia_inquiries/services/sharia_semantic_ai_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // Mock asset loader for rootBundle in tests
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

  test('ShariaSemanticAiService initializes, tokenizes, and computes semantic similarity', () async {
    final aiService = ShariaSemanticAiService();
    final ok = await aiService.initialize();
    expect(ok, isTrue);
    expect(aiService.isAiAvailable, isTrue);
    expect(aiService.indexedCount, greaterThanOrEqualTo(600));

    // Test tokenization of exact user question
    const query = 'ما حكم من صلى وأكمل صلاته وبعدها عرف أن الوقت للصلاة لم يبدأ؟';
    final tokens = aiService.tokenize('query: $query');
    expect(tokens.first, equals(0)); // <s>
    expect(tokens.last, equals(2));  // </s>
    expect(tokens.length, greaterThan(15));

    // Test embedding generation
    final vec = await aiService.embedQuery(query);
    expect(vec, isNotNull);
    expect(vec!.length, equals(384));

    // Test semantic search candidates
    final topCandidates = await aiService.searchSemantic(query, topK: 5);
    expect(topCandidates, isNotEmpty);

    // Top candidate must be Masala 508 (id = 1)
    print('Top Semantic Candidate Masala ID: ${topCandidates.first.masalaId}');
    print('Top Similarity Score: ${topCandidates.first.similarityScore}');
    expect(topCandidates.first.masalaId, equals(1));
    expect(topCandidates.first.similarityScore, greaterThan(0.75));
  }, timeout: const Timeout(Duration(seconds: 90)));
}
