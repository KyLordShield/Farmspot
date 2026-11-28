<?php

namespace App\Http\Controllers;

use App\Models\PasswordResetCode;
use App\Models\User;
use App\Notifications\EmailChangeMail;
use App\Services\AdminMfa;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Notification;
use Illuminate\Validation\ValidationException;

class EmailChangeController extends Controller
{
    public function send(Request $request)
    {
        $user = $this->account($request);
        $data = $request->validate([
            'new_email' => ['required', 'string', 'email', 'max:200'],
            'current_password' => ['required', 'string'],
        ]);
        $email = $data['new_email'];
        if (! Hash::check($data['current_password'], $user->getAuthPassword())) {
            throw ValidationException::withMessages(['current_password' => 'The current password is incorrect.']);
        }
        if (strcasecmp($email, $user->USR_EMAIL) === 0 || User::where('USR_EMAIL', $email)->exists()) {
            throw ValidationException::withMessages(['new_email' => 'Enter a different email address that is available.']);
        }
        if (! Cache::add('email-change-mail:'.$user->getKey(), true, 60)) {
            throw ValidationException::withMessages(['new_email' => 'Wait one minute between requests for a new code.']);
        }

        $code = sprintf('%06d', random_int(0, 999999));
        $context = $this->context($request, $user);
        $hash = $this->digest($context, $email, $code);
        $pending = DB::table('email_changes')->where('USR_ID', $user->getKey());
        DB::table('email_changes')->upsert([[
            'USR_ID' => $user->getKey(),
            'email' => $email,
            'context' => $context,
            'code_hash' => $hash,
            'expires_at' => now()->addMinutes(10)->timestamp,
            'attempts' => 0,
        ]], ['USR_ID'], ['email', 'context', 'code_hash', 'expires_at', 'attempts']);

        try {
            $this->deliver($user, $email, new EmailChangeMail($code));
        } catch (\Exception $exception) {
            $pending->where('code_hash', $hash)->delete();
            Log::warning('Email change code delivery failed.', ['exception_type' => $exception::class]);
            throw ValidationException::withMessages(['new_email' => 'We could not send the code. Try again in a minute.']);
        }

        if ($request->routeIs('profile.email.send')) {
            $request->session()->put('pending_profile_email', $email);
            return redirect()->route('profile.edit')->with('status', 'email-change-code-sent');
        }

        return response()->json(['email' => $email]);
    }

    public function confirm(Request $request, AdminMfa $mfa)
    {
        $id = $this->account($request)->getKey();
        $data = $request->validate(['email_code' => ['required', 'string', 'regex:/\A[0-9]{6}\z/']]);

        try {
            [$user, $oldEmail, $error] = DB::transaction(function () use ($request, $id, $data) {
                $user = User::whereKey($id)->lockForUpdate()->firstOrFail();
                $pending = DB::table('email_changes')->where('USR_ID', $id);
                $change = $pending->lockForUpdate()->first();
                $context = $this->context($request, $user);
                if ($user->USR_STATUS !== 'ACTIVE' || ! $change
                    || ! hash_equals($change->context, $context) || $change->expires_at <= now()->timestamp) {
                    return [null, null, 'Request a new verification code.'];
                }
                if ($change->attempts >= 5) {
                    return [null, null, 'Too many incorrect attempts. Request a new code.'];
                }
                if (! hash_equals($change->code_hash, $this->digest($context, $change->email, $data['email_code']))) {
                    $pending->increment('attempts');
                    return [null, null, 'The verification code is incorrect.'];
                }

                $oldEmail = $user->USR_EMAIL;
                $user->update(['USR_EMAIL' => $change->email]);
                $pending->delete();
                if ($user->USR_ROLE === 'GENERAL_USER') {
                    PasswordResetCode::whereKey($id)->delete();
                }
                return [$user, $oldEmail, null];
            }, 3);
        } catch (UniqueConstraintViolationException) {
            $error = 'That email address is no longer available. Request a code for a different address.';
        }

        if ($error !== null) {
            throw ValidationException::withMessages(['email_code' => $error]);
        }

        defer(function () use ($user, $oldEmail) {
            try {
                $this->deliver($user, $oldEmail, new EmailChangeMail);
            } catch (\Exception $exception) {
                Log::warning('Email change notice delivery failed.', ['exception_type' => $exception::class]);
            }
        });

        if ($request->routeIs('profile.email.confirm')) {
            $request->session()->put('admin_mfa.verified', $mfa->fingerprint($user));
            $request->session()->forget(['admin_password', 'pending_profile_email']);
            return redirect()->route('profile.edit')->with('status', 'email-changed');
        }

        return response()->json(['user' => $user]);
    }

    private function account(Request $request): User
    {
        $user = $request->user();
        $role = $request->routeIs('profile.email.*') ? 'ADMIN' : 'GENERAL_USER';
        abort_unless($user->USR_ROLE === $role && $user->USR_STATUS === 'ACTIVE', 403);

        return $user;
    }

    private function context(Request $request, User $user): string
    {
        $session = $request->routeIs('profile.email.*')
            ? 'web:'.$request->session()->getId()
            : 'api:'.$request->user()->currentAccessToken()?->id;

        return hash_hmac('sha256', serialize([
            $session, $user->getKey(), $user->USR_EMAIL, $user->getAuthPassword(),
        ]), config('app.key'));
    }

    private function digest(string $context, string $email, string $code): string
    {
        return hash_hmac('sha256', serialize([$context, $email, $code]), config('app.key'));
    }

    private function deliver(User $user, string $address, EmailChangeMail $message): void
    {
        if ($user->USR_ROLE === 'ADMIN') {
            $recipient = clone $user;
            $recipient->USR_EMAIL = $address;
            app(AdminMfa::class)->deliverCode($recipient, $message);
            return;
        }

        $mailer = config('mail.default');
        if (in_array(config("mail.mailers.{$mailer}.transport"), [null, 'log', 'array'], true)) {
            throw new \RuntimeException('Email changes require a live mail transport.');
        }

        Notification::route('mail', $address)->notify($message);
    }
}
