<?php

namespace App\Http\Controllers;

use App\Http\Requests\ProfileUpdateRequest;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Redirect;
use Illuminate\View\View;

class ProfileController extends Controller
{
    /**
     * Display the user's profile form.
     */
    public function edit(Request $request, \App\Services\AdminPasswordReset $reset): View
    {
        return view('profile.edit', [
            'user' => $request->user(),
            'resetCodeSent' => $reset->active($request),
            'resetVerified' => $reset->authorized($request),
            'resetReference' => $request->session()->get('admin_password.reference'),
        ]);
    }

    /**
     * Update the user's profile information.
     */
    public function update(ProfileUpdateRequest $request): RedirectResponse
    {
        $user = $request->user();
        $phone = $request->validated('phone') ?? $user->USR_MOBILE_NUMBER;
        $update = fn () => $user->update(['USR_NAME' => $request->validated('name'), 'USR_MOBILE_NUMBER' => $phone]);
        if ($phone === $user->USR_MOBILE_NUMBER) {
            $update();
        } else {
            \App\Support\ContactNumbers::claim($phone, function () use ($phone, $update) {
                if (\App\Support\ContactNumbers::taken($phone)) {
                    throw \Illuminate\Validation\ValidationException::withMessages(['phone' => 'This mobile number is already in use.']);
                }
                $update();
            });
        }

        return Redirect::route('profile.edit')->with('status', 'profile-updated');
    }

    /**
     * Delete the user's account.
     */
    public function destroy(Request $request): RedirectResponse
    {
        $request->validateWithBag('userDeletion', [
            'password' => ['required', 'current_password'],
        ]);

        $user = $request->user();

        Auth::logout();

        $user->delete();

        $request->session()->invalidate();
        $request->session()->regenerateToken();

        return Redirect::to('/');
    }
}
