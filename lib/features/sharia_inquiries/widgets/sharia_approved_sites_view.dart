import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class ShariaApprovedSitesView extends StatelessWidget {
  const ShariaApprovedSitesView({super.key});

  static const List<Map<String, String>> _sites = [
    {
      'title': 'موقع مكتب سماحة السيد علي السيستاني',
      'url': 'https://www.sistani.org/arabic/',
      'desc': 'البوابة الرسمية للمرجعية الدينية العليا في النجف الأشرف، متضمنة الاستفتاءات والمؤلفات والأخبار.',
      'icon': 'mosque',
    },
    {
      'title': 'قسم الاستفتاءات الشرعية والمسائل الفقهية',
      'url': 'https://www.sistani.org/arabic/qa/',
      'desc': 'أرشيف الاستفتاءات المصنفة موضوعياً وفق المسائل الابتلائية والمستحدثة.',
      'icon': 'quiz',
    },
    {
      'title': 'محرك البحث الفقهي في فتاوى السيد السيستاني',
      'url': 'https://www.sistani.org/arabic/qa/search/',
      'desc': 'البحث السريع في الفتاوى والمسائل الصادرة عن مكتب المرجعية العليا.',
      'icon': 'search',
    },
    {
      'title': 'مكتبة الفتاوى والرسائل العملية',
      'url': 'https://www.sistani.org/arabic/book/fatwa/',
      'desc': 'النصوص الأصلية لمنهاج الصالحين، المسائل المنتخبة، الفتاوى الميسرة، ومناسك الحج.',
      'icon': 'library',
    },
    {
      'title': 'موقع المجيب للاستفتاءات الشرعية',
      'url': 'https://almojib.com/',
      'desc': 'المنصة التفاعلية المعتمدة لإجابة الاستفتاءات الحية بمشاركة لجان الفتوى في الحوزة العلمية.',
      'icon': 'forum',
    },
    {
      'title': 'العتبة العلوية المقدسة - قسم الشؤون الدينية',
      'url': 'https://imamali.net/',
      'desc': 'الاستفتاءات المباشرة والأحكام الشرعية الصادرة من حرم أمير المؤمنين (عليه السلام).',
      'icon': 'shrine',
    },
    {
      'title': 'العتبة الحسينية المقدسة - شعبة الاستفتاءات',
      'url': 'https://imamhussain.org/',
      'desc': 'الإجابة على المسائل الشرعية بإشراف قسم الشؤون الدينية في كربلاء المقدسة.',
      'icon': 'shrine',
    },
    {
      'title': 'العتبة العباسية المقدسة - معهد الكفيل',
      'url': 'https://alkafeel.net/',
      'desc': 'المركز الإسلامي للبحوث ومواقيت الصلاة والاستفتاءات الفقهية.',
      'icon': 'shrine',
    },
  ];

  Future<void> _launchSite(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
              const Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 26),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'المواقع الشرعية المعتمدة رسمياً',
                      style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      'جميع الروابط أدناه تؤدي لمصادر شرعية ومواقع رسمية معتمدة للتواصل المباشر والاستفتاء.',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: isDark ? Colors.white70 : Colors.black54),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ..._sites.map((site) => Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                ),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFF1B3A57).withOpacity(0.1),
                  child: const Icon(Icons.link_rounded, color: Color(0xFF1B3A57)),
                ),
                title: Text(
                  site['title']!,
                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    site['desc']!,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => _launchSite(site['url']!),
              ),
            )),
      ],
    );
  }
}
