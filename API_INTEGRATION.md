# License verification

`ATHWorkspace/App/Info.plist` holds the HTTPS base URL (`LicenseServerURL`) for the existing ATH Cloudflare Worker. The app POSTs `key` and a random, Keychain-persisted installation `device_id` to `/api/license/mobile-verify`. It sends neither files nor the device name. Redirects are not followed. The Worker is responsible for key status, expiry and device limits. Since this build uses a separate app identity, existing installations may count as new devices for an existing key.

The Worker response must indicate a valid license; if an expiration is supplied, it must be a future ISO 8601 date. A failed or denied verification never grants an active status. Key storage is opt-in and uses a device-only Keychain item when the device is unlocked. Verifying with Remember off removes any previously saved key before contacting the service. A saved key can be retried without restarting; an active license automatically expires in the UI. Forgetting the key removes it from the device, but does not reset the installation ID or change the server's records.

Keep all Telegram and signing credentials and server secrets in their server-side stores. Do not put them in this repo or the app bundle. Test real activations only with a purpose-issued test key; do not commit or share it.
