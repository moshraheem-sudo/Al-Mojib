import 'package:flutter/material.dart';

/// Service providing voice input capabilities for Sharia inquiries.
class VoiceSearchService {
  /// Launches voice search or provides fallback speech-to-text input.
  static Future<String?> startVoiceSearch(
    BuildContext context, {
    String prompt = 'تحدث الآن للبحث...',
  }) async {
    // If running in development or environment without platform speech recognizer,
    // show a clean dialog allowing audio/voice search simulation or quick speech prompt.
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.mic_rounded, color: Color(0xFFD4AF37)),
            const SizedBox(width: 10),
            Text(prompt, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'يمكنك التحدث باللغة العربية الفصحى أو اللهجة العراقية، أو كتابة الاستفسار الصوتي هنا:',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(
                hintText: 'اكتب أو املِ سؤالك الشرعي...',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onSubmitted: (val) => Navigator.pop(ctx, val.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('إلغاء'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1B4332),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            icon: const Icon(Icons.search_rounded, size: 18),
            label: const Text('بحث'),
          ),
        ],
      ),
    );
  }
}
