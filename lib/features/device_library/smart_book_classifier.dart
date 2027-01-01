import '../../core/models/app_settings.dart';
import '../reading_progress/domain/entities/reading_progress.dart';
import 'device_pdf_service.dart';

/// Smart offline book/document categories inferred from filename and folder
/// metadata only (zero network access, zero heavy file parsing).
enum BookCategory {
  literature,
  psychology,
  historyPolitics,
  scienceTech,
  business,
  education,
  religious,
  health,
  documents,
  other;

  String label(bool fa) => switch (this) {
    BookCategory.literature => fa ? 'ادبیات و داستان' : 'Literature & Fiction',
    BookCategory.psychology =>
      fa ? 'روان‌شناسی و خودیاری' : 'Psychology & Self',
    BookCategory.historyPolitics =>
      fa ? 'تاریخ، فلسفه و سیاست' : 'History & Politics',
    BookCategory.scienceTech =>
      fa ? 'علم، فناوری و هوش مصنوعی' : 'Science & Tech',
    BookCategory.business => fa ? 'کسب‌وکار و اقتصاد' : 'Business & Finance',
    BookCategory.education => fa ? 'آموزش، مقاله و جزوه' : 'Education & Papers',
    BookCategory.religious => fa ? 'دین، اخلاق و معنویت' : 'Religion & Ethics',
    BookCategory.health => fa ? 'سلامت و پزشکی' : 'Health & Medicine',
    BookCategory.documents => fa ? 'اسناد، فرم و عمومی' : 'Documents & Forms',
    BookCategory.other => fa ? 'سایر' : 'Other',
  };

  /// Concise label for compact horizontal filter pills.
  String shortLabel(bool fa) => switch (this) {
    BookCategory.literature => fa ? 'ادبیات' : 'Fiction',
    BookCategory.psychology => fa ? 'روان‌شناسی' : 'Mindset',
    BookCategory.historyPolitics => fa ? 'سیاست و تاریخ' : 'Politics',
    BookCategory.scienceTech => fa ? 'فناوری' : 'Tech',
    BookCategory.business => fa ? 'اقتصاد' : 'Business',
    BookCategory.education => fa ? 'آموزش' : 'Education',
    BookCategory.religious => fa ? 'دین و اخلاق' : 'Ethics',
    BookCategory.health => fa ? 'سلامت' : 'Health',
    BookCategory.documents => fa ? 'اسناد' : 'Docs',
    BookCategory.other => fa ? 'سایر' : 'Other',
  };
}

enum LibrarySortMode {
  recent,
  titleAsc,
  progressDesc,
  remainingAsc,
  sizeDesc,
  category;

  String label(bool fa) => switch (this) {
    LibrarySortMode.recent => fa ? 'جدیدترین' : 'Most recent',
    LibrarySortMode.titleAsc => fa ? 'نام کتاب (الف تا ی)' : 'Title (A–Z)',
    LibrarySortMode.progressDesc =>
      fa ? 'بیشترین پیشرفت مطالعه' : 'Highest progress',
    LibrarySortMode.remainingAsc =>
      fa ? 'کمترین صفحه باقی‌مانده' : 'Fewest pages left',
    LibrarySortMode.sizeDesc => fa ? 'حجم فایل (بزرگ‌تر)' : 'Largest file size',
    LibrarySortMode.category =>
      fa ? 'دسته‌بندی هوشمند (موضوع)' : 'Smart category',
  };

  static LibrarySortMode fromKey(String? key) {
    for (final v in LibrarySortMode.values) {
      if (v.name == key) return v;
    }
    return LibrarySortMode.recent;
  }
}

enum LibraryGroupMode {
  none,
  smartCategory,
  folder,
  status;

  String label(bool fa) => switch (this) {
    LibraryGroupMode.none => fa ? 'بدون گروه‌بندی' : 'No grouping',
    LibraryGroupMode.smartCategory =>
      fa ? 'دسته‌بندی هوشمند موضوعی' : 'Smart topic categories',
    LibraryGroupMode.folder => fa ? 'بر اساس پوشهٔ فایل' : 'By folder',
    LibraryGroupMode.status =>
      fa ? 'بر اساس وضعیت مطالعه' : 'By reading status',
  };

  static LibraryGroupMode fromKey(String? key) {
    for (final v in LibraryGroupMode.values) {
      if (v.name == key) return v;
    }
    return LibraryGroupMode.none;
  }
}

