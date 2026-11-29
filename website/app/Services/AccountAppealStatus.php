<?php

namespace App\Services;

use App\Models\ReviewRequest;
use App\Models\User;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Encryption\DecryptException;
use Illuminate\Support\Facades\Crypt;

class AccountAppealStatus
{
    public function issueTicket(User $user): string
    {
        return Crypt::encryptString(json_encode([
            'purpose' => 'account-appeal',
            'user' => $user->getKey(),
            'fingerprint' => $this->fingerprint($user),
            'expires' => now()->addMinutes(30)->timestamp,
        ], JSON_THROW_ON_ERROR));
    }

    public function readTicket(string $ticket): ?array
    {
        try {
            $data = json_decode(Crypt::decryptString($ticket), true, flags: JSON_THROW_ON_ERROR);
        } catch (DecryptException|\JsonException) {
            return null;
        }

        if (! is_array($data) || ($data['purpose'] ?? null) !== 'account-appeal'
            || ! is_string($data['user'] ?? null) || ! is_string($data['fingerprint'] ?? null)
            || ! is_int($data['expires'] ?? null) || $data['expires'] <= now()->timestamp) {
            return null;
        }

        return $data;
    }

    public function fingerprint(User $user): string
    {
        return hash_hmac('sha256', serialize([
            $user->getKey(), $user->USR_EMAIL, $user->getAuthPassword(),
            $user->USR_TAKEDOWN_AT, $user->USR_TAKEDOWN_REASON,
        ]), config('app.key'));
    }

    public function deadline(User $user): ?CarbonImmutable
    {
        if (! $user->USR_TAKEDOWN_AT) {
            return null;
        }

        return CarbonImmutable::parse($user->USR_TAKEDOWN_AT)->utc()->addHours(72);
    }

    public function belongsToCurrentTakedown(User $user, ReviewRequest $appeal): bool
    {
        return $user->isTakenDown()
            && (! $user->USR_TAKEDOWN_AT || $appeal->RRQ_CREATED_AT >= $user->USR_TAKEDOWN_AT);
    }

    public function refusal(User $user): array
    {
        if ($user->USR_STATUS !== 'DEACTIVATED') {
            return [
                'code' => 'ACCOUNT_PENDING_VERIFICATION',
                'message' => 'This account is pending verification.',
            ];
        }
        if (! $user->isTakenDown()) {
            return [
                'code' => 'ACCOUNT_DEACTIVATED',
                'message' => 'This account has been deactivated.',
            ];
        }

        $deadline = $this->deadline($user);
        $latest = ReviewRequest::latestFor(ReviewRequest::TARGET_USER, $user->USR_ID);
        if ($latest && $this->belongsToCurrentTakedown($user, $latest) && $latest->isPending()) {
            $code = 'ACCOUNT_APPEAL_PENDING';
            $message = 'Your appeal is under review. Access stays suspended until your appeal is approved.';
        } elseif ($latest && $this->belongsToCurrentTakedown($user, $latest)
            && $latest->RRQ_STATUS === ReviewRequest::STATUS_DENIED) {
            $code = 'ACCOUNT_APPEAL_DENIED';
            $message = 'Your appeal was denied. This account is locked.';
        } elseif ($deadline === null || now()->greaterThanOrEqualTo($deadline)) {
            $code = 'ACCOUNT_APPEAL_EXPIRED';
            $message = 'The 72-hour appeal window has closed. This account is locked.';
        } else {
            $code = 'ACCOUNT_TAKEN_DOWN';
            $message = 'This account is suspended. You have 72 hours from suspension to submit an appeal.';
        }

        return [
            'code' => $code,
            'message' => $message,
            'reason' => $user->USR_TAKEDOWN_REASON,
            'appeal_deadline' => $deadline?->toIso8601String(),
        ];
    }
}
