<?php

namespace App\Support;

/**
 * Mirrors mobile DocumentTextCheck name matching so submitted OCR text
 * can be verified server-side against the authenticated seller's name.
 */
final class DocumentNameMatcher
{
    public static function normalize(string $text): string
    {
        $upper = mb_strtoupper($text, 'UTF-8');
        $upper = str_replace(['Ñ', 'É'], ['N', 'E'], $upper);
        $clean = preg_replace('/[^A-Z0-9]+/', ' ', $upper) ?? '';

        return trim($clean);
    }

    public static function matches(string $name, string $text): bool
    {
        $parts = array_values(array_filter(
            explode(' ', self::normalize($name)),
            static fn (string $p): bool => $p !== ''
        ));
        $significant = array_values(array_filter(
            $parts,
            static fn (string $p): bool => strlen($p) > 1
        ));

        if (count($significant) < 2) {
            return false;
        }

        $words = array_flip(array_filter(
            explode(' ', self::normalize($text)),
            static fn (string $w): bool => $w !== ''
        ));

        foreach ($significant as $token) {
            if (! isset($words[$token])) {
                return false;
            }
        }

        return true;
    }

    public static function matchesPermitName(string $name, string $text): bool
    {
        $withoutInitials = static fn (string $value): string => trim(
            preg_replace('/\b[A-Z]\b\s*/', '', self::normalize($value)) ?? ''
        );
        $parts = explode(' ', $withoutInitials($name));
        if (count($parts) < 2) {
            return false;
        }

        $document = ' '.$withoutInitials($text).' ';
        for ($offset = 0; $offset < count($parts); $offset++) {
            $ordered = array_merge(array_slice($parts, $offset), array_slice($parts, 0, $offset));
            if (str_contains($document, ' '.implode(' ', $ordered).' ')) {
                return true;
            }
        }

        return false;
    }
}
