import 'package:flutter_test/flutter_test.dart';
import 'package:farmspot_app/services/document_text_check.dart';

void main() {
  test('permit screening checks the name and the expiry in Manila', () {
    final now = DateTime.utc(2026, 11, 28, 16);
    String? check(String text) =>
        DocumentTextCheck.permitError('Juan Dela Cruz', text, now: now);
    const permit =
        'KATIBAYAN NG PAGPAPAREHISTRO NG SAKAHAN BARANGAY CRUZ, JUAN DELA';
    expect(check('$permit Valid until November 29, 2026'), isNull);
    expect(check('$permit MAY BISA HANGGANG 29/11/2026'), isNull);
    expect(check('$permit Valid until 2026-11-28'), contains('expired'));
    expect(check('$permit Issued 2026-11-29'), contains('expiry date'));
    expect(check('$permit Expires 2026-02-30'), contains('expiry date'));
    expect(
      check(
        'Farm permit owner Juan Reyes signed by Dela Cruz Expires 2099-12-31',
      ),
      contains('does not match'),
    );
  });

  test(
    'permits need a supported title and school certificates are rejected',
    () {
      final now = DateTime.utc(2026, 11, 29);
      String? check(String title) => DocumentTextCheck.permitError(
        'Juan Dela Cruz',
        '$title NAME Juan Dela Cruz Valid until 2099-12-31',
        now: now,
      );
      expect(check('Mayor’s Permit'), isNull);
      expect(check('Barangay Business Clearance'), isNull);
      expect(check('DTI Certificate of Business Name Registration'), isNull);
      for (final title in [
        'School Certificate',
        'Certificate of Good Moral Character',
        'Certificate of Enrollment mentioning Business Permit',
        'DOLE Certificate',
        'DTI Certificate',
      ]) {
        expect(check(title), contains('supported business or farm permit'));
      }
    },
  );

  test('random photos and isolated ID text do not qualify', () {
    for (final text in [
      '',
      'ID',
      'A beautiful farm with green plants',
      'NAME Juan Dela Cruz ADDRESS Manila',
    ]) {
      expect(DocumentTextCheck.looksLikeDocument(text, isId: true), isFalse);
    }
  });
  test('only a matching business clearance can omit its expiry date', () {
    String? check(String text) => DocumentTextCheck.permitError(
      'Juan Dela Cruz',
      text,
      now: DateTime.utc(2026, 11, 29),
    );
    expect(check('Barangay Business Clearance Owner Juan Dela Cruz'), isNull);
    expect(check('Business Clearance Owner Juan Dela Cruz'), isNull);
    expect(check('Business Clearance Owner Ana Reyes'), contains('does not match'));
    expect(check('Business Clearance Owner Juan Dela Cruz Valid until 2026-11-28'), contains('expired'));
    expect(check('Business Clearance Owner Juan Dela Cruz Valid until unreadable'), contains('expiry date'));
    expect(check('Business Permit Owner Juan Dela Cruz attached Business Clearance'), contains('expiry date'));
  });
  test('ID and permit screening use different document clues', () {
    const id = 'PHILIPPINE IDENTIFICATION NAME Juan Dela Cruz ADDRESS Manila';
    const permit = 'BUSINESS PERMIT OWNER Juan Dela Cruz FARM Manila';
    expect(DocumentTextCheck.looksLikeDocument(id, isId: true), isTrue);
    expect(DocumentTextCheck.looksLikeDocument(permit, isId: false), isTrue);
    expect(DocumentTextCheck.looksLikeDocument(permit, isId: true), isFalse);
    expect(DocumentTextCheck.looksLikeDocument(id, isId: false), isFalse);
  });
  test(
    'name matching tolerates order, case, punctuation and middle initials',
    () {
      expect(
        DocumentTextCheck.matchesName('Juan M. Dela Cruz', 'CRUZ, JUAN DELA'),
        isTrue,
      );
      expect(DocumentTextCheck.matchesName('Juan Peña', 'PENA JUAN'), isTrue);
      expect(
        DocumentTextCheck.matchesName('Juan Cruz', 'JUAN CRUZADO'),
        isFalse,
      );
      expect(DocumentTextCheck.matchesName('Juan Cruz', 'PEDRO CRUZ'), isFalse);
      expect(DocumentTextCheck.matchesName('', 'JUAN CRUZ'), isFalse);
    },
  );
}
