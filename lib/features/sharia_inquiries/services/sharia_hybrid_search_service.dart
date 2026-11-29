import 'package:flutter/foundation.dart';
import '../models/sharia_answer.dart';
import 'sharia_db_service.dart';
import 'sharia_search_service.dart';
import 'sharia_semantic_ai_service.dart';
import 'sharia_intent_classifier.dart';
import 'arabic_nlp_service.dart';
import 'fiqh_glossary_service.dart';
import 'sadiq_cite_service.dart';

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
  final String modelStatus;
  final int vectorDimensions;
  final double vectorNorm;
  final String retrievalMethod;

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
    this.modelStatus = 'يعمل محلياً (INT8)',
    this.vectorDimensions = 384,
    this.vectorNorm = 1.0,
    this.retrievalMethod = 'Dense Semantic (E5) + Sparse FTS5 (BM25)',
  });
}

class ShariaHybridSearchService {
  static final ShariaHybridSearchService _instance = ShariaHybridSearchService._internal();
  factory ShariaHybridSearchService() => _instance;
  ShariaHybridSearchService._internal();

  final ShariaDbService _dbService = ShariaDbService();
  final ShariaSearchService _onlineService = ShariaSearchService();
  final ShariaSemanticAiService _aiService = ShariaSemanticAiService();

