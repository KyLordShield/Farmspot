<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;

class Farmer extends Model
{
    protected $table = 'farmer';

    protected $primaryKey = 'FMR_ID';

    public $incrementing = false;

    protected $keyType = 'string';

    public $timestamps = false;

    protected $guarded = [];

    public function scopeWithSuspendedAccount(Builder $query): Builder
    {
        return $query->whereHas('buyer.user', fn (Builder $user) =>
            $user->where('USR_STATUS', 'DEACTIVATED'));
    }

    public function scopeVisibleInMarketplace(Builder $query): Builder
    {
        return $query->whereDoesntHave('buyer.user', fn (Builder $user) =>
            $user->where('USR_STATUS', 'DEACTIVATED'));
    }

    public function buyer()
    {
        return $this->belongsTo(Buyer::class, 'BUY_ID', 'BUY_ID');
    }

    public function farms()
    {
        return $this->hasMany(Farm::class, 'FMR_ID', 'FMR_ID');
    }

    public function listings()
    {
        return $this->hasMany(Listing::class, 'FMR_ID', 'FMR_ID');
    }
}
