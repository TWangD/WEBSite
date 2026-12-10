/*
  Multi-channel controller  (W12)
  Board: Adafruit HUZZAH32 ESP32 Feather

  Sends four sensor values to the computer over USB serial, about 25 times
  a second, as one line of text:

      pad1,pad2,distance,shade
      e.g.  0,1000,412,87

  Every value is scaled to 0-1000.
    pad1, pad2   how strongly each touch pad is being touched
    distance     hand in front of the ultrasonic sensor: 0 = close (5 cm), 1000 = far (50 cm)
    shade        how much the light sensor is covered: 0 = bright, 1000 = dark

  Wiring
    Touch pad 1             -> pin 32   (a jumper wire, ideally taped to foil)
    Touch pad 2             -> pin 33
    Ultrasonic RCWL-1601    VCC -> 3V, Trig -> pin 27, Echo -> pin 14, GND -> GND
    Photoresistor           one leg -> 3V, other leg -> pin A2
    10k resistor            from pin A2 -> GND

  Do not touch the pads while the board starts up: it measures the
  "untouched" level during the first second.
*/

const int NUM_TOUCH = 2;
const int TOUCH_PINS[NUM_TOUCH] = {32, 33};
const int TRIG_PIN = 27;
const int ECHO_PIN = 14;
const int LIGHT_PIN = A2;              // GPIO 34

const float TOUCH_RANGE = 0.60;   // a drop of 60% from untouched counts as a full touch
const float SMOOTHING   = 0.30;   // 0 = frozen, 1 = no smoothing

const float NEAR_CM = 5;          // distance that sends 0
const float FAR_CM  = 50;         // distance that sends 1000

float lightSmooth = 0;            // smoothed raw light reading, 0-4095
float lightMin = 4095;            // darkest reading seen so far
float lightMax = 0;               // brightest reading seen so far

float baseline[NUM_TOUCH];        // untouched reading for each pad
float touchAmount[NUM_TOUCH];     // smoothed 0.0-1.0
float distAmount = 1.0;           // smoothed 0.0-1.0, starts at "far"
float shadeAmount = 0.0;          // 0.0-1.0

void setup() {
  Serial.begin(115200);
  pinMode(TRIG_PIN, OUTPUT);
  pinMode(ECHO_PIN, INPUT);
  digitalWrite(TRIG_PIN, LOW);
  delay(500);

  // Measure what "untouched" looks like for each pad.
  for (int i = 0; i < NUM_TOUCH; i++) {
    long sum = 0;
    for (int n = 0; n < 50; n++) {
      sum += touchRead(TOUCH_PINS[i]);
      delay(5);
    }
    baseline[i] = sum / 50.0;
    touchAmount[i] = 0;
  }
  lightSmooth = analogRead(LIGHT_PIN);
}

void readTouch() {
  for (int i = 0; i < NUM_TOUCH; i++) {
    float raw = touchRead(TOUCH_PINS[i]);   // on this ESP32 the number DROPS when touched

    float amount = 0;
    if (baseline[i] > 1) {
      amount = (baseline[i] - raw) / (baseline[i] * TOUCH_RANGE);
    }
    amount = constrain(amount, 0.0, 1.0);
    touchAmount[i] += SMOOTHING * (amount - touchAmount[i]);

    // While the pad is not being touched, let the baseline follow slow drift.
    if (amount < 0.05) {
      baseline[i] += 0.01 * (raw - baseline[i]);
    }
  }
}

void readDistance() {
  // Send a short ping, then time how long the echo takes to come back.
  digitalWrite(TRIG_PIN, LOW);
  delayMicroseconds(2);
  digitalWrite(TRIG_PIN, HIGH);
  delayMicroseconds(10);
  digitalWrite(TRIG_PIN, LOW);

  unsigned long echoMicros = pulseIn(ECHO_PIN, HIGH, 25000);   // gives up after 25 ms
  float target = 1.0;                                          // no echo = nothing in range = far
  if (echoMicros > 0) {
    float cm = echoMicros / 58.0;
    target = constrain((cm - NEAR_CM) / (FAR_CM - NEAR_CM), 0.0, 1.0);
  }
  distAmount += SMOOTHING * (target - distAmount);
}

void readShade() {
  lightSmooth += SMOOTHING * (analogRead(LIGHT_PIN) - lightSmooth);

  // Every room is lit differently, so learn the brightest and darkest
  // readings as we go and scale between them.
  if (lightSmooth < lightMin) lightMin = lightSmooth;
  if (lightSmooth > lightMax) lightMax = lightSmooth;

  if (lightMax - lightMin < 300) {
    shadeAmount = 0;              // not enough change seen yet: cover the sensor once
    return;
  }
  float brightness = (lightSmooth - lightMin) / (lightMax - lightMin);
  shadeAmount = constrain(1.0 - brightness, 0.0, 1.0);
}

void loop() {
  readTouch();
  readDistance();
  readShade();

  Serial.print((int)(touchAmount[0] * 1000));
  Serial.print(',');
  Serial.print((int)(touchAmount[1] * 1000));
  Serial.print(',');
  Serial.print((int)(distAmount * 1000));
  Serial.print(',');
  Serial.println((int)(shadeAmount * 1000));

  delay(10);
}
