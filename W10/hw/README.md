# Push, Turn, Blink

Three rhythmic patterns for a single LED, played live with one push button and one knob on an **Adafruit HUZZAH32 ESP32 Feather**.

*Creative Technology: DIY & Controllerism assignment*

**Project page:** https://twangd.github.io/WEBSite/W10/hw/

| Pattern | Knob | Button | Video |
|---|---|---|---|
| [01 Morse code: "HELLO WORLD!"](code/Pattern1_Morse/Pattern1_Morse.ino) | speed | pause / resume | [Watch](https://youtube.com/shorts/jug17Zv7D14) |
| [02 Musical rhythms](code/Pattern2_Rhythms/Pattern2_Rhythms.ino) | tempo 60–200 BPM | next rhythm | [Watch](https://youtube.com/shorts/mi9Z41PSnu8) |
| [03 Heartbeat](code/Pattern3_Heartbeat/Pattern3_Heartbeat.ino) | resting heart rate | startle (+40 BPM) | [Watch](https://youtube.com/shorts/JtvsH8FtjbI) |

![The finished circuit](images/build.jpg)

## Wiring

| Part | Feather pin |
|---|---|
| LED (through a 220 Ω resistor) | `27` |
| Push button (other side to GND) | `33` |
| Knob middle pin | `A2` |
| Knob outer pins | `3V` and `GND` |

![Wiring diagram](images/wiring-diagram.png)

The Feather runs on 3.3 V. Power the knob from `3V`, never from `USB` or `BAT`.

## How to run it

1. Install the [Arduino IDE](https://www.arduino.cc/en/software).
2. In **File → Preferences → Additional boards manager URLs**, add
   `https://espressif.github.io/arduino-esp32/package_esp32_index.json`
3. In **Tools → Board → Boards Manager**, install **esp32 by Espressif Systems**.
4. Select **Tools → Board → esp32 → Adafruit ESP32 Feather** and the board's port.
5. Open a sketch from the `code` folder and click **Upload**.
6. Open the Serial Monitor at **115200** baud to see the message, tempo or heart rate.

Start with `code/Wiring_Test` to check the LED, knob and button one at a time.

## Files

```
code/
  Pattern1_Morse/      Morse code "HELLO WORLD!"
  Pattern2_Rhythms/    We Will Rock You, son clave, Shave and a Haircut
  Pattern3_Heartbeat/  lub-dub heartbeat with a startle button
  Wiring_Test/         checks each part of the circuit
images/                photos and wiring diagram
index.html             the project page (https://twangd.github.io/WEBSite/W10/hw/)
```
