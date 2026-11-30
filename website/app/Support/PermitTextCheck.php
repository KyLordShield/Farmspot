<?php

namespace App\Support;

use DateTimeImmutable;
use DateTimeZone;

final class PermitTextCheck
{
    private const TITLE = '/\b(?:BUSINESS PERMIT|MAYOR(?: S|S)? PERMIT|PERMIT TO OPERATE (?:A |AN )?(?:BUSINESS|FARM)|BARANGAY BUSINESS CLEARANCE|BUSINESS CLEARANCE|FARM PERMIT|FARM REGISTRATION CERTIFICATE|CERTIFICATE OF FARM REGISTRATION|AGRICULTURAL PERMIT|KATIBAYAN NG PAGPAPAREHISTRO NG (?:NEGOSYO|SAKAHAN))\b/';

    private const DTI_ISSUER = '/\b(?:DTI|DEPARTMENT OF TRADE AND INDUSTRY)\b/';

    private const DTI_TITLE = '/\bCERTIFICATE OF BUSINESS NAME REGISTRATION\b/';

    private const BUSINESS_CLEARANCE = '/\b(?:BARANGAY )?BUSINESS CLEARANCE\b/';

    private const SCHOOL_TITLE = '/\b(?:CERTIFICAT(?:E|ION) OF (?:ENROLLMENT|ENROLMENT|ATTENDANCE|COMPLETION|GRADUATION|GOOD MORAL CHARACTER)|SCHOOL (?:CERTIFICATE|CLEARANCE)|STUDENT CLEARANCE|TRANSCRIPT OF RECORDS)\b/';

    private const SUPPORT = '/\b(?:NAME|OWNER|BUSINESS|FARM|AGRICULTURE|BARANGAY|REGISTRATION|ISSUED|VALID)\b/';

    private const EXPIRY_LABEL = '/\b(?:VALID\s+(?:UNTIL|THRU|THROUGH|UP\s+TO|TO)|EXPIRY(?:\s+DATE)?|EXPIRATION(?:\s+DATE)?|DATE\s+OF\s+EXPIRATION|EXPIRES(?:\s+ON)?|PETSA\s+NG\s+PAGKAPASO|MAY\s+BISA\s+HANGGANG)\b[\s:.\-]*/i';

    private const MONTHS = [
        'JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE', 'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER',
    ];

    public static function error(string $name, string $text, ?string $today = null): ?string
    {
        $normalized = DocumentNameMatcher::normalize($text);
        $hasSupportedTitle = preg_match(self::TITLE, $normalized)
            || (preg_match(self::DTI_ISSUER, $normalized) && preg_match(self::DTI_TITLE, $normalized));
        if (! $hasSupportedTitle || preg_match(self::SCHOOL_TITLE, $normalized) || ! preg_match(self::SUPPORT, $normalized)) {
            return 'Could not read a supported business or farm permit or certificate. Retake with the title and details visible.';
        }
        if (! DocumentNameMatcher::matchesPermitName($name, $text)) {
            return "The name on the Seller's Permit does not match your account name.";
        }

        $today ??= (new DateTimeImmutable('now', new DateTimeZone('Asia/Manila')))->format('Y-m-d');
        $sections = preg_split(self::EXPIRY_LABEL, $text);
        array_shift($sections);
        if ($sections === []) {
            $withoutClearance = preg_replace(self::BUSINESS_CLEARANCE, '', $normalized, -1, $clearanceCount);
            if ($clearanceCount > 0 && ! preg_match(self::TITLE, $withoutClearance)
                && ! preg_match(self::DTI_TITLE, $withoutClearance)) {
                return null;
            }

            return 'Could not read the permit expiry date. Retake with the full expiry date visible.';
        }
        foreach ($sections as $section) {
            $date = self::dateAtStart($section);
            if ($date === null) {
                return 'Could not read the permit expiry date. Retake with the full expiry date visible.';
            }
            if ($date < $today) {
                return 'The permit has expired. Submit a current permit.';
            }
        }

        return null;
    }

    private static function dateAtStart(string $text): ?string
    {
        $month = '([A-Z]+)\.?';
        $separator = '[\s/-]+';
        if (preg_match('/^(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})\b/', $text, $parts)) {
            [, $year, $monthNumber, $day] = $parts;
        } elseif (preg_match('/^(\d{1,2})[-\/.](\d{1,2})[-\/.](\d{4})\b/', $text, $parts)) {
            [, $monthNumber, $day, $year] = $parts;
            if ((int) $monthNumber > 12) {
                [$monthNumber, $day] = [$day, $monthNumber];
            }
        } elseif (preg_match("~^$month$separator(\d{1,2}),?$separator(\d{4})\b~i", $text, $parts)) {
            [, $monthName, $day, $year] = $parts;
        } elseif (preg_match("~^(\d{1,2})$separator$month,?$separator(\d{4})\b~i", $text, $parts)) {
            [, $day, $monthName, $year] = $parts;
        } else {
            return null;
        }
        if (isset($monthName)) {
            $index = array_search(strtoupper($monthName), self::MONTHS, true);
            if ($index === false) {
                $index = array_search(strtoupper($monthName), array_map(static fn (string $value): string => substr($value, 0, 3), self::MONTHS), true);
            }
            $monthNumber = $index === false ? 0 : $index + 1;
        }
        if (! checkdate((int) $monthNumber, (int) $day, (int) $year)) {
            return null;
        }

        return sprintf('%04d-%02d-%02d', $year, $monthNumber, $day);
    }
}
