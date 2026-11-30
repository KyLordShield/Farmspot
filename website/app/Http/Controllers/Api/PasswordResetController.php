<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\PasswordResetCode;
use App\Models\User;
use App\Services\TextBeeSms;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rules\Password;

/** Password reset for active mobile-app users, delivered via TextBee. */
class PasswordResetController extends Controller
{
    public function requestCode(Request $request): JsonResponse
    {
        $request->validate(['mobile_number' => ['required', 'string', 'max:30']]);
        $mobile = $this->normalizeMobile($request->input('mobile_number'));
        if (! $mobile) return $this->fail('Please enter a valid Philippine mobile number.', 422);
        // Check configuration before lookup, preventing an outage from exposing accounts.
        if (! filled(getenv('TEXTBEE_API_KEY'))) {
            report(new \RuntimeException('TextBee password-reset configuration is missing.'));
            return $this->fail('Password reset is temporarily unavailable. Please try again later.', 503);
        }
        $user = User::where('USR_MOBILE_NUMBER', $this->localMobile($mobile))->first();
        if (! $this->isUsableAppUser($user)) { $this->wasteTime(); return $this->genericSuccess(); }
        try {
            DB::transaction(function () use ($user, $mobile): void {
                $user = User::whereKey($user->getKey())->lockForUpdate()->first();
                if (! $this->isUsableAppUser($user) || $user->USR_MOBILE_NUMBER !== $this->localMobile($mobile)) return;
                $record = PasswordResetCode::find($user->USR_ID);
                // Same generic response during cooldown avoids account disclosure.
                if ($record?->RSTC_SENT_AT?->gt(now()->subSeconds(PasswordResetCode::resendCooldownSeconds()))) return;
                $code = (string) random_int(100000, 999999);
                $this->sendSms($mobile, $code); // throws unless TextBee accepted the request
                PasswordResetCode::updateOrCreate(['USR_ID' => $user->USR_ID], [
                    'RSTC_CODE_HASH' => Hash::make($code), 'RSTC_EXPIRES_AT' => now()->addMinutes(PasswordResetCode::expiryMinutes()),
                    'RSTC_ATTEMPTS' => 0, 'RSTC_CONSUMED_AT' => null, 'RSTC_VERIFIED_AT' => null,
                    'RSTC_AUTH_TOKEN_HASH' => null, 'RSTC_AUTH_EXPIRES_AT' => null, 'RSTC_SENT_AT' => now(), 'RSTC_CREATED_AT' => now(),
                ]);
            }, 3);
        } catch (\Throwable $e) {
            // Provider details stay in server logs; no code record is committed.
            report($e);
            return $this->fail('We could not send a reset code right now. Please try again later.', 503);
        }
        return $this->genericSuccess();
    }

    /** Consume the OTP and issue a short-lived, one-use reset authorization. */
    public function verifyCode(Request $request): JsonResponse
    {
        $request->validate(['mobile_number' => ['required', 'string', 'max:30'], 'code' => ['required', 'string', 'regex:/^[0-9]{6}$/']]);
        $mobile = $this->normalizeMobile($request->input('mobile_number'));
        if (! $mobile) return $this->fail('That reset code is not valid.', 422);
        return DB::transaction(function () use ($request, $mobile) {
            $user = User::where('USR_MOBILE_NUMBER', $this->localMobile($mobile))->lockForUpdate()->first();
            $record = $user ? PasswordResetCode::find($user->USR_ID) : null;
            if (! $this->isUsableAppUser($user) || ! $record) return $this->fail('That reset code is not valid.', 422);
            if ($record->usability() === 'expired') return $this->fail('That code has expired. Request a new one.', 422);
            if ($record->usability() === 'used') return $this->fail('That code has already been used. Request a new one.', 422);
            if ($record->usability() === 'locked') return $this->fail('Too many incorrect attempts. Request a new code.', 422);
            if (! $record->attempt($request->input('code'))) {
                $left = max(0, PasswordResetCode::maxAttempts() - $record->fresh()->RSTC_ATTEMPTS);
                return $this->fail($left ? "That code is not correct. {$left} attempt(s) left." : 'Too many incorrect attempts. Request a new code.', 422);
            }
            $token = bin2hex(random_bytes(32));
            $record->forceFill(['RSTC_CONSUMED_AT' => now(), 'RSTC_VERIFIED_AT' => now(), 'RSTC_AUTH_TOKEN_HASH' => hash('sha256', $token), 'RSTC_AUTH_EXPIRES_AT' => now()->addMinutes(PasswordResetCode::authorizationExpiryMinutes())])->save();
            return response()->json(['reset_token' => $token]);
        }, 3);
    }

    public function resetPassword(Request $request): JsonResponse
    {
        $request->validate(['mobile_number' => ['required', 'string', 'max:30'], 'reset_token' => ['required', 'string', 'size:64'], 'password' => ['required', 'confirmed', Password::defaults()]]);
        $mobile = $this->normalizeMobile($request->input('mobile_number'));
        if (! $mobile) return $this->fail('Your reset authorization is no longer valid. Start again.', 422);
        return DB::transaction(function () use ($request, $mobile) {
            $user = User::where('USR_MOBILE_NUMBER', $this->localMobile($mobile))->lockForUpdate()->first();
            $record = $user ? PasswordResetCode::find($user->USR_ID) : null;
            if (! $this->isUsableAppUser($user) || ! $record || ! $record->RSTC_VERIFIED_AT || ! $record->RSTC_AUTH_EXPIRES_AT?->isFuture() || ! $record->RSTC_AUTH_TOKEN_HASH || ! hash_equals($record->RSTC_AUTH_TOKEN_HASH, hash('sha256', $request->input('reset_token')))) return $this->fail('Your reset authorization is no longer valid. Start again.', 422);
            $user->forceFill(['USR_PASSWORD' => Hash::make($request->input('password'))])->save();
            $record->forceFill(['RSTC_AUTH_TOKEN_HASH' => null, 'RSTC_AUTH_EXPIRES_AT' => now()])->save();
            DB::table('personal_access_tokens')->where('tokenable_type', User::class)->where('tokenable_id', $user->USR_ID)->delete();
            return response()->json(['message' => 'Your password has been changed. Please log in again.']);
        }, 3);
    }

    private function sendSms(string $recipient, string $code): void
    {
        app(TextBeeSms::class)->send('+'.$recipient, "Your FarmSpot password reset code is {$code}. It expires in 5 minutes. Do not share this code.");
    }

    private function isUsableAppUser(?User $user): bool { return $user && $user->USR_ROLE === 'GENERAL_USER' && $user->USR_STATUS === 'ACTIVE'; }
    private function genericSuccess(): JsonResponse { return response()->json(['message' => 'If that mobile number belongs to a FarmSpot account, a reset code is on its way.']); }
    private function fail(string $message, int $status): JsonResponse { return response()->json(['message' => $message], $status); }
    private function wasteTime(): void { usleep(random_int(120000, 260000)); }
    private function localMobile(string $number): string { return '0'.substr($number, 2); }
    private function normalizeMobile(string $value): ?string { $number = preg_replace('/[\s()-]+/', '', trim($value)); return preg_match('/^09\d{9}$/', $number) ? '63'.substr($number, 1) : (preg_match('/^\+639\d{9}$/', $number) ? substr($number, 1) : (preg_match('/^639\d{9}$/', $number) ? $number : null)); }
}
