<?php
namespace App\Models;
use Illuminate\Database\Eloquent\Model;
class PendingRegistration extends Model {
    protected $table = 'pending_registration'; protected $primaryKey = 'PRG_ID'; public $incrementing = false; protected $keyType = 'string'; public $timestamps = false;
    protected $guarded = []; protected $hidden = ['PRG_SESSION_HASH','PRG_CODE_HASH','PRG_AUTH_HASH'];
    protected $casts = ['PRG_EXPIRES_AT'=>'datetime','PRG_CODE_EXPIRES_AT'=>'datetime','PRG_SENT_AT'=>'datetime','PRG_VERIFIED_AT'=>'datetime','PRG_AUTH_EXPIRES_AT'=>'datetime'];
}
