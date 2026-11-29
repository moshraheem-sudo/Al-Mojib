import 'dart:async';
import 'package:flutter/foundation.dart';

import '../models/sharia_answer.dart';
import 'sharia_db_service.dart';
import 'sharia_search_service.dart';
import 'arabic_nlp_service.dart';
import 'sharia_semantic_ai_service.dart';
import 'sharia_intent_classifier.dart';

enum ShariaSearchMode {
  offline,
  online,
  hybrid,
}

class ShariaAssistantResult {
  final String assistantText;
  final List<ShariaAnswer> results;
  final String modeUsed;
  final bool isOfflineFallback;
  final String? directRuling;
  final SemanticDiagnosticInfo? diagnosticInfo;
  final FiqhIntent? detectedIntent;
  final String? rejectionReason;
  final int totalLatencyMs;

  const ShariaAssistantResult({
    required this.assistantText,
    required this.results,
    required this.modeUsed,
    this.isOfflineFallback = false,
    this.directRuling,
    this.diagnosticInfo,
    this.detectedIntent,
    this.rejectionReason,
    this.totalLatencyMs = 0,
  });
}

class ShariaHybridSearchService {
  static final ShariaHybridSearchService _instance = ShariaHybridSearchService._internal();
  factory ShariaHybridSearchService() => _instance;
  ShariaHybridSearchService._internal();

  final ShariaDbService _dbService = ShariaDbService();
  final ShariaSearchService _onlineService = ShariaSearchService();
  final ShariaSemanticAiService _aiService = ShariaSemanticAiService();

  /// Executes hybrid search according to chosen mode
  Future<ShariaAssistantResult> askAssistant(
    String userQuery, {
    ShariaSearchMode mode = ShariaSearchMode.hybrid,
    String? category,
  }) async {
    final sw = Stopwatch()..start();
    final query = userQuery.trim();
    if (query.isEmpty) {
      return const ShariaAssistantResult(
        assistantText: 'يرجى كتابة سؤالك أو استفسارك الشرعي أولاً للبحث في الأحكام والاستفتاءات.',
        results: [],
        modeUsed: 'offline',
      );
    }

    // 1. Intent Classification
    final intent = ShariaIntentClassifier.classify(query);

    // 2. Initialize AI if not ready
    if (!_aiService.isAiAvailable) {
      await _aiService.initialize();
    }

    List<ShariaAnswer> localResults = [];
    List<ShariaAnswer> onlineResults = [];
    bool usedOfflineFallback = false;

    // 3. Fetch Local (Dense ONNX Semantic + Sparse FTS5 + Domain Gating)
    if (mode == ShariaSearchMode.offline || mode == ShariaSearchMode.hybrid) {
      try {
        localResults = await _dbService.searchMasael(query, category: category, limit: 10);
      } catch (e) {
        debugPrint('[ShariaHybridSearch] Error searching local Sharia DB: $e');
      }
    }

    // 4. Fetch Online if Online or Hybrid
    if (mode == ShariaSearchMode.online || mode == ShariaSearchMode.hybrid) {
      try {
        final onlineResponse = await _onlineService.search(query, marjaId: 1); // 1 = Sistani
        if (onlineResponse.hasResults) {
          // Filter online results by domain compatibility
          onlineResults = onlineResponse.results.where((ans) {
            return ShariaIntentClassifier.isDomainCompatible(
              intent.primaryDomain,
              ans.domain ?? 'general',
            );
          }).toList();
        } else if (mode == ShariaSearchMode.online && localResults.isEmpty) {
          localResults = await _dbService.searchMasael(query, category: category, limit: 10);
          if (localResults.isNotEmpty) usedOfflineFallback = true;
        }
      } catch (e) {
        debugPrint('[ShariaHybridSearch] Error in online search: $e');
        if (mode == ShariaSearchMode.online && localResults.isEmpty) {
          localResults = await _dbService.searchMasael(query, category: category, limit: 10);
          usedOfflineFallback = true;
        }
      }
    }

    // 5. Merge & Deduplicate
    final Map<String, ShariaAnswer> combinedMap = {};

    // Prioritize high-scoring local verified book records first
    for (final ans in localResults) {
      final key = ArabicNlpService.normalize(ans.title);
      combinedMap[key] = ans;
    }

    // Then add online Q&A results
    for (final ans in onlineResults) {
      final key = ArabicNlpService.normalize(ans.title);
      if (!combinedMap.containsKey(key)) {
        combinedMap[key] = ans;
      }
    }

    final finalResults = combinedMap.values.toList();

    // 6. Developer Diagnostics
    SemanticDiagnosticInfo? diag;
    try {
      diag = await _aiService.getDiagnosticInfo(query);
    } catch (_) {}

    sw.stop();

    // 7. Relevance Validation and Honest Response Generation
    String? rejectionReason;
    if (finalResults.isEmpty) {
      rejectionReason = 'لم تتجاوز أي نتيجة عتبة التطابق الدلالي والموضوعي (Score < 0.65 أو اختلاف المجال الفقهي)';
    }

    final assistantText = _generateAssistantResponse(
      query: query,
      results: finalResults,
      mode: mode,
      intent: intent,
      rejectionReason: rejectionReason,
    );

    return ShariaAssistantResult(
      assistantText: assistantText,
      results: finalResults,
      modeUsed: mode.name,
      isOfflineFallback: usedOfflineFallback,
      directRuling: finalResults.isNotEmpty ? finalResults.first.answer : null,
      diagnosticInfo: diag,
      detectedIntent: intent,
      rejectionReason: rejectionReason,
      totalLatencyMs: sw.elapsedMilliseconds,
    );
  }

  String _generateAssistantResponse({
    required String query,
    required List<ShariaAnswer> results,
    required ShariaSearchMode mode,
    required FiqhIntent intent,
    required String? rejectionReason,
  }) {
    if (results.isEmpty) {
      final officialUrl = ShariaSearchService.buildSistaniOfficialSearchUrl(query);
      return 'لم يتم العثور على حكم شرعي مطابق لسؤالك بدقة كافية في قاعدة البيانات المتاحة.\n\n'
          '• الموضوع المكتشف: ${intent.subTopic}\n'
          '• تجنباً للخطأ في الفتوى ونسبتها بغير تثبّت، يُرجى مراجعة الموقع الرسمي لمكتب سماحة السيد السيستاني (دام ظله) عبر الرابط المباشر:\n'
          '$officialUrl\n\n'
          '• كما يمكنك إعادة صياغة السؤال بكلمات فقهية رئيسية واضحة ومحددة.';
    }

    final topMatch = results.first;
    final buffer = StringBuffer();

    buffer.writeln('وفق فتاوى سماحة آية الله العظمى السيد علي السيستاني (دام ظله):\n');
    buffer.writeln(topMatch.answer);
    buffer.writeln();

    if (topMatch.reference != null && topMatch.reference!.isNotEmpty) {
      buffer.writeln('المصدر: ${topMatch.reference}');
    } else if (topMatch.source != null && topMatch.source!.isNotEmpty) {
      buffer.writeln('المصدر: ${topMatch.source}');
    }

    if (topMatch.url != null && topMatch.url!.isNotEmpty) {
      buffer.writeln('رابط الفتوى الرسمي: ${topMatch.url}');
    }

    if (results.length > 1) {
      buffer.writeln('\nوجدت أيضاً ${results.length - 1} مسألة واستفتاء ذات صلة في القائمة أدناه.');
    }

    return buffer.toString();
  }
}
