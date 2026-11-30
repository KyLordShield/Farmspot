<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

class RecordLastSeen
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();
        $now = now();
        $cutoff = $now->copy()->subMinute();

        if ($user && ($user->last_seen_at === null || $user->last_seen_at->lte($cutoff))) {
            $user->newQuery()
                ->whereKey($user->getKey())
                ->where(fn ($query) => $query->whereNull('last_seen_at')
                    ->orWhere('last_seen_at', '<=', $cutoff))
                ->update(['last_seen_at' => $now]);
        }

        return $next($request);
    }
}
