import 'arabic_nlp_service.dart';

class FiqhIntent {
  final String primaryDomain;
  final String subTopic;
  final double confidence;
  final List<String> extractedKeywords;
  final bool requiresStrictFiltering;

  const FiqhIntent({
    required this.primaryDomain,
    required this.subTopic,
    required this.confidence,
    required this.extractedKeywords,
    this.requiresStrictFiltering = true,
  });

  static const FiqhIntent unknown = FiqhIntent(
    primaryDomain: 'general',
    subTopic: 'عام',
    confidence: 0.0,
    extractedKeywords: [],
    requiresStrictFiltering: false,
  );
}

class ShariaIntentClassifier {
  /// Classifies user question into fiqh domain and subtopic
  static FiqhIntent classify(String rawQuery) {
    final query = ArabicNlpService.normalize(rawQuery).toLowerCase();
    final tokens = query.split(RegExp(r'\s+'));

    // 1. Check for Prayer Times (salah_time) - Highest precedence for time keywords
    final isTimeRelated = query.contains('وقت') ||
        query.contains('قبل الوقت') ||
        query.contains('بعد الوقت') ||
        query.contains('دخول الوقت') ||
        query.contains('خروج الوقت') ||
        query.contains('لم يبدا') ||
        query.contains('لم يحن') ||
        query.contains('فاتت') ||
        query.contains('قضاء') ||
        query.contains('الزوال') ||
        query.contains('الفجر الصادق') ||
        query.contains('نصف الليل') ||
        query.contains('الحمرة المشرقية') ||
        query.contains('صلى واكمل') ||
        query.contains('اكمل صلاته') ||
        query.contains('ادرك ركعة') ||
        query.contains('اذان') ||
        query.contains('مواقيت');

    if (isTimeRelated) {
      String subTopic = 'أوقات الصلاة';
      if (query.contains('قبل الوقت') || query.contains('لم يبدا') || query.contains('اكمل صلاته')) {
        subTopic = 'الصلاة قبل دخول الوقت';
      } else if (query.contains('قضاء') || query.contains('فاتت')) {
        subTopic = 'قضاء الصلوات الفائتة';
      } else if (query.contains('نصف الليل') || query.contains('المغرب والعشاء')) {
        subTopic = 'امتداد وقت العشاءين ونصف الليل';
      }

      return FiqhIntent(
        primaryDomain: 'salah_time',
        subTopic: subTopic,
        confidence: 0.95,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 2. Check for Doubts in Prayer (salah_doubts)
    final isDoubts = query.contains('شك') ||
        query.contains('شككت') ||
        query.contains('سهو') ||
        query.contains('سجدتا السهو') ||
        query.contains('سجود السهو') ||
        query.contains('صلاة الاحتياط') ||
        query.contains('بين الثانية والثالثة') ||
        query.contains('بين الثالثة والرابعة') ||
        query.contains('بين الثانية والرابعة') ||
        query.contains('كثير الشك') ||
        query.contains('وسواس');

    if (isDoubts) {
      return FiqhIntent(
        primaryDomain: 'salah_doubts',
        subTopic: 'الشك في الركعات وأحكام السهو',
        confidence: 0.92,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 3. Check for Prayer Actions & Invalidation (salah_action)
    final isSalahAction = query.contains('تكبيرة الاحرام') ||
        query.contains('ركوع') ||
        query.contains('سجود') ||
        query.contains('فاتحة') ||
        query.contains('سورة') ||
        query.contains('تشهد') ||
        query.contains('تسليم') ||
        query.contains('قراءة') ||
        query.contains('جهر') ||
        query.contains('اخفات') ||
        query.contains('مبطلات الصلاة') ||
        query.contains('ضحك في الصلاة') ||
        query.contains('كلام في الصلاة') ||
        query.contains('التفات');

    if (isSalahAction) {
      return FiqhIntent(
        primaryDomain: 'salah_action',
        subTopic: 'واجبات الصلاة وأفعالها ومبطلاتها',
        confidence: 0.90,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 4. Check for Fasting (sawm)
    final isSawm = query.contains('صوم') ||
        query.contains('صيام') ||
        query.contains('رمضان') ||
        query.contains('مفطرات') ||
        query.contains('افطار') ||
        query.contains('كفارة') ||
        query.contains('بخاخ') ||
        query.contains('قطرة') ||
        query.contains('غبار') ||
        query.contains('امساك') ||
        query.contains('فدية');

    if (isSawm) {
      return FiqhIntent(
        primaryDomain: 'sawm',
        subTopic: 'أحكام الصيام والمفطرات والكفارات',
        confidence: 0.92,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 5. Check for Water Taharah (taharah_water)
    final isWater = query.contains('ماء') ||
        query.contains('مياه') ||
        query.contains('كر') ||
        query.contains('مطلق') ||
        query.contains('مضاف') ||
        query.contains('حنفية') ||
        query.contains('جاري') ||
        query.contains('مطر') ||
        query.contains('بئر');

    if (isWater) {
      return FiqhIntent(
        primaryDomain: 'taharah_water',
        subTopic: 'أقسام المياه وأحكام التطهير بالماء',
        confidence: 0.90,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 6. Check for Wudu & Ghusl (taharah_wudu / taharah_ghusl)
    if (query.contains('وضوء') || query.contains('توضأت') || query.contains('حائل') || query.contains('جبيرة')) {
      return FiqhIntent(
        primaryDomain: 'taharah_wudu',
        subTopic: 'أحكام الوضوء والجبيرة والموانع',
        confidence: 0.90,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    if (query.contains('غسل') || query.contains('جنابة') || query.contains('حيض') || query.contains('نفاس') || query.contains('استحاضة')) {
      return FiqhIntent(
        primaryDomain: 'taharah_ghusl',
        subTopic: 'أحكام الأغسال الواجبة والمستحبة',
        confidence: 0.90,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 7. Check for Khums (khums)
    if (query.contains('خمس') || query.contains('راس السنة') || query.contains('سهم الامام') || query.contains('سهم السادة') || query.contains('ارباح المكاسب')) {
      return FiqhIntent(
        primaryDomain: 'khums',
        subTopic: 'أحكام الخمس وأرباح المكاسب ورأس السنة',
        confidence: 0.92,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 8. Check for Hajj (hajj)
    if (query.contains('حج') || query.contains('عمرة') || query.contains('احرام') || query.contains('طواف') || query.contains('سعي') || query.contains('عرفات') || query.contains('رمي')) {
      return FiqhIntent(
        primaryDomain: 'hajj',
        subTopic: 'مناسك الحج والعمرة وأعمالها',
        confidence: 0.92,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 9. Check for Muamalat & Banking (muamalat)
    if (query.contains('بنك') || query.contains('فوائد') || query.contains('ربا') || query.contains('قرض') || query.contains('ذهب') || query.contains('تقسيط') || query.contains('عملات')) {
      return FiqhIntent(
        primaryDomain: 'muamalat',
        subTopic: 'المعاملات المالية والبنوك والربا',
        confidence: 0.90,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    // 10. Check for Family (family)
    if (query.contains('زواج') || query.contains('نكاح') || query.contains('طلاق') || query.contains('مهر') || query.contains('حجاب') || query.contains('ولي')) {
      return FiqhIntent(
        primaryDomain: 'family',
        subTopic: 'أحكام الأسرة والزواج والحجاب',
        confidence: 0.90,
        extractedKeywords: tokens.where((t) => t.length > 2).toList(),
        requiresStrictFiltering: true,
      );
    }

    return FiqhIntent(
      primaryDomain: 'general',
      subTopic: 'استفتاءات شرعية عامة',
      confidence: 0.50,
      extractedKeywords: tokens.where((t) => t.length > 2).toList(),
      requiresStrictFiltering: false,
    );
  }

  /// Verifies if a candidate domain is compatible with the detected question intent
  static bool isDomainCompatible(String questionDomain, String candidateDomain) {
    if (questionDomain == 'general' || candidateDomain == 'general') return true;
    if (questionDomain == candidateDomain) return true;

    // Strict boundary rules:
    // 1. Time vs Doubts vs Actions: Never mix!
    if (questionDomain == 'salah_time' && (candidateDomain == 'salah_doubts' || candidateDomain == 'sawm' || candidateDomain == 'taharah_water')) {
      return false;
    }
    if (questionDomain == 'salah_doubts' && (candidateDomain == 'salah_time' || candidateDomain == 'sawm' || candidateDomain == 'taharah_water')) {
      return false;
    }
    // 2. Taharah water vs salah time:
    if (questionDomain == 'salah_time' && candidateDomain.startsWith('taharah_')) {
      return false;
    }
    // 3. Sawm vs Salah time:
    if (questionDomain == 'salah_time' && candidateDomain == 'sawm') {
      return false;
    }
    if (questionDomain == 'sawm' && candidateDomain == 'salah_time') {
      return false;
    }

    return false;
  }
}
