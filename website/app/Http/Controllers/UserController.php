<?php

namespace App\Http\Controllers;

use App\Rules\PersonName;

use App\Models\User;
use App\Services\ModerationService;
use App\Services\NotificationService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
use Illuminate\Validation\Rules\Password;

class UserController extends Controller
{
    public function index(Request $request)
    {
        $search = trim((string) $request->input('search', ''));
        $role = (string) $request->input('role', '');
        $status = (string) $request->input('status', '');
        $membership = (string) $request->input('membership', '');
        $membershipNow = now();

        $users = User::query()
            ->when($search !== '', function ($query) use ($search) {
                $like = '%'.$search.'%';

                $query->where(function ($q) use ($like) {
                    $q->where('USR_NAME', 'like', $like)
                      ->orWhere('USR_EMAIL', 'like', $like)
                      ->orWhere('USR_MOBILE_NUMBER', 'like', $like)
                      ->orWhere('USR_ID', 'like', $like);
                });
            })
            // USR_ROLE only knows ADMIN and GENERAL_USER. "Farmer" is the
            // USR_IS_SELLER flag, so filtering on the enum alone could never
            // surface sellers, and "General User" quietly included them.
            ->when($role === 'ADMIN' || $role === 'GENERAL_USER', function ($query) use ($role) {
                $query->where('USR_ROLE', $role);
            })
            ->when($role === 'FARMER', function ($query) {
                $query->where('USR_IS_SELLER', 1);
            })
            ->when($role === 'BUYER', function ($query) {
                $query->where('USR_IS_SELLER', 0)
                      ->where('USR_ROLE', 'GENERAL_USER');
            })
            ->when($status !== '', function ($query) use ($status) {
                $query->where('USR_STATUS', $status);
            })
            ->when($membership === 'premium', function ($query) use ($membershipNow) {
                $query->where('USR_PREMIUM_EXPIRES_AT', '>', $membershipNow);
            })
            ->when($membership === 'standard', function ($query) use ($membershipNow) {
                $query->where(function ($q) use ($membershipNow) {
                    $q->whereNull('USR_PREMIUM_EXPIRES_AT')
                      ->orWhere('USR_PREMIUM_EXPIRES_AT', '<=', $membershipNow);
                });
            })
            ->orderBy('USR_CREATED_AT', 'desc')
            ->paginate(10)
            ->withQueryString();

        // Counts are over the whole table, not the current page. The old card
        // called $users->where(...)->count(), which only sees the ten rows on
        // screen — so "Active users" capped out at 10 and was wrong on page 2.
        $counts = [
            'total' => User::count(),
            'active' => User::where('USR_STATUS', 'ACTIVE')->count(),
            'farmers' => User::where('USR_IS_SELLER', 1)->count(),
            'deactivated' => User::where('USR_STATUS', 'DEACTIVATED')->count(),
        ];

        return view('users', compact('users', 'counts'));
    }

    public function show($id)
    {
        $user = User::with(['buyer.farmer.farms' => fn ($query) => $query->orderByDesc('FRM_CREATED_AT')])
            ->where('USR_ID', $id)
            ->firstOrFail();

        $farmer = $user->buyer?->farmer;

        return view('users.show', compact('user', 'farmer'));
    }

    public function farm(string $id, string $farmId)
    {
        $farmOwner = User::findOrFail($id);
        $farm = \App\Models\Farm::with(['farmer.buyer.user', 'photos'])
            ->whereKey($farmId)
            ->whereHas('farmer.buyer', fn ($buyer) => $buyer->where('USR_ID', $farmOwner->USR_ID))
            ->firstOrFail();

        return view('seller-requests.show', compact('farm', 'farmOwner'));
    }

    public function create()
    {
        return view('users.create');
    }

