<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        $collation = in_array(DB::getDriverName(), ['mysql', 'mariadb'], true)
            ? collect(Schema::getColumns('user'))->firstWhere('name', 'USR_ID')['collation']
            : null;

        if (! Schema::hasTable('user_backup_contacts')) {
            Schema::create('user_backup_contacts', function (Blueprint $table) use ($collation) {
                $table->id();
                $table->char('USR_ID', 6)->collation($collation);
                $table->string('mobile_number', 11)->unique();
                $table->dateTime('verified_at');
                $table->foreign('USR_ID')->references('USR_ID')->on('user')->cascadeOnDelete();
            });
        }

        Schema::create('user_contact_challenges', function (Blueprint $table) use ($collation) {
            $table->char('USR_ID', 6)->collation($collation)->primary();
            $table->string('mobile_number', 11);
            $table->boolean('primary_change');
            $table->string('code_hash', 255);
            $table->unsignedTinyInteger('attempts')->default(0);
            $table->dateTime('sent_at');
            $table->dateTime('expires_at');
            $table->dateTime('consumed_at')->nullable();
            $table->foreign('USR_ID')->references('USR_ID')->on('user')->cascadeOnDelete();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('user_contact_challenges');
        Schema::dropIfExists('user_backup_contacts');
    }
};
