## 0.1.1-rc.4

- Added the Sinlú Sensor icon and logo in the Home Assistant app store.
- External Home Assistant connections with an access token require HTTPS. NUT connections with credentials require STARTTLS. The built-in Supervisor connection continues to read local Home Assistant entities.
- The update keeps pairing and saved input settings. If a saved external source uses credentials over an unencrypted connection, switch that source to HTTPS or STARTTLS to resume readings.