    public function store(Request $request)
    {
        PersonName::normalize($request, 'USR_NAME');
        $validated = $request->validate([
            'USR_NAME' => ['bail', 'required', 'string', 'max:'.PersonName::MAX_LENGTH, new PersonName],
            'USR_EMAIL' => ['required', 'email', 'max:255', 'unique:user,USR_EMAIL'],
            'USR_PASSWORD' => ['required', 'confirmed', Password::defaults()],
            'USR_MOBILE_NUMBER' => ['required', 'string', 'max:20'],
        ]);

        do {
            $id = strtoupper(Str::random(6));
        } while (User::where('USR_ID', $id)->exists());

        $number = \App\Support\ContactNumbers::normalize($validated['USR_MOBILE_NUMBER']);
        $create = fn () => User::create([
            'USR_ID' => $id,
            'USR_NAME' => $validated['USR_NAME'],
            'USR_EMAIL' => $validated['USR_EMAIL'],
            'USR_PASSWORD' => Hash::make($validated['USR_PASSWORD']),
            'USR_MOBILE_NUMBER' => $number ?? $validated['USR_MOBILE_NUMBER'],
            'USR_ROLE' => 'GENERAL_USER',
            'USR_IS_SELLER' => 0,
            'USR_STATUS' => 'ACTIVE',
            'USR_CREATED_AT' => now(),
        ]);
        if ($number === null) {
            $create();
        } else {
            \App\Support\ContactNumbers::claim($number, function () use ($number, $create) {
                $this->ensureContactAvailable($number);
                $create();
            });
        }

        return redirect()->route('users')->with('success', 'User created successfully.');
    }

    public function edit($id)
    {
        $user = User::where('USR_ID', $id)->firstOrFail();

        return view('users.edit', compact('user'));
    }

    public function update(Request $request, $id)
    {
        $user = User::where('USR_ID', $id)->firstOrFail();

        // Read before the update. Without this the "did the status actually
        // change" test below is impossible, because $user->update() has already
        // overwritten the old value by the time anything looks at it — and a
        // form that re-saves an unchanged user would then "suspend" them every
        // single time an admin fixed a typo in their email.
        $previousStatus = $user->USR_STATUS;

        PersonName::normalize($request, 'USR_NAME');
        $validated = $request->validate([
            'USR_NAME' => ['bail', 'required', 'string', 'max:'.PersonName::MAX_LENGTH, new PersonName],
            'USR_EMAIL' => [
                'required', 'email', 'max:255',
                Rule::unique('user', 'USR_EMAIL')->ignore($user->USR_ID, 'USR_ID'),
            ],
            'USR_MOBILE_NUMBER' => ['required', 'string', 'max:20'],
            'USR_ROLE' => ['prohibited'],
            'USR_STATUS' => ['required', 'in:ACTIVE,PENDING_VERIFICATION,DEACTIVATED'],
            // A deactivation from this panel is a takedown: the owner gets a
            // reason they can read at the refused login and a re-evaluation they
            // can request, exactly like one that arrives through the reports
            // queue. Required only when the save is actually deactivating, so
            // fixing a typo in a name never demands a reason.
            'USR_TAKEDOWN_REASON' => [
                Rule::excludeIf($previousStatus === 'DEACTIVATED' || $request->input('USR_STATUS') !== 'DEACTIVATED'),
                'required', 'string', 'max:500',
            ],
        ]);

        $newStatus = $validated['USR_STATUS'];
        $number = \App\Support\ContactNumbers::normalize($validated['USR_MOBILE_NUMBER']);
        $update = function () use ($id, $newStatus, $validated, $number) {
            $user = User::whereKey($id)->lockForUpdate()->firstOrFail();
            $previousStatus = $user->USR_STATUS;
            $mobile = $validated['USR_MOBILE_NUMBER'];
            if ($mobile !== $user->USR_MOBILE_NUMBER && $number !== null) {
                $this->ensureContactAvailable($number);
                $mobile = $number;
            }
            $updates = [
                'USR_NAME' => $validated['USR_NAME'],
                'USR_EMAIL' => $validated['USR_EMAIL'],
                'USR_MOBILE_NUMBER' => $mobile,
                'USR_STATUS' => $newStatus,
            ];

            if ($newStatus === 'DEACTIVATED' && $previousStatus !== 'DEACTIVATED') {
                if (! isset($validated['USR_TAKEDOWN_REASON'])) {
                    throw ValidationException::withMessages([
                        'USR_TAKEDOWN_REASON' => 'A suspension reason is required.',
                    ]);
                }
                $updates += [
                    'USR_TAKEDOWN_REASON' => $validated['USR_TAKEDOWN_REASON'],
                    'USR_TAKEDOWN_AT' => now(),
                    'USR_HIDDEN_BY_TAKEDOWN' => true,
                ];
            }

            if ($mobile !== $user->USR_MOBILE_NUMBER) {
                \App\Models\PasswordResetCode::whereKey($user->USR_ID)->delete();
            }
            $user->update($updates);

            if ($newStatus === 'DEACTIVATED' && $previousStatus !== 'DEACTIVATED') {
                $user->tokens()->delete();
            } elseif ($previousStatus === 'DEACTIVATED' && $newStatus === 'ACTIVE') {
                app(ModerationService::class)->restoreAccount($user);
            }

            return [$user, $previousStatus];
        };
        [$user, $previousStatus] = $number === null
            ? DB::transaction($update, 3)
            : \App\Support\ContactNumbers::claim($number, $update);

        $this->notifyStatusChange($user, $previousStatus, $newStatus);

        return redirect()->route('users')->with('success', 'User updated successfully.');
    }

