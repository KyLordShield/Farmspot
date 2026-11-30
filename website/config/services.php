<?php

return [
    'gemini' => [
        'key' => env('GEMINI_API_KEY'),
        'model' => env('GEMINI_MODEL', 'gemini-3.5-flash-lite'),
    ],

    'image_detect' => [
        'url' => env('HF_SPACE_URL'),
        'token' => env('HF_TOKEN'),
    ],

    /*
    |--------------------------------------------------------------------------
    | Third Party Services
    |--------------------------------------------------------------------------
    |
    | This file is for storing the credentials for third party services such
    | as Mailgun, Postmark, AWS and more. This file provides the de facto
    | location for this type of information, allowing packages to have
    | a conventional file to locate the various service credentials.
    |
    */

    'postmark' => [
        'key' => env('POSTMARK_API_KEY'),
    ],

    'resend' => [
        'key' => env('RESEND_API_KEY'),
    ],

    'brevo' => [
        'admin_mail_key' => env('BREVO_ADMIN_MAIL_API_KEY'),
        'admin_mail_from' => env('BREVO_ADMIN_MAIL_FROM'),
    ],

    'ses' => [
        'key' => env('AWS_ACCESS_KEY_ID'),
        'secret' => env('AWS_SECRET_ACCESS_KEY'),
        'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
    ],

    'slack' => [
        'notifications' => [
            'bot_user_oauth_token' => env('SLACK_BOT_USER_OAUTH_TOKEN'),
            'channel' => env('SLACK_BOT_USER_DEFAULT_CHANNEL'),
        ],
    ],

    /*
    |--------------------------------------------------------------------------
    | Groq (AI assistant)
    |--------------------------------------------------------------------------
    |
    | The assistant's provider credentials live here and nowhere else — the
    | Flutter app never sees the key, it only ever talks to /api/ai/chat.
    |
    | When the key is missing the assistant degrades to a friendly "unavailable"
    | message instead of erroring, so the rest of the app keeps working.
    |
    */

    'groq' => [
        'key' => env('GROQ_API_KEY'),
        'model' => env('GROQ_MODEL', 'openai/gpt-oss-120b'),
        'base_url' => env('GROQ_BASE_URL', 'https://api.groq.com/openai/v1'),
    ],

    /*
    |--------------------------------------------------------------------------
    | OneSignal (push notifications)
    |--------------------------------------------------------------------------
    |
    | Credentials for the push half of the notification system. Like the Groq
    | key above, these live on the server only — the Flutter app never sees
    | either one, it just registers its push token with OneSignal and reads
    | /api/notifications for the inbox.
    |
    | When either key is blank NotificationService skips the push and writes
    | only the inbox row, so the site keeps working before OneSignal is set up.
    |
    */

    'onesignal' => [
        'app_id' => env('ONESIGNAL_APP_ID'),
        'rest_api_key' => env('ONESIGNAL_REST_API_KEY'),
        'base_url' => env('ONESIGNAL_BASE_URL', 'https://api.onesignal.com'),
        // Android drawable names bundled with the app. The small icon is the
        // monochrome silhouette Android paints in the status bar; the large one
        // is the coloured mark shown beside the message. Both must match files
        // under mobile/farmspot_app/android/app/src/main/res/. Without them
        // OneSignal falls back to its app-level defaults, which are not the
        // FarmSpot mark.
        'small_icon' => env('ONESIGNAL_SMALL_ICON', 'ic_stat_onesignal_default'),
        'large_icon' => env('ONESIGNAL_LARGE_ICON', 'ic_onesignal_large_icon_default'),
    ],

];
