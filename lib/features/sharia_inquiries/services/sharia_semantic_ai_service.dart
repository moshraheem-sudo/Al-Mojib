import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:onnxruntime/onnxruntime.dart';

import 'arabic_nlp_service.dart';

class SemanticMatchCandidate {
  final int masalaId;
  final double similarityScore;

  const SemanticMatchCandidate({
    required this.masalaId,
    required this.similarityScore,
  });
}

class EmbeddingInferenceResult {
  final Float32List? vector;
  final int dimensions;
  final double vectorNorm;
  final int latencyMs;
  final bool isSuccess;
  final String statusMessage;
  final List<int> tokenIds;

  const EmbeddingInferenceResult({
    required this.vector,
    required this.dimensions,
    required this.vectorNorm,
    required this.latencyMs,
    required this.isSuccess,
    required this.statusMessage,
    required this.tokenIds,
  });

  static const empty = EmbeddingInferenceResult(
    vector: null,
    dimensions: 0,
    vectorNorm: 0.0,
    latencyMs: 0,
    isSuccess: false,
    statusMessage: 'النموذج غير مهيأ',
    tokenIds: [],
  );
}

class SemanticDiagnosticInfo {
  final String query;
  final String normalizedQuery;
  final int tokenCount;
  final List<int> tokenIds;
  final double vectorNorm;
  final int dimensions;
  final bool isModelLoaded;
  final String modelStatus;
  final int inferenceLatencyMs;
  final List<SemanticMatchCandidate> topCandidates;

  const SemanticDiagnosticInfo({
    required this.query,
    required this.normalizedQuery,
    required this.tokenCount,
    required this.tokenIds,
    required this.vectorNorm,
    required this.dimensions,
    required this.isModelLoaded,
    required this.modelStatus,
    required this.inferenceLatencyMs,
    required this.topCandidates,
  });
}

class ShariaSemanticAiService {
  static final ShariaSemanticAiService _instance = ShariaSemanticAiService._internal();
  factory ShariaSemanticAiService() => _instance;
  ShariaSemanticAiService._internal();

  OrtSession? _session;
  OrtSessionOptions? _sessionOptions;
  bool _isInitialized = false;
  bool _isAiAvailable = false;
  String _initStatus = 'غير مهيأ';

  final Map<String, int> _vocabIds = {};
  final Map<String, double> _vocabScores = {};

  final List<int> _indexedMasalaIds = [];
  final List<Float32List> _indexedVectors = [];

  // Single-pass query embedding cache
  final Map<String, EmbeddingInferenceResult> _inferenceCache = {};

  bool get isAiAvailable => _isAiAvailable;
  bool get isInitialized => _isInitialized;
  String get initStatus => _initStatus;
  int get indexedCount => _indexedMasalaIds.length;

  /// Initializes the local ONNX model, tokenizer vocabulary, and embeddings index
  Future<bool> initialize() async {
    if (_isInitialized && _isAiAvailable) return true;

    try {
      debugPrint('[ShariaSemanticAI] Initializing Local AI Engine...');
      OrtEnv.instance.init();

      // 1. Load ONNX Model Buffer from Assets
      final modelData = await rootBundle.load('assets/models/e5_small/model_quantized.onnx');
      final modelBytes = modelData.buffer.asUint8List();

      _sessionOptions = OrtSessionOptions();
      _session = OrtSession.fromBuffer(modelBytes, _sessionOptions!);

      // 2. Load Compact Tokenizer Vocab
      final vocabData = await rootBundle.loadString('assets/models/e5_small/vocab_compact.json');
      final Map<String, dynamic> rawVocab = jsonDecode(vocabData);

      _vocabIds.clear();
      _vocabScores.clear();
      rawVocab.forEach((key, val) {
        if (val is List && val.length >= 2) {
          _vocabIds[key] = (val[0] as num).toInt();
          _vocabScores[key] = (val[1] as num).toDouble();
        }
      });

      // 3. Load Precomputed Embeddings Binary Index
      final binData = await rootBundle.load('assets/data/sharia_embeddings.bin');
      final binBytes = binData.buffer.asUint8List();
      _parseBinaryIndex(binBytes);

      _isAiAvailable = true;
      _initStatus = 'يعمل محلياً (ONNX Runtime INT8)';
      debugPrint('[ShariaSemanticAI] $_initStatus. Indexed rulings: ${_indexedMasalaIds.length}');
    } catch (e, stack) {
      _isAiAvailable = false;
      _initStatus = 'فشل تشغيل نموذج الذكاء الاصطناعي محلياً: $e';
      debugPrint('[ShariaSemanticAI] Initialization Error: $e\n$stack');
    } finally {
      _isInitialized = true;
    }

    return _isAiAvailable;
  }