    private function ensureContactAvailable(string $number): void
    {
        if (\App\Support\ContactNumbers::taken($number)) {
            throw ValidationException::withMessages(['USR_MOBILE_NUMBER' => 'This mobile number is already in use.']);
        }
    }

    public function destroy(Request $request, $id)
    {
        // Same rule as the edit form: the quick deactivate button collects a
        // reason in its confirm dialog and posts it as a hidden field, so a
        // one-click deactivation is still an appealable takedown.
        $validated = $request->validate([
            'USR_TAKEDOWN_REASON' => ['required', 'string', 'max:500'],
        ]);

        [$user, $previousStatus] = DB::transaction(function () use ($id, $validated) {
            $user = User::whereKey($id)->lockForUpdate()->firstOrFail();
            $previousStatus = $user->USR_STATUS;
            if ($previousStatus !== 'DEACTIVATED') {
                $user->update([
                    'USR_STATUS' => 'DEACTIVATED',
                    'USR_TAKEDOWN_REASON' => $validated['USR_TAKEDOWN_REASON'],
                    'USR_TAKEDOWN_AT' => now(),
                    'USR_HIDDEN_BY_TAKEDOWN' => true,
                ]);
                $user->tokens()->delete();
            }

            return [$user, $previousStatus];
        }, 3);

        $this->notifyStatusChange($user, $previousStatus, 'DEACTIVATED');

        return redirect()->route('users')->with('success', 'User deactivated successfully.');
    }

    /**
     * Tell a user their account status actually changed.
     *
     * Three rules, all of them about not sending something misleading:
     *
     *  - Only a real transition counts. Both admin actions here are forms or
     *    buttons that get clicked repeatedly, and a user must not be told they
     *    were suspended by a save that never suspended them.
     *  - Only DEACTIVATED and the way back out of it. A move to
     *    PENDING_VERIFICATION is a routine admin correction with nothing the
     *    user needs to act on.
     *  - Never an admin. An admin's access is managed by another admin out of
     *    band, and mailing them "Please contact your Association Secretary"
     *    would send an authority figure to the authority figures.
     *
     * The inbox row is written even though the tokens were just revoked: that
     * row is the durable record, and it is what the user reads when they next
     * sign in to find out what happened.
     */
    private function notifyStatusChange(User $user, string $previousStatus, string $newStatus): void
    {
        if ($previousStatus === $newStatus) {
            return;
        }

        if ($user->USR_ROLE === 'ADMIN') {
            return;
        }

        if ($newStatus === 'DEACTIVATED') {
            $type = 'ACCOUNT_SUSPENDED';
            $title = 'Your account was suspended';
            // When the deactivation carries a reason it is an appealable
            // takedown, so the message points at the re-evaluation instead of
            // sending the person to the Association first.
            $body = $user->USR_TAKEDOWN_REASON !== null
                ? 'Reason: '.$user->USR_TAKEDOWN_REASON.' Sign in within 72 hours of suspension to submit an appeal.'
                : 'Please contact your Association Secretary for help.';
        } elseif ($previousStatus === 'DEACTIVATED' && $newStatus === 'ACTIVE') {
            $type = 'ACCOUNT_REACTIVATED';
            $title = 'Your account is active again';
            $body = 'You can use FarmSpot normally again.';
        } else {
            return;
        }

        try {
            app(NotificationService::class)->notify($user->USR_ID, $type, $title, $body);
        } catch (\Throwable $e) {
            // The status change is already saved. A user who is genuinely
            // suspended but never told is a much smaller problem than an admin
            // action that fails because a notification table hiccupped.
            Log::warning('[notifications] account status notification failed', [
                'usr_id' => $user->USR_ID,
                'type' => $type,
                'message' => $e->getMessage(),
            ]);
        }
    }
}
