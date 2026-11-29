<?php

namespace Tests\Feature;

use App\Models\Farm;
use App\Models\Farmer;
use App\Models\Listing;
use App\Models\User;
use App\Services\ModerationService;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class SuspendedSellerVisibilityTest extends TestCase
{
    public function test_suspension_hides_marketplace_content_and_reinstatement_preserves_independent_hides(): void
    {
        Schema::create('user', function (Blueprint $table) {
            $table->string('USR_ID')->primary();
            $table->string('USR_STATUS');
            $table->string('USR_TAKEDOWN_REASON')->nullable();
            $table->dateTime('USR_TAKEDOWN_AT')->nullable();
            $table->boolean('USR_HIDDEN_BY_TAKEDOWN')->default(false);
        });
        Schema::create('buyer', function (Blueprint $table) {
            $table->string('BUY_ID')->primary();
            $table->string('USR_ID');
        });
        Schema::create('farmer', function (Blueprint $table) {
            $table->string('FMR_ID')->primary();
            $table->string('BUY_ID');
        });
        Schema::create('farm', function (Blueprint $table) {
            $table->string('FRM_ID')->primary();
            $table->string('FMR_ID');
            $table->string('FRM_STATUS');
            $table->boolean('FRM_PIN_ACTIVE');
        });
        Schema::create('listing', function (Blueprint $table) {
            $table->string('LST_ID')->primary();
            $table->string('FMR_ID');
            $table->string('FRM_ID');
            $table->string('LST_AVAILABILITY');
            $table->string('LST_STATUS')->default('AVAILABLE_NOW');
            $table->boolean('LST_HIDDEN_BY_TAKEDOWN')->default(false);
        });
        Schema::create('listing_review', function (Blueprint $table) {
            $table->string('LST_ID');
            $table->string('LRV_STATUS');
            $table->integer('LRV_RATING');
        });

        foreach (['SELLER', 'OTHER'] as $id) {
            DB::table('user')->insert(['USR_ID' => $id, 'USR_STATUS' => 'ACTIVE']);
            DB::table('buyer')->insert(['BUY_ID' => $id, 'USR_ID' => $id]);
            DB::table('farmer')->insert(['FMR_ID' => $id, 'BUY_ID' => $id]);
            DB::table('farm')->insert([
                'FRM_ID' => $id, 'FMR_ID' => $id, 'FRM_STATUS' => 'APPROVED', 'FRM_PIN_ACTIVE' => 1,
            ]);
            DB::table('listing')->insert([
                'LST_ID' => $id, 'FMR_ID' => $id, 'FRM_ID' => $id, 'LST_AVAILABILITY' => 'ACTIVE',
            ]);
        }
        DB::table('farm')->insert([
            'FRM_ID' => 'PINOFF', 'FMR_ID' => 'SELLER', 'FRM_STATUS' => 'APPROVED', 'FRM_PIN_ACTIVE' => 0,
        ]);
        DB::table('listing')->insert([
            'LST_ID' => 'HIDDEN', 'FMR_ID' => 'SELLER', 'FRM_ID' => 'SELLER',
            'LST_AVAILABILITY' => 'REMOVED', 'LST_HIDDEN_BY_TAKEDOWN' => true,
        ]);
        $seller = User::findOrFail('SELLER');
        $onSale = fn () => Listing::visibleInMarketplace()->where('LST_AVAILABILITY', 'ACTIVE')
            ->orderBy('LST_ID')->pluck('LST_ID')->all();
        $mapPins = fn () => Farm::visibleInMarketplace()->where('FRM_STATUS', 'APPROVED')
            ->where('FRM_PIN_ACTIVE', 1)->orderBy('FRM_ID')->pluck('FRM_ID')->all();
        $this->assertSame(['OTHER', 'SELLER'], $onSale());
        $this->assertSame(['OTHER', 'SELLER'], $mapPins());

        $seller->update(['USR_STATUS' => 'DEACTIVATED']);
        $this->assertSame(['OTHER'], $onSale());
        $this->assertSame(['OTHER'], $mapPins());
        $this->assertNull(Farmer::visibleInMarketplace()->find('SELLER'));
        $this->assertNotNull(Farmer::find('SELLER'));
        $this->assertSame('ACTIVE', Listing::findOrFail('SELLER')->LST_AVAILABILITY);
        $this->assertSame(1, (int) Farm::findOrFail('SELLER')->FRM_PIN_ACTIVE);

        foreach ([
            '/api/listings/SELLER',
            '/api/listings/SELLER/reviews',
            '/api/farms/SELLER/profile',
            '/api/sellers/SELLER',
            '/api/users/SELLER/profile',
        ] as $url) {
            $this->getJson($url)->assertNotFound();
        }

        app(ModerationService::class)->restoreAccount($seller);
        $this->assertSame(['OTHER', 'SELLER'], $onSale());
        $this->assertSame(['OTHER', 'SELLER'], $mapPins());
        $this->assertNotNull(Farmer::visibleInMarketplace()->find('SELLER'));
        $this->assertSame('REMOVED', Listing::findOrFail('HIDDEN')->LST_AVAILABILITY);
        $this->assertSame(0, (int) Farm::findOrFail('PINOFF')->FRM_PIN_ACTIVE);
    }
}
