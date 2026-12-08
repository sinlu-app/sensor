# Standalone HTTPS setup

Sinlú Sensor creates its own certificate the first time it starts. Install that certificate on your phone, then create a username and password the first time you open the dashboard. Use the phone on the same Wi-Fi as the sensor.

## With the installer

The [installer](install.sh) prints the dashboard address. It saves the public certificate as `~/sinlu-sensor/sinlu-sensor-ca.cer`. Transfer the file from the Pi to your phone and trust it. On iPhone, enable full trust after installing the profile. [Apple’s certificate instructions](https://support.apple.com/en-us/102390)

## Upgrading an existing installation

Rerun the installer to update a standard configuration. The first startup encrypts saved NUT passwords and manually entered Home Assistant tokens. Pairing and saved source settings stay in the existing volume. If you move to another host, transfer the complete Docker volume so the credentials and encryption key move together. A downgrade to a release that predates encryption requires a matching pre-upgrade backup.

## With Docker Compose

After the [Compose file](compose.yaml) starts the sensor, run these commands in that folder to find the address and export the public certificate.

```sh
docker compose exec -T sensor python3 -m sinlu_sensor open
docker compose exec -T sensor python3 -m sinlu_sensor dashboard-ca > sinlu-sensor-ca.cer
```

The dashboard uses `https://<hostname>.local:1787` by default for a short Linux hostname. If your phone cannot resolve that name, set `SINLU_DASHBOARD_HOST` in the Compose `.env` to a reserved LAN IP before first start. The installer normally detects the LAN address for you.

If you forget the username or password, run `docker compose exec -T sensor python3 -m sinlu_sensor dashboard-account --reset`, then open the dashboard to create a new account. The certificate lasts 397 days. To renew it, stop the service, run `docker compose run --rm --no-deps -T sensor python3 -m sinlu_sensor dashboard-setup HOST --renew > sinlu-sensor-ca.cer` with the dashboard hostname or IP in place of `HOST`, then start the service and trust the replacement certificate on your phone.
