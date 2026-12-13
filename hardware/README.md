# Hardware

- [renke/](renke/README.md): the RS485 soil, wind, rain and light sensors. LunCoSim reads them itself.
- [soil_probe/](soil_probe/soil_probe.ino): the Arduino sketch for an analog soil probe.
- [bridge/](bridge/feed.py): sends the Arduino readings, or a recorded trace, to LunCoSim. [Setup and checks](../docs/probe.md)
