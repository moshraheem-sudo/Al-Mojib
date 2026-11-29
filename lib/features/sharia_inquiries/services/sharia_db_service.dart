import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/sharia_answer.dart';
import '../models/sharia_chat_message.dart';
import 'arabic_nlp_service.dart';
import 'sharia_semantic_ai_service.dart';
import 'sharia_intent_classifier.dart';

class ShariaDbService {
  static final ShariaDbService _instance = ShariaDbService._internal();
  factory ShariaDbService() => _instance;
  ShariaDbService._internal();

  Database? _db;
  bool _isInitializing = false;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    _db = await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    if (_isInitializing) {
      while (_isInitializing) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      if (_db != null && _db!.isOpen) return _db!;
    }
    _isInitializing = true;

    try {
      final dbFolder = await getDatabasesPath();
      final dbPath = p.join(dbFolder, 'sharia_knowledge_v2.db');

      final db = await openDatabase(
        dbPath,
        version: 2,
        onCreate: (db, version) async {
          await _createTables(db);
          await _seedFromAsset(db);
        },
      );

      // Verify that tables exist and have seed data
      try {
        final countResult = await db.rawQuery('SELECT COUNT(*) as count FROM masael');
        final count = Sqflite.firstIntValue(countResult) ?? 0;
        if (count < 600) {
          await _seedFromAsset(db);
        }
      } catch (_) {
        await _createTables(db);
        await _seedFromAsset(db);
      }

      _db = db;
      return db;
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _createTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS masael (
        id INTEGER PRIMARY KEY,
        masala_number TEXT,
        title TEXT NOT NULL,
        question TEXT NOT NULL,
        answer TEXT NOT NULL,
        book_name TEXT NOT NULL,
        chapter TEXT,
        category TEXT,
        domain TEXT NOT NULL,
        marja TEXT NOT NULL,
        source_url TEXT,
        verified INTEGER DEFAULT 1,
        keywords TEXT
      );
    ''');

    // Indexes on core fields
    await db.execute('CREATE INDEX IF NOT EXISTS idx_masael_domain ON masael(domain);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_masael_book ON masael(book_name);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_masael_number ON masael(masala_number);');

    // FTS5 Virtual Table for BM25 full-text search
    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS masael_fts USING fts5(
          title,
          question,
          answer,
          keywords,
          book_name,
          category,
          domain,
          content='masael',
          content_rowid='id',
          tokenize = 'unicode61 remove_diacritics 2'
        );
      ''');

      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS masael_ai AFTER INSERT ON masael BEGIN
          INSERT INTO masael_fts(rowid, title, question, answer, keywords, book_name, category, domain)
          VALUES (new.id, new.title, new.question, new.answer, new.keywords, new.book_name, new.category, new.domain);
        END;
      ''');
    } catch (e) {
      debugPrint('FTS5 virtual table note: $e');
    }

    // Chat history table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chat_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id TEXT NOT NULL,
        sender TEXT NOT NULL,
        message TEXT NOT NULL,
        sources_json TEXT,
        timestamp TEXT NOT NULL,
        search_mode TEXT NOT NULL
      );
    ''');

    // Saved fatwas table
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_fatwas (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        masala_id INTEGER,
        title TEXT NOT NULL,
        question TEXT NOT NULL,
        answer TEXT NOT NULL,
        book_name TEXT NOT NULL,
        masala_number TEXT,
        marja TEXT NOT NULL,
        source_url TEXT,
        category TEXT,
        saved_at TEXT NOT NULL,
        user_note TEXT
      );
    ''');
  }

  Future<void> _seedFromAsset(Database db) async {
    try {
      final jsonStr = await rootBundle.loadString('assets/data/sharia_seed.json');
      final List<dynamic> list = jsonDecode(jsonStr);

      await db.execute('DELETE FROM masael;');
      try {
        await db.execute('DELETE FROM masael_fts;');
      } catch (_) {}

      final batch = db.batch();
      for (final item in list) {
        final m = item as Map<String, dynamic>;
        batch.insert('masael', {
          'id': m['id'],
          'masala_number': m['masala_number'] ?? '',
          'title': m['title'] ?? '',
          'question': m['question'] ?? '',
          'answer': m['answer'] ?? '',
          'book_name': m['book_name'] ?? 'الاستفتاءات الشرعية',
          'chapter': m['chapter'] ?? '',
          'category': m['category'] ?? 'عام',
          'domain': m['domain'] ?? 'general',
          'marja': m['marja'] ?? 'السيد علي السيستاني',
          'source_url': m['source_url'] ?? 'https://www.sistani.org/arabic/',
          'verified': 1,
          'keywords': m['keywords'] ?? '',
        });
      }
      await batch.commit(noResult: true);
      debugPrint('Successfully seeded ${list.length} Sharia records into SQLite database.');
    } catch (e) {
      debugPrint('Error loading sharia_seed.json: $e');
    }
  }

  /// Searches the local knowledge base using Hybrid RAG (Dense ONNX Semantic + SQLite FTS5 BM25 + Domain Gating)
  Future<List<ShariaAnswer>> searchMasael(
    String query, {
    Float32List? precomputedEmbedding,
    FiqhIntent? precomputedIntent,
    String? category,
    String? bookName,
    int limit = 15,
  }) async {
    final db = await database;
    final intent = precomputedIntent ?? ShariaIntentClassifier.classify(query);

    if (intent.isOutOfDomain) {
      return const [];
    }

    // 1. Dense Semantic Vector Search via ONNX Model
    final semanticAi = ShariaSemanticAiService();
    List<SemanticMatchCandidate> semanticMatches = [];
    try {
      semanticMatches = await semanticAi.searchSemantic(
        query,
        precomputedEmbedding: precomputedEmbedding,
        topK: 30,
      );
    } catch (e) {
      debugPrint('[ShariaDbService] Semantic search error: $e');
    }

    // 2. Sparse FTS5 Full Text Search with true BM25 ORDER BY
    final ftsQuery = ArabicNlpService.buildFtsQuery(query);
    List<Map<String, dynamic>> ftsRows = [];
    if (ftsQuery.isNotEmpty) {
      try {
        const sql = '''
          SELECT m.*, bm25(masael_fts) AS bm25_rank
          FROM masael m
          JOIN masael_fts f ON m.id = f.rowid
          WHERE masael_fts MATCH ?
          ORDER BY bm25(masael_fts) ASC
          LIMIT 30
        ''';
        ftsRows = await db.rawQuery(sql, [ftsQuery]);
      } catch (e) {
        debugPrint('FTS5 query failed: $e');
      }
    }

    // 3. Fallback to SQL LIKE only if both Semantic and FTS gave zero candidates
    if (semanticMatches.isEmpty && ftsRows.isEmpty) {
      final terms = ArabicNlpService.expandQueryTerms(query);
      final likeTokens = terms.where((t) => t.length > 2).take(3).toList();
      if (likeTokens.isNotEmpty) {
        final likeConditions = likeTokens
            .map((_) => '(title LIKE ? OR question LIKE ? OR keywords LIKE ?)')
            .join(' AND ');

        final likeArgs = likeTokens.map((t) => '%$t%').toList();
        try {
          ftsRows = await db.rawQuery(
            'SELECT *, 0.0 AS bm25_rank FROM masael WHERE ($likeConditions) LIMIT 15',
            likeArgs,
          );
        } catch (_) {}
      }
    }

    // Candidate ranking map
    final Map<int, double> semanticScores = {
      for (final m in semanticMatches) m.masalaId: m.similarityScore
    };
    final Map<int, int> semanticRanks = {};
    for (int i = 0; i < semanticMatches.length; i++) {
      semanticRanks[semanticMatches[i].masalaId] = i + 1;
    }

    final Map<int, int> ftsRanks = {};
    for (int i = 0; i < ftsRows.length; i++) {
      final id = ftsRows[i]['id'] as int;
      ftsRanks[id] = i + 1;
    }

    final candidateIds = <int>{...semanticScores.keys, ...ftsRanks.keys};
    if (candidateIds.isEmpty) return const [];

    final placeholders = List.filled(candidateIds.length, '?').join(',');
    final candidateRows = await db.rawQuery(
      'SELECT * FROM masael WHERE id IN ($placeholders)',
      candidateIds.toList(),
    );

    final List<MapEntry<ShariaAnswer, double>> scoredAnswers = [];
    final Set<String> deduplicationFingerprints = {};

    final queryNormalized = ArabicNlpService.normalize(query);

    for (final row in candidateRows) {
      final id = row['id'] as int;
      final domain = row['domain'] as String? ?? 'general';

      // STRICT DOMAIN GATING:
      if (intent.requiresStrictFiltering &&
          !ShariaIntentClassifier.isDomainCompatible(intent.primaryDomain, domain)) {
        continue;
      }

      final title = row['title'] as String? ?? '';
      final question = row['question'] as String? ?? '';
      final answer = row['answer'] as String? ?? '';
      final book = row['book_name'] as String? ?? 'المصادر المعتمدة';
      final masalaNum = row['masala_number'] as String? ?? '';
      final keywords = row['keywords'] as String? ?? '';

      // Deduplication by Book + Masala Number + Normalized Title Prefix
      final normTitle = ArabicNlpService.normalize(title);
      final fingerprint = '$book:$masalaNum:${normTitle.takeChars(30)}';
      if (deduplicationFingerprints.contains(fingerprint)) {
        continue;
      }
      deduplicationFingerprints.add(fingerprint);

      final semScore = semanticScores[id] ?? 0.0;
      final semRank = semanticRanks[id] ?? 100;
      final ftsRank = ftsRanks[id] ?? 100;

      // Lexical topic overlap
      final candidateCombinedText = '$title $question $keywords $answer';
      final lexicalOverlap = ArabicNlpService.computeLexicalRelevance(query, candidateCombinedText);

      // Topic specificity boost / penalty
      double specificityModifier = 0.0;
      final normCombined = ArabicNlpService.normalize(candidateCombinedText);

      // Check specific user subtopic matches
      if (queryNormalized.contains(ArabicNlpService.normalize('كيفية')) ||
          queryNormalized.contains(ArabicNlpService.normalize('شلون'))) {
        if (normCombined.contains(ArabicNlpService.normalize('ترتيبي')) ||
            normCombined.contains(ArabicNlpService.normalize('كيفية')) ||
            normCombined.contains(ArabicNlpService.normalize('طريقة'))) {
          specificityModifier += 0.15;
        }
      }

      if (queryNormalized.contains(ArabicNlpService.normalize('بخاخ')) &&
          normCombined.contains(ArabicNlpService.normalize('بخاخ'))) {
        specificityModifier += 0.25;
      }

      if (queryNormalized.contains(ArabicNlpService.normalize('مضاف')) &&
          normCombined.contains(ArabicNlpService.normalize('مضاف'))) {
        specificityModifier += 0.25;
      }

      if ((queryNormalized.contains(ArabicNlpService.normalize('الثانية والثالثة')) ||
          (queryNormalized.contains(ArabicNlpService.normalize('ثانية')) && queryNormalized.contains(ArabicNlpService.normalize('ثالثة')))) &&
          (normCombined.contains(ArabicNlpService.normalize('الثانية والثالثة')) ||
           normCombined.contains(ArabicNlpService.normalize('880')) ||
           masalaNum.contains('880'))) {
        specificityModifier += 0.35;
      }

      if (queryNormalized.contains(ArabicNlpService.normalize('قبل')) &&
          queryNormalized.contains(ArabicNlpService.normalize('وقت'))) {
        if (normCombined.contains(ArabicNlpService.normalize('قبل الوقت')) ||
            normCombined.contains(ArabicNlpService.normalize('508')) ||
            masalaNum.contains('508') ||
            normCombined.contains(ArabicNlpService.normalize('لم يبدا')) ||
            normCombined.contains(ArabicNlpService.normalize('تقديم الصلاة'))) {
          specificityModifier += 0.50;
        } else if (normCombined.contains(ArabicNlpService.normalize('فضل')) ||
                   normCombined.contains(ArabicNlpService.normalize('افضل الاعمال'))) {
          specificityModifier -= 0.35;
        }
      }

      if (queryNormalized.contains(ArabicNlpService.normalize('خمس')) &&
          normCombined.contains(ArabicNlpService.normalize('خمس'))) {
        specificityModifier += 0.20;
      }

      // Reciprocal Rank Fusion (RRF) with BM25
      final rrf = (1.0 / (60.0 + semRank)) + (1.0 / (60.0 + ftsRank));
      final finalScore = (semScore * 0.50) + (rrf * 15.0) + (lexicalOverlap * 0.20) + specificityModifier;

      // Culling threshold: reject completely unrelated answers
      if (semScore < 0.65 && ftsRank > 25 && lexicalOverlap < 0.05) {
        continue;
      }

      final reference = '$book ${masalaNum.isNotEmpty ? "($masalaNum)" : ""}';

      final shariaAnswer = ShariaAnswer(
        id: id,
        title: title,
        question: question,
        answer: answer,
        source: book,
        category: row['category'] as String?,
        reference: reference,
        url: row['source_url'] as String?,
        createdAt: row['chapter'] as String?,
        domain: domain,
        masalaNumber: masalaNum,
        relevanceScore: finalScore,
      );

      scoredAnswers.add(MapEntry(shariaAnswer, finalScore));
    }

    // Sort by final hybrid score descending
    scoredAnswers.sort((a, b) => b.value.compareTo(a.value));

    return scoredAnswers.map((e) => e.key).take(limit).toList();
  }

  // Chat History & Saved Fatwas methods
  Future<void> saveChatMessage(ShariaChatMessage msg) async {
    final db = await database;
    await db.insert('chat_history', msg.toMap());
  }

  Future<List<ShariaChatMessage>> getChatHistory({int limit = 50}) async {
    final db = await database;
    final rows = await db.query(
      'chat_history',
      orderBy: 'id ASC',
      limit: limit,
    );
    return rows.map(ShariaChatMessage.fromMap).toList();
  }

  Future<void> clearChatHistory() async {
    final db = await database;
    await db.delete('chat_history');
  }

  Future<void> saveFatwa(ShariaAnswer ans) async {
    final db = await database;
    await db.insert('saved_fatwas', {
      'masala_id': ans.id,
      'title': ans.title,
      'question': ans.question,
      'answer': ans.answer,
      'book_name': ans.source ?? '',
      'masala_number': ans.masalaNumber ?? '',
      'marja': 'السيد علي السيستاني',
      'source_url': ans.url,
      'category': ans.category,
      'saved_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<ShariaAnswer>> getSavedFatwas() async {
    final db = await database;
    final rows = await db.query('saved_fatwas', orderBy: 'id DESC');
    return rows.map((r) => ShariaAnswer(
      id: r['masala_id'] as int?,
      title: r['title'] as String? ?? '',
      question: r['question'] as String? ?? '',
      answer: r['answer'] as String? ?? '',
      source: r['book_name'] as String?,
      category: r['category'] as String?,
      url: r['source_url'] as String?,
      masalaNumber: r['masala_number'] as String?,
      reference: '${r['book_name']} (${r['masala_number'] ?? ""})',
    )).toList();
  }

  Future<void> deleteSavedFatwa(int id) async {
    final db = await database;
    await db.delete('saved_fatwas', where: 'id = ? OR masala_id = ?', whereArgs: [id, id]);
  }

  Future<void> removeSavedFatwa(int id) => deleteSavedFatwa(id);

  Future<List<ShariaAnswer>> getMasaelByBook(String bookPrefix) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT * FROM masael WHERE book_name LIKE ? ORDER BY id ASC LIMIT 100',
      ['%$bookPrefix%'],
    );
    return rows.map((r) => ShariaAnswer(
      id: r['id'] as int?,
      title: r['title'] as String? ?? '',
      question: r['question'] as String? ?? '',
      answer: r['answer'] as String? ?? '',
      source: r['book_name'] as String?,
      category: r['category'] as String?,
      reference: '${r['book_name']} (${r['masala_number'] ?? ""})',
      url: r['source_url'] as String?,
      masalaNumber: r['masala_number'] as String?,
    )).toList();
  }
}

extension _StringExt on String {
  String takeChars(int n) => length <= n ? this : substring(0, n);
}
