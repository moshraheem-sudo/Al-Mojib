class ArabicNlpService {
  ArabicNlpService._();

  static final RegExp _tashkeelRegex = RegExp(r'[\u0617-\u061A\u064B-\u0652]');
  static final RegExp _tatweelRegex = RegExp(r'\u0640');
  static final RegExp _punctuationRegex = RegExp(r'[،؟؛.!?:,()\[\]{}"\-_/\\|*&^%$#@~`+=<>«»]');

  /// Iraqi dialect to canonical Sharia search terms mapping
  static const Map<String, List<String>> _iraqiDialectSynonyms = {
    'يصير': ['يجوز', 'يصح', 'حكم'],
    'ميصير': ['لا يجوز', 'باطل', 'يحرم'],
    'ما يصير': ['لا يجوز', 'باطل', 'يحرم'],
    'مايصير': ['لا يجوز', 'باطل', 'يحرم'],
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
    'ماي': ['ماء', 'الماء'],
    'ماي ورد': ['ماء الورد', 'الماء المضاف'],
    'احسب': ['حساب', 'كيفية حساب', 'طريقة حساب'],
    'خمس': ['الخمس', 'رأس السنة الخمسية', 'مؤونة السنة'],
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
    'يفطر': ['المفطرات', 'يبطل الصوم', 'مفطر'],
  };

  /// Normalizes Arabic text canonically.
  /// Converts diacritics, tatweel, Alef variants, Teh Marbuta ('ة' -> 'ه'), and Alef Maksura ('ى' -> 'ي').
  static String normalize(String text) {
    if (text.isEmpty) return '';
    var result = text;
    // Remove diacritics / tashkeel
    result = result.replaceAll(_tashkeelRegex, '');
    // Remove tatweel
    result = result.replaceAll(_tatweelRegex, '');
    // Normalize Alef variants to plain bare Alef
    result = result.replaceAll(RegExp(r'[إأآاٱ]'), 'ا');
    // Normalize Teh Marbuta to Heh
    result = result.replaceAll('ة', 'ه');
    // Normalize Alef Maksura to Yeh
    result = result.replaceAll('ى', 'ي');
    // Normalize Persian/Urdu Yeh and Kaf if any
    result = result.replaceAll('ك', 'ك');
    result = result.replaceAll('ي', 'ي');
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
    final normalized = normalize(query);
    final words = tokenize(normalized);
    final terms = <String>{...words};

    for (final entry in _iraqiDialectSynonyms.entries) {
      final normalizedKey = normalize(entry.key);
      if (normalized.contains(normalizedKey)) {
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
    const stopWords = {
      'في', 'من', 'عن', 'على', 'إلى', 'الى', 'مع', 'هل', 'لو', 'ان', 'أن', 'او', 'أو',
      'ما', 'هو', 'هي', 'هذا', 'هذه', 'ذلك', 'تلك', 'كان', 'يكون', 'التي', 'الذي'
    };
    final normalizedStopWords = stopWords.map(normalize).toSet();
    final filtered = terms.where((t) => !normalizedStopWords.contains(t) && t.length > 1).toList();

    if (filtered.isEmpty) {
      return terms.map((t) => '"$t"*').join(' OR ');
    }

    // Generate lexical variants (Teh Marbuta 'ة' / 'ه' and definite article 'ال') for SQLite FTS5 unicode61 matching
    final expandedVariants = <String>{};
    for (final t in filtered) {
      expandedVariants.add(t);
      if (t.endsWith('ه')) {
        expandedVariants.add('${t.substring(0, t.length - 1)}ة');
      }
      if (!t.startsWith('ال')) {
        expandedVariants.add('ال$t');
        if (t.endsWith('ه')) {
          expandedVariants.add('ال${t.substring(0, t.length - 1)}ة');
        }
      } else if (t.length > 3) {
        final withoutAl = t.substring(2);
        expandedVariants.add(withoutAl);
        if (withoutAl.endsWith('ه')) {
          expandedVariants.add('${withoutAl.substring(0, withoutAl.length - 1)}ة');
        }
      }
    }

    // Combine terms with OR for high recall in FTS5
    return expandedVariants.map((t) => '"$t"*').join(' OR ');
  }

  /// Computes lexical Jaccard & keyword match score for topic verification
  static double computeLexicalRelevance(String query, String text) {
    final qTokens = tokenize(query).toSet();
    final tTokens = tokenize(text).toSet();
    if (qTokens.isEmpty || tTokens.isEmpty) return 0.0;

    final intersection = qTokens.intersection(tTokens).length;
    final union = qTokens.union(tTokens).length;
    return union > 0 ? (intersection / union) : 0.0;
  }

  /// Backward-compatible relevance score helper
  static double computeRelevanceScore({
    required String query,
    required String title,
    required String question,
    required String answer,
    String keywords = '',
  }) {
    final qTokens = tokenize(query).toSet();
    final tTokens = tokenize(title).toSet();
    final kTokens = tokenize(keywords).toSet();
    final aTokens = tokenize(answer).toSet();

    double score = 0.0;
    for (final q in qTokens) {
      if (tTokens.contains(q)) score += 10.0;
      if (kTokens.contains(q)) score += 5.0;
      if (aTokens.contains(q)) score += 2.0;
    }
    return score;
  }
}
