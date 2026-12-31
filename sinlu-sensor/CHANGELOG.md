## 1.1.2

- When the selected Generac MobileLink backup status is `Running`, Sinlú keeps the utility outage open even if the generator brings the house back to 120 V. A fresh `Ready` status and a positive primary reading confirm that grid power is back.
- If the backup status briefly stops responding, Sinlú retries the reading. A scheduled `Exercising` cycle alone does not start an outage.
- Update in place from Home Assistant to keep your pairing, selected entities and history.

## 1.1.1

- Sinlú Sensor now syncs saved power readings automatically when the local history queue fills up. The dashboard stays Online while live pulses are confirmed.
- If you saw `JOURNAL_FULL`, update in place and leave monitoring on. Your pairing, selected inputs and existing history stay in place. Sinlú can recover eligible readings from the last 24 hours.

## 1.1.0

- The redesigned dashboard puts power status, session time and accepted pulses together.
- Sinlú Sensor now checks the live Home Assistant timestamp when a reading looks stale. This helps keep monitoring active when an entity repeatedly reports the same value.
- Both voltage phases show their latest readings separately from chart history. Outage dips stay inside the chart.
- If Sinlú rejects a check-in, the sensor verifies its pairing. It asks you to pair again only when Sinlú confirms the pairing is invalid. Your saved input settings stay in place.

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
