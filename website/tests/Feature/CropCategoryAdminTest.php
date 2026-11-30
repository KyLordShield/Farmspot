<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Pagination\LengthAwarePaginator;
use Tests\TestCase;

class CropCategoryAdminTest extends TestCase
{
    public function test_listings_keep_the_category_filter_without_category_management(): void
    {
        $this->actingAs(new User(['USR_NAME' => 'Admin', 'USR_ROLE' => 'ADMIN']));

        $this->view('listings', [
            'listings' => new LengthAwarePaginator([], 0, 10),
            'categories' => [(object) ['CAT_ID' => 'ROOT01', 'CAT_NAME' => 'Root Crops']],
        ])
            ->assertSee('Root Crops')
            ->assertSee('name="category"', false)
            ->assertDontSee('Manage Categories')
            ->assertDontSee('id="categoryPanel"', false);
    }

    public function test_catalog_category_write_routes_are_removed(): void
    {
        $this->post('/categories', ['CAT_NAME' => 'New Catalog Category'])->assertNotFound();
        $this->put('/categories/ROOT01', ['CAT_NAME' => 'Renamed Category'])->assertNotFound();
        $this->delete('/categories/ROOT01')->assertNotFound();
    }
}
