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
      final countResult = await db.rawQuery('SELECT COUNT(*) as count FROM masael');
      final count = Sqflite.firstIntValue(countResult) ?? 0;
      if (count < 600) {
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
        category TEXT NOT NULL,
        domain TEXT NOT NULL DEFAULT 'general',
        marja TEXT NOT NULL,
        source_url TEXT,
        verified INTEGER DEFAULT 1,
        keywords TEXT
      );
    ''');

    // FTS5 Virtual Table for fast Arabic full text search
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
          tokenize='unicode61'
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

  /// Searches the local knowledge base using Hybrid RAG (Dense ONNX Semantic + Sparse FTS5 + Domain Gating)
  Future<List<ShariaAnswer>> searchMasael(
    String query, {
    String? category,
    String? bookName,
    int limit = 15,
  }) async {
    final db = await database;
    final intent = ShariaIntentClassifier.classify(query);

    // 1. Dense Semantic Vector Search via ONNX Model
    final semanticAi = ShariaSemanticAiService();
    List<SemanticMatchCandidate> semanticMatches = [];
    try {
      if (semanticAi.isAiAvailable) {
        semanticMatches = await semanticAi.searchSemantic(query, topK: 30);
      }
    } catch (e) {
      debugPrint('[ShariaDbService] Semantic search error: $e');
    }

    // 2. Sparse FTS5 Full Text Search
    final ftsQuery = ArabicNlpService.buildFtsQuery(query);
    List<Map<String, dynamic>> ftsRows = [];
    if (ftsQuery.isNotEmpty) {
      try {
        const sql = '''
          SELECT m.*
          FROM masael m
          JOIN masael_fts f ON m.id = f.rowid
          WHERE masael_fts MATCH ?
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
            'SELECT * FROM masael WHERE ($likeConditions) LIMIT 15',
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

    for (final row in candidateRows) {
      final id = row['id'] as int;
      final domain = row['domain'] as String? ?? 'general';

      // STRICT DOMAIN GATING:
      if (intent.requiresStrictFiltering &&
          !ShariaIntentClassifier.isDomainCompatible(intent.primaryDomain, domain)) {
        continue;
      }

      final semScore = semanticScores[id] ?? 0.0;
      final semRank = semanticRanks[id] ?? 100;
      final ftsRank = ftsRanks[id] ?? 100;

      // Reciprocal Rank Fusion (RRF)
      final rrf = (1.0 / (60.0 + semRank)) + (1.0 / (60.0 + ftsRank));
      final finalScore = (semScore * 0.70) + (rrf * 15.0);

      // Relevance score threshold: reject weak matches
      if (semScore < 0.65 && ftsRank > 20) {
        continue;
      }

      final title = row['title'] as String? ?? '';
      final question = row['question'] as String? ?? '';
      final answer = row['answer'] as String? ?? '';
      final book = row['book_name'] as String? ?? 'المصادر المعتمدة';
      final masalaNum = row['masala_number'] as String? ?? '';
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
        relevanceScore: finalScore,
      );

      scoredAnswers.add(MapEntry(shariaAnswer, finalScore));
    }

    scoredAnswers.sort((a, b) => b.value.compareTo(a.value));
    return scoredAnswers.map((e) => e.key).take(limit).toList();
  }

  /// Returns masael for a specific book
  Future<List<ShariaAnswer>> getMasaelByBook(
    String bookName, {
    int limit = 50,
    int offset = 0,
  }) async {
    final db = await database;
    final rows = await db.query(
      'masael',
      where: 'book_name LIKE ?',
      whereArgs: ['%$bookName%'],
      limit: limit,
      offset: offset,
      orderBy: 'id ASC',
    );

    return rows.map((row) {
      final masalaNum = row['masala_number'] as String? ?? '';
      final book = row['book_name'] as String? ?? '';
      final reference = '$book ${masalaNum.isNotEmpty ? "($masalaNum)" : ""}';

      return ShariaAnswer(
        id: row['id'] as int?,
        title: row['title'] as String? ?? '',
        question: row['question'] as String? ?? '',
        answer: row['answer'] as String? ?? '',
        source: book,
        category: row['category'] as String?,
        reference: reference,
        url: row['source_url'] as String?,
        createdAt: row['chapter'] as String?,
      );
    }).toList();
  }

  /// Returns total count of indexed masa'il
  Future<int> getTotalMasaelCount() async {
    final db = await database;
    final res = await db.rawQuery('SELECT COUNT(*) as count FROM masael');
    return Sqflite.firstIntValue(res) ?? 0;
  }

  /// Returns unique books and count of rulings in each
  Future<List<Map<String, dynamic>>> getBooksSummary() async {
    final db = await database;
    return await db.rawQuery('''
      SELECT book_name, COUNT(*) as count, category
      FROM masael
      GROUP BY book_name
      ORDER BY count DESC
    ''');
  }

  // --- Saved Fatwas (Bookmarks) ---

  Future<int> saveFatwa(ShariaAnswer answer, {String? userNote}) async {
    final db = await database;
    return await db.insert(
      'saved_fatwas',
      {
        'masala_id': answer.id,
        'title': answer.title,
        'question': answer.question,
        'answer': answer.answer,
        'book_name': answer.source ?? 'المجيب',
        'masala_number': '',
        'marja': answer.reference ?? 'السيد علي السيستاني',
        'source_url': answer.url ?? '',
        'category': answer.category ?? 'عام',
        'saved_at': DateTime.now().toIso8601String(),
        'user_note': userNote ?? '',
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getSavedFatwas() async {
    final db = await database;
    return await db.query('saved_fatwas', orderBy: 'id DESC');
  }

  Future<bool> isFatwaSaved(int? id, String title) async {
    final db = await database;
    final res = await db.query(
      'saved_fatwas',
      where: 'title = ? OR (masala_id IS NOT NULL AND masala_id = ?)',
      whereArgs: [title, id ?? -1],
    );
    return res.isNotEmpty;
  }

  Future<int> removeSavedFatwa(int id) async {
    final db = await database;
    return await db.delete('saved_fatwas', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> removeSavedFatwaByTitle(String title) async {
    final db = await database;
    return await db.delete('saved_fatwas', where: 'title = ?', whereArgs: [title]);
  }

  // --- Chat History ---

  Future<void> saveChatMessage(ShariaChatMessage message) async {
    final db = await database;
    await db.insert('chat_history', message.toMap());
  }

  Future<List<ShariaChatMessage>> getChatHistory({
    String sessionId = 'default',
    int limit = 50,
  }) async {
    final db = await database;
    final rows = await db.query(
      'chat_history',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'id ASC',
      limit: limit,
    );
    return rows.map((r) => ShariaChatMessage.fromMap(r)).toList();
  }

  Future<void> clearChatHistory({String sessionId = 'default'}) async {
    final db = await database;
    await db.delete('chat_history', where: 'session_id = ?', whereArgs: [sessionId]);
  }
}
