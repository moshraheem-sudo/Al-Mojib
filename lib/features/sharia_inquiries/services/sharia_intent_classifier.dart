import 'arabic_nlp_service.dart';

class FiqhIntent {
  final String primaryDomain;
  final String subTopic;
  final double confidence;
  final List<String> extractedKeywords;
  final bool requiresStrictFiltering;
  final bool isOutOfDomain;

  const FiqhIntent({
    required this.primaryDomain,
    required this.subTopic,
    required this.confidence,
    required this.extractedKeywords,
    this.requiresStrictFiltering = true,
    this.isOutOfDomain = false,
  });

  static const FiqhIntent unknown = FiqhIntent(
    primaryDomain: 'general',
    subTopic: 'استفتاءات عامة',
    confidence: 0.0,
    extractedKeywords: [],
    requiresStrictFiltering: false,
    isOutOfDomain: false,
  );

  static const FiqhIntent outOfDomain = FiqhIntent(
    primaryDomain: 'out_of_domain',
    subTopic: 'خارج النطاق الفقهي',
    confidence: 1.0,
    extractedKeywords: [],
    requiresStrictFiltering: true,
    isOutOfDomain: true,
  );
}

class ShariaIntentClassifier {
  static String _n(String s) => ArabicNlpService.normalize(s);

  /// Helper to test if normalized query contains any of the normalized patterns
  static bool _has(String query, List<String> patterns) {
    for (final p in patterns) {
      if (query.contains(_n(p))) return true;
    }
    return false;
  }

