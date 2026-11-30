import 'package:cross_file/cross_file.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// A local screening aid only. Admin review still determines authenticity.
class DocumentTextCheck {
  static Future<String> read(XFile photo) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      return (await recognizer.processImage(
        InputImage.fromFilePath(photo.path),
      )).text;
    } finally {
      await recognizer.close();
    }
  }

  static String normalize(String text) => text
      .toUpperCase()
      .replaceAll('Ñ', 'N')
      .replaceAll('É', 'E')
      .replaceAll(RegExp(r'[^A-Z0-9]+'), ' ')
      .trim();

  static bool looksLikeDocument(String text, {required bool isId}) {
    if (!isId) return _looksLikePermit(normalize(text));

    final value = ' ${normalize(text)} ';
    final types = [
      'PHILIPPINE IDENTIFICATION',
      'PAMBANSANG PAGKAKAKILANLAN',
      'PHILSYS',
      'PASSPORT',
      'DRIVER LICENSE',
      'DRIVERS LICENSE',
      'DRIVER S LICENSE',
      'UNIFIED MULTI PURPOSE',
      'UMID',
      'SOCIAL SECURITY',
      'SSS',
      'GSIS',
      'POSTAL ID',
      'VOTER',
      'VOTERS',
      'VOTER S',
      'PHILHEALTH',
      'PRC',
      'PROFESSIONAL REGULATION',
      'SENIOR CITIZEN',
      'PWD',
      'PERSON WITH DISABILITY',
      'BUREAU OF INTERNAL REVENUE',
    ];
    final fields = [
      'NAME',
      'PANGALAN',
      'SURNAME',
      'APELYIDO',
      'BIRTH',
      'ADDRESS',
      'SEX',
      'EXPIRY',
      'EXPIRATION',
    ];
    bool contains(String phrase) => value.contains(' $phrase ');
    return normalize(text).split(' ').length >= 6 &&
        types.any(contains) &&
        fields.any(contains);
  }

  static final _permitTitle = RegExp(
    r'\b(?:BUSINESS PERMIT|MAYOR(?: S|S)? PERMIT|PERMIT TO OPERATE (?:A |AN )?(?:BUSINESS|FARM)|BARANGAY BUSINESS CLEARANCE|BUSINESS CLEARANCE|FARM PERMIT|FARM REGISTRATION CERTIFICATE|CERTIFICATE OF FARM REGISTRATION|AGRICULTURAL PERMIT|KATIBAYAN NG PAGPAPAREHISTRO NG (?:NEGOSYO|SAKAHAN))\b',
  );
  static final _dtiIssuer = RegExp(
    r'\b(?:DTI|DEPARTMENT OF TRADE AND INDUSTRY)\b',
  );
  static final _dtiTitle = RegExp(
    r'\bCERTIFICATE OF BUSINESS NAME REGISTRATION\b',
  );
  static final _businessClearance = RegExp(
    r'\b(?:BARANGAY )?BUSINESS CLEARANCE\b',
  );
  static final _schoolTitle = RegExp(
    r'\b(?:CERTIFICAT(?:E|ION) OF (?:ENROLLMENT|ENROLMENT|ATTENDANCE|COMPLETION|GRADUATION|GOOD MORAL CHARACTER)|SCHOOL (?:CERTIFICATE|CLEARANCE)|STUDENT CLEARANCE|TRANSCRIPT OF RECORDS)\b',
  );
  static final _permitSupport = RegExp(
    r'\b(?:NAME|OWNER|BUSINESS|FARM|AGRICULTURE|BARANGAY|REGISTRATION|ISSUED|VALID)\b',
  );

  static bool _looksLikePermit(String text) {
    final hasSupportedTitle =
        _permitTitle.hasMatch(text) ||
        (_dtiIssuer.hasMatch(text) && _dtiTitle.hasMatch(text));
    return hasSupportedTitle &&
        !_schoolTitle.hasMatch(text) &&
        _permitSupport.hasMatch(text);
  }

  /// Match complete name tokens in any order, tolerating punctuation and
  /// optional middle initials. No fuzzy surname matching or OCR auto-correction.
  static bool matchesName(String name, String text) {
    final parts = normalize(
      name,
    ).split(' ').where((p) => p.isNotEmpty).toList();
    final significant = parts.where((p) => p.length > 1).toList();
    if (significant.length < 2) return false;
    final words = normalize(text).split(' ').toSet();
    return significant.every(words.contains);
  }

  static String? permitError(String name, String text, {DateTime? now}) {
    if (!looksLikeDocument(text, isId: false)) {
      return 'Could not read a supported business or farm permit or certificate. Retake with the title and details visible.';
    }
    String withoutInitials(String value) =>
        normalize(value).replaceAll(RegExp(r'\b[A-Z]\b\s*'), '').trim();
    final parts = withoutInitials(name).split(' ');
    final document = ' ${withoutInitials(text)} ';
    final nameMatches =
        parts.length >= 2 &&
        Iterable<int>.generate(parts.length).any((offset) {
          final ordered = [...parts.skip(offset), ...parts.take(offset)];
          return document.contains(" ${ordered.join(' ')} ");
        });
    if (!nameMatches) {
      return "The name on the Seller's Permit does not match your account name.";
    }

    final expirySections = text.split(_expiryLabel).skip(1);
    const unreadable =
        'Could not read the permit expiry date. Retake with the full expiry date visible.';
    if (expirySections.isEmpty) {
      final normalized = normalize(text);
      final withoutClearance = normalized.replaceAll(_businessClearance, '');
      if (withoutClearance != normalized &&
          !_permitTitle.hasMatch(withoutClearance) &&
          !_dtiTitle.hasMatch(withoutClearance)) {
        return null;
      }
      return unreadable;
    }
    final manila = (now ?? DateTime.now()).toUtc().add(
      const Duration(hours: 8),
    );
    final today = DateTime.utc(manila.year, manila.month, manila.day);
    for (final section in expirySections) {
      final date = _dateAtStart(section);
      if (date == null) return unreadable;
      if (date.isBefore(today)) {
        return 'The permit has expired. Submit a current permit.';
      }
    }

    return null;
  }

  static final _expiryLabel = RegExp(
    r'\b(?:VALID\s+(?:UNTIL|THRU|THROUGH|UP\s+TO|TO)|EXPIRY(?:\s+DATE)?|EXPIRATION(?:\s+DATE)?|DATE\s+OF\s+EXPIRATION|EXPIRES(?:\s+ON)?|PETSA\s+NG\s+PAGKAPASO|MAY\s+BISA\s+HANGGANG)\b[\s:.\-]*',
    caseSensitive: false,
  );

  static final _yearFirst = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\b');
  static final _numeric = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})\b');
  static final _monthFirst = RegExp(
    r'^([A-Z]+)\.?[\s/-]+(\d{1,2}),?[\s/-]+(\d{4})\b',
  );
  static final _dayFirst = RegExp(
    r'^(\d{1,2})[\s/-]+([A-Z]+)\.?,?[\s/-]+(\d{4})\b',
  );
  static const _months = [
    'JANUARY',
    'FEBRUARY',
    'MARCH',
    'APRIL',
    'MAY',
    'JUNE',
    'JULY',
    'AUGUST',
    'SEPTEMBER',
    'OCTOBER',
    'NOVEMBER',
    'DECEMBER',
  ];

  static DateTime? _dateAtStart(String text) {
    final yearFirst = _yearFirst.firstMatch(text);
    final numeric = _numeric.firstMatch(text);
    int year;
    int month;
    int day;
    if (yearFirst != null) {
      year = int.parse(yearFirst[1]!);
      month = int.parse(yearFirst[2]!);
      day = int.parse(yearFirst[3]!);
    } else if (numeric != null) {
      month = int.parse(numeric[1]!);
      day = int.parse(numeric[2]!);
      year = int.parse(numeric[3]!);
      if (month > 12) {
        (month, day) = (day, month);
      }
    } else {
      final monthFirst = _monthFirst.firstMatch(text.toUpperCase());
      final match = monthFirst ?? _dayFirst.firstMatch(text.toUpperCase());
      if (match == null) return null;
      final monthText = match[monthFirst == null ? 2 : 1]!;
      month =
          _months.indexWhere(
            (value) => value == monthText || value.substring(0, 3) == monthText,
          ) +
          1;
      day = int.parse(match[monthFirst == null ? 1 : 2]!);
      year = int.parse(match[3]!);
    }
    final date = DateTime.utc(year, month, day);
    return year > 0 &&
            date.year == year &&
            date.month == month &&
            date.day == day
        ? date
        : null;
  }
}
