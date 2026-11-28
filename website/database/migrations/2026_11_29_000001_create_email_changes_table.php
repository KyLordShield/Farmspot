<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('email_changes', function (Blueprint $table) {
            $userId = $table->char('USR_ID', 6)->primary();
            if (in_array(Schema::getConnection()->getDriverName(), ['mysql', 'mariadb'], true)) {
                $userId->charset('utf8mb4')->collation('utf8mb4_general_ci');
            }
            $table->foreign('USR_ID')->references('USR_ID')->on('user')->cascadeOnDelete();
            $table->string('email', 200);
            $table->string('context', 64);
            $table->string('code_hash', 64);
            $table->unsignedBigInteger('expires_at');
            $table->unsignedTinyInteger('attempts')->default(0);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('email_changes');
    }
};
