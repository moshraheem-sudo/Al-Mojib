import 'package:flutter/material.dart';
import '../services/sharia_download_service.dart';

class ShariaDownloadSheet extends StatefulWidget {
  const ShariaDownloadSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ShariaDownloadSheet(),
    );
  }

  @override
  State<ShariaDownloadSheet> createState() => _ShariaDownloadSheetState();
}

class _ShariaDownloadSheetState extends State<ShariaDownloadSheet> {
  final ShariaDownloadService _service = ShariaDownloadService();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: _service,
      builder: (context, _) {
        final status = _service.status;
        final progress = _service.progress;
        final isDownloading = status == DownloadStatus.downloading;
        final isCompleted = status == DownloadStatus.completed;

        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(20),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withOpacity(0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.download_for_offline_rounded, color: Color(0xFF1B3A57), size: 28),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'إدارة تنزيل وتحديث البيانات الفقهية',
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'يتيح لك هذا النظام تنزيل النصوص الكاملة لكتب المرجعية العليا ونموذج البحث الدلالي المدمج للعمل التام دون إنترنت.',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: isDark ? Colors.white70 : Colors.black54),
                ),
                const SizedBox(height: 18),

                // Package cards
                ..._service.availablePackages.map((pkg) => Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isCompleted ? Icons.check_circle_rounded : Icons.folder_zip_rounded,
                            color: isCompleted ? Colors.green : const Color(0xFF1B3A57),
                            size: 32,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pkg.title,
                                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12.5),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  pkg.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: isDark ? Colors.white60 : Colors.black54),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'الحجم: ${pkg.sizeFormatted} • الإصدار: ${pkg.version}',
                                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 10, color: Color(0xFFD97706), fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )),

                const SizedBox(height: 12),

                // Progress Bar if downloading
                if (isDownloading || status == DownloadStatus.paused) ...[
                  LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.grey.withOpacity(0.2),
                    color: const Color(0xFF1B3A57),
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'نسبة التقدم: ${(progress * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${(_service.downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} / 285 ميغابايت',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                // Action Buttons
                SizedBox(
                  width: double.infinity,
                  child: isCompleted
                      ? OutlinedButton.icon(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          label: const Text('حذف الحزمة الموسعة وتحرير المساحة (285 MB)',
                              style: TextStyle(fontFamily: 'Cairo', color: Colors.red)),
                          onPressed: () async {
                            await _service.deleteDownloadedData();
                          },
                        )
                      : isDownloading
                          ? ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
                              icon: const Icon(Icons.pause, color: Colors.white),
                              label: const Text('إيقاف التنزيل مؤقتاً', style: TextStyle(fontFamily: 'Cairo', color: Colors.white)),
                              onPressed: () => _service.pauseDownload(),
                            )
                          : status == DownloadStatus.paused
                              ? ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1B3A57)),
                                  icon: const Icon(Icons.play_arrow, color: Colors.white),
                                  label: const Text('استئناف التنزيل', style: TextStyle(fontFamily: 'Cairo', color: Colors.white)),
                                  onPressed: () => _service.resumeDownload(),
                                )
                              : ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF1B3A57),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                  ),
                                  icon: const Icon(Icons.download_rounded, color: Colors.white),
                                  label: const Text('بدء تنزيل الحزمة الموسعة (285 MB)',
                                      style: TextStyle(fontFamily: 'Cairo', color: Colors.white, fontWeight: FontWeight.bold)),
                                  onPressed: () => _service.startDownload(),
                                ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