const Map<BookCategory, List<String>> _categoryKeywords = {
  BookCategory.scienceTech: [
    'هوش مصنوعی',
    'هوش-مصنوعی',
    'برنامه نویسی',
    'برنامه‌نویسی',
    'الگوریتم',
    'فناوری',
    'تکنولوژی',
    'کامپیوتر',
    'نرم افزار',
    'نرم‌افزار',
    'امنیت',
    'شبکه',
    'داده',
    'فیزیک',
    'ریاضی',
    'شیمی',
    'مهندسی',
    'هوافضا',
    'ربات',
    'وب',
    'سایت',
    'دیجیتال',
    'اینستاگرام',
    'ai ',
    ' ai',
    'artificial intelligence',
    'flutter',
    'dart',
    'python',
    'javascript',
    'typescript',
    'programming',
    'software',
    'algorithm',
    'machine learning',
    'deep learning',
    'neural',
    'cyber',
    'security',
    'cloud',
    'devops',
    'data science',
    'physics',
    'math',
    'chemistry',
    'biology',
    'engineering',
    'science',
    'instagram',
    'growth agent',
    'coding',
    'tech',
  ],
  BookCategory.historyPolitics: [
    'سیاست',
    'سیاسی',
    'تاریخ',
    'تاریخی',
    'فلسفه',
    'فلسفی',
    'جامعه',
    'جامعه‌شناسی',
    'فرهنگ',
    'سلطه',
    'قدرت',
    'حکومت',
    'دولت',
    'انقلاب',
    'جنگ',
    'ایران',
    'جهان',
    'امپراتوری',
    'اندیشه',
    'ایدئولوژی',
    'آزادی',
    'دموکراسی',
    'history',
    'politics',
    'political',
    'life as politics',
    'philosophy',
    'sociology',
    'society',
    'culture',
    'empire',
    'democracy',
    'war',
    'revolution',
    'ideology',
    'geopolitics',
    'power',
    'weil',
    'simone',
    'bayat',
  ],
  BookCategory.psychology: [
    'روانشناس',
    'روان‌شناس',
    'روان',
    'ذهن',
    'اضطراب',
    'افسردگی',
    'تمرکز',
    'عادت',
    'خودیاری',
    'خودشناسی',
    'شخصیت',
    'هوش هیجانی',
    'عزت نفس',
    'انگیزه',
    'موفقیت',
    'استرس',
    'مدیتیشن',
    'psychology',
    'mindset',
    'habit',
    'atomic habits',
    'self help',
    'self-help',
    'therapy',
    'anxiety',
    'depression',
    'mindfulness',
    'focus',
    'emotion',
    'cognitive',
    'mental',
    'behavior',
  ],
  BookCategory.literature: [
    'رمان',
    'داستان',
    'شعر',
    'دیوان',
    'حافظ',
    'سعدی',
    'مولانا',
    'فردوسی',
    'شاهنامه',
    'ادبیات',
    'نمایشنامه',
    'قصه',
    'نثر',
    'حماسه',
    'خاطرات',
    'novel',
    'fiction',
    'story',
    'stories',
    'poetry',
    'poem',
    'literature',
    'drama',
    'memoir',
    'biography',
    'classic',
  ],
  BookCategory.business: [
    'اقتصاد',
    'بازاریابی',
    'فروش',
    'مدیریت',
    'کسب و کار',
    'کسب‌وکار',
    'تجارت',
    'سرمایه',
    'بورس',
    'ارز',
    'مالی',
    'استارتاپ',
    'برند',
    'تبلیغ',
    'مذاکره',
    'رهبری',
    'business',
    'marketing',
    'sales',
    'finance',
    'financial',
    'economy',
    'economics',
    'startup',
    'management',
    'money',
    'invest',
    'brand',
    'leadership',
    'strategy',
    'market',
    'growth',
  ],
  BookCategory.education: [
    'آموزش',
    'آموزشی',
    'درس',
    'جزوه',
    'تمرین',
    'آزمون',
    'کنکور',
    'فصل',
    'دانشگاه',
    'تحقیق',
    'پژوهش',
    'مقاله',
    'راهنما',
    'مقدمه',
    'دوره',
    'کتابچه',
    'نمونه سوال',
    'پروژه',
    'پایان نامه',
    'پایان‌نامه',
    'گزارش',
    'lecture',
    'course',
    'guide',
    'manual',
    'tutorial',
    'thesis',
    'paper',
    'chapter',
    'exam',
    'study',
    'textbook',
    'handbook',
    'workbook',
    'research',
    'syllabus',
    'notes',
    'intro',
    'report',
    'sample',
  ],
  BookCategory.religious: [
    'قرآن',
    'قران',
    'نهج',
    'حدیث',
    'دعا',
    'فقه',
    'اخلاق',
    'معنویت',
    'اسلام',
    'دین',
    'تفسیر',
    'مذهب',
    'الهیات',
    'عرفان',
    'quran',
    'islam',
    'islamic',
    'hadith',
    'spirituality',
    'ethics',
    'religion',
    'theology',
    'tafsir',
    'prayer',
  ],
  BookCategory.health: [
    'پزشک',
    'پزشکی',
    'دارو',
    'درمان',
    'سلامت',
    'تغذیه',
    'ورزش',
    'خواب',
    'رژیم',
    'بیماری',
    'تندرستی',
    'بهداشت',
    'health',
    'medical',
    'medicine',
    'nutrition',
    'fitness',
    'sleep',
    'diet',
    'doctor',
    'clinic',
    'anatomy',
    'wellness',
  ],
  BookCategory.documents: [
    'فرم',
    'فاکتور',
    'قرارداد',
    'رسید',
    'قبض',
    'بلیط',
    'رزومه',
    'گواهی',
    'کارت',
    'مجوز',
    'بیمه',
    'بانک',
    'گذرنامه',
    'پاسپورت',
    'نامه',
    'حکم',
    'سند',
    'invoice',
    'receipt',
    'contract',
    'form',
    'ticket',
    'resume',
    'cv',
    'certificate',
    'bill',
    'bank',
    'passport',
    'license',
    'statement',
    'insurance',
    'agreement',
  ],
};

