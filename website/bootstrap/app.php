<?php

use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        web: __DIR__.'/../routes/web.php',
        api: __DIR__.'/../routes/api.php',
        commands: __DIR__.'/../routes/console.php',
        health: '/up',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        $middleware->trustProxies(at: '*');

        $middleware->api(append: ['throttle:api', 'throttle:writes']);
        $middleware->web(append: ['throttle:website', 'throttle:writes']);

        $middleware->alias([
            'admin' => \App\Http\Middleware\EnsureUserIsAdmin::class,
            'admin.mfa' => \App\Http\Middleware\EnsureAdminMfa::class,
            'active' => \App\Http\Middleware\EnsureAccountIsActive::class,
        ]);
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        $exceptions->dontFlash(['code', 'email_code']);
        $exceptions->shouldRenderJsonWhen(fn ($request, $exception) =>
            $request->expectsJson() || $request->is('api/ai/estimate-harvest'));
        $exceptions->respond(function ($response, $exception, $request) {
            if (! $request->is('api/ai/estimate-harvest')) {
                return $response;
            }
            $status = $response->getStatusCode();
            $message = match ($status) {
                401 => 'Sign in to use farmer photo AI.',
                403 => 'Your account cannot access farmer photo AI.',
                413 => 'Choose a photo up to 5 MB.',
                429 => 'Too many requests. Please try again later.',
                default => 'Farmer photo AI is temporarily unavailable. Please try again later.',
            };
            $headers = $response->headers->all();
            unset($headers['content-type']);

            return response()->json(['success' => false, 'message' => $message, 'data' => null], $status, $headers);
        });
    })->create();
