<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Listing;
use App\Models\ReviewRequest;
use App\Models\User;
use App\Services\AccountAppealStatus;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;

/**
 * Appeal submission endpoints for mobile.
 *
 * A listing that was taken down (REMOVED + LST_TAKEDOWN_REASON) can be appealed
 * by its owner. An account that was deactivated with a takedown reason can be
 * appealed by its owner using email and password, because the app is denied
 * access at login.
 *
 * One pending appeal per target. A DENIED appeal stays denied until a new
 * takedown — compared against the target's takedown timestamp — so a repeat
 * attempt against the same takedown is refused. No appeal for farmer-deleted
 * listings (no takedown reason).
 */
class AppealController extends Controller
{
    /**
     * Appeal a listing that was taken down.
     *
     * POST /api/listings/{listing}/appeal
     */
    public function storeListing(Request $request, string $listingId)
    {
        $user = $request->user();

        $listing = Listing::where('LST_ID', $listingId)->first();

        if (! $listing) {
            return response()->json([
                'message' => 'Listing not found.',
            ], 404);
        }

        // Only the owner can appeal their own listing.
        $ownerId = $listing->farmer?->buyer?->user?->USR_ID;
        if (! $ownerId || $ownerId !== $user->USR_ID) {
            return response()->json([
                'message' => 'You do not have permission to appeal this listing.',
            ], 403);
        }

        // Only a takedown — not a farmer-deleted listing — is appealable.
        if (! $listing->isTakenDown()) {
            return response()->json([
                'message' => 'This listing is not appealable.',
            ], 403);
        }

        // One pending appeal per target.
        $latest = ReviewRequest::latestFor(ReviewRequest::TARGET_LISTING, $listing->LST_ID);
        if ($latest && $latest->isPending()) {
            return response()->json([
                'message' => 'There is already a pending appeal for this listing.',
            ], 422);
        }

        // A denial is final until a new takedown happens. Compare against the
        // takedown timestamp recorded on the listing.
        if ($latest && $latest->RRQ_STATUS === ReviewRequest::STATUS_DENIED && $listing->LST_TAKEDOWN_AT) {
            if ($latest->RRQ_DECIDED_AT && $latest->RRQ_DECIDED_AT >= $listing->LST_TAKEDOWN_AT) {
                return response()->json([
                    'message' => 'A previous appeal was denied for this takedown.',
                ], 422);
            }
        }

        $validated = $request->validate([
            'reason' => ['nullable', 'string', 'max:2000'],
        ]);

        $appeal = ReviewRequest::create([
            'RRQ_ID' => ReviewRequest::newId(),
            'USR_ID' => $user->USR_ID,
            'RRQ_TARGET_TYPE' => ReviewRequest::TARGET_LISTING,
            'RRQ_TARGET_ID' => $listing->LST_ID,
            'RRQ_REASON' => $validated['reason'] ?? null,
            'RRQ_STATUS' => ReviewRequest::STATUS_PENDING,
            'RRQ_CREATED_AT' => now(),
        ]);

        return response()->json([
            'message' => 'Appeal submitted. An admin will review it.',
            'appeal_id' => $appeal->RRQ_ID,
        ], 201);
    }

    /**
     * Appeal a suspended account using its appeal-only sign-in ticket.
     *
     * POST /api/appeals/account
     */
    public function storeAccount(Request $request, AccountAppealStatus $status)
    {
        $data = $request->validate([
            'appeal_token' => ['required_without:email', 'prohibits:email,password', 'string', 'max:1500'],
            'email' => ['required_without:appeal_token', 'email'],
            'password' => ['required_without:appeal_token', 'string'],
            'reason' => ['required_with:appeal_token', 'nullable', 'string', 'max:2000'],
        ]);

        $ticket = isset($data['appeal_token']) ? $status->readTicket($data['appeal_token']) : null;
        if (isset($data['appeal_token']) && $ticket === null) {
            return $this->invalidAppealTicket();
        }

        // Older mobile builds still authenticate the appeal with credentials.
        $user = $ticket === null
            ? User::where('USR_EMAIL', $data['email'])->first()
            : User::find($ticket['user']);

        if ($ticket === null && (! $user || ! Hash::check($data['password'], $user->USR_PASSWORD))) {
            return response()->json(['message' => 'Invalid credentials.'], 401);
        }

        return DB::transaction(function () use ($user, $data, $status, $ticket) {
            $account = $user ? User::whereKey($user->getKey())->lockForUpdate()->first() : null;
            $fingerprint = $ticket['fingerprint'] ?? ($user ? $status->fingerprint($user) : '');
            if (! $account || ! hash_equals($fingerprint, $status->fingerprint($account))
                || ($ticket !== null && $ticket['expires'] <= now()->timestamp)) {
                return $this->invalidAppealTicket();
            }
            if ($account->USR_ROLE !== 'GENERAL_USER' || ! $account->isTakenDown()) {
                return response()->json(['message' => 'This account is not appealable.'], 403);
            }

            $state = $status->refusal($account);
            if ($state['code'] !== 'ACCOUNT_TAKEN_DOWN') {
                return response()->json($state, $state['code'] === 'ACCOUNT_APPEAL_EXPIRED' ? 403 : 422);
            }

            $appeal = ReviewRequest::create([
                'RRQ_ID' => ReviewRequest::newId(),
                'USR_ID' => $account->USR_ID,
                'RRQ_TARGET_TYPE' => ReviewRequest::TARGET_USER,
                'RRQ_TARGET_ID' => $account->USR_ID,
                'RRQ_REASON' => $data['reason'] ?? null,
                'RRQ_STATUS' => ReviewRequest::STATUS_PENDING,
                'RRQ_CREATED_AT' => now(),
            ]);

            return response()->json([
                'message' => 'Appeal submitted. Your account stays suspended until the appeal is approved.',
                'appeal_id' => $appeal->RRQ_ID,
            ], 201);
        }, 3);
    }

    private function invalidAppealTicket()
    {
        return response()->json([
            'code' => 'ACCOUNT_APPEAL_REAUTH_REQUIRED',
            'message' => 'Sign in again to open a new appeal form.',
        ], 401);
    }
}