  void _parseBinaryIndex(Uint8List bytes) {
    _indexedMasalaIds.clear();
    _indexedVectors.clear();

    final byteData = ByteData.sublistView(bytes);
    if (bytes.length < 12) return;

    final numRecords = byteData.getUint32(4, Endian.little);
    final dim = byteData.getUint32(8, Endian.little);

    int offset = 12;
    for (int i = 0; i < numRecords; i++) {
      if (offset + 4 + dim * 4 > bytes.length) break;

      final masalaId = byteData.getUint32(offset, Endian.little);
      offset += 4;

      final vec = Float32List(dim);
      for (int d = 0; d < dim; d++) {
        vec[d] = byteData.getFloat32(offset, Endian.little);
        offset += 4;
      }

      _indexedMasalaIds.add(masalaId);
      _indexedVectors.add(vec);
    }
  }

  /// Tokenizes text using SentencePiece Unigram dynamic programming
  List<int> tokenize(String text) {
    if (_vocabIds.isEmpty) return [0, 2];

    final metaText = '\u2581${text.replaceAll(' ', '\u2581')}';
    final n = metaText.length;

    final bestScores = List<double>.filled(n + 1, -1e9);
    final bestPrev = List<int?>.filled(n + 1, null);
    final bestTok = List<int?>.filled(n + 1, null);

    bestScores[0] = 0.0;

    for (int i = 0; i < n; i++) {
      if (bestScores[i] == -1e9) continue;

      final maxJ = math.min(n + 1, i + 32);
      for (int j = i + 1; j < maxJ; j++) {
        final sub = metaText.substring(i, j);
        final tokId = _vocabIds[sub];
        if (tokId != null) {
          final score = _vocabScores[sub] ?? -10.0;
          final s = bestScores[i] + score;
          if (s > bestScores[j]) {
            bestScores[j] = s;
            bestPrev[j] = i;
            bestTok[j] = tokId;
          }
        }
      }
    }

    final List<int> tokens = [];
    int curr = n;
    while (curr > 0) {
      final tokId = bestTok[curr];
      final prev = bestPrev[curr];
      if (tokId != null && prev != null) {
        tokens.add(tokId);
        curr = prev;
      } else {
        curr -= 1;
        tokens.add(3); // <unk>
      }
    }

    return [0, ...tokens.reversed, 2]; // <s> ... </s>
  }

