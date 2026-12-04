// PATTERN 3 - HEARTBEAT (Adafruit HUZZAH32 ESP32 Feather)
// Knob (A2): resting heart rate 40-160 BPM.
// Button (33): "startle" +40 BPM, then it calms down. LED on pin 27.

const int LED_PIN = 27;
const int BUTTON_PIN = 33;
const int POT_PIN = A2;

const float STARTLE_AMOUNT = 40.0;   // BPM added per press
const float CALM_DOWN_RATE = 10.0;   // BPM lost per second
const int MAX_BPM = 200;

float boost = 0;
unsigned long lastUpdate = 0;
unsigned long beatStart = 0;
unsigned long period = 1000;

int lastReading = HIGH;
int stableState = HIGH;
unsigned long lastChange = 0;

bool buttonPressed() {
  int reading = digitalRead(BUTTON_PIN);
  if (reading != lastReading) {
    lastChange = millis();
    lastReading = reading;
  }
  if (millis() - lastChange > 30 && reading != stableState) {
    stableState = reading;
    if (stableState == LOW) return true;
  }
  return false;
}

// Brightness of a pulse that starts at 'peak' and fades to 0 over 'length' ms
int pulse(unsigned long t, unsigned long start, unsigned long length, int peak) {
  if (t < start || t >= start + length) return 0;
  float x = (float)(t - start) / length;
  return (int)(peak * (1.0 - x) * (1.0 - x));
}

int currentBpm() {
  int resting = map(analogRead(POT_PIN), 0, 4095, 40, 160);
  int bpm = resting + (int)boost;
  return bpm > MAX_BPM ? MAX_BPM : bpm;
}

void setup() {
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  Serial.begin(115200);
  beatStart = millis();
  lastUpdate = millis();
}

void loop() {
  unsigned long now = millis();

  if (buttonPressed()) {
    boost += STARTLE_AMOUNT;
    Serial.println("Startled!");
  }

  float seconds = (now - lastUpdate) / 1000.0;
  lastUpdate = now;
  boost -= CALM_DOWN_RATE * seconds;
  if (boost < 0) boost = 0;

  if (now - beatStart >= period) {
    beatStart = now;
    int bpm = currentBpm();
    period = 60000UL / bpm;
    Serial.print("Heart rate: ");
    Serial.print(bpm);
    Serial.println(" BPM");
  }

  unsigned long t = now - beatStart;
  int lub = pulse(t, 0, period * 12 / 100, 255);
  int dub = pulse(t, period * 22 / 100, period * 10 / 100, 140);
  analogWrite(LED_PIN, lub > dub ? lub : dub);
}
