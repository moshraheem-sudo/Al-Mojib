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

class SemanticDiagnosticInfo {
  final bool isAiLoaded;
  final String statusMessage;
  final int vectorDimensions;
  final double vectorNorm;
  final List<double> sampleVector;
  final int inferenceTimeMs;
  final List<SemanticMatchCandidate> topCandidates;

  const SemanticDiagnosticInfo({
    required this.isAiLoaded,
    required this.statusMessage,
    this.vectorDimensions = 0,
    this.vectorNorm = 0.0,
    this.sampleVector = const [],
    this.inferenceTimeMs = 0,
    this.topCandidates = const [],
  });
}

class ShariaSemanticAiService {
  static final ShariaSemanticAiService _instance = ShariaSemanticAiService._internal();
  factory ShariaSemanticAiService() => _instance;
  ShariaSemanticAiService._internal();

  bool _isInitialized = false;
  bool _isAiAvailable = false;
  String _initStatus = 'لم يتم التهيئة بعد';

  OrtSession? _session;
  OrtSessionOptions? _sessionOptions;

  // Compact vocabulary: token -> [id, score]
  final Map<String, int> _vocabIds = {};
  final Map<String, double> _vocabScores = {};

  // Precomputed index: masalaId -> Float32List(384)
  final List<int> _indexedMasalaIds = [];
  final List<Float32List> _indexedVectors = [];

  bool get isAiAvailable => _isAiAvailable;
  String get initStatus => _initStatus;
  int get indexedCount => _indexedMasalaIds.length;

