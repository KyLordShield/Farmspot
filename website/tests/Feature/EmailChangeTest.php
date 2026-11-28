<?php

namespace Tests\Feature;

use App\Models\User;
use App\Notifications\EmailChangeMail;
use App\Services\AdminMfa;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Notifications\AnonymousNotifiable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Notification;
use Illuminate\Support\Facades\Schema;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class EmailChangeTest extends TestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        config([
            'app.key' => 'base64:'.base64_encode(random_bytes(32)),
            'mail.default' => 'smtp',
            'services.brevo.admin_mail_key' => null,
            'services.brevo.admin_mail_from' => null,
        ]);
        Schema::create('user', function (Blueprint $table) {
            $table->string('USR_ID')->primary();
            $table->string('USR_EMAIL')->unique();
            $table->string('USR_PASSWORD');
            $table->string('USR_ROLE');
            $table->string('USR_STATUS');
        });
        Schema::create('password_reset_code', function (Blueprint $table) {
            $table->string('USR_ID')->primary();
        });
        (require database_path('migrations/2026_11_29_000001_create_email_changes_table.php'))->up();
        Notification::fake();
    }

    public function test_app_changes_email_only_after_verification_and_invalidates_old_reset_code(): void
    {
        $user = $this->account('GENERAL_USER');
        DB::table('password_reset_code')->insert(['USR_ID' => $user->getKey()]);
        Sanctum::actingAs($user);
        $payload = ['new_email' => 'new@example.test', 'current_password' => 'wrong'];
        $this->postJson('/api/user/email/code', $payload)->assertJsonValidationErrors('current_password');
        Notification::assertNothingSent();

        $payload['current_password'] = 'current-password';
        $this->postJson('/api/user/email/code', $payload)->assertOk();
        $message = Notification::sent(new AnonymousNotifiable, EmailChangeMail::class)->sole();
        Notification::assertSentOnDemand(EmailChangeMail::class, fn ($mail, $channels, $recipient) =>
            $recipient->routes['mail'] === $payload['new_email']);
        $this->assertSame('old@example.test', $user->fresh()->USR_EMAIL);

        $code = $this->code($message, $user);
        $this->postJson('/api/user/email/confirm', ['email_code' => $code === '000000' ? '000001' : '000000'])
            ->assertJsonValidationErrors('email_code');
        $this->postJson('/api/user/email/confirm', ['email_code' => $code])
            ->assertOk()->assertJsonPath('user.USR_EMAIL', $payload['new_email']);
        $this->assertDatabaseMissing('password_reset_code', ['USR_ID' => $user->getKey()]);
        $this->postJson('/api/user/email/confirm', ['email_code' => $code])->assertJsonValidationErrors('email_code');
        Notification::assertSentOnDemand(EmailChangeMail::class, fn ($mail, $channels, $recipient) =>
            $recipient->routes['mail'] === 'old@example.test');
    }

    public function test_verified_admin_can_change_email_and_keep_current_session(): void
    {
        $user = $this->account('ADMIN');
        $mfa = app(AdminMfa::class);
        $this->actingAs($user)->withSession([
            'admin_mfa.verified' => $mfa->fingerprint($user),
            'admin_mfa.started' => now()->timestamp,
            'admin_mfa.last_seen' => now()->timestamp,
        ]);
        $this->post('/profile/email/code', [
            'new_email' => 'new@example.test', 'current_password' => 'current-password',
        ])->assertRedirect('/profile')->assertSessionHasNoErrors();

        $message = Notification::sent($user, EmailChangeMail::class)->sole();
        $this->withCookie(config('session.cookie'), session()->getId())
            ->post('/profile/email/confirm', ['email_code' => $this->code($message, $user)])
            ->assertRedirect('/profile')->assertSessionHas('status', 'email-changed');
        $this->assertSame('new@example.test', $user->fresh()->USR_EMAIL);
        $this->assertSame($mfa->fingerprint($user->fresh()), session('admin_mfa.verified'));
    }

    private function account(string $role): User
    {
        return User::create([
            'USR_ID' => 'TEST01',
            'USR_EMAIL' => 'old@example.test',
            'USR_PASSWORD' => Hash::make('current-password'),
            'USR_ROLE' => $role,
            'USR_STATUS' => 'ACTIVE',
        ]);
    }

    private function code(EmailChangeMail $mail, User $user): string
    {
        preg_match('/\b[0-9]{6}\b/', $mail->toMail($user)->introLines[0], $match);

        return $match[0];
    }
}
