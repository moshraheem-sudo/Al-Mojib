class ArabicNlpService {
  ArabicNlpService._();

  static final RegExp _tashkeelRegex = RegExp(r'[\u0617-\u061A\u064B-\u0652]');
  static final RegExp _tatweelRegex = RegExp(r'\u0640');
  static final RegExp _punctuationRegex = RegExp(r'[،؟؛.!?:,()\[\]{}"\-_/\\|*&^%$#@~`+=]');

  /// Iraqi dialect to canonical Sharia search terms mapping
  static const Map<String, List<String>> _iraqiDialectSynonyms = {
    'يصير': ['يجوز', 'يصح', 'حكم'],
    'ميصير': ['لا يجوز', 'باطل', 'يحرم'],
    'ما يصير': ['لا يجوز', 'باطل', 'يحرم'],
    'اكدر': ['استطيع', 'يصح', 'امكن'],
    'ماكدر': ['اعجز', 'لا استطيع', 'لا اتمكن'],
    'ما اكدر': ['اعجز', 'لا استطيع', 'لا اتمكن'],
    'شلون': ['كيف', 'كيفية', 'طريقة'],
    'شنو': ['ما حكم', 'ما هو', 'حكم'],
    'ششنو': ['ما حكم', 'ما هو'],
    'عادي': ['يجوز', 'مباح', 'جائز'],
    'شكيت': ['الشك', 'شككت', 'سهوت'],
    'نسيت': ['السهو', 'النسيان', 'غفلت'],
    'توضيت': ['توضأ', 'الوضوء'],
    'صليت': ['صلى', 'الصلاة'],
    'صمت': ['صام', 'الصوم', 'الصيام'],
    'خمس': ['الخمس', 'رأس السنة الخمسية'],
    'جبيرة': ['الجبيرة', 'جرح', 'كسر', 'لاصق'],
    'تاتو': ['الوشم', 'تاتو', 'الحواجب'],
    'مناكير': ['طلاء الأظافر', 'صبغ', 'مانع'],
    'سفر': ['المسافر', 'قصر', 'مسافة'],
    'مغذي': ['المغذي', 'السيلان', 'وريد'],
    'ابرة': ['الإبرة', 'الحقن', 'عضل'],
    'دوام': ['كثير السفر', 'العمل', 'السفر للعمل'],
    'جامعة': ['كثير السفر', 'الدراسة', 'السفر للدراسة'],
    'طريق': ['المسافر', 'المسافة الشرعية'],
    'فوات': ['قضاء', 'فائتة', 'فاتته'],
  };

  /// Normalizes Arabic text by removing tashkeel, tatweel, and normalizing letter forms
  static String normalize(String text) {
    if (text.isEmpty) return '';
    var result = text;
    // Remove diacritics / tashkeel
    result = result.replaceAll(_tashkeelRegex, '');
    // Remove tatweel
    result = result.replaceAll(_tatweelRegex, '');
    // Normalize Alef
    result = result.replaceAll(RegExp(r'[إأآا]'), 'ا');
    // Normalize Teh Marbuta
    result = result.replaceAll('ة', 'ه');
    // Normalize Alef Maksura
    result = result.replaceAll('ى', 'ي');
    // Normalize multiple spaces
    result = result.replaceAll(RegExp(r'\s+'), ' ').trim();
    return result;
  }

  /// Removes punctuation and returns clean tokens
  static List<String> tokenize(String text) {
    final cleaned = text.replaceAll(_punctuationRegex, ' ');
    final normalized = normalize(cleaned);
    return normalized
        .split(' ')
        .where((token) => token.trim().length > 1)
        .toList();
  }

  /// Expands query with Iraqi dialect synonyms and canonical fiqhi terms
  static List<String> expandQueryTerms(String query) {
    final normalized = normalize(query.toLowerCase());
    final words = tokenize(normalized);
    final terms = <String>{...words};

    for (final entry in _iraqiDialectSynonyms.entries) {
      if (normalized.contains(entry.key)) {
        for (final syn in entry.value) {
          terms.addAll(tokenize(syn));
        }
      }
    }

    return terms.toList();
  }

  /// Formulates an FTS5 MATCH expression for SQLite
  static String buildFtsQuery(String query) {
    final terms = expandQueryTerms(query);
    if (terms.isEmpty) return '';

    // Filter short noisy stop-words
    const stopWords = {'في', 'من', 'عن', 'على', 'إلى', 'الى', 'مع', 'هل', 'لو', 'ان', 'أن', 'او', 'أو'};
    final filtered = terms.where((t) => !stopWords.contains(t) && t.length > 1).toList();

    if (filtered.isEmpty) {
      return terms.map((t) => '"$t"*').join(' OR ');
    }

    // Combine terms with OR for high recall in FTS5
    return filtered.map((t) => '"$t"*').join(' OR ');
  }

  /// Computes a lightweight semantic match score between query and a document
  static double computeRelevanceScore({
    required String query,
    required String title,
    required String question,
    required String answer,
    required String keywords,
  }) {
    final queryTokens = expandQueryTerms(query);
    if (queryTokens.isEmpty) return 0.0;

    final normTitle = normalize(title);
    final normQuestion = normalize(question);
    final normAnswer = normalize(answer);
    final normKeywords = normalize(keywords);

    double score = 0.0;

    for (final token in queryTokens) {
      if (token.length <= 1) continue;

      if (normTitle.contains(token)) {
        score += 4.0;
      }
      if (normQuestion.contains(token)) {
        score += 3.0;
      }
      if (normKeywords.contains(token)) {
        score += 2.5;
      }
      if (normAnswer.contains(token)) {
        score += 1.0;
      }
    }

    // Exact phrase match bonus
    final cleanQuery = normalize(query);
    if (cleanQuery.length > 4) {
      if (normTitle.contains(cleanQuery)) score += 10.0;
      if (normQuestion.contains(cleanQuery)) score += 8.0;
    }

    return score;
  }
}
