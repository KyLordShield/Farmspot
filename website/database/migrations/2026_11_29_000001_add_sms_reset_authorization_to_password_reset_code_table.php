<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('password_reset_code', function (Blueprint $table) {
            $table->dateTime('RSTC_VERIFIED_AT')->nullable()->after('RSTC_CONSUMED_AT');
            // SHA-256 of the random post-verification bearer token. The clear
            // token exists only in the verify response, never in this table.
            $table->char('RSTC_AUTH_TOKEN_HASH', 64)->nullable()->after('RSTC_VERIFIED_AT');
            $table->dateTime('RSTC_AUTH_EXPIRES_AT')->nullable()->after('RSTC_AUTH_TOKEN_HASH');
            $table->dateTime('RSTC_SENT_AT')->nullable()->after('RSTC_AUTH_EXPIRES_AT');
        });
    }

    public function down(): void
    {
        Schema::table('password_reset_code', function (Blueprint $table) {
            $table->dropColumn(['RSTC_VERIFIED_AT', 'RSTC_AUTH_TOKEN_HASH', 'RSTC_AUTH_EXPIRES_AT', 'RSTC_SENT_AT']);
        });
    }
};