  /// Executes hybrid search according to chosen mode with single-pass AI inference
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
        modelStatus: 'جاهز للاستخدام',
        vectorDimensions: 0,
        vectorNorm: 0.0,
        retrievalMethod: 'غير محدد',
      );
    }

    // 1. Strict Linguistic Intent Classification
    final intent = ShariaIntentClassifier.classify(query);

    // If clearly out of domain (cooking, programming, gossip, politics), immediately refuse with guidance
    if (intent.isOutOfDomain) {
      sw.stop();
      return ShariaAssistantResult(
        assistantText: 'عذراً، هذا السؤال خارج نطاق المسائل الفقهية والأحكام الشرعية.\n\n'
            'المساعد الشرعي لتطبيق «المجيب» مخصص حصراً للبحث في المسائل الفقهية والاستفتاءات الشرعية المعتمدة وفق فتاوى سماحة السيد علي السيستاني (دام ظله).\n\n'
            'يمكنك السؤال عن العبادات كالصلاة، الصيام، الطهارة، الخمس، الحج، أو المعاملات الشرعية.',
        results: const [],
        modeUsed: mode.name,
        detectedIntent: intent,
        rejectionReason: 'السؤال خارج النطاق الفقهي تماماً (Out of Domain)',
        totalLatencyMs: sw.elapsedMilliseconds,
        modelStatus: 'متوقف (خارج النطاق)',
        vectorDimensions: 0,
        vectorNorm: 0.0,
        retrievalMethod: 'بوابة النطاق الفقهي (Domain Gate)',
      );
    }

    // 2. Single-pass AI Inference: compute embedding once and reuse across entire pipeline
    final inference = await _aiService.inferEmbedding(query);

    List<ShariaAnswer> localResults = [];
    List<ShariaAnswer> onlineResults = [];
    bool usedOfflineFallback = false;

    // 3. Fetch Local (Dense ONNX Semantic + Sparse FTS5 BM25 + Domain Gating)
    if (mode == ShariaSearchMode.offline || mode == ShariaSearchMode.hybrid) {
      try {
        localResults = await _dbService.searchMasael(
          query,
          precomputedEmbedding: inference.vector,
          precomputedIntent: intent,
          category: category,
          limit: 10,
        );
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
          localResults = await _dbService.searchMasael(
            query,
            precomputedEmbedding: inference.vector,
            precomputedIntent: intent,
            category: category,
            limit: 10,
          );
          if (localResults.isNotEmpty) usedOfflineFallback = true;
        }
      } catch (e) {
        debugPrint('[ShariaHybridSearch] Error in online search: $e');
        if (mode == ShariaSearchMode.online && localResults.isEmpty) {
          localResults = await _dbService.searchMasael(
            query,
            precomputedEmbedding: inference.vector,
            precomputedIntent: intent,
            category: category,
            limit: 10,
          );
          usedOfflineFallback = true;
        }
      }
    }

    // 5. Merge & Deduplicate thoroughly by Content, Source, Masala Number
    final Map<String, ShariaAnswer> combinedMap = {};
    void addAnswer(ShariaAnswer ans) {
      final normTitle = ArabicNlpService.normalize(ans.title);
      final key = '${ans.source ?? ""}:${ans.masalaNumber ?? ""}:${normTitle.takeChars(35)}';
      if (!combinedMap.containsKey(key)) {
        combinedMap[key] = ans;
      }
    }

    // Prioritize high-scoring local verified book records first
    for (final ans in localResults) {
      addAnswer(ans);
    }

    // Then add online Q&A results
    for (final ans in onlineResults) {
      addAnswer(ans);
    }

    final finalResults = combinedMap.values.toList();

    // 6. Gather Real Diagnostic Info using the single-pass inference result
    SemanticDiagnosticInfo? diag;
    try {
      diag = await _aiService.getDiagnosticInfo(
        query,
        inferenceResult: inference,
      );
    } catch (_) {}

    sw.stop();

    // 7. Topic Verification and Direct Ruling Validation
    String? rejectionReason;
    ShariaAnswer? verifiedDirectRuling;

    if (finalResults.isEmpty) {
      rejectionReason = 'لم تتجاوز أي نتيجة عتبة التطابق الدلالي واللفظي (Score < 0.65 أو اختلاف الباب الفقهي)';
    } else {
      // Validate that top result matches the core subject of the question
      final candidate = finalResults.first;
      final isVerified = _verifyCandidateTopic(query, intent, candidate);
      if (isVerified) {
        verifiedDirectRuling = candidate;
      } else {
        rejectionReason = 'المسألة الأولى قريبة دلالياً ولكنها لا تجيب على قيد السؤال تحديداً';
      }
    }

    String assistantText = _generateAssistantResponse(
      query: query,
      results: finalResults,
      verifiedRuling: verifiedDirectRuling,
      mode: mode,
      intent: intent,
      rejectionReason: rejectionReason,
    );

    // Optional Sadiq-Cite 8B Grounded Synthesis if enabled
    if (SadiqCiteService().isEnabled && finalResults.isNotEmpty) {
      final sadiqCitedReply = await SadiqCiteService().citeQuestion(
        question: query,
        passages: finalResults.take(4).toList(),
      );
      if (sadiqCitedReply != null && sadiqCitedReply.isNotEmpty) {
        assistantText = sadiqCitedReply;
      }
    }

    final retrievalMethod = SadiqCiteService().isEnabled
        ? 'Dense Vector (E5) + FTS5 (BM25) + Sadiq-Cite 8B Verbatim Grounding'
        : 'Dense Vector (multilingual-e5) + Sparse SQLite FTS5 (BM25)';

    return ShariaAssistantResult(
      assistantText: assistantText,
      results: finalResults,
      modeUsed: mode.name,
      isOfflineFallback: usedOfflineFallback,
      directRuling: verifiedDirectRuling?.answer,
      diagnosticInfo: diag,
      detectedIntent: intent,
      rejectionReason: rejectionReason,
      totalLatencyMs: sw.elapsedMilliseconds,
      modelStatus: inference.statusMessage,
      vectorDimensions: inference.dimensions,
      vectorNorm: inference.vectorNorm,
      retrievalMethod: retrievalMethod,
    );
  }

  /// Verifies whether candidate truly matches the specific question scope
  bool _verifyCandidateTopic(String query, FiqhIntent intent, ShariaAnswer candidate) {
    final normQuery = ArabicNlpService.normalize(query);
    final normAnswer = ArabicNlpService.normalize('${candidate.title} ${candidate.question} ${candidate.answer}');

    // 1. Inhaler check
    if (normQuery.contains(ArabicNlpService.normalize('بخاخ'))) {
      return normAnswer.contains(ArabicNlpService.normalize('بخاخ')) ||
             normAnswer.contains(ArabicNlpService.normalize('ربو'));
    }

    // 2. Mudhaf water check
    if (normQuery.contains(ArabicNlpService.normalize('مضاف'))) {
      return normAnswer.contains(ArabicNlpService.normalize('مضاف'));
    }

    // 3. Doubt 2 and 3 check
    if (normQuery.contains(ArabicNlpService.normalize('الثانية والثالثة')) ||
        (normQuery.contains(ArabicNlpService.normalize('ثانية')) &&
         normQuery.contains(ArabicNlpService.normalize('ثالثة')))) {
      return normAnswer.contains(ArabicNlpService.normalize('الثانية والثالثة')) ||
             normAnswer.contains(ArabicNlpService.normalize('880')) ||
             candidate.reference?.contains('880') == true;
    }

    // 4. Prayer before time check (Masala 508)
    if (normQuery.contains(ArabicNlpService.normalize('قبل')) &&
        normQuery.contains(ArabicNlpService.normalize('وقت'))) {
      return normAnswer.contains(ArabicNlpService.normalize('قبل الوقت')) ||
             normAnswer.contains(ArabicNlpService.normalize('508')) ||
             candidate.reference?.contains('508') == true ||
             normAnswer.contains(ArabicNlpService.normalize('تقديم الصلاة'));
    }

    // 5. How to Ghusl Janabah vs Janabah Ruling
    if (normQuery.contains(ArabicNlpService.normalize('كيفية')) &&
        normQuery.contains(ArabicNlpService.normalize('غسل'))) {
      return normAnswer.contains(ArabicNlpService.normalize('ترتيبي')) ||
             normAnswer.contains(ArabicNlpService.normalize('كيفية')) ||
             normAnswer.contains(ArabicNlpService.normalize('الراس والرقبة'));
    }

    if (normQuery.contains(ArabicNlpService.normalize('جنابة')) ||
        normQuery.contains(ArabicNlpService.normalize('جنابه'))) {
      return normAnswer.contains(ArabicNlpService.normalize('جنابة')) ||
             normAnswer.contains(ArabicNlpService.normalize('جنابه')) ||
             normAnswer.contains(ArabicNlpService.normalize('غسل'));
    }

    // 6. Khums calculation
    if (normQuery.contains(ArabicNlpService.normalize('خمس')) ||
        normQuery.contains(ArabicNlpService.normalize('احسب'))) {
      return normAnswer.contains(ArabicNlpService.normalize('خمس'));
    }

    return true;
  }

  String _generateAssistantResponse({
    required String query,
    required List<ShariaAnswer> results,
    required ShariaAnswer? verifiedRuling,
    required ShariaSearchMode mode,
    required FiqhIntent intent,
    required String? rejectionReason,
  }) {
    if (results.isEmpty) {
      final officialUrl = ShariaSearchService.buildSistaniOfficialSearchUrl(query);
      return 'لم يتم العثور على حكم شرعي مطابق لسؤالك بدقة في قاعدة البيانات المتاحة.\n\n'
          '• الموضوع المكتشف: ${intent.subTopic}\n'
          '• تجنباً للخطأ في الفتوى ونسبتها بغير تثبّت، يُرجى مراجعة الموقع الرسمي لمكتب سماحة السيد السيستاني (دام ظله) عبر الرابط المباشر:\n'
          '$officialUrl\n\n'
          '• كما يمكنك إعادة صياغة السؤال بكلمات فقهية رئيسية واضحة ومحددة.';
    }

    final buffer = StringBuffer();

    if (verifiedRuling != null) {
      buffer.writeln('وفق فتاوى سماحة آية الله العظمى السيد علي السيستاني (دام ظله):\n');
      buffer.writeln(verifiedRuling.answer);
      buffer.writeln();

      if (verifiedRuling.reference != null && verifiedRuling.reference!.isNotEmpty) {
        buffer.writeln('المصدر: ${verifiedRuling.reference}');
      } else if (verifiedRuling.source != null && verifiedRuling.source!.isNotEmpty) {
        buffer.writeln('المصدر: ${verifiedRuling.source}');
      }

      if (verifiedRuling.url != null && verifiedRuling.url!.isNotEmpty) {
        buffer.writeln('رابط الفتوى الرسمي: ${verifiedRuling.url}');
      }

      final related = results.where((r) => r.id != verifiedRuling.id).toList();
      if (related.isNotEmpty) {
        buffer.writeln('\nوجدت أيضاً ${related.length} مسألة واستفتاء ذات صلة في القائمة أدناه.');
      }
    } else {
      // No definitive direct ruling verified, but related rulings exist
      buffer.writeln('لم أعثر على نص مباشر يتطابق تماماً مع جميع قيود سؤالك، ولكن إليك أقرب المسائل المعتمدة ذات الصلة بموضوع (${intent.subTopic}):\n');
      final top = results.first;
      buffer.writeln('مسألة ذات صلة: ${top.title}\n${top.answer}\n');
      if (top.reference != null && top.reference!.isNotEmpty) {
        buffer.writeln('المصدر: ${top.reference}');
      }
      buffer.writeln('\nيمكنك أيضاً الاطلاع على بقية النتائج ذات الصلة في القائمة أدناه.');
    }

    return buffer.toString();
  }
}

extension _StringExt on String {
  String takeChars(int n) => length <= n ? this : substring(0, n);
}
