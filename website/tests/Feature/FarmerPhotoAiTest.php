<?php

namespace Tests\Feature;

use App\Models\Buyer;
use App\Models\Farmer;
use App\Models\User;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Http;
use Laravel\Sanctum\Sanctum;
use PHPUnit\Framework\Attributes\DataProvider;
use Tests\TestCase;

class FarmerPhotoAiTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        config([
            'services.gemini.key' => 'fake-server-key',
            'services.gemini.model' => 'gemini-3.5-flash-lite',
            'cache.default' => 'array',
        ]);
        $this->travelTo(now('Asia/Manila')->setDate(2026, 11, 30)->setTime(12, 0));
        Http::preventStrayRequests();
    }

    private function signIn(?int $sellerMode = 1): void
    {
        $user = new User(['USR_STATUS' => 'ACTIVE']);
        $user->USR_ID = 'USER01';
        $user->setRelation('buyer', null);
        if ($sellerMode !== null) {
            $buyer = new Buyer;
            $buyer->setRelation('farmer', new Farmer([
                'FMR_ID' => 'FARM01', 'FMR_SELLER_MODE_ACTIVE' => $sellerMode,
            ]));
            $user->setRelation('buyer', $buyer);
        }
        Sanctum::actingAs($user);
    }

    private function photo(string $name = 'crop.jpg'): UploadedFile
    {
        return UploadedFile::fake()->createWithContent($name, file_get_contents(base_path('../ml_service/test.jpg')));
    }

    private static function harvest(string $stage, ?int $days, string $crop): array
    {
        $ready = $days === 0;
        return [
            'crop_name' => $crop, 'growth_stage' => $stage, 'estimated_days_to_harvest' => $days,
            'predicted_harvest_date' => $days === null ? null : ($ready ? '2026-11-30' : '2026-12-20'),
            'harvest_window_start' => $days === null ? null : ($ready ? '2026-11-30' : '2026-12-17'),
            'harvest_window_end' => $days === null ? null : ($ready ? '2026-12-02' : '2026-12-23'),
            'harvest_readiness' => $days === null ? 'Unable to Determine' : ($ready ? 'Ready to Harvest' : 'Not Yet Ready'),
            'estimation_confidence' => 65, 'reasoning_summary' => 'Estimate from crop and appearance.',
            'recommendations' => ['Inspect the crop in person.'], 'estimation_limitations' => ['Variety unknown.'],
        ];
    }

    public static function analyses(): iterable
    {
        foreach (['cabbage', 'cucumber', 'lettuce', 'tomato', 'chayote', 'chili', 'beans', 'bok_choy'] as $crop) {
            yield $crop => [$crop, self::harvest('Vegetative', 20, $crop)];
        }
        yield 'ready' => ['cabbage', self::harvest('Ready to Harvest', 0, 'cabbage')];
        yield 'unclear' => ['lettuce', self::harvest('Unable to Determine', null, 'lettuce')];
    }

    #[DataProvider('analyses')]
    public function test_validates_structured_results(string $crop, array $result): void
    {
        $this->signIn();
        $this->fakeResult($result);
        $this->post('/api/ai/estimate-harvest', ['crop_name' => $crop, 'image' => $this->photo()])
            ->assertOk()->assertJsonPath('success', true)->assertJsonPath('data', $result)
            ->assertDontSee('fake-server-key');
        Http::assertSent(fn ($request) =>
            $request->hasHeader('x-goog-api-key', 'fake-server-key')
            && str_ends_with($request->url(), 'gemini-3.5-flash-lite:generateContent')
            && data_get($request->data(), 'contents.0.parts.1.inlineData.mimeType') === 'image/jpeg'
            && data_get($request->data(), 'generationConfig.responseMimeType') === 'application/json'
            && data_get($request->data(), 'generationConfig.responseJsonSchema.required') === array_keys($result));
    }

    public function test_requires_auth_and_active_seller(): void
    {
        $this->post('/api/ai/estimate-harvest')->assertUnauthorized()->assertJsonPath('success', false);
        $this->signIn(0);
        $this->post('/api/ai/estimate-harvest')->assertForbidden()->assertJsonPath('data', null);
    }

    public function test_rejects_invalid_uploads_and_unsupported_crop_before_provider_call(): void
    {
        $this->signIn();
        foreach ([
            UploadedFile::fake()->createWithContent('crop.jpg', 'not an image'),
            $this->photo('crop.png')->mimeType('image/jpeg'),
            $this->photo()->size(5121),
        ] as $photo) {
            $this->post('/api/ai/estimate-harvest', ['image' => $photo, 'crop_name' => 'cabbage'])->assertUnprocessable()->assertJsonPath('success', false);
        }
        $this->post('/api/ai/estimate-harvest', ['image' => $this->photo(), 'crop_name' => 'carrot'])
            ->assertUnprocessable()->assertJsonPath('success', false);
        Http::assertNothingSent();
    }

    public function test_standalone_gemini_crop_and_freshness_endpoints_were_removed(): void
    {
        $this->signIn();
        $this->postJson('/api/ai/analyze-crop')->assertNotFound();
        $this->postJson('/api/ai/assess-freshness')->assertNotFound();
        Http::assertNothingSent();
    }

    public function test_hides_provider_failure_details_and_limits_requests(): void
    {
        $this->signIn();
        Http::fake(['generativelanguage.googleapis.com/*' => Http::response('private provider information', 429)]);
        for ($i = 0; $i < 4; $i++) {
            $this->post('/api/ai/estimate-harvest', ['image' => $this->photo(), 'crop_name' => 'cabbage'])
                ->assertTooManyRequests()->assertJsonPath('data', null)->assertDontSee('private provider information');
        }
        $this->post('/api/ai/estimate-harvest', ['image' => $this->photo(), 'crop_name' => 'tomato'])
            ->assertTooManyRequests()->assertJsonPath('success', false);
        Http::assertSentCount(4);
    }

    public function test_bad_confidence_and_missing_key_are_safe_errors(): void
    {
        $this->signIn();
        $this->fakeResult(array_replace(self::harvest('Vegetative', 20, 'cabbage'), ['estimation_confidence' => 101]));
        $this->post('/api/ai/estimate-harvest', ['image' => $this->photo(), 'crop_name' => 'cabbage'])->assertStatus(502)->assertJsonPath('data', null);
        config(['services.gemini.key' => '']);
        $this->post('/api/ai/estimate-harvest', ['image' => $this->photo(), 'crop_name' => 'cabbage'])->assertStatus(503)->assertJsonPath('success', false);
        Http::assertSentCount(1);
    }

    public function test_malformed_results_refusals_and_unavailable_provider_are_safe_errors(): void
    {
        $this->signIn();
        Http::fake(['generativelanguage.googleapis.com/*' => Http::sequence()
            ->push(['candidates' => [['finishReason' => 'STOP', 'content' => [
                'parts' => [['text' => 'invalid json']],
            ]]]])
            ->push(['candidates' => [['finishReason' => 'SAFETY']]])
            ->push('private provider error', 503)]);
        foreach ([502, 422, 503] as $status) {
            $this->post('/api/ai/estimate-harvest', ['image' => $this->photo(), 'crop_name' => 'cabbage'])
                ->assertStatus($status)->assertJsonPath('success', false)
                ->assertJsonPath('data', null)->assertDontSee('private provider error');
        }
    }

    private function fakeResult(array $result): void
    {
        Http::fake(['generativelanguage.googleapis.com/*' => Http::response(['candidates' => [[
            'finishReason' => 'STOP', 'content' => ['parts' => [['text' => json_encode($result)]]],
        ]]])]);
    }
}