  /// Classifies user question into fiqh domain and subtopic with strict linguistic normalization
  static FiqhIntent classify(String rawQuery) {
    final query = ArabicNlpService.normalize(rawQuery).toLowerCase();
    final tokens = ArabicNlpService.tokenize(query);

    // 0. Out of Domain Detection (Non-Fiqh queries)
    final isNonFiqh = _has(query, [
      'طبخ', 'اكل', 'برياني', 'كليجة', 'كيك', 'طريقة عمل كعك', 'وصفة',
      'برمجة', 'كود', 'بايثون', 'كمبيوتر', 'هاتف', 'سيارة', 'كرة قدم', 'مباراة',
      'طقس', 'جو', 'درجة حرارة', 'فيلم', 'مسلسل', 'اغنية', 'موسيقى',
      'رئيس وزراء', 'انتخابات', 'سياسة', 'حرب', 'دولار اليوم', 'سعر الصرف'
    ]);
    if (isNonFiqh && !_has(query, ['حكم', 'شرع', 'فقه', 'صلاة', 'صوم', 'خمس', 'طهارة', 'حلال', 'حرام'])) {
      return FiqhIntent.outOfDomain;
    }

    // 1. Janabah & Ghusl Sub-distinction
    // Question: "ما كيفية غسل الجنابة؟" vs "ما حكم الجنابة؟"
    final hasJanabah = _has(query, ['جنابة', 'مجنب', 'جنابه']);
    final hasKaifiyya = _has(query, ['كيفية', 'طريقة', 'شلون اغتسل', 'كيف اغتسل', 'كيف يغتسل', 'خطوات الغسل', 'شلون اغسل']);
    final hasGhusl = _has(query, ['غسل', 'اغتسال', 'ترتيبي', 'ارتماسي']);

    if (hasJanabah && hasKaifiyya) {
      return FiqhIntent(
        primaryDomain: 'taharah_ghusl',
        subTopic: 'كيفية غسل الجنابة والأغسال الواجبة',
        confidence: 0.98,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    if (hasJanabah && !hasKaifiyya) {
      return FiqhIntent(
        primaryDomain: 'taharah_janabah',
        subTopic: 'أحكام الجنابة وما يحرم ويجب على المجنب',
        confidence: 0.98,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    if (hasGhusl && hasKaifiyya) {
      return FiqhIntent(
        primaryDomain: 'taharah_ghusl',
        subTopic: 'كيفية الغسل الترتيبي والارتماسي',
        confidence: 0.95,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    if (hasGhusl && _has(query, ['حيض', 'نفاس', 'استحاضة', 'مس ميت', 'جمعة'])) {
      return FiqhIntent(
        primaryDomain: 'taharah_ghusl',
        subTopic: 'أحكام الأغسال الواجبة والمستحبة',
        confidence: 0.95,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 2. Mudhaf Water & Water Taharah (taharah_water)
    final isWaterMudhaf = _has(query, ['ماء مضاف', 'ماء ورد', 'عصير', 'شاي', 'الماء المضاف', 'ماي ورد']);
    if (isWaterMudhaf) {
      return FiqhIntent(
        primaryDomain: 'taharah_water',
        subTopic: 'أحكام الماء المضاف والوضوء والتطهير به',
        confidence: 0.98,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    final isWaterGeneral = _has(query, ['كر', 'مطلق', 'حنفية', 'ماء جاري', 'ماء مطر', 'بئر', 'تطهير بالماء', 'قليل', 'ماء راكد']);
    if (isWaterGeneral) {
      return FiqhIntent(
        primaryDomain: 'taharah_water',
        subTopic: 'أقسام المياه وأحكام التطهير بالماء المطلق',
        confidence: 0.92,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 3. Fasting & Asthma Inhaler (sawm)
    final isAsthmaInhaler = _has(query, ['بخاخ', 'ربو', 'بخاخ الربو', 'استنشاق']);
    if (isAsthmaInhaler) {
      return FiqhIntent(
        primaryDomain: 'sawm',
        subTopic: 'استعمال بخاخ الربو للمريض في نهار الصيام',
        confidence: 0.98,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    final isSawm = _has(query, [
      'صوم', 'صيام', 'رمضان', 'مفطرات', 'افطار', 'كفارة', 'قطرة', 'غبار', 'امساك',
      'فدية', 'ابتلاع', 'بلع ريق', 'دم لثة', 'تقيؤ', 'سحور', 'نية الصوم'
    ]);
    if (isSawm) {
      return FiqhIntent(
        primaryDomain: 'sawm',
        subTopic: 'أحكام الصيام والمفطرات والكفارات',
        confidence: 0.94,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 4. Prayer Times & Prayer Before Time (salah_time)
    final isPrayerBeforeTime = _has(query, [
      'قبل دخول وقتها', 'قبل الوقت', 'صلى قبل الوقت', 'اكمل صلاته وعرف ان الوقت لم يبدا',
      'لم يبدا الوقت', 'لم يدخل الوقت', 'صلاة قبل الاذان'
    ]);
    if (isPrayerBeforeTime) {
      return FiqhIntent(
        primaryDomain: 'salah_time',
        subTopic: 'الصلاة قبل دخول الوقت',
        confidence: 0.98,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    final isSalahTime = _has(query, [
      'وقت الصلاة', 'دخول الوقت', 'خروج الوقت', 'اذان', 'مواقيت', 'الفجر الصادق',
      'نصف الليل', 'الحمرة المشرقية', 'الزوال', 'قضاء الصلوات', 'فائتة', 'فاتتني صلاة'
    ]);
    if (isSalahTime) {
      return FiqhIntent(
        primaryDomain: 'salah_time',
        subTopic: 'أوقات الفرائض اليومية ونوافلها وقضائها',
        confidence: 0.94,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 5. Doubts in Prayer & Raka'at (salah_doubts)
    final isDoubt23 = _has(query, [
      'بين الثانية والثالثة', 'بين الركعة الثانية والثالثة', 'بين 2 و 3', 'بين ثانية وثالثة', 'بين ركعة ثانية وثالثة'
    ]) || (_has(query, ['شك', 'شككت', 'شكيت', 'الشك']) &&
           _has(query, ['ثانية', 'الثانية', '2']) &&
           _has(query, ['ثالثة', 'الثالثة', '3']));
    if (isDoubt23) {
      return FiqhIntent(
        primaryDomain: 'salah_doubts',
        subTopic: 'الشك بين الركعة الثانية والثالثة في الصلاة الرباعية',
        confidence: 0.98,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    final isSalahDoubts = _has(query, [
      'شك في الصلاة', 'شككت', 'شكيت', 'سهو', 'سجدتا السهو', 'سجود السهو', 'صلاة الاحتياط',
      'بين الثالثة والرابعة', 'بين الركعة الثالثة والرابعة', 'بين الثانية والرابعة', 'كثير الشك',
      'وسواس', 'شك في الركعات', 'الشك في الصلاة'
    ]) || (_has(query, ['شك', 'شكيت', 'شككت', 'الشك']) && _has(query, ['ركعة', 'ركعات', 'صلاة', 'سجدة', 'تشهد']));
    if (isSalahDoubts) {
      return FiqhIntent(
        primaryDomain: 'salah_doubts',
        subTopic: 'الشك في الركعات وأحكام السهو وصلاة الاحتياط',
        confidence: 0.94,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 6. Khums & Calculation (khums) - Supports Iraqi dialect ("شلون احسب الخمس")
    final isKhumsCalc = _has(query, [
      'شلون احسب الخمس', 'كيف احسب الخمس', 'طريقة حساب الخمس', 'راس السنة الخمسية',
      'تخميس', 'حساب الخمس', 'مؤونة السنة'
    ]);
    if (isKhumsCalc || _has(query, ['خمس', 'سهم الامام', 'سهم السادة', 'ارباح المكاسب'])) {
      return FiqhIntent(
        primaryDomain: 'khums',
        subTopic: 'أحكام الخمس وأرباح المكاسب وتعيين رأس السنة الخمسية',
        confidence: 0.96,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 7. Wudu & Jabirah (taharah_wudu)
    final isWudu = _has(query, ['وضوء', 'توضات', 'توضيت', 'حائل', 'جبيرة', 'طلاء الاظافر', 'مسح الراس', 'مسح القدمين']);
    if (isWudu) {
      return FiqhIntent(
        primaryDomain: 'taharah_wudu',
        subTopic: 'أحكام الوضوء والجبيرة والموانع',
        confidence: 0.92,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 8. Prayer Actions & Invalidators (salah_action)
    final isSalahAction = _has(query, [
      'تكبيرة الاحرام', 'ركوع', 'سجود', 'فاتحة', 'سورة', 'تشهد', 'تسليم', 'قراءة',
      'جهر', 'اخفات', 'مبطلات الصلاة', 'ضحك في الصلاة', 'كلام في الصلاة', 'التفات'
    ]);
    if (isSalahAction) {
      return FiqhIntent(
        primaryDomain: 'salah_action',
        subTopic: 'واجبات الصلاة وأفعالها ومبطلاتها',
        confidence: 0.90,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 9. Hajj & Umrah (hajj)
    if (_has(query, ['حج', 'عمرة', 'احرام', 'طواف', 'سعي', 'عرفات', 'رمي الجمرات', 'منى'])) {
      return FiqhIntent(
        primaryDomain: 'hajj',
        subTopic: 'مناسك الحج والعمرة وأعمالها',
        confidence: 0.92,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 10. Financial Muamalat & Banking (muamalat)
    if (_has(query, ['بنك', 'فوائد', 'ربا', 'قرض', 'ذهب', 'تقسيط', 'عملات', 'تجارة', 'بيع'])) {
      return FiqhIntent(
        primaryDomain: 'muamalat',
        subTopic: 'المعاملات المالية والبنوك والربا والبيوع',
        confidence: 0.90,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    // 11. Family & Marriage (family)
    if (_has(query, ['زواج', 'نكاح', 'طلاق', 'مهر', 'حجاب', 'عقد', 'نفقة'])) {
      return FiqhIntent(
        primaryDomain: 'family',
        subTopic: 'أحكام الأسرة والزواج والطلاق والحجاب',
        confidence: 0.90,
        extractedKeywords: tokens,
        requiresStrictFiltering: true,
      );
    }

    return FiqhIntent(
      primaryDomain: 'general',
      subTopic: 'استفتاءات فقهية عامة',
      confidence: 0.50,
      extractedKeywords: tokens.where((t) => t.length > 2).toList(),
      requiresStrictFiltering: false,
    );
  }

  /// Verifies if a candidate domain is compatible with the detected question intent
  static bool isDomainCompatible(String questionDomain, String candidateDomain) {
    if (questionDomain == 'out_of_domain') return false;
    if (questionDomain == 'general' || candidateDomain == 'general') return true;
    if (questionDomain == candidateDomain) return true;

    // Taharah sub-compatibilities
    if (questionDomain == 'taharah_ghusl' && candidateDomain == 'taharah_janabah') return true;
    if (questionDomain == 'taharah_janabah' && candidateDomain == 'taharah_ghusl') return true;
    if (questionDomain == 'taharah_wudu' && candidateDomain == 'taharah_water') return true;

    // Strict boundary rules: Never mix incompatible domains
    const incompatiblePairs = [
      {'salah_time', 'salah_doubts'},
      {'salah_time', 'sawm'},
      {'salah_time', 'taharah_water'},
      {'salah_time', 'taharah_ghusl'},
      {'salah_time', 'taharah_janabah'},
      {'salah_doubts', 'sawm'},
      {'salah_doubts', 'taharah_water'},
      {'salah_doubts', 'khums'},
      {'sawm', 'taharah_water'},
      {'sawm', 'salah_time'},
      {'sawm', 'salah_doubts'},
      {'khums', 'salah_time'},
      {'khums', 'salah_doubts'},
      {'khums', 'taharah_water'},
      {'khums', 'taharah_ghusl'},
      {'taharah_water', 'salah_time'},
      {'taharah_water', 'salah_doubts'},
      {'taharah_water', 'sawm'},
    ];

    for (final pair in incompatiblePairs) {
      if (pair.contains(questionDomain) && pair.contains(candidateDomain)) {
        return false;
      }
    }

    return false;
  }
}
