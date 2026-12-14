/*
  Air Synth controller  (W14)
  Board: Adafruit HUZZAH32 ESP32 Feather

  Four sensors, five numbers. About 25 times a second the board sends one
  line of text over USB serial, every value scaled to 0-1000:

      pitch,bright,wobble,gate,octave
      e.g.  412,800,0,1000,0

    pitch    ultrasonic sensor: hand close (5 cm) = 0, hand far (45 cm) = 1000
    gate     ultrasonic sensor: 1000 while a hand is in range, 0 when it is not
    bright   photoresistor: 0 = dark, 1000 = bright
    wobble   knob (potentiometer): 0 = turned fully down, 1000 = turned fully up
    octave   push button: 1000 while pressed

  Wiring (by the labels printed on the Feather's sockets)
    Ultrasonic RCWL-1601   VCC -> 3V, Trig -> 27, Echo -> 14, GND -> GND
    Photoresistor          one leg -> 3V, other leg -> A2
    10k resistor           A2 -> GND
    Knob (potentiometer)   one outer leg -> 3V, other outer leg -> GND, middle leg -> A3
    Push button            one side -> 32, other side -> GND
    Note light             socket 21 -> LED long leg, LED short leg -> 220 ohm resistor -> GND
                           (the Feather's built-in red LED on pin 13 lights up too)
    Servo (pitch needle)   orange/yellow wire -> 33, red wire -> USB (5 volts), brown wire -> GND

  Needs the ESP32Servo library: Tools > Manage Libraries, search "ESP32Servo", Install.
*/

#include <ESP32Servo.h>

const int TRIG_PIN  = 27;
const int ECHO_PIN  = 14;
const int LIGHT_PIN = A2;     // GPIO 34
const int KNOB_PIN  = A3;     // GPIO 39
const int BUTTON_PIN = 32;
const int BOARD_LED_PIN = 13;  // the small red light built into the Feather, next to the USB plug
const int NOTE_LED_PIN  = 21;  // the LED on the case
const int SERVO_PIN     = 33;  // the pitch needle

const int NOTE_STEPS = 11;         // must match the number of notes in the Processing sketch's scale
const int NEEDLE_LOW_ANGLE  = 20;  // needle position for the lowest note
const int NEEDLE_HIGH_ANGLE = 160; // needle position for the highest note

Servo needle;
int needleStep = -1;               // which note the needle points at now

const float NEAR_CM = 5;      // hand distance that sends pitch 0
const float FAR_CM  = 45;     // hand distance that sends pitch 1000
const unsigned long HOLD_MS = 200;   // keep the note this long after the echo is lost

const float SMOOTHING = 0.35; // 0 = frozen, 1 = no smoothing

float pitchAmount = 0.5;
unsigned long lastEcho = 0;   // when a hand was last seen
bool handSeen = false;

float lightSmooth = 0;
float lightMin = 4095;
float lightMax = 0;

float knobSmooth = 0;


void setup() {
  Serial.begin(115200);
  pinMode(TRIG_PIN, OUTPUT);
  pinMode(ECHO_PIN, INPUT);
  pinMode(BOARD_LED_PIN, OUTPUT);
  pinMode(NOTE_LED_PIN, OUTPUT);

  needle.setPeriodHertz(50);              // standard hobby servo signal
  needle.attach(SERVO_PIN, 500, 2400);
  needle.write(NEEDLE_LOW_ANGLE);
  digitalWrite(TRIG_PIN, LOW);
  delay(500);

  pinMode(BUTTON_PIN, INPUT_PULLUP);   // reads HIGH normally, LOW while pressed

  lightSmooth = analogRead(LIGHT_PIN);
}

void readDistance() {
  // Send a short ping, then time how long the echo takes to come back.
  digitalWrite(TRIG_PIN, LOW);
  delayMicroseconds(2);
  digitalWrite(TRIG_PIN, HIGH);
  delayMicroseconds(10);
  digitalWrite(TRIG_PIN, LOW);

  unsigned long echoMicros = pulseIn(ECHO_PIN, HIGH, 25000);   // gives up after 25 ms
  float cm = echoMicros / 58.0;

  if (echoMicros > 0 && cm <= FAR_CM + 10) {
    float target = constrain((cm - NEAR_CM) / (FAR_CM - NEAR_CM), 0.0, 1.0);
    if (!handSeen) {
      pitchAmount = target;                 // first sight of the hand: jump straight there
    } else {
      pitchAmount += SMOOTHING * (target - pitchAmount);
    }
    handSeen = true;
    lastEcho = millis();
  } else if (millis() - lastEcho > HOLD_MS) {
    handSeen = false;                       // hand has gone: note off, pitch stays where it was
  }
}

float readLight() {
  lightSmooth += SMOOTHING * (analogRead(LIGHT_PIN) - lightSmooth);

  // Every room is lit differently, so learn the brightest and darkest
  // readings as we go and scale between them.
  if (lightSmooth < lightMin) lightMin = lightSmooth;
  if (lightSmooth > lightMax) lightMax = lightSmooth;
  if (lightMax - lightMin < 300) return 0.6;   // not enough change seen yet
  return constrain((lightSmooth - lightMin) / (lightMax - lightMin), 0.0, 1.0);
}

float readKnob() {
  knobSmooth += SMOOTHING * (analogRead(KNOB_PIN) / 4095.0 - knobSmooth);
  if (knobSmooth < 0.04) return 0;             // fully down means exactly zero
  return constrain(knobSmooth, 0.0, 1.0);
}

void loop() {
  readDistance();
  float bright = readLight();
  float wobble = readKnob();
  bool pressed = (digitalRead(BUTTON_PIN) == LOW);

  // Lights on = a note is sounding.
  digitalWrite(BOARD_LED_PIN, handSeen ? HIGH : LOW);
  digitalWrite(NOTE_LED_PIN, handSeen ? HIGH : LOW);

  // Point the needle at the current note. It only moves when the note
  // changes, so it does not twitch, and it rests where it is between notes.
  if (handSeen) {
    int step = constrain((int)(pitchAmount * NOTE_STEPS), 0, NOTE_STEPS - 1);
    if (step != needleStep) {
      needleStep = step;
      needle.write(map(step, 0, NOTE_STEPS - 1, NEEDLE_LOW_ANGLE, NEEDLE_HIGH_ANGLE));
    }
  }

  Serial.print((int)(pitchAmount * 1000));
  Serial.print(',');
  Serial.print((int)(bright * 1000));
  Serial.print(',');
  Serial.print((int)(wobble * 1000));
  Serial.print(',');
  Serial.print(handSeen ? 1000 : 0);
  Serial.print(',');
  Serial.println(pressed ? 1000 : 0);

  delay(10);
}
