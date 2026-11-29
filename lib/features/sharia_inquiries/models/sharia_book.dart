import 'dart:convert';
import 'package:flutter/services.dart';

class ShariaBook {
  final String id;
  final String title;
  final String author;
  final String description;
  final int masaelCount;
  final int totalPages;
  final String category;
  final String? url;
  final String? pdfFilename;
  final bool verified;
  final String? license;

  const ShariaBook({
    required this.id,
    required this.title,
    required this.author,
    required this.description,
    this.masaelCount = 0,
    this.totalPages = 0,
    required this.category,
    this.url,
    this.pdfFilename,
    this.verified = true,
    this.license,
  });

  factory ShariaBook.fromJson(Map<String, dynamic> json) {
    return ShariaBook(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      author: json['author'] as String? ?? 'سماحة السيد علي السيستاني',
      description: json['description'] as String? ?? '',
      masaelCount: (json['indexed_masael_count'] as num?)?.toInt() ?? 0,
      totalPages: (json['total_pages'] as num?)?.toInt() ?? 0,
      category: json['category'] as String? ?? 'فقه',
      url: json['source_url'] as String?,
      pdfFilename: json['pdf_filename'] as String?,
      verified: json['verified'] as bool? ?? true,
      license: json['license'] as String?,
    );
  }

  static const List<ShariaBook> defaultBooks = [
    ShariaBook(
      id: 'minhaj_1',
      title: 'منهاج الصالحين (الجزء الأول - العبادات)',
      author: 'سماحة السيد علي السيستاني',
      description: 'يشتمل على أحكام التقليد، الطهارة، الصلاة، الصوم، والاعتكاف وفق أحدث فتاوى المرجع الأعلى.',
      masaelCount: 1080,
      totalPages: 464,
      category: 'عبادات',
      url: 'https://www.sistani.org/arabic/book/13/',
    ),
    ShariaBook(
      id: 'minhaj_2',
      title: 'منهاج الصالحين (الجزء الثاني - المعاملات)',
      author: 'سماحة السيد علي السيستاني',
      description: 'أحكام البيع، الشفعة، الإجارة، المزارعة، المساقاة، الجعالة، والسبق والرماية والوديعة والعارية.',
      masaelCount: 1450,
      totalPages: 512,
      category: 'معاملات',
      url: 'https://www.sistani.org/arabic/book/16/',
    ),
    ShariaBook(
      id: 'minhaj_3',
      title: 'منهاج الصالحين (الجزء الثالث - الأحكام)',
      author: 'سماحة السيد علي السيستاني',
      description: 'أحكام النكاح، الطلاق، الكفارات، النذر، العهد، الصيد، والذباحة، والأطعمة والأشربة، والمواريث.',
      masaelCount: 1200,
      totalPages: 480,
      category: 'أحكام عامة',
      url: 'https://www.sistani.org/arabic/book/22/',
    ),
    ShariaBook(
      id: 'muntakhabah',
      title: 'المسائل المنتخبة',
      author: 'سماحة السيد علي السيستاني',
      description: 'مجموعة منتقاة من أهم المسائل الشرعية الابتلائية في العبادات والمعاملات بعبارة ميسرة.',
      masaelCount: 1350,
      totalPages: 520,
      category: 'مسائل ابتلائية',
      url: 'https://www.sistani.org/arabic/book/14/',
    ),
    ShariaBook(
      id: 'muyassarah',
      title: 'الفتاوى الميسرة',
      author: 'سماحة السيد علي السيستاني (صياغة حوارية)',
      description: 'عرض الفقه وأحكام العبادات والمعاملات بأسلوب حواري عصري ميسر وشامل.',
      masaelCount: 820,
      totalPages: 416,
      category: 'فقه حواري ميسر',
      url: 'https://www.sistani.org/arabic/book/17/',
    ),
    ShariaBook(
      id: 'manasik',
      title: 'مناسك الحج وملحقاتها',
      author: 'سماحة السيد علي السيستاني',
      description: 'الرسالة الشاملة في أحكام ومناسك الحج والعمرة المفردة وزيارة النبي (ص) والأئمة (ع).',
      masaelCount: 560,
      totalPages: 340,
      category: 'حج وعمرة',
      url: 'https://www.sistani.org/arabic/book/15/',
    ),
    ShariaBook(
      id: 'mughtaribin',
      title: 'الفقه للمغتربين',
      author: 'سماحة السيد علي السيستاني',
      description: 'أحكام المسائل الابتلائية الخاصة بالمسلمين المقيمين في البلاد غير الإسلامية.',
      masaelCount: 650,
      totalPages: 380,
      category: 'فقه المغتربين',
      url: 'https://www.sistani.org/arabic/book/18/',
    ),
    ShariaBook(
      id: 'rafid',
      title: 'الرافد في علم الأصول',
      author: 'سماحة السيد علي السيستاني',
      description: 'مباحث أصولية وتحقيقات فقهية معمقة ومحررة لفضيلة الأستاذ المرجع الأعلى.',
      masaelCount: 420,
      totalPages: 360,
      category: 'أصول وفقه استدلالي',
      url: 'https://www.sistani.org/arabic/book/19/',
    ),
  ];

  /// Loads books dynamically from books_manifest.json if present
  static Future<List<ShariaBook>> loadDynamicBooks() async {
    try {
      final jsonStr = await rootBundle.loadString('assets/data/books_manifest.json');
      final List<dynamic> list = jsonDecode(jsonStr);
      if (list.isNotEmpty) {
        return list.map((item) => ShariaBook.fromJson(item as Map<String, dynamic>)).toList();
      }
    } catch (_) {}
    return defaultBooks;
  }
}
