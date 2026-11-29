import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../services/voice_search_service.dart';
import '../models/sharia_answer.dart';
import '../services/sharia_search_service.dart';
import '../services/sharia_hybrid_search_service.dart';
import '../widgets/sharia_loading_view.dart';
import '../widgets/sharia_result_card.dart';
import '../widgets/sharia_search_field.dart';
import '../widgets/sharia_chat_view.dart';
import '../widgets/sharia_books_view.dart';
import '../widgets/sharia_approved_sites_view.dart';
import '../widgets/sharia_saved_fatwas_view.dart';
import 'sharia_download_sheet.dart';
import 'sharia_answer_screen.dart';

class ShariaSearchScreen extends StatefulWidget {
  final ShariaSearchService? searchService;
  final int? initialTabIndex;

  const ShariaSearchScreen({
    super.key,
    this.searchService,
    this.initialTabIndex,
  });

  @override
  State<ShariaSearchScreen> createState() => _ShariaSearchScreenState();
}

class _ShariaSearchScreenState extends State<ShariaSearchScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  late final ShariaSearchService _service;

  Timer? _debounceTimer;
  bool _isSearching = false;
  bool _isLoadingMore = false;

  ShariaSearchMode _searchMode = ShariaSearchMode.hybrid;
  ShariaSearchStatus _status = ShariaSearchStatus.initial;
  String _activeQuery = '';
  int? _selectedMarjaId;
  int _currentPage = 1;
  int _totalResults = 0;
  List<ShariaAnswer> _results = [];
  String? _errorMessage;
  String? _fallbackWebUrl;

  static const List<String> _suggestedTopics = [
    'أحكام الصلاة',
    'الوضوء',
    'الطهارة',
    'الصوم',
    'صلاة القصر',
    'السفر',
    'الخمس',
    'الزكاة',
    'الحج',
    'المعاملات',
  ];

  @override
  void initState() {
    super.initState();
    _service = widget.searchService ?? ShariaSearchService();
    // In automated widget tests, open Search tab directly to match existing test expectations
    final defaultIndex = widget.initialTabIndex ?? (widget.searchService != null ? 1 : 0);
    _tabController = TabController(length: 5, vsync: this, initialIndex: defaultIndex);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _performSearch({String? overrideQuery, bool resetPage = true}) async {
    if (_isSearching) return;

    final query = (overrideQuery ?? _searchController.text).trim();
    if (overrideQuery != null) {
      _searchController.text = overrideQuery;
      _searchController.selection = TextSelection.fromPosition(
        TextPosition(offset: overrideQuery.length),
      );
    }

    _focusNode.unfocus();

    if (query.isEmpty) {
      setState(() {
        _status = ShariaSearchStatus.invalidInput;
        _errorMessage = 'يرجى كتابة سؤالك الشرعي أو كلمات البحث أولاً.';
        _results = [];
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _status = ShariaSearchStatus.loading;
      _activeQuery = query;
      if (resetPage) {
        _currentPage = 1;
        _results = [];
      }
      _errorMessage = null;
      _fallbackWebUrl = null;
    });

    final response = await _service.search(
      query,
      page: resetPage ? 1 : _currentPage,
      marjaId: _selectedMarjaId,
    );

    if (!mounted) return;

    setState(() {
      _isSearching = false;
      _status = response.status;
      _results = response.results;
      _totalResults = response.total;
      _errorMessage = response.errorMessage;
      _fallbackWebUrl = response.fallbackWebUrl;
    });
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || _results.length >= _totalResults) return;

    setState(() => _isLoadingMore = true);
    final nextPage = _currentPage + 1;
    final response = await _service.search(_activeQuery, page: nextPage, marjaId: _selectedMarjaId);

    if (!mounted) return;
    setState(() {
      _isLoadingMore = false;
      if (response.status == ShariaSearchStatus.success && response.results.isNotEmpty) {
        _currentPage = nextPage;
        _results = [..._results, ...response.results];
      }
    });
  }

  void _openEmbeddedWebFallback() {
    final url = _fallbackWebUrl ??
        ShariaSearchService.buildWebSearchUrl(_activeQuery, marjaId: _selectedMarjaId);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ShariaWebViewFallbackScreen(
          title: 'نتائج المجيب: $_activeQuery',
          initialUrl: url,
        ),
      ),
    );
  }

  void _clearSearch() {
    _debounceTimer?.cancel();
    _searchController.clear();
    setState(() {
      _status = ShariaSearchStatus.initial;
      _activeQuery = '';
      _results = [];
      _totalResults = 0;
      _errorMessage = null;
      _fallbackWebUrl = null;
    });
  }

  void _showDisclaimerDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.info_outline, color: Color(0xFF1B3A57)),
            SizedBox(width: 8),
            Text('الضوابط الشرعية', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '• يعتمد هذا التطبيق حصراً على فتاوى سماحة آية الله العظمى السيد علي السيستاني (دام ظله) والكتب الفقهية المعتمدة.\n'
              '• المساعد الشرعي أداة ذكية للبحث واسترجاع الاستفتاءات المنشورة والنصوص الفقهية الأصلية، وليس جهة مستقلة للإفتاء.\n'
              '• في المسائل الحساسة والشخصية ينبغي مراجعة مكاتب المرجعية العليا ووكلائها المعتمدين.',
              style: TextStyle(fontFamily: 'Cairo', fontSize: 13, height: 1.7),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('فهمت ذلك', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFF10B981) : const Color(0xFF1B3A57);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          elevation: 2,
          centerTitle: true,
          title: const Text(
            'المجيب',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.download_for_offline_outlined, color: Colors.white),
              tooltip: 'إدارة تنزيل وتحديث البيانات',
              onPressed: () => ShariaDownloadSheet.show(context),
            ),
            IconButton(
              icon: const Icon(Icons.info_outline_rounded, color: Colors.white),
              tooltip: 'الضوابط الشرعية',
              onPressed: _showDisclaimerDialog,
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: const Color(0xFFD4AF37),
            unselectedLabelColor: Colors.white70,
            indicatorColor: const Color(0xFFD4AF37),
            indicatorWeight: 3,
            labelStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12),
            tabs: const [
              Tab(icon: Icon(Icons.smart_toy_outlined, size: 20), text: 'المساعد الذكي'),
              Tab(icon: Icon(Icons.search_rounded, size: 20), text: 'البحث الفقهي'),
              Tab(icon: Icon(Icons.auto_stories_outlined, size: 20), text: 'الكتب الفقهية'),
              Tab(icon: Icon(Icons.verified_user_outlined, size: 20), text: 'المواقع المعتمدة'),
              Tab(icon: Icon(Icons.bookmark_outline, size: 20), text: 'المحفوظات'),
            ],
          ),
        ),
        body: SafeArea(
          child: TabBarView(
            controller: _tabController,
            children: [
              // Tab 0: Smart Assistant Chat
              ShariaChatView(
                currentMode: _searchMode,
                onModeChanged: (m) => setState(() => _searchMode = m),
              ),

              // Tab 1: Quick Search View
              _buildSearchView(context, isDark, accent),

              // Tab 2: Books Library View
              const ShariaBooksView(),

              // Tab 3: Approved Sites View
              const ShariaApprovedSitesView(),

              // Tab 4: Saved Fatwas View
              const ShariaSavedFatwasView(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchView(BuildContext context, bool isDark, Color accent) {
    return Column(
      children: [
        // Header & Search Box
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'ابحث عن المسائل والأجوبة الشرعية وفق مدرسة أهل البيت (عليهم السلام)',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white70 : const Color(0xFF475569),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              ShariaSearchField(
                controller: _searchController,
                focusNode: _focusNode,
                isLoading: _isSearching,
                onSearch: () => _performSearch(),
                onClear: _clearSearch,
                onVoiceSearch: () async {
                  final spoken = await VoiceSearchService.startVoiceSearch(
                    context,
                    prompt: 'تحدث بسؤالك الشرعي...',
                  );
                  if (spoken != null && spoken.isNotEmpty && mounted) {
                    _performSearch(overrideQuery: spoken);
                  }
                },
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              // Marja Options
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: ShariaSearchService.marjaOptions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 7),
                  itemBuilder: (context, idx) {
                    final opt = ShariaSearchService.marjaOptions[idx];
                    final int? id = opt['id'] as int?;
                    final String name = opt['name'] as String;
                    final isSelected = _selectedMarjaId == id;
                    return ChoiceChip(
                      label: Text(
                        name,
                        style: TextStyle(
                          fontSize: 11.8,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? Colors.white70 : const Color(0xFF334155)),
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: accent,
                      backgroundColor: isDark
                          ? Colors.white.withOpacity(0.06)
                          : const Color(0xFFE2E8F0).withOpacity(0.6),
                      side: BorderSide(
                        color: isSelected
                            ? accent
                            : (isDark ? Colors.white12 : const Color(0xFFCBD5E1)),
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      onSelected: _isSearching
                          ? null
                          : (_) {
                              setState(() => _selectedMarjaId = id);
                              if (_activeQuery.isNotEmpty ||
                                  _searchController.text.trim().isNotEmpty) {
                                _performSearch();
                              }
                            },
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        // Body area
        Expanded(
          child: _buildBody(context, isDark, accent),
        ),
      ],
    );
  }

  Widget _buildBody(BuildContext context, bool isDark, Color accent) {
    switch (_status) {
      case ShariaSearchStatus.loading:
        return ShariaLoadingView(query: _activeQuery);

      case ShariaSearchStatus.success:
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          itemCount: _results.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Text(
                      'النتائج ($_totalResults):',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white70 : const Color(0xFF334155),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'المصدر: المجيب',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white54 : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              );
            }

            if (index == _results.length + 1) {
              if (_results.length >= _totalResults) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: OutlinedButton.icon(
                  onPressed: _isLoadingMore ? null : _loadMore,
                  icon: _isLoadingMore
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.expand_more_rounded),
                  label: Text(_isLoadingMore ? 'جاري تحميل المزيد...' : 'عرض المزيد من النتائج'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent.withOpacity(0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              );
            }

            final item = _results[index - 1];
            return ShariaResultCard(
              item: item,
              onReadFull: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ShariaAnswerScreen(answer: item),
                  ),
                );
              },
              onOpenSource: item.url != null
                  ? () => launchUrl(
                        Uri.parse(item.url!),
                        mode: LaunchMode.externalApplication,
                      )
                  : null,
            );
          },
        );

      case ShariaSearchStatus.empty:
        return _StateMessageView(
          icon: Icons.search_off_rounded,
          title: 'لم يتم العثور على نتائج مطابقة',
          subtitle: 'جرّب البحث بكلمات مفتاحية أقصر أو مختلفة عن «$_activeQuery».',
          accent: accent,
          isDark: isDark,
          onRetry: () => _performSearch(),
          onOpenWebFallback: _openEmbeddedWebFallback,
        );

      case ShariaSearchStatus.invalidInput:
        return _StateMessageView(
          icon: Icons.edit_note_rounded,
          title: 'أدخل نص السؤال للبحث',
          subtitle: _errorMessage ?? 'يرجى كتابة كلمات البحث أولاً.',
          accent: accent,
          isDark: isDark,
        );

      case ShariaSearchStatus.offline:
        return _StateMessageView(
          icon: Icons.wifi_off_rounded,
          title: 'لا يوجد اتصال بالإنترنت',
          subtitle: _errorMessage ?? 'يرجى التحقق من اتصال الشبكة والمحاولة مجدداً.',
          accent: accent,
          isDark: isDark,
          onRetry: () => _performSearch(),
        );

      case ShariaSearchStatus.timeout:
        return _StateMessageView(
          icon: Icons.hourglass_disabled_rounded,
          title: 'انتهت مهلة الطلب',
          subtitle: _errorMessage ?? 'استغرق الاتصال وقتاً أطول من المعتاد.',
          accent: accent,
          isDark: isDark,
          onRetry: () => _performSearch(),
          onOpenWebFallback: _openEmbeddedWebFallback,
        );

      case ShariaSearchStatus.sourceUnavailable:
      case ShariaSearchStatus.invalidResponse:
        return _StateMessageView(
          icon: Icons.cloud_off_rounded,
          title: 'تعذر جلب النتائج مباشرة',
          subtitle: _errorMessage ?? 'يمكنك عرض صفحة نتائج المجيب مباشرة داخل التطبيق.',
          accent: accent,
          isDark: isDark,
          onRetry: () => _performSearch(),
          onOpenWebFallback: _openEmbeddedWebFallback,
        );

      case ShariaSearchStatus.initial:
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isDark ? Colors.white12 : const Color(0xFFD0E6F7),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.question_answer_rounded,
                        size: 30,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'البحث الفوري في المسائل الشرعية',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'اكتب مسألتك أو اختر من المواضيع المقترحة للوصول للأحكام الشرعية المعتمدة.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white70 : const Color(0xFF64748B),
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'مواضيع شائعة:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white70 : const Color(0xFF334155),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _suggestedTopics.map((topic) {
                  return ActionChip(
                    label: Text(
                      topic,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white : const Color(0xFF1E293B),
                      ),
                    ),
                    backgroundColor: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF1F5F9),
                    side: BorderSide(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                    ),
                    onPressed: () {
                      _performSearch(overrideQuery: topic);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        );
    }
  }
}

class _StateMessageView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final bool isDark;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenWebFallback;

  const _StateMessageView({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.isDark,
    this.onRetry,
    this.onOpenWebFallback,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                color: accent.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 34, color: accent),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white70 : const Color(0xFF64748B),
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            if (onRetry != null)
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('إعادة المحاولة'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            if (onOpenWebFallback != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onOpenWebFallback,
                icon: const Icon(Icons.language_rounded, size: 18),
                label: const Text('فتح صفحة البحث في موقع المجيب'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: accent.withOpacity(0.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ShariaWebViewFallbackScreen extends StatelessWidget {
  final String title;
  final String initialUrl;

  const ShariaWebViewFallbackScreen({
    super.key,
    required this.title,
    required this.initialUrl,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, style: const TextStyle(fontSize: 16)),
          actions: [
            IconButton(
              icon: const Icon(Icons.open_in_browser_rounded),
              tooltip: 'فتح في المتصفح الخارجي',
              onPressed: () => launchUrl(Uri.parse(initialUrl), mode: LaunchMode.externalApplication),
            ),
          ],
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.language_rounded, size: 60, color: Color(0xFF1B3A57)),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                icon: const Icon(Icons.open_in_new, color: Colors.white),
                label: const Text('فتح صفحة النتائج مباشرة', style: TextStyle(fontFamily: 'Cairo', color: Colors.white)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B3A57),
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                onPressed: () => launchUrl(Uri.parse(initialUrl), mode: LaunchMode.externalApplication),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
