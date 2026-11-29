<?php

namespace Tests\Feature;

use App\Http\Middleware\EnsureAdminMfa;
use App\Http\Middleware\RecordAdminChanges;
use App\Models\ReviewRequest;
use App\Models\User;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class AccountAppealWindowTest extends TestCase
{
    private User $account;

    protected function setUp(): void
    {
        parent::setUp();

        config(['app.key' => 'base64:'.base64_encode(random_bytes(32))]);

        Schema::create('user', function (Blueprint $table) {
            $table->string('USR_ID')->primary();
            $table->string('USR_EMAIL')->unique();
            $table->string('USR_PASSWORD');
            $table->string('USR_ROLE');
            $table->string('USR_STATUS');
            $table->string('USR_TAKEDOWN_REASON')->nullable();
            $table->dateTime('USR_TAKEDOWN_AT')->nullable();
            $table->boolean('USR_HIDDEN_BY_TAKEDOWN')->default(false);
        });
        Schema::create('review_request', function (Blueprint $table) {
            $table->string('RRQ_ID')->primary();
            $table->string('USR_ID');
            $table->string('RRQ_TARGET_TYPE');
            $table->string('RRQ_TARGET_ID');
            $table->string('RRQ_REASON')->nullable();
            $table->string('RRQ_STATUS');
            $table->string('RRQ_ADMIN_NOTE')->nullable();
            $table->string('RRQ_DECIDED_BY')->nullable();
            $table->dateTime('RRQ_CREATED_AT');
            $table->dateTime('RRQ_DECIDED_AT')->nullable();
        });
        Schema::create('personal_access_tokens', function (Blueprint $table) {
            $table->id();
            $table->string('tokenable_type');
            $table->string('tokenable_id');
            $table->string('name');
            $table->string('token', 64)->unique();
            $table->text('abilities')->nullable();
            $table->timestamp('last_used_at')->nullable();
            $table->timestamp('expires_at')->nullable();
            $table->timestamps();
        });

        $this->freezeSecond();
        $this->account = User::create([
            'USR_ID' => 'APPEAL',
            'USR_EMAIL' => 'buyer@example.test',
            'USR_PASSWORD' => Hash::make('correct-password'),
            'USR_ROLE' => 'GENERAL_USER',
            'USR_STATUS' => 'DEACTIVATED',
            'USR_TAKEDOWN_REASON' => 'Fake listings',
            'USR_TAKEDOWN_AT' => now(),
        ]);
    }

    public function test_appeal_closes_exactly_72_hours_after_suspension(): void
    {
        $deadline = now()->addHours(72)->toIso8601String();
        $this->travel(72 * 3600 - 1)->seconds();
        $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->assertJsonPath('code', 'ACCOUNT_TAKEN_DOWN')
            ->assertJsonPath('appeal_deadline', $deadline)
            ->assertJsonMissingPath('token');

        $this->travel(1)->seconds();
        $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_EXPIRED');
        $this->postJson('/api/appeals/account', $this->credentials())->assertForbidden()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_EXPIRED');
        $this->assertDatabaseCount('review_request', 0);
    }

    public function test_sign_in_ticket_can_submit_one_appeal_without_password_or_app_access(): void
    {
        $this->postJson('/api/login', ['email' => $this->account->USR_EMAIL, 'password' => 'wrong'])
            ->assertUnauthorized()->assertJsonMissingPath('appeal_token');
        $ticket = $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->assertJsonMissingPath('token')->json('appeal_token');
        $this->assertIsString($ticket);
        $this->withToken($ticket)->getJson('/api/user')->assertUnauthorized();

        $body = ['appeal_token' => $ticket, 'reason' => 'Please review the reports.'];
        $this->postJson('/api/appeals/account', $body)->assertCreated();
        $this->postJson('/api/appeals/account', $body)->assertUnprocessable()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_PENDING');
        $this->assertDatabaseCount('review_request', 1);
        $this->assertDatabaseCount('personal_access_tokens', 0);
    }

    public function test_appeal_ticket_expires_and_cannot_be_forged(): void
    {
        $ticket = $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->json('appeal_token');
        $body = ['appeal_token' => 'invalid-ticket', 'reason' => 'Please review.'];
        $this->postJson('/api/appeals/account', $body)->assertUnauthorized()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_REAUTH_REQUIRED');

        $this->travel(30)->minutes();
        $this->postJson('/api/appeals/account', [...$body, 'appeal_token' => $ticket])
            ->assertUnauthorized()->assertJsonPath('code', 'ACCOUNT_APPEAL_REAUTH_REQUIRED');
        $this->assertDatabaseCount('review_request', 0);
    }

    public function test_appeal_explanation_has_a_2000_character_limit(): void
    {
        $ticket = $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->json('appeal_token');

        $this->postJson('/api/appeals/account', [
            'appeal_token' => $ticket, 'reason' => str_repeat('x', 2001),
        ])->assertUnprocessable()->assertJsonValidationErrors('reason');
        $this->assertDatabaseCount('review_request', 0);

        $this->postJson('/api/appeals/account', [
            'appeal_token' => $ticket, 'reason' => str_repeat('x', 2000),
        ])->assertCreated();
    }

    public function test_timely_appeal_remains_pending_and_access_stays_blocked_after_deadline(): void
    {
        $this->travel(71)->hours();
        $this->postJson('/api/appeals/account', $this->credentials())->assertCreated();
        $this->travel(2)->hours();

        $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_PENDING')
            ->assertJsonMissingPath('token');
        $this->postJson('/api/appeals/account', $this->credentials())->assertUnprocessable()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_PENDING');

        $token = $this->account->createToken('surviving token')->plainTextToken;
        $this->withToken($token)->getJson('/api/user')->assertForbidden()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_PENDING');
        $this->assertDatabaseCount('personal_access_tokens', 0);
        $this->assertDatabaseCount('review_request', 1);
    }

    public function test_denial_locks_account_even_before_deadline(): void
    {
        $id = $this->postJson('/api/appeals/account', $this->credentials())
            ->assertCreated()->json('appeal_id');
        ReviewRequest::findOrFail($id)->update([
            'RRQ_STATUS' => ReviewRequest::STATUS_DENIED,
            'RRQ_DECIDED_AT' => now(),
        ]);

        $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_DENIED');
        $this->postJson('/api/appeals/account', $this->credentials())->assertUnprocessable()
            ->assertJsonPath('code', 'ACCOUNT_APPEAL_DENIED');
    }

    public function test_admin_can_approve_a_timely_appeal_after_the_window_closes(): void
    {
        Schema::create('buyer', function (Blueprint $table) {
            $table->string('BUY_ID')->primary();
            $table->string('USR_ID');
        });
        $this->createReportTable();

        $appeal = $this->postJson('/api/appeals/account', $this->credentials())
            ->assertCreated()->json('appeal_id');
        $this->travel(4)->days();
        $this->signInAdmin();
        $this->post("/appeals/{$appeal}/approve")->assertRedirect('/appeals');

        $this->assertSame('ACTIVE', $this->account->fresh()->USR_STATUS);
        $this->assertDatabaseHas('review_request', [
            'RRQ_ID' => $appeal, 'RRQ_STATUS' => ReviewRequest::STATUS_APPROVED,
        ]);
        $this->postJson('/api/login', $this->credentials())->assertOk()
            ->assertJsonStructure(['token']);
    }

    public function test_quick_suspension_revokes_tokens_and_repeating_it_keeps_the_deadline(): void
    {
        $this->account->update([
            'USR_STATUS' => 'ACTIVE', 'USR_TAKEDOWN_REASON' => null, 'USR_TAKEDOWN_AT' => null,
        ]);
        $this->account->createToken('phone');
        $this->signInAdmin();

        $url = '/users/'.$this->account->getKey();
        $body = ['USR_TAKEDOWN_REASON' => 'Fake listings'];
        $this->delete($url, $body)->assertRedirect('/users');
        $firstSuspension = $this->account->fresh()->USR_TAKEDOWN_AT;
        $this->assertNotNull($firstSuspension);
        $this->assertDatabaseCount('personal_access_tokens', 0);

        $this->travel(12)->hours();
        $this->delete($url, $body)->assertRedirect('/users');
        $this->assertSame($firstSuspension, $this->account->fresh()->USR_TAKEDOWN_AT);
    }

    public function test_report_deactivation_starts_the_same_window_and_revokes_tokens(): void
    {
        $this->createReportTable();
        Schema::create('buyer', function (Blueprint $table) {
            $table->string('USR_ID');
        });
        Schema::create('farmer', function (Blueprint $table) {
            $table->string('FMR_ID')->primary();
        });
        Schema::create('report_action', function (Blueprint $table) {
            $table->string('RAC_ID')->primary();
            foreach (['RPT_ID', 'RAC_ACTION', 'RAC_SUBJECT_TYPE', 'RAC_SUBJECT_ID', 'RAC_PREV', 'RAC_NOTE', 'RAC_BY', 'RAC_APPLIED_AT', 'RAC_REVERTED_AT'] as $column) {
                $table->text($column)->nullable();
            }
        });
        $this->account->update([
            'USR_STATUS' => 'ACTIVE', 'USR_TAKEDOWN_REASON' => null, 'USR_TAKEDOWN_AT' => null,
        ]);
        $this->account->createToken('phone');
        $this->signInAdmin();
        DB::table('report')->insert([
            'RPT_ID' => 'REPORT',
            'USR_ID' => 'ADMIN1',
            'RPT_TARGET_TYPE' => 'USER',
            'RPT_TARGET_ID' => $this->account->getKey(),
            'RPT_STATUS' => 'New',
        ]);

        $this->post('/reports/REPORT/action/ACCOUNT_DEACTIVATED', ['note' => 'Fake listings'])
            ->assertRedirect('/reports/REPORT')->assertSessionHas('success');
        $this->assertDatabaseCount('personal_access_tokens', 0);
        $this->postJson('/api/login', $this->credentials())->assertForbidden()
            ->assertJsonPath('code', 'ACCOUNT_TAKEN_DOWN')
            ->assertJsonPath('appeal_deadline', now()->addHours(72)->toIso8601String());
    }

    private function createReportTable(): void
    {
        Schema::create('report', function (Blueprint $table) {
            $table->string('RPT_ID')->primary();
            foreach (['USR_ID', 'RPT_TARGET_TYPE', 'RPT_TARGET_ID', 'RPT_STATUS'] as $column) {
                $table->string($column);
            }
            $table->string('LST_ID')->nullable();
            foreach (['RPT_CREATED_AT', 'RPT_UPDATED_AT', 'RPT_FLAGGED_AT'] as $column) {
                $table->dateTime($column)->nullable();
            }
        });
    }

    private function signInAdmin(): void
    {
        $this->withoutMiddleware([EnsureAdminMfa::class, RecordAdminChanges::class]);
        $this->actingAs(User::create([
            'USR_ID' => 'ADMIN1',
            'USR_EMAIL' => 'admin@example.test',
            'USR_PASSWORD' => Hash::make('admin-password'),
            'USR_ROLE' => 'ADMIN',
            'USR_STATUS' => 'ACTIVE',
        ]), 'web');
    }

    private function credentials(): array
    {
        return ['email' => $this->account->USR_EMAIL, 'password' => 'correct-password'];
    }
}
