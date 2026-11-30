<?php

namespace App\Services;

use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

class TextBeeSms
{
    public function send(string $recipient, string $message): void
    {
        $key = getenv('TEXTBEE_API_KEY');
        if (! filled($key)) throw new \RuntimeException('TextBee configuration is missing.');
        $payload = ['recipients' => [$recipient], 'message' => $message];
        $deviceId = getenv('TEXTBEE_DEVICE_ID');
        if (is_string($deviceId) && trim($deviceId) !== '') $payload['deviceId'] = trim($deviceId);
        $response = Http::acceptJson()->withHeaders(['x-api-key' => $key])->connectTimeout(5)->timeout(15)
            ->post('https://api.textbee.dev/api/v1/gateway/send-sms', $payload);
        if ($response->status() !== 200) {
            Log::warning('TextBee rejected SMS.', ['http_status' => $response->status(), 'message' => substr((string) ($response->json('message') ?? $response->json('error')), 0, 300)]);
            throw new \RuntimeException('TextBee rejected SMS.');
        }
    }
}
