<?php

namespace Tests\Feature;

use App\Models\User;
use App\Services\TextBeeSms;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Schema;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ContactNumbersTest extends TestCase
{
    private string $code;

    protected function setUp(): void
    {
        parent::setUp();
        config(['database.default' => 'sqlite', 'database.connections.sqlite.database' => ':memory:', 'cache.default' => 'array']);
        DB::purge('sqlite');
        Schema::create('user', function (Blueprint $table) {
            $table->string('USR_ID')->primary();
            foreach (['USR_NAME', 'USR_EMAIL', 'USR_PASSWORD', 'USR_MOBILE_NUMBER', 'USR_ROLE', 'USR_STATUS'] as $column) {
                $table->string($column);
            }
            $table->string('USR_ADDRESS')->nullable();
            $table->boolean('USR_IS_SELLER')->default(false);
            $table->timestamp('USR_CREATED_AT')->nullable();
            $table->unique('USR_MOBILE_NUMBER');
        });
        Schema::create('password_reset_code', fn (Blueprint $table) => $table->string('USR_ID')->primary());
        (require database_path('migrations/2026_11_30_000003_create_user_contact_tables.php'))->up();
        foreach (['FIRST1' => '09171234567', 'OTHER1' => '09171234568'] as $id => $number) {
            DB::table('user')->insert([
                'USR_ID' => $id, 'USR_NAME' => 'Contact Tester', 'USR_EMAIL' => "{$id}@example.test",
                'USR_MOBILE_NUMBER' => $number, 'USR_PASSWORD' => Hash::make('SamplePass123'),
                'USR_ROLE' => 'GENERAL_USER', 'USR_STATUS' => 'ACTIVE',
            ]);
        }
        $this->mock(TextBeeSms::class, function ($mock) {
            $mock->shouldReceive('send')->andReturnUsing(function (string $number, string $message) {
                $this->assertSame('+639171234569', $number);
                preg_match('/[0-9]{6}/', $message, $matches);
                $this->code = $matches[0];
            });
        });
        Sanctum::actingAs(User::findOrFail('FIRST1'));
    }

    public function test_verified_backup_is_unique_and_only_its_owner_can_remove_it(): void
    {
        $base = '/api/user/contact-numbers';
        $payload = ['mobile_number' => '+639171234569', 'primary_change' => false];
        $this->getJson($base)->assertOk()->assertJsonPath('primary', '09171234567')->assertJsonCount(0, 'backups');
        $this->postJson("$base/verify", $payload + ['code' => '000000'])->assertUnprocessable();
        $this->postJson("$base/otp", $payload)->assertOk()->assertJsonMissingPath('code');
        $this->postJson("$base/otp", $payload)->assertTooManyRequests();
        $this->getJson($base)->assertJsonCount(0, 'backups');
        $wrong = $this->code === '000000' ? '000001' : '000000';
        $this->postJson("$base/verify", $payload + ['code' => $wrong])->assertUnprocessable();
        $this->postJson("$base/verify", $payload + ['code' => $this->code])->assertOk();
        $this->postJson("$base/verify", $payload + ['code' => $this->code])->assertUnprocessable();
        $id = $this->getJson($base)->assertJsonPath('backups.0.mobile_number', '09171234569')->json('backups.0.id');
        Sanctum::actingAs(User::findOrFail('OTHER1'));
        $this->postJson("$base/otp", $payload)->assertUnprocessable();
        $this->deleteJson("$base/$id")->assertNotFound();
        Sanctum::actingAs(User::findOrFail('FIRST1'));
        $this->deleteJson("$base/$id")->assertNoContent();
        $this->getJson($base)->assertJsonPath('primary', '09171234567')->assertJsonCount(0, 'backups');
    }

    public function test_primary_change_needs_password_and_invalidates_password_reset_state(): void
    {
        $base = '/api/user/contact-numbers';
        $payload = ['mobile_number' => '639171234569', 'primary_change' => true];
        DB::table('password_reset_code')->insert(['USR_ID' => 'FIRST1']);
        $this->patchJson('/api/user', ['mobile_number' => '09171234569'])->assertUnprocessable();
        $this->postJson("$base/otp", $payload)->assertOk();
        $payload['code'] = $this->code;
        $this->postJson("$base/verify", $payload + ['current_password' => 'wrong'])->assertUnprocessable();
        $this->postJson("$base/verify", $payload + ['current_password' => 'SamplePass123'])->assertOk();
        $this->assertDatabaseHas('user', ['USR_ID' => 'FIRST1', 'USR_MOBILE_NUMBER' => '09171234569']);
        $this->assertDatabaseMissing('password_reset_code', ['USR_ID' => 'FIRST1']);
    }

    public function test_registration_still_verifies_and_creates_an_account(): void
    {
        (require database_path('migrations/2026_11_30_000002_create_pending_registration_table.php'))->up();
        (require database_path('migrations/2026_08_30_140207_create_personal_access_tokens_table.php'))->up();
        $details = [
            'USR_NAME' => 'New Tester', 'USR_EMAIL' => 'new@example.test',
            'USR_MOBILE_NUMBER' => '09171234569',
        ];
        $session = $this->postJson('/api/registration/otp', $details)->assertOk()->json('registration_session');
        $token = $this->postJson('/api/registration/otp/verify', [
            'registration_session' => $session, 'code' => $this->code,
        ])->assertOk()->json('registration_token');
        $this->postJson('/api/register', $details + [
            'registration_token' => $token, 'USR_PASSWORD' => 'SamplePass123',
            'USR_PASSWORD_confirmation' => 'SamplePass123',
        ])->assertCreated()->assertJsonStructure(['token']);
        $this->assertDatabaseHas('user', ['USR_MOBILE_NUMBER' => '09171234569']);
    }

    public function test_expiry_lockout_and_resend_are_enforced(): void
    {
        $base = '/api/user/contact-numbers';
        $payload = ['mobile_number' => '09171234569', 'primary_change' => false];
        $this->postJson("$base/otp", $payload)->assertOk();
        $wrong = $this->code === '000000' ? '000001' : '000000';
        for ($attempt = 0; $attempt < 5; $attempt++) {
            $this->postJson("$base/verify", $payload + ['code' => $wrong])->assertUnprocessable();
        }
        $this->postJson("$base/verify", $payload + ['code' => $this->code])
            ->assertUnprocessable()->assertJsonPath('message', 'Too many attempts. Request a new code.');
        $this->travel(61)->seconds();
        $this->postJson("$base/otp", $payload)->assertOk();
        $this->assertDatabaseHas('user_contact_challenges', ['USR_ID' => 'FIRST1', 'attempts' => 0]);
        $this->travel(5)->minutes();
        $this->postJson("$base/verify", $payload + ['code' => $this->code])
            ->assertUnprocessable()->assertJsonPath('message', 'Request a fresh verification code.');
    }

    public function test_only_the_owner_can_swap_a_verified_backup_into_primary(): void
    {
        $id = DB::table('user_backup_contacts')->insertGetId([
            'USR_ID' => 'FIRST1', 'mobile_number' => '09171234569', 'verified_at' => now(),
        ]);
        DB::table('password_reset_code')->insert(['USR_ID' => 'FIRST1']);
        $base = '/api/user/contact-numbers';
        Sanctum::actingAs(User::findOrFail('OTHER1'));
        $this->postJson("$base/$id/primary", ['current_password' => 'SamplePass123'])->assertNotFound();
        Sanctum::actingAs(User::findOrFail('FIRST1'));
        $this->postJson("$base/$id/primary", ['current_password' => 'wrong'])->assertUnprocessable();
        $this->postJson("$base/$id/primary", ['current_password' => 'SamplePass123'])->assertOk();
        $this->assertDatabaseHas('user', ['USR_ID' => 'FIRST1', 'USR_MOBILE_NUMBER' => '09171234569']);
        Sanctum::actingAs(User::findOrFail('FIRST1'));
        $this->getJson($base)->assertOk()->assertJsonPath('primary', '09171234569')
            ->assertJsonPath('backups.0.mobile_number', '09171234567')->assertJsonCount(1, 'backups');
        $this->assertDatabaseMissing('password_reset_code', ['USR_ID' => 'FIRST1']);
    }
}
