<?php

namespace App\Support;

use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;

class ContactNumbers
{
    public static function normalize(string $number): ?string
    {
        $number = preg_replace('/[\s()-]+/', '', $number);
        if (preg_match('/\A(?:0|\+?63)(9[0-9]{9})\z/', $number, $match)) {
            return '0'.$match[1];
        }

        return null;
    }

    public static function backupFor(User $user)
    {
        return DB::table('user_backup_contacts')->where('USR_ID', $user->USR_ID);
    }

    public static function taken(string $number): bool
    {
        return User::whereIn('USR_MOBILE_NUMBER', [$number, '63'.substr($number, 1), '+63'.substr($number, 1)])->exists()
            || DB::table('user_backup_contacts')->where('mobile_number', $number)->exists();
    }

    public static function claim(string $number, callable $write): mixed
    {
        return Cache::lock('contact-claim:'.hash('sha256', $number), 30)
            ->block(5, fn () => DB::transaction($write));
    }
}
