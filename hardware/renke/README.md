# Renke RS485 sensors

A soil probe, a wind sensor and a rain and light gauge, each on its own USB to RS485 adapter. LunCoSim reads them itself: open `scene/renke.usda` and choose **Sensors**. No other program runs.

The engine polls every `/dev/ttyUSB*` with read-only Modbus requests (function 0x03) and `scenarios/sensors.rhai` decodes the registers. This needs a LunCoSim build with the `WatchModbus` command, which current `main` has.

New `/dev/ttyUSB*` ports belong to the `dialout` group. Add yourself once with `sudo usermod -aG dialout $USER`, then log in again.

`read_soil.py` is a standalone check for the soil probe. Close LunCoSim first, so that only one program uses the port.

## Sensors

| Sensor | Model | Supply |
| --- | --- | --- |
| Soil, 3 depths 10 cm apart | RS-3W3S3E-N01-TR-6-T | 10-30 V DC |
| Wind speed | RS-FSA-N01-T | 10-30 V DC |
| Rain and light | RS-FYLGZ-N01-1-T | 9-30 V DC |

Wiring on all three: brown V+, black V-, yellow 485A, blue 485B. Settings: 4800 baud, 8N1, address 1. Give them different addresses before sharing one bus.

## Registers

| Sensor | Register | Content |
| --- | --- | --- |
| Soil | 0x0000, 0x0001, 0x0002 | Top layer moisture x10 %, temperature x10 C (signed), EC uS/cm |
| Soil | 0x0003-0x0008 | Middle and bottom layers, same order |
| Wind | 0x0000 | Speed x10 m/s |
| Rain | 0x0000 | Running rainfall counter x10 mm |
| Rain | 0x0002-0x0003 | Light, 32-bit, high word first, lux |

The soil and wind maps come from the vendor manuals ([soil](http://save.jnrsmcu.com/%E4%BA%A7%E5%93%81%E4%BD%BF%E7%94%A8%E8%AF%B4%E6%98%8E%E4%B9%A6/%E6%99%AE%E9%80%9A%E5%9E%8B%E4%BA%A7%E5%93%81/%E5%9C%9F%E5%A3%A4/%E7%AE%A1%E5%BC%8F%E5%9C%9F%E5%A3%A4%E5%A2%92%E6%83%85%E7%9B%91%E6%B5%8B%E4%BB%AA%E5%B8%A6%E7%94%B5%E5%AF%BC%E7%8E%87%EF%BC%88485%E5%9E%8B%EF%BC%89%E7%94%A8%E6%88%B7%E6%89%8B%E5%86%8C.pdf), [wind](https://www.imiconsystem.com/wp-content/uploads/2024/03/RS-FSA-N01Instruction-manual-for-wind-speed-transmitter-485.pdf)). No register table was found for the rain gauge: its map was worked out by testing.

The script tells the sensors apart by values seen on these three units: register 9 reads 259 on the rain gauge, registers 4 and 7 are non-zero on the soil probe, and anything else is taken as wind. Recheck this if a sensor is replaced.

## Calibration status

- **Rain correction x1.142 is provisional.** One 200 mL pour into the 6 cm funnel (70.7 mm) first counted 61.9 mm. The counter later rose by another 6.5 mm, and it is not yet known whether that was the same water. If it was, the raw reading is within the rated 4 % and no correction is needed. Set `RAIN_FACTOR` to 1.0 in `scenarios/sensors.rhai` for raw values.
- Soil, wind and light values have not been checked against reference instruments.

## Poll period

`inputs:poll_period_s` on `/World/SensorFeed` in `scene/renke.usda` sets how often each port is polled. The default is 0.05 s, and it can be changed while running. At 4800 baud one reading takes about 0.07 s on the wire, so the real rate tops out near 12 readings a second. The engine accepts 0.02 to 60 s.
