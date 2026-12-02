# Standalone HTTPS setup

Sinlú Sensor creates its own certificate the first time it starts. Trusted access from a phone requires installing that certificate and entering a one-time sign-in code. Use the phone on the same Wi-Fi as the sensor.

## With the installer

The [installer](install.sh) will print the dashboard address and a code that expires after five minutes. It saves the public certificate as `~/sinlu-sensor/sinlu-sensor-ca.cer`. Transfer the file from the Pi to your phone and trust it. On iPhone, enable full trust after installing the profile. [Apple’s certificate instructions](https://support.apple.com/en-us/102390)

## With Docker Compose

After the [Compose file](compose.yaml) starts the sensor, run these commands in that folder to find the address, export the public certificate, and get a code.

```sh
docker compose exec -T sensor python3 -m sinlu_sensor open
docker compose exec -T sensor python3 -m sinlu_sensor dashboard-ca > sinlu-sensor-ca.cer
docker compose exec sensor python3 -m sinlu_sensor dashboard-code
```

The dashboard uses `https://<hostname>.local:1787` by default for a short Linux hostname. If your phone cannot resolve that name, set `SINLU_DASHBOARD_HOST` in the Compose `.env` to a reserved LAN IP before first start. The installer normally detects the LAN address for you.

Request a new code with the last command if the earlier one expires. The certificate lasts 397 days. To renew it, stop the service, run `docker compose run --rm --no-deps -T sensor python3 -m sinlu_sensor dashboard-setup HOST --renew > sinlu-sensor-ca.cer` with the dashboard hostname or IP in place of `HOST`, then start the service and trust the replacement certificate on your phone.