  /// Single-pass embedding inference: computes embedding once and caches it
  Future<EmbeddingInferenceResult> inferEmbedding(String query) async {
    final cacheKey = query.trim();
    if (_inferenceCache.containsKey(cacheKey)) {
      return _inferenceCache[cacheKey]!;
    }

    if (!_isInitialized) {
      await initialize();
    }
    if (!_isAiAvailable || _session == null) {
      return EmbeddingInferenceResult(
        vector: null,
        dimensions: 0,
        vectorNorm: 0.0,
        latencyMs: 0,
        isSuccess: false,
        statusMessage: _initStatus,
        tokenIds: const [],
      );
    }

    final sw = Stopwatch()..start();
    try {
      final textWithPrefix = 'query: $cacheKey';
      final tokens = tokenize(textWithPrefix);

      const seqLen = 64;
      final inputIds = Int64List(seqLen);
      final attentionMask = Int64List(seqLen);

      for (int i = 0; i < seqLen; i++) {
        if (i < tokens.length) {
          inputIds[i] = tokens[i];
          attentionMask[i] = 1;
        } else {
          inputIds[i] = 1; // <pad>
          attentionMask[i] = 0;
        }
      }

      final shape = [1, seqLen];
      final inputIdsOrt = OrtValueTensor.createTensorWithDataList(inputIds, shape);
      final attentionMaskOrt = OrtValueTensor.createTensorWithDataList(attentionMask, shape);

      final inputs = {
        'input_ids': inputIdsOrt,
        'attention_mask': attentionMaskOrt,
      };

      final runOptions = OrtRunOptions();
      final outputs = _session!.run(runOptions, inputs);

      inputIdsOrt.release();
      attentionMaskOrt.release();
      runOptions.release();

      final firstOutput = outputs.first;
      final rawData = firstOutput?.value as List<dynamic>?;

      if (rawData == null || rawData.isEmpty) {
        outputs.forEach((element) => element?.release());
        sw.stop();
        return EmbeddingInferenceResult(
          vector: null,
          dimensions: 0,
          vectorNorm: 0.0,
          latencyMs: sw.elapsedMilliseconds,
          isSuccess: false,
          statusMessage: 'فشل استخراج مخرجات النموذج',
          tokenIds: tokens,
        );
      }

      // 3. Extract embedding vector (handles both [1, 384] direct output and [1, seqLen, 384] token states)
      const hiddenDim = 384;
      final pooled = Float32List(hiddenDim);

      final row0 = rawData[0];
      if (row0 is List && row0.isNotEmpty && row0.first is num) {
        // Direct sentence embedding from model head [1, 384]
        for (int d = 0; d < hiddenDim && d < row0.length; d++) {
          pooled[d] = (row0[d] as num).toDouble();
        }
      } else if (row0 is List && row0.isNotEmpty && row0.first is List) {
        // Token hidden states [1, seqLen, 384] with mean pooling
        int validTokenCount = 0;
        final limitTokens = math.min(row0.length, seqLen);
        for (int t = 0; t < limitTokens; t++) {
          if (attentionMask[t] == 1) {
            validTokenCount++;
            final hiddenState = row0[t] as List;
            for (int d = 0; d < hiddenDim && d < hiddenState.length; d++) {
              pooled[d] += (hiddenState[d] as num).toDouble();
            }
          }
        }
        if (validTokenCount > 0) {
          for (int d = 0; d < hiddenDim; d++) {
            pooled[d] /= validTokenCount;
          }
        }
      }

      // 4. L2 Normalization
      double normSq = 0.0;
      for (int d = 0; d < hiddenDim; d++) {
        normSq += pooled[d] * pooled[d];
      }
      final norm = math.sqrt(normSq);
      if (norm > 1e-12) {
        for (int d = 0; d < hiddenDim; d++) {
          pooled[d] /= norm;
        }
      }

      outputs.forEach((element) => element?.release());
      sw.stop();

      final result = EmbeddingInferenceResult(
        vector: pooled,
        dimensions: pooled.length,
        vectorNorm: norm,
        latencyMs: sw.elapsedMilliseconds,
        isSuccess: true,
        statusMessage: 'يعمل محلياً (INT8 Quantized)',
        tokenIds: tokens,
      );

      _inferenceCache[cacheKey] = result;
      return result;
    } catch (e) {
      sw.stop();
      return EmbeddingInferenceResult(
        vector: null,
        dimensions: 0,
        vectorNorm: 0.0,
        latencyMs: sw.elapsedMilliseconds,
        isSuccess: false,
        statusMessage: 'خطأ أثناء الاستدلال: $e',
        tokenIds: const [],
      );
    }
  }

  /// Backward-compatible embedQuery
  Future<Float32List?> embedQuery(String query) async {
    final res = await inferEmbedding(query);
    return res.vector;
  }

  /// Searches indexed Sharia rulings using Cosine Similarity against binary index
  Future<List<SemanticMatchCandidate>> searchSemantic(
    String query, {
    Float32List? precomputedEmbedding,
    int topK = 10,
  }) async {
    final queryVec = precomputedEmbedding ?? await embedQuery(query);
    if (queryVec == null || _indexedVectors.isEmpty) {
      return const [];
    }

    final dim = queryVec.length;
    final List<SemanticMatchCandidate> candidates = [];

    for (int i = 0; i < _indexedVectors.length; i++) {
      final docVec = _indexedVectors[i];
      if (docVec.length != dim) continue;

      // Cosine similarity between L2-normalized vectors is pure dot product
      double dot = 0.0;
      for (int d = 0; d < dim; d++) {
        dot += queryVec[d] * docVec[d];
      }

      candidates.add(SemanticMatchCandidate(
        masalaId: _indexedMasalaIds[i],
        similarityScore: dot,
      ));
    }

    candidates.sort((a, b) => b.similarityScore.compareTo(a.similarityScore));
    return candidates.take(topK).toList();
  }

  /// Gathers real diagnostic info using single-pass inference result
  Future<SemanticDiagnosticInfo> getDiagnosticInfo(
    String query, {
    EmbeddingInferenceResult? inferenceResult,
  }) async {
    final inf = inferenceResult ?? await inferEmbedding(query);
    final topCandidates = await searchSemantic(
      query,
      precomputedEmbedding: inf.vector,
      topK: 5,
    );

    return SemanticDiagnosticInfo(
      query: query,
      normalizedQuery: ArabicNlpService.normalize(query),
      tokenCount: inf.tokenIds.length,
      tokenIds: inf.tokenIds,
      vectorNorm: inf.vectorNorm,
      dimensions: inf.dimensions,
      isModelLoaded: _isAiAvailable,
      modelStatus: inf.statusMessage,
      inferenceLatencyMs: inf.latencyMs,
      topCandidates: topCandidates,
    );
  }
}
