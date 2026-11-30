<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\GeminiFarmerPhoto;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Validator;
use Illuminate\Validation\Rule;
use RuntimeException;

class FarmerPhotoAiController extends Controller
{
    public function __construct(private GeminiFarmerPhoto $gemini) {}

    public function estimateHarvest(Request $request): JsonResponse
    {
        $farmer = $request->user()->buyer?->farmer;
        if (! $farmer || (int) $farmer->FMR_SELLER_MODE_ACTIVE !== 1) {
            return $this->error('Activate seller mode to use farmer photo AI.', 403);
        }

        $today = now('Asia/Manila')->toDateString();
        $validation = Validator::make($request->all(), [
            'crop_name' => ['required', 'string', Rule::in(array_keys(GeminiFarmerPhoto::HARVEST_CROPS))],
            'image' => ['bail', 'required', 'file', 'max:5120', 'mimetypes:image/jpeg,image/png,image/webp',
                'extensions:jpg,jpeg,png,webp', 'dimensions:min_width=32,min_height=32,max_width=8192,max_height=8192'],
        ], [
            'image.*' => 'Choose a readable JPG, PNG or WebP photo up to 5 MB (32–8192 pixels per side).',
            'crop_name.in' => 'This crop is not supported for photo-based harvest estimates.',
        ]);
        if ($validation->fails()) {
            return $this->error($validation->errors()->first(), 422);
        }

        $input = $validation->validated();
        $photo = $input['image'];
        $mime = $photo->getMimeType();
        $extensionMime = match (strtolower($photo->getClientOriginalExtension())) {
            'jpg', 'jpeg' => 'image/jpeg',
            'png' => 'image/png',
            'webp' => 'image/webp',
            default => null,
        };
        $dimensions = $photo->dimensions();
        if ($mime !== $extensionMime || ! $dimensions || $dimensions[0] * $dimensions[1] > 25000000) {
            return $this->error('Choose a supported photo with a matching file extension and at most 25 megapixels.', 422);
        }

        // Read PHP's request-scoped temporary upload. PHP removes it at request shutdown.
        $bytes = file_get_contents($photo->getRealPath());
        if ($bytes === false || $bytes === '') {
            return $this->error('Could not read the photo. Please select it again.', 422);
        }

        try {
            $data = $this->gemini->estimateHarvest($input['crop_name'], $today, $mime, $bytes);
        } catch (RuntimeException $exception) {
            $status = $exception->getCode();
            if (! in_array($status, [422, 429, 502, 503], true)) {
                $status = 503;
                $reason = 'unexpected';
            } else {
                $reason = $exception->getMessage();
            }
            Log::warning('Photo harvest estimate failed', ['reason' => $reason, 'status' => $status]);

            return $this->error(match ($status) {
                422 => 'Unable to analyze this photo. Please try another photograph.',
                429 => 'Too many AI requests. Please try again later.',
                502 => 'AI returned an incomplete result. Please try again or choose another photo.',
                default => 'Farmer photo AI is temporarily unavailable. Please try again later.',
            }, $status);
        }

        return response()->json(['success' => true, 'message' => 'Analysis complete.', 'data' => $data]);
    }

    private function error(string $message, int $status): JsonResponse
    {
        return response()->json(['success' => false, 'message' => $message, 'data' => null], $status);
    }
}
