class ShariaBook {
  final String id;
  final String title;
  final String author;
  final String description;
  final int masaelCount;
  final String category;
  final String? url;

  const ShariaBook({
    required this.id,
    required this.title,
    required this.author,
    required this.description,
    this.masaelCount = 0,
    required this.category,
    this.url,
  });

  static const List<ShariaBook> defaultBooks = [
    ShariaBook(
      id: 'minhaj_1',
      title: 'منهاج الصالحين (الجزء الأول - العبادات)',
      author: 'سماحة السيد علي السيستاني',
      description: 'يشتمل على أحكام التقليد، الطهارة، الصلاة، الصوم، والاعتكاف وفق أحدث فتاوى المرجع الأعلى.',
      masaelCount: 1080,
      category: 'عبادات',
      url: 'https://www.sistani.org/arabic/book/13/',
    ),
    ShariaBook(
      id: 'minhaj_2',
      title: 'منهاج الصالحين (الجزء الثاني - المعاملات)',
      author: 'سماحة السيد علي السيستاني',
      description: 'أحكام البيع، الشفعة، الإجارة، المزارعة، المساقاة، الجعالة، والسبق والرماية والوديعة والعارية.',
      masaelCount: 1450,
      category: 'معاملات',
      url: 'https://www.sistani.org/arabic/book/16/',
    ),
    ShariaBook(
      id: 'minhaj_3',
      title: 'منهاج الصالحين (الجزء الثالث - الأحكام)',
      author: 'سماحة السيد علي السيستاني',
      description: 'أحكام النكاح، الطلاق، الكفارات، النذر، العهد، الصيد، والذباحة، والأطعمة والأشربة، والمواريث.',
      masaelCount: 1200,
      category: 'أحكام عامة',
      url: 'https://www.sistani.org/arabic/book/22/',
    ),
    ShariaBook(
      id: 'muntakhabah',
      title: 'المسائل المنتخبة',
      author: 'سماحة السيد علي السيستاني',
      description: 'مجموعة منتقاة من أهم المسائل الشرعية الابتلائية في العبادات والمعاملات بعبارة ميسرة.',
      masaelCount: 1350,
      category: 'مسائل ابتلائية',
      url: 'https://www.sistani.org/arabic/book/14/',
    ),
    ShariaBook(
      id: 'muyassarah',
      title: 'الفتاوى الميسرة',
      author: 'سماحة السيد علي السيستاني (صياغة حوارية)',
      description: 'عرض الأحكام الشرعية بأسلوب الحوار الشيق الميسر بين الأب وابنه لتسهيل الفهم والتطبيق.',
      masaelCount: 650,
      category: 'فقه ميسر',
      url: 'https://www.sistani.org/arabic/book/15/',
    ),
    ShariaBook(
      id: 'manasik',
      title: 'مناسك الحج وملحقاتها',
      author: 'سماحة السيد علي السيستاني',
      description: 'دليل شامل ومفصل لأعمال الحج والعمرة والزيارة وأحكام المواقيت ومحرمات الإحرام.',
      masaelCount: 480,
      category: 'الحج والعمرة',
      url: 'https://www.sistani.org/arabic/book/18/',
    ),
    ShariaBook(
      id: 'mughtaribin',
      title: 'الفقه للمغتربين',
      author: 'سماحة السيد علي السيستاني',
      description: 'أحكام المسلمين المقيمين في بلاد المهجر والمسائل المستحدثة في الغرب والتعاملات اليومية.',
      masaelCount: 520,
      category: 'فقه المهجر',
      url: 'https://www.sistani.org/arabic/book/17/',
    ),
    ShariaBook(
      id: 'wajeez',
      title: 'الوجيز في أحكام العبادات',
      author: 'سماحة السيد علي السيستاني',
      description: 'موجز فقهي مركز في أساسيات الصلاة، الصوم، الطهارة، والحقوق الشرعية للمكلفين.',
      masaelCount: 300,
      category: 'موجز عبادي',
      url: 'https://www.sistani.org/arabic/book/20/',
    ),
  ];
}
