import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/sharia_answer.dart';

/// Optional local citation and synthesis service powered by Sadiq-Cite 8B (Sadiqoon)
/// Communicates with a local OpenAI-compatible server (Ollama, LM Studio, llama.cpp)
/// Strictly quotes retrieved rulings verbatim («...») and lists book & page citations without inventing rulings.
class SadiqCiteService {
  static final SadiqCiteService _instance = SadiqCiteService._internal();
  factory SadiqCiteService() => _instance;
  SadiqCiteService._internal();

  /// Default local OpenAI-compatible endpoint (e.g. Ollama or LM Studio)
  String baseUrl = 'http://localhost:11434/v1';
  String modelName = 'sadiqoon/sadiq-cite-8b';
  bool isEnabled = false;

  /// Official system prompt from Sadiqoon Technologies (sadiq_fiqh.py)
  static const String sadiqSystemPrompt =
      'أنت «صادق»، مساعد بحث في فقه أهل البيت (عليهم السلام). مهمتك أن تعثر في المقاطع المرفقة '
      'على النصوص الشرعية التي تخصّ سؤال السائل وتنقلها حرفيًّا بين علامتي «» مرقّمةً، ثم تسرد '
      'مصادرها بالكتاب ورقم الصفحة. لا تفتِ ولا تستنبط ولا تطبّق الحكم على حالة السائل. '
      'إن لم تجد في المقاطع ما يخصّ السؤال فقل ذلك صراحةً، وإن كان السؤال ناقصًا فاطلب التوضيح.';

  /// Checks if the local LLM server is accessible
  Future<bool> checkServerHealth() async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/models')).timeout(const Duration(seconds: 3));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Formats user question and retrieved passages exactly as Sadiq-Cite expects
  String formatPrompt(String question, List<ShariaAnswer> passages) {
    final buffer = StringBuffer();
    buffer.writeln('السؤال: $question\n');
    buffer.writeln('المقاطع المسترجعة من الكتب المعتمدة:');

    for (int i = 0; i < passages.length; i++) {
      final p = passages[i];
      final book = p.source ?? 'المصدر المعتمد';
      final ref = p.reference ?? (p.masalaNumber != null ? 'مسألة ${p.masalaNumber}' : '');
      buffer.writeln('[$i] [الكتاب: $book | $ref]');
      buffer.writeln('${p.title}\n${p.answer}\n');
    }

    return buffer.toString();
  }

  /// Invokes Sadiq-Cite 8B locally to formulate citation-grounded response
  Future<String?> citeQuestion({
    required String question,
    required List<ShariaAnswer> passages,
  }) async {
    if (!isEnabled || passages.isEmpty) return null;

    final userContent = formatPrompt(question, passages);

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/chat/completions'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'model': modelName,
          'messages': [
            {'role': 'system', 'content': sadiqSystemPrompt},
            {'role': 'user', 'content': userContent},
          ],
          'temperature': 0.1, // Near-zero temperature for strict faithfulness
          'max_tokens': 1024,
        }),
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final choice = data['choices']?[0];
        final reply = choice?['message']?['content'] as String?;
        if (reply != null && reply.trim().isNotEmpty) {
          return reply.trim();
        }
      }
    } catch (_) {
      // Local LLM server unavailable or timed out; fallback to extractive search
    }

    return null;
  }
}
