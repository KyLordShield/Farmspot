<?php

namespace App\Notifications;

use Illuminate\Notifications\Messages\MailMessage;
use Illuminate\Notifications\Notification;

class EmailChangeMail extends Notification
{
    public function __construct(private readonly ?string $code = null) {}

    public function via(object $notifiable): array
    {
        return ['mail'];
    }

    public function toMail(object $notifiable): MailMessage
    {
        if ($this->code === null) {
            return (new MailMessage)
                ->subject('Your FarmSpot email address changed')
                ->line('The email address on your FarmSpot account was changed.')
                ->line('If you did not make this change, contact FarmSpot support.');
        }

        return (new MailMessage)
            ->subject('Verify your new FarmSpot email')
            ->line('Your email change code is '.$this->code.'.')
            ->line('Enter this code in FarmSpot within 10 minutes.')
            ->line('If you did not request this change, ignore this email.');
    }
}
