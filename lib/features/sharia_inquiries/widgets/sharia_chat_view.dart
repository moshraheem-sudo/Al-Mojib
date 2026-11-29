import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../services/voice_search_service.dart';
import '../models/sharia_answer.dart';
import '../models/sharia_chat_message.dart';
import '../services/sharia_db_service.dart';
import '../services/sharia_hybrid_search_service.dart';
import '../screens/sharia_answer_screen.dart';

class ShariaChatView extends StatefulWidget {
  final ShariaSearchMode currentMode;
  final ValueChanged<ShariaSearchMode> onModeChanged;

  const ShariaChatView({
    super.key,
    required this.currentMode,
    required this.onModeChanged,
  });

  @override
  State<ShariaChatView> createState() => _ShariaChatViewState();
}

class _ShariaChatViewState extends State<ShariaChatView> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ShariaDbService _dbService = ShariaDbService();
  final ShariaHybridSearchService _assistantService = ShariaHybridSearchService();

  List<ShariaChatMessage> _messages = [];
  bool _isLoading = false;
  bool _developerDebugMode = true; // Enabled in experimental build

  static const List<String> _quickSuggestions = [
    'الشك بين الثالثة والرابعة',
    'وضوء الجبيرة واللصقة',
    'بخاخ الربو في الصيام',
    'حساب رأس السنة الخمسية',
    'حكم التاتو والوشم',
    'مسافة قصر الصلاة للمسافر',
    'طلاء الأظافر والوضوء',
    'فوائد البنوك والودائع',
  ];

  @override
  void initState() {
    super.initState();
    _loadChatHistory();
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadChatHistory() async {
    final history = await _dbService.getChatHistory();
    if (history.isNotEmpty) {
      if (mounted) setState(() => _messages = history);
    } else {
      // Add welcome assistant message
      final welcome = ShariaChatMessage(
        sessionId: 'default',
        sender: 'assistant',
        message: 'أهلاً بك في المساعد الشرعي الذكي لتطبيق نور العترة.\n\n'
            'يمكنك سؤالي عن أي مسألة فقهية أو حكم شرعي وفق فتاوى سماحة السيد علي السيستاني (دام ظله) باللغة العربية الفصحى أو باللهجة العراقية.\n\n'
            'تنبيه: هذا المساعد أداة ذكية للبحث في الاستفتاءات المنشورة والكتب المعتمدة وليس جهة مستقلة للإفتاء.',
        timestamp: DateTime.now(),
        searchMode: widget.currentMode.name,
      );
      if (mounted) setState(() => _messages = [welcome]);
    }
  }

  Future<void> _sendMessage([String? predefinedText]) async {
    final text = (predefinedText ?? _textController.text).trim();
    if (text.isEmpty || _isLoading) return;

    _textController.clear();

    final userMsg = ShariaChatMessage(
      sessionId: 'default',
      sender: 'user',
      message: text,
      timestamp: DateTime.now(),
      searchMode: widget.currentMode.name,
    );

    setState(() {
      _messages.add(userMsg);
      _isLoading = true;
    });
    _scrollToBottom();
    await _dbService.saveChatMessage(userMsg);

    try {
      final response = await _assistantService.askAssistant(
        text,
        mode: widget.currentMode,
      );

      final assistantMsg = ShariaChatMessage(
        sessionId: 'default',
        sender: 'assistant',
        message: response.assistantText,
        sources: response.results,
        timestamp: DateTime.now(),
        searchMode: response.modeUsed,
        detectedDomain: response.detectedIntent?.primaryDomain,
        detectedSubtopic: response.detectedIntent?.subTopic,
        latencyMs: response.totalLatencyMs,
        topSemanticScore: response.diagnosticInfo?.topCandidates.isNotEmpty == true
            ? response.diagnosticInfo!.topCandidates.first.similarityScore
            : null,
        rejectionReason: response.rejectionReason,
        modelStatus: response.modelStatus,
        vectorDimensions: response.vectorDimensions,
        vectorNorm: response.vectorNorm,
        retrievalMethod: response.retrievalMethod,
      );

      if (mounted) {
        setState(() {
          _messages.add(assistantMsg);
          _isLoading = false;
        });
      }
      _scrollToBottom();
      await _dbService.saveChatMessage(assistantMsg);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _messages.add(ShariaChatMessage(
            sessionId: 'default',
            sender: 'assistant',
            message: 'حدث خطأ أثناء معالجة السؤال. يرجى المحاولة مرة أخرى.',
            timestamp: DateTime.now(),
            searchMode: widget.currentMode.name,
          ));
        });
      }
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _triggerVoiceSearch() async {
    final recognized = await VoiceSearchService.startVoiceSearch(
      context,
      prompt: 'تحدث بسؤالك الشرعي...',
    );
    if (recognized != null && recognized.trim().isNotEmpty) {
      _sendMessage(recognized.trim());
    }
  }

  void _clearChat() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مسح سجل المحادثة', style: TextStyle(fontFamily: 'Cairo')),
        content: const Text('هل أنت متأكد من رغبتك في حذف جميع رسائل المحادثة الحالية؟',
            style: TextStyle(fontFamily: 'Cairo')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _dbService.clearChatHistory();
      setState(() => _messages.clear());
      _loadChatHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        // Top Toolbar: Search Mode Selector & Clear Button
        _buildModeToolbar(isDark),

        // Messages List
        Expanded(
          child: _messages.isEmpty && !_isLoading
              ? _buildEmptyState(isDark)
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  itemCount: _messages.length + (_isLoading ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _messages.length && _isLoading) {
                      return _buildLoadingBubble(isDark);
                    }
                    final msg = _messages[index];
                    return _buildMessageBubble(msg, index, isDark);
                  },
                ),
        ),

        // Quick Suggestions Horizontal Carousel (when idle)
        if (!_isLoading && _messages.length <= 2)
          _buildQuickSuggestionsCarousel(isDark),

        // Input Field Bar
        _buildInputBar(isDark),
      ],
    );
  }

  Widget _buildModeToolbar(bool isDark) {
    final modeLabel = switch (widget.currentMode) {
      ShariaSearchMode.offline => 'البحث دون إنترنت (Offline)',
      ShariaSearchMode.online => 'البحث الشبكي المباشر (Online)',
      ShariaSearchMode.hybrid => 'البحث الهجين الذكي (Hybrid)',
    };

    final modeColor = switch (widget.currentMode) {
      ShariaSearchMode.offline => const Color(0xFF10B981),
      ShariaSearchMode.online => const Color(0xFF3B82F6),
      ShariaSearchMode.hybrid => const Color(0xFFD97706),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.shield_outlined, size: 18, color: modeColor),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: _showModeSelectDialog,
              child: Row(
                children: [
                  Text(
                    modeLabel,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: modeColor,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_drop_down, size: 18, color: modeColor),
                ],
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.bug_report_outlined,
              size: 20,
              color: _developerDebugMode ? Colors.amber : (isDark ? Colors.grey : Colors.blueGrey),
            ),
            tooltip: 'وضع تشخيص المطور (Debug Mode)',
            onPressed: () {
              setState(() => _developerDebugMode = !_developerDebugMode);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    _developerDebugMode
                        ? 'تم تفعيل وضع تشخيص المطور (Developer Debug Mode)'
                        : 'تم تعطيل وضع تشخيص المطور',
                    style: const TextStyle(fontFamily: 'Cairo'),
                  ),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined, size: 20),
            tooltip: 'مسح المحادثة',
            onPressed: _messages.length > 1 ? _clearChat : null,
          ),
        ],
      ),
    );
  }

  void _showModeSelectDialog() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'اختر وضع البحث الشرعي:',
              style: TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _buildModeOption(
              mode: ShariaSearchMode.hybrid,
              title: 'البحث الهجين الذكي (موصى به)',
              desc: 'يجمع بين الكتب الفقهية المخزنة وموقع المجيب لتقديم أفضل إجابة متكاملة.',
              icon: Icons.auto_awesome,
              color: const Color(0xFFD97706),
            ),
            _buildModeOption(
              mode: ShariaSearchMode.offline,
              title: 'البحث دون إنترنت (محلي)',
              desc: 'يبحث في الكتب الفقهية والاستفتاءات المخزنة بالهاتف دون الحاجة لأي اتصال.',
              icon: Icons.wifi_off_rounded,
              color: const Color(0xFF10B981),
            ),
            _buildModeOption(
              mode: ShariaSearchMode.online,
              title: 'البحث الشبكي المباشر',
              desc: 'يبحث مباشرة في محرك موقع المجيب المعتمد لأحدث الاستفتاءات.',
              icon: Icons.language_rounded,
              color: const Color(0xFF3B82F6),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeOption({
    required ShariaSearchMode mode,
    required String title,
    required String desc,
    required IconData icon,
    required Color color,
  }) {
    final isSelected = widget.currentMode == mode;
    return InkWell(
      onTap: () {
        widget.onModeChanged(mode);
        Navigator.pop(context);
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? color : Colors.grey.withOpacity(0.3),
            width: isSelected ? 2 : 1,
          ),
          color: isSelected ? color.withOpacity(0.08) : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(desc, style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: Colors.grey.shade600)),
                ],
              ),
            ),
            if (isSelected) Icon(Icons.check_circle, color: color, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.smart_toy_outlined,
              size: 64,
              color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF1B3A57),
            ),
            const SizedBox(height: 16),
            const Text(
              'المساعد الشرعي الذكي',
              style: TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'اطرح سؤالك الفقهي أو استفسارك وسأبحث لك عن الحكم الشرعي المعتمد مباشرة.',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: isDark ? Colors.white70 : Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(ShariaChatMessage msg, int index, bool isDark) {
    final isUser = msg.isUser;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: isUser ? MainAxisAlignment.start : MainAxisAlignment.end,
        children: [
          if (!isUser) ...[
            const CircleAvatar(
              radius: 16,
              backgroundColor: Color(0xFF1B3A57),
              child: Icon(Icons.menu_book_rounded, color: Colors.white, size: 16),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isUser
                    ? (isDark ? const Color(0xFF1E3A5F) : const Color(0xFF0F3D39))
                    : (isDark ? const Color(0xFF1E293B) : Colors.white),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isUser ? 0 : 16),
                  bottomRight: Radius.circular(isUser ? 16 : 0),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.04),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
                border: Border.all(
                  color: isUser
                      ? Colors.transparent
                      : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Message Text
                  SelectableText(
                    msg.message,
                    style: TextStyle(
                      fontFamily: isUser ? 'Cairo' : 'Amiri',
                      fontSize: isUser ? 14 : 16,
                      height: 1.7,
                      color: isUser ? Colors.white : (isDark ? Colors.white : const Color(0xFF1E293B)),
                    ),
                  ),

                  // Action Buttons for Assistant response
                  if (!isUser) ...[
                    const Divider(height: 18),
                    _buildAssistantActions(msg, index, isDark),
                  ],

                  // References / Sources List
                  if (!isUser && msg.sources.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildSourcesAccordion(msg.sources, isDark),
                  ],

                  // Developer Diagnostics Panel (when Debug Mode is enabled)
                  if (!isUser && _developerDebugMode) ...[
                    _buildDeveloperDebugTile(msg, isDark),
                  ],
                ],
              ),
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 16,
              backgroundColor: isDark ? const Color(0xFF38BDF8) : const Color(0xFF1565C0),
              child: const Icon(Icons.person, color: Colors.white, size: 18),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeveloperDebugTile(ShariaChatMessage msg, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0B1320) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.amber.shade700, width: 1.2),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
          childrenPadding: const EdgeInsets.only(left: 10, right: 10, bottom: 10),
          leading: Icon(Icons.terminal_rounded, size: 18, color: Colors.amber.shade800),
          title: Text(
            'تشخيص المحرك والذكاء الاصطناعي',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.amber.shade400 : Colors.amber.shade900,
            ),
          ),
          subtitle: Text(
            'الزمن: ${msg.latencyMs ?? 0} ms | المتجه: ${msg.vectorDimensions ?? 384}d',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 10,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
            ),
          ),
          children: [
            const Divider(height: 12),
            _buildDebugRow('المجال الفقهي المكتشف:', msg.detectedDomain ?? 'عام'),
            _buildDebugRow('الموضوع الفرعي:', msg.detectedSubtopic ?? 'عام'),
            _buildDebugRow('حالة محرك الاستدلال:', msg.modelStatus ?? 'يعمل محلياً (ONNX Runtime)'),
            _buildDebugRow('أبعاد المتجه (Embedding):', '${msg.vectorDimensions ?? 384} بُعداً (L2 Norm: ${msg.vectorNorm?.toStringAsFixed(4) ?? '1.0000'})'),
            _buildDebugRow('آلية البحث والاسترجاع:', msg.retrievalMethod ?? 'Dense Semantic (E5) + FTS5 (BM25)'),
            if (msg.topSemanticScore != null)
              _buildDebugRow('أعلى درجة تطابق دلالي:', msg.topSemanticScore!.toStringAsFixed(4)),
            if (msg.latencyMs != null)
              _buildDebugRow('زمن المعالجة الكلي:', '${msg.latencyMs} ms'),
            if (msg.rejectionReason != null)
              _buildDebugRow('سبب الرفض/التحفظ:', msg.rejectionReason!, color: Colors.redAccent),
          ],
        ),
      ),
    );
  }

  Widget _buildDebugRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.grey,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              value,
              softWrap: true,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAssistantActions(ShariaChatMessage msg, int index, bool isDark) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton(
          icon: const Icon(Icons.copy_rounded, size: 18),
          tooltip: 'نسخ الإجابة',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: msg.message));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تم نسخ النص الشرعي بنجاح ✓'),
                duration: Duration(seconds: 2),
              ),
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.share_rounded, size: 18),
          tooltip: 'مشاركة الفتوى',
          onPressed: () {
            Share.share(
              '${msg.message}\n\n(عبر تطبيق نور العترة - المساعد الشرعي)',
              subject: 'حكم شرعي موثق',
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.bookmark_add_outlined, size: 18),
          tooltip: 'حفظ الاستفتاء',
          onPressed: () async {
            if (msg.sources.isNotEmpty) {
              await _dbService.saveFatwa(msg.sources.first);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم حفظ المسألة في الاستفتاءات المحفوظة ✓')),
                );
              }
            } else {
              final tempAns = ShariaAnswer(
                title: 'استفتاء محفوظ',
                question: 'سؤال فقهي',
                answer: msg.message,
                source: 'المساعد الشرعي',
              );
              await _dbService.saveFatwa(tempAns);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم حفظ الإجابة بنجاح ✓')),
                );
              }
            }
          },
        ),
      ],
    );
  }

  Widget _buildSourcesAccordion(List<ShariaAnswer> sources, bool isDark) {
    // Deduplicate sources based on source, reference, and title
    final seen = <String>{};
    final uniqueSources = <ShariaAnswer>[];
    for (final s in sources) {
      final key = '${s.source?.trim() ?? ''}_${s.reference?.trim() ?? ''}_${s.title.trim()}';
      if (seen.add(key)) {
        uniqueSources.add(s);
      }
    }

    if (uniqueSources.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.library_books_rounded, size: 16, color: Color(0xFFD97706)),
              const SizedBox(width: 6),
              Text(
                'المصادر والمسائل المرتبطة (${uniqueSources.length}):',
                style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...uniqueSources.take(3).map((source) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ShariaAnswerScreen(answer: source),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                source.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (source.reference != null)
                                Text(
                                  source.reference!,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 10,
                                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const Icon(Icons.arrow_forward_ios_rounded, size: 12),
                      ],
                    ),
                  ),
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildLoadingBubble(bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CircleAvatar(
            radius: 16,
            backgroundColor: Color(0xFF1B3A57),
            child: Icon(Icons.menu_book_rounded, color: Colors.white, size: 16),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Text(
                  'جاري البحث والتحقق من الأحكام الشرعية...',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: isDark ? Colors.white70 : Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickSuggestionsCarousel(bool isDark) {
    return Container(
      height: 40,
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: _quickSuggestions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final suggestion = _quickSuggestions[index];
          return ActionChip(
            label: Text(
              suggestion,
              style: const TextStyle(fontFamily: 'Cairo', fontSize: 11),
            ),
            backgroundColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
            onPressed: () => _sendMessage(suggestion),
          );
        },
      ),
    );
  }

  Widget _buildInputBar(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: SafeArea(
        child: Row(
          children: [
            // Voice Input Button
            IconButton(
              icon: const Icon(Icons.mic_rounded),
              tooltip: 'البحث الصوتي',
              color: const Color(0xFF1B3A57),
              onPressed: _triggerVoiceSearch,
            ),
            // Text Input Field
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _textController,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                  decoration: const InputDecoration(
                    hintText: 'اكتب سؤالك الفقهي هنا...',
                    hintStyle: TextStyle(fontFamily: 'Cairo', fontSize: 13),
                    border: InputBorder.none,
                  ),
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                ),
              ),
            ),
            const SizedBox(width: 6),
            // Send Button
            IconButton(
              icon: const Icon(Icons.send_rounded),
              color: const Color(0xFF1B3A57),
              onPressed: _isLoading ? null : () => _sendMessage(),
            ),
          ],
        ),
      ),
    );
  }
}
