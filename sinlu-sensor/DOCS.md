# Sinlú Sensor for Home Assistant OS

Sinlú Sensor runs in the background on Home Assistant OS. Start the app and
select **Open Web UI** to set it up.

Open Web UI through Ingress using your existing Home Assistant access; there is
no second local account to create. Pair in the matching Sinlú app environment, choose
a power source, preview it and start monitoring. No raw dashboard port is exposed.
Choose an entity that reports the electrical input you want to monitor. For
example, an inverter can report when the utility grid is connected. An
unavailable or stale reading leaves the power state unknown.

The app declares Home Assistant administrator API access for the entity adapter.
This is broader than access to a single entity, even when Sinlú reads only the
selected entity. NUT readings do not use the Core API, but this app manifest still
declares that permission. The Supervisor credential stays inside the container.

Home Assistant Container users run the ordinary Docker package instead.
