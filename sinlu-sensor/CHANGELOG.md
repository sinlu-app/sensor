## 1.0.1

- Sinlú assigns a fresh device ID on new pairings. Already connected installations keep their pairing, settings and history. Upgrade before requesting a new code.
- Home Assistant supports a second voltage phase.
- Updated the BusyBox and SQLite packages.

## 1.0.0

- Reads input voltage, battery level, and other available measurements from a NUT server. Shows a specific error if TLS is unavailable or the server certificate can't be verified.
- Encrypts saved NUT passwords and manually entered Home Assistant access tokens. The upgrade keeps saved source settings and pairing. The built-in Supervisor connection continues to use its runtime token.

## 0.1.1-rc.4

- Added the Sinlú Sensor icon and logo in the Home Assistant app store.
- External Home Assistant connections with an access token require HTTPS. NUT connections with credentials require STARTTLS. The built-in Supervisor connection continues to read local Home Assistant entities.
- The update keeps pairing and saved input settings. If a saved external source uses credentials over an unencrypted connection, switch that source to HTTPS or STARTTLS to resume readings.
