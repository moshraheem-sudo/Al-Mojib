import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/sharia_book.dart';
import '../models/sharia_answer.dart';
import '../services/sharia_db_service.dart';
import '../screens/sharia_answer_screen.dart';

class ShariaBooksView extends StatefulWidget {
  const ShariaBooksView({super.key});

  @override
  State<ShariaBooksView> createState() => _ShariaBooksViewState();
}

class _ShariaBooksViewState extends State<ShariaBooksView> {
  final ShariaDbService _dbService = ShariaDbService();
  String _selectedBook = '';
  List<ShariaAnswer> _bookMasael = [];
  bool _isLoadingMasael = false;

  void _openBook(ShariaBook book) async {
    setState(() {
      _selectedBook = book.title;
      _isLoadingMasael = true;
    });

    final masael = await _dbService.getMasaelByBook(book.title.split('(').first.trim());
    if (mounted) {
      setState(() {
        _bookMasael = masael;
        _isLoadingMasael = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_selectedBook.isNotEmpty) {
      return _buildBookDetailsView(isDark);
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Intro banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_stories_rounded, color: Color(0xFF1B3A57), size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'المكتبة والمصادر الفقهية المعتمدة',
                      style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      'تصفح الكتب والرسائل العملية لسماحة آية الله العظمى السيد علي السيستاني (دام ظله).',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: isDark ? Colors.white70 : Colors.black54),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Books Cards
        ...ShariaBook.defaultBooks.map((book) => _buildBookCard(book, isDark)),
      ],
    );
  }

  Widget _buildBookCard(ShariaBook book, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFF1B3A57).withOpacity(0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.menu_book_rounded, color: Color(0xFF1B3A57)),
        ),
        title: Text(
          book.title,
          style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            book.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
          ),
        ),
        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
        onTap: () => _openBook(book),
      ),
    );
  }

  Widget _buildBookDetailsView(bool isDark) {
    return Column(
      children: [
        // Back header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _selectedBook = ''),
              ),
              Expanded(
                child: Text(
                  _selectedBook,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _isLoadingMasael
              ? const Center(child: CircularProgressIndicator())
              : _bookMasael.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.library_books_outlined, size: 48, color: Colors.grey),
                          const SizedBox(height: 12),
                          const Text(
                            'المسائل مفهرسة في قاعدة البيانات المحلية',
                            style: TextStyle(fontFamily: 'Cairo', fontSize: 13),
                          ),
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            icon: const Icon(Icons.open_in_browser, size: 16),
                            label: const Text('فتح الكتاب على الموقع الرسمي', style: TextStyle(fontFamily: 'Cairo')),
                            onPressed: () {
                              launchUrl(Uri.parse('https://www.sistani.org/arabic/book/'),
                                  mode: LaunchMode.externalApplication);
                            },
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(14),
                      itemCount: _bookMasael.length,
                      itemBuilder: (context, index) {
                        final masala = _bookMasael[index];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          child: ListTile(
                            title: Text(
                              masala.title,
                              style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                masala.answer,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontFamily: 'Amiri', fontSize: 13),
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => ShariaAnswerScreen(answer: masala)),
                              );
                            },
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
