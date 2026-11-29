import 'dart:convert';
import 'sharia_answer.dart';

class ShariaChatMessage {
  final int? id;
  final String sessionId;
  final String sender; // 'user' | 'assistant'
  final String message;
  final List<ShariaAnswer> sources;
  final DateTime timestamp;
  final String searchMode; // 'offline' | 'online' | 'hybrid'
  final bool isVoice;
  final String? detectedDomain;
  final String? detectedSubtopic;
  final int? latencyMs;
  final double? topSemanticScore;
  final String? rejectionReason;

  const ShariaChatMessage({
    this.id,
    required this.sessionId,
    required this.sender,
    required this.message,
    this.sources = const [],
    required this.timestamp,
    this.searchMode = 'hybrid',
    this.isVoice = false,
    this.detectedDomain,
    this.detectedSubtopic,
    this.latencyMs,
    this.topSemanticScore,
    this.rejectionReason,
  });

  bool get isUser => sender == 'user';
  bool get isAssistant => sender == 'assistant';

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'session_id': sessionId,
      'sender': sender,
      'message': message,
      'sources_json': jsonEncode(sources.map((s) => {
        'id': s.id,
        'title': s.title,
        'question': s.question,
        'answer': s.answer,
        'source': s.source,
        'category': s.category,
        'reference': s.reference,
        'url': s.url,
        'created_at': s.createdAt,
      }).toList()),
      'timestamp': timestamp.toIso8601String(),
      'search_mode': searchMode,
    };
  }

  factory ShariaChatMessage.fromMap(Map<String, dynamic> map) {
    List<ShariaAnswer> parsedSources = [];
    final sourcesStr = map['sources_json'] as String?;
    if (sourcesStr != null && sourcesStr.isNotEmpty) {
      try {
        final decoded = jsonDecode(sourcesStr) as List<dynamic>;
        parsedSources = decoded.map((item) {
          final m = item as Map<String, dynamic>;
          return ShariaAnswer(
            id: m['id'] as int?,
            title: m['title'] as String? ?? '',
            question: m['question'] as String? ?? '',
            answer: m['answer'] as String? ?? '',
            source: m['source'] as String?,
            category: m['category'] as String?,
            reference: m['reference'] as String?,
            url: m['url'] as String?,
            createdAt: m['created_at'] as String?,
          );
        }).toList();
      } catch (_) {}
    }

    return ShariaChatMessage(
      id: map['id'] as int?,
      sessionId: map['session_id'] as String? ?? 'default',
      sender: map['sender'] as String? ?? 'user',
      message: map['message'] as String? ?? '',
      sources: parsedSources,
      timestamp: DateTime.tryParse(map['timestamp'] as String? ?? '') ?? DateTime.now(),
      searchMode: map['search_mode'] as String? ?? 'hybrid',
    );
  }
}
