<?php

namespace Tests\Feature;

use App\Models\PasswordResetCode;
use App\Models\User;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class AppPasswordResetCodeTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        // Isolated in-memory fixtures: never migrate or modify the local/live DB.
        config(['database.default' => 'sqlite', 'database.connections.sqlite.database' => ':memory:']);
        DB::purge('sqlite');
        Schema::create('user', function (Blueprint $t) {
            $t->string('USR_ID')->primary();
            foreach (['USR_NAME', 'USR_EMAIL', 'USR_PASSWORD', 'USR_MOBILE_NUMBER', 'USR_ROLE', 'USR_STATUS'] as $column) $t->string($column);
        });
        Schema::create('password_reset_code', function (Blueprint $t) {
            $t->string('USR_ID')->primary();
            $t->string('RSTC_CODE_HASH');
            $t->dateTime('RSTC_EXPIRES_AT');
            $t->integer('RSTC_ATTEMPTS')->default(0);
            $t->dateTime('RSTC_CONSUMED_AT')->nullable();
            $t->dateTime('RSTC_VERIFIED_AT')->nullable();
            $t->string('RSTC_AUTH_TOKEN_HASH')->nullable();
            $t->dateTime('RSTC_AUTH_EXPIRES_AT')->nullable();
            $t->dateTime('RSTC_SENT_AT')->nullable();
            $t->dateTime('RSTC_CREATED_AT');
        });
        Schema::create('personal_access_tokens', function (Blueprint $t) {
            $t->id(); $t->string('tokenable_type'); $t->string('tokenable_id');
        });
        DB::table('user')->insert([
            'USR_ID' => 'RESET1', 'USR_NAME' => 'Reset Tester', 'USR_EMAIL' => 'reset@example.test',
            'USR_PASSWORD' => Hash::make('OldPassword123!'), 'USR_MOBILE_NUMBER' => '09171234567', 'USR_ROLE' => 'GENERAL_USER', 'USR_STATUS' => 'ACTIVE',
        ]);
        putenv('TEXTBEE_API_KEY=test-textbee-key');
        putenv('TEXTBEE_DEVICE_ID');
    }

    public function test_request_stores_hashed_code_in_canonical_table_after_textbee_accepts_it(): void
    {
        // SQLite ignores table-name case, so explicitly enforce the Linux contract.
        $this->assertSame('password_reset_code', (new PasswordResetCode)->getTable());
        Http::fake(['https://api.textbee.dev/*' => Http::response(['data' => ['success' => true, 'smsBatchId' => 'batch-123']], 200)]);
        $this->postJson('/api/forgot-password', ['mobile_number' => '+639171234567'])->assertOk();
        $row = PasswordResetCode::findOrFail('RESET1');
        $this->assertNotEmpty($row->RSTC_CODE_HASH);
        $this->assertSame('usable', $row->usability());
        Http::assertSent(fn ($request) => $request->hasHeader('x-api-key', 'test-textbee-key')
            && $request['recipients'] === ['+639171234567']
            && ! array_key_exists('deviceId', $request->data()));
    }

    public function test_issued_code_resets_password_revokes_tokens_and_cannot_be_reused(): void
    {
        $code = null;
        Http::fake(function ($request) use (&$code) { $code = $request['message']; preg_match('/is ([0-9]{6})\./', $code, $matches); $code = $matches[1]; return Http::response(['data' => ['success' => true, 'smsBatchId' => 'batch-123']], 200); });
        $this->postJson('/api/forgot-password', ['mobile_number' => '09171234567'])->assertOk();
        DB::table('personal_access_tokens')->insert(['tokenable_type' => User::class, 'tokenable_id' => 'RESET1']);
        $verify = $this->postJson('/api/forgot-password/verify', ['mobile_number' => '09171234567', 'code' => $code])->assertOk();
        $payload = ['mobile_number' => '09171234567', 'reset_token' => $verify->json('reset_token'), 'password' => 'NewPassword123!', 'password_confirmation' => 'NewPassword123!'];
        $this->postJson('/api/reset-password', $payload)->assertOk();
        $this->assertTrue(Hash::check('NewPassword123!', User::findOrFail('RESET1')->USR_PASSWORD));
        $this->assertSame(0, DB::table('personal_access_tokens')->count());
        $this->postJson('/api/reset-password', $payload)->assertUnprocessable();
    }

    public function test_normalization_preserves_existing_codes_and_is_repeatable(): void
    {
        Http::fake(['https://api.textbee.dev/*' => Http::response(['data' => ['success' => true, 'smsBatchId' => 'batch-123']], 200)]);
        $this->postJson('/api/forgot-password', ['mobile_number' => '09171234567'])->assertOk();
        $before = PasswordResetCode::findOrFail('RESET1')->getAttributes();
        $migration = require database_path('migrations/2026_11_25_000001_normalize_password_reset_code_table_name.php');
        $migration->up();
        $migration->up();
        $migration->down();
        $this->assertSame($before, PasswordResetCode::findOrFail('RESET1')->getAttributes());
    }

    public function test_unknown_mobile_has_same_response_without_sending_sms(): void
    {
        Http::fake(['https://api.textbee.dev/*' => Http::response(['data' => ['success' => true, 'smsBatchId' => 'batch-123']], 200)]);
        $known = $this->postJson('/api/forgot-password', ['mobile_number' => '09171234567'])->assertOk();
        Http::fake();
        $unknown = $this->postJson('/api/forgot-password', ['mobile_number' => '09991234567'])->assertOk();
        $this->assertSame($known->json(), $unknown->json());
        Http::assertNothingSent();
    }
}
