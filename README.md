<p align="center">
  <br>
  <img src="docs/logo/sinlu-sensor-on-dark.png#gh-dark-mode-only" alt="Sinlú Sensor" width="220">
  <img src="docs/logo/sinlu-sensor-on-light.png#gh-light-mode-only" alt="Sinlú Sensor" width="220">
</p>

<h3 align="center">Keep an eye on the power, with equipment you already have.</h3>

<p align="center">
  Sinlú Sensor turns a UPS, an inverter or a computer into a power sensor,<br>
  so the Sinlú app can tell you when the power goes out and when it comes back.
</p>
<br>

![Sinlú Sensor dashboard for Casa de los abuelos. Power is on, the sensor is online, and the two-hour voltage chart shows a current reading of 123 V. The UPS battery is at 98%.](docs/screenshots/linux-dashboard.webp)

## Two ways to install

Pick the one that fits where the sensor will run. Either way, you pair it with the [Sinlú app](https://sinlu.app) on your phone, choose where the power reading comes from, and start monitoring.

| [Home Assistant OS](#install-on-home-assistant-os) | [Linux, Raspberry Pi, and macOS](#install-standalone-with-docker) |
| :-- | :-- |
| For homes that already run Home Assistant OS. It installs from the App store and opens in the Home Assistant sidebar. | For Raspberry Pi OS 64-bit, Linux servers on ARM64 or AMD64, and Macs with Docker Desktop. |

---

## Install on Home Assistant OS

Sinlú Sensor installs from the Home Assistant OS **App store**.

[![Add the Sinlú Sensor repository to Home Assistant](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fsinlu-app%2Fsensor)

1. Select the button above, then confirm **Add app repository?** in Home Assistant.
2. Open [Sinlú Sensor](https://my.home-assistant.io/redirect/supervisor_app/?app=7389c994_sinlu_sensor_production) in the App store and select **Install**.
3. Select **Start**, then turn on **Show in sidebar**.
4. Select **Sinlú Sensor** in the sidebar, or **Open Web UI** on the app's page.

The dashboard opens in the main area of Home Assistant, beside the sidebar. You're already signed in through Home Assistant, so there's no second account and no port to open.

![Sinlú Sensor selected in the Home Assistant sidebar. Casa de mamá has power at 121 V, with Generac configured as backup. The Change buttons let you choose the voltage, backup power and temperature readings.](docs/screenshots/home-assistant-dashboard.webp)

To add it from the Home Assistant terminal instead:

```sh
ha store add https://github.com/sinlu-app/sensor
ha store apps install 7389c994_sinlu_sensor_production
```

Good to know:

- It runs on `aarch64` and `amd64`.
- Only Home Assistant administrators see it in the sidebar.
- It asks for Home Assistant administrator API access so it can read the entities you choose. That access is broader than one entity, even though Sinlú Sensor reads only what you pick.
- Using Home Assistant Container? It has no App store, so use the [standalone install with Docker](#install-standalone-with-docker).

---

[Release notes and downloads](https://github.com/sinlu-app/sensor/releases/latest)

## Install standalone with Docker

Sinlú Sensor runs in Docker on Raspberry Pi OS 64-bit, Linux servers with ARM64 or AMD64 processors, and Macs with Docker Desktop.

### With Docker Compose

Save [`compose.yaml`](compose.yaml) for Linux and Raspberry Pi or [`compose.macos.yaml`](compose.macos.yaml) for macOS in a new folder as `compose.yaml`, then run:

```sh
docker compose up -d
```

### With one command

The [installer](install.sh) installs Docker if needed on Debian, Ubuntu, and Raspberry Pi OS 64-bit, or uses Docker Desktop on macOS, then starts Sinlú Sensor.

```sh
curl -fsSL https://sinlu.app/sensor/install.sh | sh
```

To upgrade an installation made with the official script, run the same command. The existing Docker volume keeps your pairing, dashboard login, and saved source settings.

### Open the dashboard

Use the dashboard address on your phone while connected to the same Wi-Fi. The app creates its certificate on first start. [Trust the certificate and create a username and password](standalone-setup.md) the first time you open the dashboard.

### Remove an installation made with the installer

```sh
curl -fsSL https://sinlu.app/sensor/uninstall.sh | sh
```

The uninstaller asks before removing Sinlú Sensor and its local settings. Your sensor and its history stay in the Sinlú app. Docker stays installed.

<details>
<summary>What Compose sets up</summary>
<br>

- **Image:** `ghcr.io/sinlu-app/sinlu-sensor:1.1.2`, for `amd64` and `arm64`.
- **Dashboard:** port `1787`. Keep it on your local network.
- **Network:** Compose creates a bridge network for this project.
- **Data:** the named volume `sensor-state` keeps the sensor's pairing and settings through restarts and updates.
- **Power reading:** the host's `/sys` is mounted read-only, so the sensor can read this computer's battery or charger.

</details>

---

<p align="center">
  <a href="https://sinlu.app">sinlu.app</a> · Made with love in Puerto Rico 🇵🇷
</p>
