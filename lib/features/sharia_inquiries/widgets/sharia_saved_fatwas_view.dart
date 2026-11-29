import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../models/sharia_answer.dart';
import '../services/sharia_db_service.dart';
import '../screens/sharia_answer_screen.dart';

class ShariaSavedFatwasView extends StatefulWidget {
  const ShariaSavedFatwasView({super.key});

  @override
  State<ShariaSavedFatwasView> createState() => _ShariaSavedFatwasViewState();
}

class _ShariaSavedFatwasViewState extends State<ShariaSavedFatwasView> {
  final ShariaDbService _dbService = ShariaDbService();
  List<Map<String, dynamic>> _saved = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    setState(() => _isLoading = true);
    final items = await _dbService.getSavedFatwas();
    if (mounted) {
      setState(() {
        _saved = items;
        _isLoading = false;
      });
    }
  }

  Future<void> _removeFatwa(int id) async {
    await _dbService.removeSavedFatwa(id);
    _loadSaved();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_saved.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.bookmark_border_rounded, size: 64, color: isDark ? Colors.white30 : Colors.black26),
              const SizedBox(height: 16),
              const Text(
                'لا توجد استفتاءات محفوظة حالياً',
                style: TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'يمكنك حفظ أي مسألة أو حكم شرعي أثناء المحادثة أو البحث بالضغط على أيقونة الإشارة المرجعية.',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: isDark ? Colors.white60 : Colors.black54),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _saved.length,
      itemBuilder: (context, index) {
        final item = _saved[index];
        final id = item['id'] as int;
        final title = item['title'] as String? ?? '';
        final answer = item['answer'] as String? ?? '';
        final book = item['book_name'] as String? ?? '';
        final sourceUrl = item['source_url'] as String?;

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.all(14),
            title: Text(
              title,
              style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 6),
                Text(
                  answer,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Amiri', fontSize: 13),
                ),
                const SizedBox(height: 8),
                Text(
                  'المصدر: $book',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: isDark ? Colors.white60 : Colors.black54),
                ),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.share_outlined, size: 18),
                  onPressed: () => Share.share('$title\n\n$answer\n\nالمصدر: $book'),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                  onPressed: () => _removeFatwa(id),
                ),
              ],
            ),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ShariaAnswerScreen(
                    answer: ShariaAnswer(
                      title: title,
                      question: item['question'] as String? ?? title,
                      answer: answer,
                      source: book,
                      url: sourceUrl,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
