<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Models\PendingRegistration;
use App\Services\AccountAppealStatus;
use App\Rules\PersonName;
use App\Services\LegalPolicies;
use App\Support\MobileNumber;
use App\Support\ContactNumbers;
use App\Support\InputLimits;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Rules\Password;
use Illuminate\Validation\ValidationException;

class AuthController extends Controller
{
    /**
     * Register a new GENERAL_USER (buyer/farmer) account via the mobile app.
     */
    public function register(Request $request)
    {
        PersonName::normalize($request, 'USR_NAME');

        $validated = $request->validate([
            'USR_NAME' => ['bail', 'required', 'string', 'max:'.PersonName::MOBILE_MAX_LENGTH, new PersonName],
            'USR_EMAIL' => ['required', 'email', 'max:200', 'unique:user,USR_EMAIL'],
            'USR_PASSWORD' => ['required', 'confirmed', Password::min(8)->mixedCase()->numbers()],
            'USR_MOBILE_NUMBER' => ['bail', 'required', 'string', MobileNumber::PATTERN, 'unique:user,USR_MOBILE_NUMBER'],
            'registration_token' => ['required', 'string', 'size:64'],
            // Optional — the buyer can skip it, and existing test flows don't send it.
            'address' => ['nullable', 'string', 'max:'.InputLimits::ADDRESS],
        ], MobileNumber::messages('USR_MOBILE_NUMBER'));

        $pending = PendingRegistration::where('PRG_AUTH_HASH', hash('sha256', $validated['registration_token']))->lockForUpdate()->first();
        if (! $pending || ! $pending->PRG_VERIFIED_AT || ! $pending->PRG_AUTH_EXPIRES_AT?->isFuture()
            || $pending->PRG_NAME !== $validated['USR_NAME'] || $pending->PRG_EMAIL !== $validated['USR_EMAIL']
            || $pending->PRG_MOBILE_NUMBER !== $validated['USR_MOBILE_NUMBER']) {
            return response()->json(['message' => 'Mobile verification is required before registration.'], 422);
        }

        $legal = app(LegalPolicies::class);
        $acceptLegal = $legal->validateRegistration($request);

        do {
            $id = strtoupper(Str::random(6));
        } while (User::where('USR_ID', $id)->exists());

        $user = ContactNumbers::claim($validated['USR_MOBILE_NUMBER'], function () use ($id, $validated, $legal, $acceptLegal, $pending) {
            if (ContactNumbers::taken($validated['USR_MOBILE_NUMBER'])) {
                throw ValidationException::withMessages(['USR_MOBILE_NUMBER' => MobileNumber::DUPLICATE]);
            }

            $user = User::create([
                'USR_ID' => $id,
                'USR_NAME' => $validated['USR_NAME'],
                'USR_EMAIL' => $validated['USR_EMAIL'],
                'USR_PASSWORD' => Hash::make($validated['USR_PASSWORD']),
                'USR_MOBILE_NUMBER' => $validated['USR_MOBILE_NUMBER'],
                'USR_ADDRESS' => $validated['address'] ?? null,
                'USR_ROLE' => 'GENERAL_USER',
                'USR_IS_SELLER' => 0,
                'USR_STATUS' => 'ACTIVE',
                'USR_CREATED_AT' => now(),
            ]);

            if ($acceptLegal) {
                $legal->record($user->USR_ID, ['terms', 'privacy']);
            }
            $pending->delete();

            return $user;
        });

        $token = $user->createToken('flutter-app')->plainTextToken;

        return response()->json([
            'message' => 'Registration successful.',
            'token' => $token,
            'user' => $user,
        ], 201);
    }

    /**
     * Log in an existing GENERAL_USER via the mobile app.
     * ADMIN accounts are blocked from the mobile API (opposite of the website's rule).
     */
    public function login(Request $request)
    {
        $request->validate([
            'email' => ['required', 'email'],
            'password' => ['required', 'string'],
        ]);

        $user = User::where('USR_EMAIL', $request->email)->first();

        if (! $user || ! Hash::check($request->password, $user->USR_PASSWORD)) {
            return response()->json([
                'message' => 'Invalid credentials.',
            ], 401);
        }

        if ($user->USR_ROLE !== 'GENERAL_USER') {
            return response()->json([
                'message' => 'This login is for buyers and farmers only.',
            ], 403);
        }

        if ($user->USR_STATUS !== 'ACTIVE') {
            $appeal = app(AccountAppealStatus::class);
            $state = $appeal->refusal($user);
            if ($state['code'] === 'ACCOUNT_TAKEN_DOWN') {
                $state['appeal_token'] = $appeal->issueTicket($user);
            }

            return response()->json($state, 403)->header('Cache-Control', 'no-store');
        }

        $token = $user->createToken('flutter-app')->plainTextToken;

        return response()->json([
            'message' => 'Login successful.',
            'token' => $token,
            'user' => $user,
        ]);
    }

    /**
     * Log out — revokes only the token used for this request,
     * not every device the user is logged in on.
     */
    public function logout(Request $request)
    {
        $request->user()->currentAccessToken()->delete();

        return response()->json([
            'message' => 'Logged out successfully.',
        ]);
    }
}
