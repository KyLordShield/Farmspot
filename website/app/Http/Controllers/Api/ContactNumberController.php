<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\PasswordResetCode;
use App\Models\User;
use App\Services\TextBeeSms;
use App\Support\ContactNumbers;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Validation\ValidationException;

class ContactNumberController extends Controller
{
    public function index(Request $request)
    {
        return response()->json([
            'primary' => $request->user()->USR_MOBILE_NUMBER,
            'backups' => ContactNumbers::backupFor($request->user())->orderBy('id')->get(['id', 'mobile_number']),
        ])->header('Cache-Control', 'no-store');
    }

    public function send(Request $request, TextBeeSms $sms)
    {
        $input = $request->validate([
            'mobile_number' => ['required', 'string', 'max:30'],
            'primary_change' => ['required', 'boolean'],
        ]);
        $number = ContactNumbers::normalize($input['mobile_number']);
        if ($number === null || ContactNumbers::taken($number)) {
            throw ValidationException::withMessages(['mobile_number' => $number === null
                ? 'Enter a valid Philippine mobile number.' : 'That contact number is already in use.']);
        }

        $key = 'contact-sms:'.hash('sha256', $number);
        $result = DB::transaction(function () use ($request, $input, $number, $key) {
            $user = User::whereKey($request->user()->getKey())->lockForUpdate()->firstOrFail();
            $previous = $this->challenge($user)->first();
            if (($previous && Carbon::parse($previous->sent_at)->addSeconds(60)->isFuture())
                || RateLimiter::tooManyAttempts($key, 3)) {
                return null;
            }

            RateLimiter::hit($key, 3600);
            $code = sprintf('%06d', random_int(0, 999999));
            $hash = Hash::make($code);
            $this->challenge($user)->updateOrInsert(['USR_ID' => $user->USR_ID], [
                'mobile_number' => $number,
                'primary_change' => $input['primary_change'],
                'code_hash' => $hash,
                'attempts' => 0,
                'sent_at' => now(),
                'expires_at' => now()->addMinutes(5),
                'consumed_at' => null,
            ]);

            return [$code, $hash];
        });

        if ($result === null) {
            return response()->json(['message' => 'Please wait before requesting another code.'], 429);
        }

        [$code, $hash] = $result;
        try {
            $sms->send('+63'.substr($number, 1), "Your FarmSpot contact verification code is {$code}. It expires in 5 minutes. Do not share it.");
        } catch (\Throwable) {
            $this->challenge($request->user())->where('code_hash', $hash)->update(['consumed_at' => now()]);
            return response()->json(['message' => 'Could not send the code. Wait a minute and try again.'], 503);
        }

        return response()->json(['mobile_number' => $number, 'resend_after' => 60]);
    }

    public function verify(Request $request)
    {
        $input = $request->validate([
            'code' => ['required', 'string', 'regex:/\A[0-9]{6}\z/'],
            'mobile_number' => ['required', 'string', 'max:30'],
            'primary_change' => ['required', 'boolean'],
            'current_password' => ['required_if:primary_change,1', 'nullable', 'string'],
        ]);
        $number = ContactNumbers::normalize($input['mobile_number']);
        if ($number === null) {
            return response()->json(['message' => 'Enter a valid Philippine mobile number.'], 422);
        }

        return ContactNumbers::claim($number, function () use ($request, $input, $number) {
            $user = User::whereKey($request->user()->getKey())->lockForUpdate()->firstOrFail();
            $challenge = $this->challenge($user)->first();
            if (! $challenge || $challenge->consumed_at || $challenge->mobile_number !== $number
                || (bool) $challenge->primary_change !== (bool) $input['primary_change']
                || ! Carbon::parse($challenge->expires_at)->isFuture()) {
                return response()->json(['message' => 'Request a fresh verification code.'], 422);
            }
            if ($challenge->attempts >= 5) {
                return response()->json(['message' => 'Too many attempts. Request a new code.'], 422);
            }
            if (! Hash::check($input['code'], $challenge->code_hash)) {
                $this->challenge($user)->increment('attempts');

                return response()->json(['message' => 'That verification code is incorrect.'], 422);
            }
            if (ContactNumbers::taken($number)) {
                return response()->json(['message' => 'That contact number is already in use.'], 409);
            }
            if ($challenge->primary_change) {
                if (! Hash::check($input['current_password'] ?? '', $user->USR_PASSWORD)) {
                    $this->challenge($user)->increment('attempts');

                    return response()->json(['message' => 'Your current password is incorrect.'], 422);
                }
                $user->forceFill(['USR_MOBILE_NUMBER' => $number])->save();
                PasswordResetCode::whereKey($user->USR_ID)->delete();
            } else {
                ContactNumbers::backupFor($user)->insert([
                    'USR_ID' => $user->USR_ID, 'mobile_number' => $number, 'verified_at' => now(),
                ]);
            }
            $this->challenge($user)->update(['consumed_at' => now()]);

            return response()->json(['message' => 'Contact number verified and saved.']);
        });
    }

    public function makePrimary(Request $request, int $contact)
    {
        $input = $request->validate(['current_password' => ['required', 'string']]);
        $backup = ContactNumbers::backupFor($request->user())->where('id', $contact)->first();
        abort_unless($backup, 404);

        return ContactNumbers::claim($backup->mobile_number, function () use ($request, $contact, $input) {
            $user = User::whereKey($request->user()->getKey())->lockForUpdate()->firstOrFail();
            $query = ContactNumbers::backupFor($user)->where('id', $contact);
            $backup = $query->lockForUpdate()->first();
            abort_unless($backup, 404);

            if (! Hash::check($input['current_password'], $user->USR_PASSWORD)) {
                throw ValidationException::withMessages(['current_password' => 'Your current password is incorrect.']);
            }

            $oldPrimary = ContactNumbers::normalize($user->USR_MOBILE_NUMBER);
            if ($oldPrimary === null || $oldPrimary === $backup->mobile_number
                || User::where('USR_MOBILE_NUMBER', $backup->mobile_number)->exists()
                || DB::table('user_backup_contacts')->where('mobile_number', $oldPrimary)->exists()) {
                return response()->json(['message' => 'These contact numbers cannot be swapped. Refresh your contact list.'], 409);
            }

            $query->delete();
            $user->forceFill(['USR_MOBILE_NUMBER' => $backup->mobile_number])->save();
            ContactNumbers::backupFor($user)->insert([
                'USR_ID' => $user->USR_ID,
                'mobile_number' => $oldPrimary,
                'verified_at' => now(),
            ]);
            PasswordResetCode::whereKey($user->USR_ID)->delete();
            $this->challenge($user)->where('primary_change', true)->update(['consumed_at' => now()]);

            return response()->json(['message' => 'Primary contact updated.']);
        });
    }

    public function destroy(Request $request, int $contact)
    {
        abort_unless(ContactNumbers::backupFor($request->user())->where('id', $contact)->delete(), 404);

        return response()->noContent();
    }

    private function challenge(User $user)
    {
        return DB::table('user_contact_challenges')->where('USR_ID', $user->USR_ID);
    }
}