final List<MapEntry<BookCategory, List<String>>> _normalizedCategoryKeywords = [
  for (final entry in _categoryKeywords.entries)
    MapEntry(entry.key, [for (final k in entry.value) k.toLowerCase()]),
];

const int _kMaxClassifyCache = 1024;
final Map<String, BookCategory> _classifyCache = <String, BookCategory>{};

final RegExp _classifySeparators = RegExp(r'[-_./\\\[\](){}]');
final RegExp _classifySpaces = RegExp(r'\s+');

String _normalizeForClassification(String raw) {
  return ' ${raw.replaceAll('\u064A', '\u06CC').replaceAll('\u0649', '\u06CC').replaceAll('\u0643', '\u06A9').replaceAll('\u200C', ' ').replaceAll(_classifySeparators, ' ').replaceAll(_classifySpaces, ' ').trim().toLowerCase()} ';
}

/// Classifies a book/PDF strictly from its title and optional folder name.
///
/// Results are memoized in a bounded cache so Library rebuilds and keyboard
/// animations stay O(1) per book even for hundreds of PDFs.
BookCategory classifyBook({required String title, String folder = ''}) {
  final cacheKey = '$title\u0000$folder';
  final cached = _classifyCache[cacheKey];
  if (cached != null) return cached;

  final normalizedTitle = _normalizeForClassification(title);
  final normalizedFolder = _normalizeForClassification(folder);

  var bestCategory = BookCategory.other;
  var bestScore = 0;

  for (final entry in _normalizedCategoryKeywords) {
    var score = 0;
    for (final normKey in entry.value) {
      if (normalizedTitle.contains(normKey)) {
        score += 3;
      } else if (normalizedFolder.contains(normKey)) {
        score += 1;
      }
    }
    if (score > bestScore) {
      bestScore = score;
      bestCategory = entry.key;
    }
  }

  if (_classifyCache.length >= _kMaxClassifyCache) {
    _classifyCache.remove(_classifyCache.keys.first);
  }
  _classifyCache[cacheKey] = bestCategory;
  return bestCategory;
}

/// Applies the selected [LibrarySortMode] in place-safe fashion returning a new
/// sorted list.
List<RecentDocument> sortLibraryDocuments(
  List<RecentDocument> docs, {
  required LibrarySortMode sortMode,
  required Map<String, ReadingProgress?> progressByPath,
  required Map<String, DevicePdfEntry> deviceByPath,
  required bool fa,
}) {
  final list = [...docs];

  String cleanTitle(RecentDocument d) => d.title
      .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
      .toLowerCase();

  int compareTitle(RecentDocument a, RecentDocument b) =>
      cleanTitle(a).compareTo(cleanTitle(b));

  list.sort((a, b) {
    final pa = progressByPath[a.path];
    final pb = progressByPath[b.path];
    // Explicitly marked completed books always move to the bottom of the list,
    // while keeping relative order intact within uncompleted and completed groups.
    final aCompleted = pa?.status == ReadingStatus.completed;
    final bCompleted = pb?.status == ReadingStatus.completed;
    if (aCompleted != bCompleted) {
      return aCompleted ? 1 : -1;
    }
    switch (sortMode) {
      case LibrarySortMode.recent:
        final ta = pa?.updatedAtUtc ?? a.lastOpenedAt.toUtc();
        final tb = pb?.updatedAtUtc ?? b.lastOpenedAt.toUtc();
        final cmp = tb.compareTo(ta);
        return cmp != 0 ? cmp : compareTitle(a, b);
      case LibrarySortMode.titleAsc:
        return compareTitle(a, b);
      case LibrarySortMode.progressDesc:
        final faPct = pa?.hasKnownPageCount == true ? pa!.positionPercent : -1;
        final fbPct = pb?.hasKnownPageCount == true ? pb!.positionPercent : -1;
        final cmp = fbPct.compareTo(faPct);
        return cmp != 0 ? cmp : compareTitle(a, b);
      case LibrarySortMode.remainingAsc:
        final ra = pa?.remainingAfterCurrent ?? 1 << 30;
        final rb = pb?.remainingAfterCurrent ?? 1 << 30;
        final cmp = ra.compareTo(rb);
        return cmp != 0 ? cmp : compareTitle(a, b);
      case LibrarySortMode.sizeDesc:
        final sa = deviceByPath[a.path]?.sizeBytes ?? -1;
        final sb = deviceByPath[b.path]?.sizeBytes ?? -1;
        final cmp = sb.compareTo(sa);
        return cmp != 0 ? cmp : compareTitle(a, b);
      case LibrarySortMode.category:
        final ca = classifyBook(
          title: a.title,
          folder: deviceByPath[a.path]?.folder ?? '',
        );
        final cb = classifyBook(
          title: b.title,
          folder: deviceByPath[b.path]?.folder ?? '',
        );
        final cmp = ca.label(fa).compareTo(cb.label(fa));
        return cmp != 0 ? cmp : compareTitle(a, b);
    }
  });
  return list;
}

