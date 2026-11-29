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
  List<ShariaBook> _books = ShariaBook.defaultBooks;
  String _selectedBook = '';
  List<ShariaAnswer> _bookMasael = [];
  bool _isLoadingMasael = false;
  bool _isLoadingBooks = true;

  @override
  void initState() {
    super.initState();
    _loadBooks();
  }

  Future<void> _loadBooks() async {
    final loaded = await ShariaBook.loadDynamicBooks();
    if (mounted) {
      setState(() {
        _books = loaded;
        _isLoadingBooks = false;
      });
    }
  }

  void _openBook(ShariaBook book) async {
    setState(() {
      _selectedBook = book.title;
      _isLoadingMasael = true;
    });

    final searchPrefix = book.title.split('(').first.trim();
    final masael = await _dbService.getMasaelByBook(searchPrefix);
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

    if (_isLoadingBooks) {
      return const Center(child: CircularProgressIndicator());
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
              const Icon(Icons.auto_stories_rounded, color: Color(0xFF1B4332), size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'المكتبة الفقهية الرقمية المعتمدة',
                      style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      'الكتب والرسائل العملية لسماحة آية الله العظمى السيد علي السيستاني (دام ظله) المفهرسة في محرك الذكاء الاصطناعي.',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: isDark ? Colors.white70 : Colors.black54),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Dynamic Books List
        ..._books.map((book) => _buildBookCard(book, isDark)),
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
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openBook(book),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Book Spine Icon
                Container(
                  width: 44,
                  height: 56,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1B4332),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.15),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(Icons.menu_book_rounded, color: Color(0xFFD4AF37), size: 24),
                  ),
                ),
                const SizedBox(width: 14),

                // Book Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        book.author,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF2D6A4F),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        book.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          height: 1.5,
                          color: isDark ? Colors.white60 : Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${book.masaelCount} مسألة',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: isDark ? Colors.white70 : Colors.black87,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (book.totalPages > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${book.totalPages} صفحة',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.white70 : Colors.black87,
                                ),
                              ),
                            ),
                          const Spacer(),
                          if (book.url != null)
                            IconButton(
                              icon: const Icon(Icons.open_in_new_rounded, size: 16),
                              tooltip: 'فتح الكتاب في الموقع الرسمي',
                              onPressed: () => launchUrl(Uri.parse(book.url!)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBookDetailsView(bool isDark) {
    return Column(
      children: [
        // Back bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
            border: Border(bottom: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_forward_rounded),
                onPressed: () => setState(() {
                  _selectedBook = '';
                  _bookMasael = [];
                }),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _selectedBook,
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),

        // List of masael
        Expanded(
          child: _isLoadingMasael
              ? const Center(child: CircularProgressIndicator())
              : _bookMasael.isEmpty
                  ? Center(
                      child: Text(
                        'لا توجد مسائل مفهرسة حالياً لهذا الكتاب.',
                        style: TextStyle(fontFamily: 'Cairo', color: isDark ? Colors.white60 : Colors.black54),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _bookMasael.length,
                      itemBuilder: (ctx, i) {
                        final m = _bookMasael[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          child: ListTile(
                            title: Text(
                              m.title,
                              style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              m.answer,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontFamily: 'Amiri', fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_left_rounded),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ShariaAnswerScreen(answer: m),
                                ),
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