  /// Initializes ONNX session, tokenizer vocabulary, and precomputed embeddings index
  Future<bool> initialize() async {
    if (_isInitialized) return _isAiAvailable;

    try {
      debugPrint('[ShariaSemanticAI] Initializing Local AI Engine...');

      // 1. Initialize ONNX Environment
      try {
        OrtEnv.instance.init();
      } catch (e) {
        debugPrint('[ShariaSemanticAI] OrtEnv already initialized or init note: $e');
      }

      // 2. Load Model from Assets
      final modelData = await rootBundle.load('assets/models/e5_small/model_quantized.onnx');
      final modelBytes = modelData.buffer.asUint8List();

      _sessionOptions = OrtSessionOptions();
      _session = OrtSession.fromBuffer(modelBytes, _sessionOptions!);

      // 3. Load Compact Tokenizer Vocab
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

      // 4. Load Precomputed Embeddings Binary Index
      final binData = await rootBundle.load('assets/data/sharia_embeddings.bin');
      final binBytes = binData.buffer.asUint8List();
      _parseBinaryIndex(binBytes);

      _isAiAvailable = true;
      _initStatus = 'نموذج Multilingual E5 Small يعمل بنجاح محلياً (ONNX Runtime INT8)';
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

    // Magic: SHAR
    final numRecords = byteData.getUint32(4, Endian.little);
    final dim = byteData.getUint32(8, Endian.little);

    if (dim != 384) {
      debugPrint('[ShariaSemanticAI] Warning: expected dim 384, found $dim');
    }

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

  /// Tokenizes text using SentencePiece Unigram algorithm matching HuggingFace exactly
  List<int> tokenize(String text) {
    if (_vocabIds.isEmpty) return [0, 2];

    // Prepend metaspace and replace spaces with metaspace U+2581
    final metaText = '\u2581${text.replaceAll(' ', '\u2581')}';
    final n = metaText.length;

    // Viterbi dynamic programming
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

    // Backtrack
    final List<int> tokens = [];
    int curr = n;
    while (curr > 0) {
      final tokId = bestTok[curr];
      final prev = bestPrev[curr];
      if (tokId != null && prev != null) {
        tokens.add(tokId);
        curr = prev;
      } else {
        // Fallback for single unknown char
        curr -= 1;
        tokens.add(3); // <unk>
      }
    }

    return [0, ...tokens.reversed, 2]; // <s> ... </s>
  }

  /// Generates a real 384-dimensional dense vector embedding using local ONNX model
  Future<Float32List?> embedQuery(String query) async {
    if (!_isInitialized) {
      await initialize();
    }
    if (!_isAiAvailable || _session == null) {
      return null;
    }

    try {
      // E5 requirement: prefix with 'query: ' for queries
      final normalizedQuery = ArabicNlpService.normalize(query);
      final textWithPrefix = 'query: $normalizedQuery';

      // 1. Tokenize
      final tokens = tokenize(textWithPrefix);

      // Pad / Truncate to fixed sequence length (e.g. 64)
      const seqLen = 64;
      final inputIdsList = List<int>.filled(seqLen, 1); // 1 = <pad>
      final attentionMaskList = List<int>.filled(seqLen, 0);

      final tokenCount = math.min(tokens.length, seqLen);
      for (int i = 0; i < tokenCount; i++) {
        inputIdsList[i] = tokens[i];
        attentionMaskList[i] = 1;
      }

      final inputIds = Int64List.fromList(inputIdsList);
      final attentionMask = Int64List.fromList(attentionMaskList);

      final inputIdsTensor = OrtValueTensor.createTensorWithDataList(
        inputIds,
        [1, seqLen],
      );
      final attentionMaskTensor = OrtValueTensor.createTensorWithDataList(
        attentionMask,
        [1, seqLen],
      );

      final runOptions = OrtRunOptions();
      final inputs = {
        'input_ids': inputIdsTensor,
        'attention_mask': attentionMaskTensor,
      };

      final outputs = _session!.run(runOptions, inputs);
      final embeddingValue = outputs.isNotEmpty ? outputs[0] : null;
      final rawList = embeddingValue?.value as List<dynamic>?;

      inputIdsTensor.release();
      attentionMaskTensor.release();
      runOptions.release();

      if (rawList == null || rawList.isEmpty) return null;

      final firstBatch = rawList[0] as List<dynamic>;
      final resultVec = Float32List(384);

      double sumSq = 0.0;
      for (int i = 0; i < 384; i++) {
        final val = (firstBatch[i] as num).toDouble();
        resultVec[i] = val;
        sumSq += val * val;
      }

      // L2 Normalization
      final norm = math.sqrt(sumSq);
      if (norm > 0) {
        for (int i = 0; i < 384; i++) {
          resultVec[i] /= norm;
        }
      }

      return resultVec;
    } catch (e) {
      debugPrint('[ShariaSemanticAI] Error during inference: $e');
      return null;
    }
  }

  /// Searches the precomputed index using Cosine Similarity
  Future<List<SemanticMatchCandidate>> searchSemantic(
    String query, {
    int topK = 15,
  }) async {
    final stopwatch = Stopwatch()..start();
    final queryVec = await embedQuery(query);
    stopwatch.stop();

    if (queryVec == null || _indexedVectors.isEmpty) {
      return const [];
    }

    final candidates = <SemanticMatchCandidate>[];
    final count = _indexedVectors.length;

    for (int i = 0; i < count; i++) {
      final docVec = _indexedVectors[i];
      // Dot product of two unit vectors equals Cosine Similarity
      double dot = 0.0;
      for (int d = 0; d < 384; d++) {
        dot += queryVec[d] * docVec[d];
      }

      candidates.add(SemanticMatchCandidate(
        masalaId: _indexedMasalaIds[i],
        similarityScore: dot,
      ));
    }

    // Sort descending by similarity score
    candidates.sort((a, b) => b.similarityScore.compareTo(a.similarityScore));

    return candidates.take(topK).toList();
  }

  /// Returns detailed diagnostic report for developer debug mode
  Future<SemanticDiagnosticInfo> getDiagnosticInfo(String query) async {
    final sw = Stopwatch()..start();
    final queryVec = await embedQuery(query);
    sw.stop();

    if (queryVec == null) {
      return SemanticDiagnosticInfo(
        isAiLoaded: _isAiAvailable,
        statusMessage: _initStatus,
      );
    }

    final top = await searchSemantic(query, topK: 5);

    double sumSq = 0.0;
    for (int i = 0; i < queryVec.length; i++) {
      sumSq += queryVec[i] * queryVec[i];
    }

    return SemanticDiagnosticInfo(
      isAiLoaded: true,
      statusMessage: 'نموذج ONNX يعمل بنجاح على المعالج المحلي',
      vectorDimensions: queryVec.length,
      vectorNorm: math.sqrt(sumSq),
      sampleVector: queryVec.take(5).toList(),
      inferenceTimeMs: sw.elapsedMilliseconds,
      topCandidates: top,
    );
  }
}