class LibrarySection {
  const LibrarySection({
    required this.key,
    required this.title,
    required this.docs,
    this.category,
  });

  final String key;
  final String title;
  final List<RecentDocument> docs;
  final BookCategory? category;
}

/// Groups already-sorted [docs] into titled sections for display.
List<LibrarySection> groupLibraryDocuments(
  List<RecentDocument> docs, {
  required LibraryGroupMode groupMode,
  required Map<String, ReadingProgress?> progressByPath,
  required Map<String, DevicePdfEntry> deviceByPath,
  required bool fa,
}) {
  if (groupMode == LibraryGroupMode.none || docs.isEmpty) {
    return [LibrarySection(key: 'all', title: '', docs: docs)];
  }

  final buckets =
      <
        String,
        ({String title, List<RecentDocument> docs, BookCategory? cat})
      >{};
  for (final d in docs) {
    final String key;
    final String title;
    BookCategory? cat;
    switch (groupMode) {
      case LibraryGroupMode.smartCategory:
        cat = classifyBook(
          title: d.title,
          folder: deviceByPath[d.path]?.folder ?? '',
        );
        key = cat.name;
        title = cat.label(fa);
      case LibraryGroupMode.folder:
        final rawFolder = deviceByPath[d.path]?.folder.trim() ?? '';
        key = rawFolder.isEmpty ? '_library_' : rawFolder.toLowerCase();
        title = rawFolder.isEmpty
            ? (fa ? 'فایل‌های کتابخانه' : 'Library files')
            : rawFolder;
      case LibraryGroupMode.status:
        final p = progressByPath[d.path];
        if (p?.status == ReadingStatus.completed) {
          key = 'completed';
          title = fa ? 'خوانده‌شده' : 'Completed';
        } else if (p?.inReadingQueue == true) {
          key = 'queue';
          title = fa ? 'در صف خواندن' : 'In reading queue';
        } else if (p != null && p.isOpened) {
          key = 'reading';
          title = fa ? 'در حال مطالعه' : 'Currently reading';
        } else {
          key = 'unopened';
          title = fa ? 'بازنشده / جدید' : 'Unopened';
        }
      case LibraryGroupMode.none:
        key = 'all';
        title = '';
    }
    final existing = buckets[key];
    if (existing != null) {
      existing.docs.add(d);
    } else {
      buckets[key] = (title: title, docs: [d], cat: cat);
    }
  }

  final sections = [
    for (final entry in buckets.entries)
      LibrarySection(
        key: entry.key,
        title: entry.value.title,
        docs: entry.value.docs,
        category: entry.value.cat,
      ),
  ];

  // Put largest topic/folder buckets first; keep "Other" at the end.
  if (groupMode == LibraryGroupMode.smartCategory) {
    sections.sort((a, b) {
      if (a.category == BookCategory.other &&
          b.category != BookCategory.other) {
        return 1;
      }
      if (b.category == BookCategory.other &&
          a.category != BookCategory.other) {
        return -1;
      }
      final countCmp = b.docs.length.compareTo(a.docs.length);
      return countCmp != 0 ? countCmp : a.title.compareTo(b.title);
    });
  } else if (groupMode == LibraryGroupMode.folder) {
    sections.sort((a, b) {
      final countCmp = b.docs.length.compareTo(a.docs.length);
      return countCmp != 0 ? countCmp : a.title.compareTo(b.title);
    });
  } else if (groupMode == LibraryGroupMode.status) {
    const order = {'reading': 0, 'queue': 1, 'unopened': 2, 'completed': 3};
    sections.sort((a, b) => (order[a.key] ?? 9).compareTo(order[b.key] ?? 9));
  }

  return sections;
}
