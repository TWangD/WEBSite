// PATTERN 2 - MUSICAL RHYTHMS (Adafruit HUZZAH32 ESP32 Feather)
// Knob (A2): tempo 60-200 BPM. Button (33): next rhythm. LED on pin 27.

const int LED_PIN = 27;
const int BUTTON_PIN = 33;
const int POT_PIN = A2;

// Each number = one 16th note: 0 rest, 1 soft hit, 2 accent
const uint8_t ROCK_YOU[16]  = { 1,0,1,0, 2,0,0,0, 1,0,1,0, 2,0,0,0 };
const uint8_t SON_CLAVE[16] = { 2,0,0,1, 0,0,1,0, 0,0,2,0, 1,0,0,0 };
const uint8_t SHAVE_HAIRCUT[32] = {
  1,0,0,0, 1,0,1,0, 1,0,0,0, 1,0,0,0,
  0,0,0,0, 2,0,0,0, 2,0,0,0, 0,0,0,0
};

struct Rhythm {
  const char* name;
  const uint8_t* steps;
  uint8_t length;
};

Rhythm rhythms[] = {
  { "We Will Rock You", ROCK_YOU, 16 },
  { "Son Clave 3-2", SON_CLAVE, 16 },
  { "Shave and a Haircut", SHAVE_HAIRCUT, 32 },
};
const int NUM_RHYTHMS = sizeof(rhythms) / sizeof(rhythms[0]);

const int SOFT_BRIGHTNESS = 40;
const int ACCENT_BRIGHTNESS = 255;

int current = 0;
int stepIndex = 0;
unsigned long stepStart = 0;
int lastPrintedBpm = -100;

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

void setup() {
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  Serial.begin(115200);
  Serial.print("Rhythm: ");
  Serial.println(rhythms[current].name);
  stepStart = millis();
}

void loop() {
  unsigned long now = millis();

  int bpm = map(analogRead(POT_PIN), 0, 4095, 60, 200);
  unsigned long stepMs = 15000UL / bpm;   // one 16th note

  if (abs(bpm - lastPrintedBpm) >= 5) {
    Serial.print("Tempo: ");
    Serial.print(bpm);
    Serial.println(" BPM");
    lastPrintedBpm = bpm;
  }

  if (buttonPressed()) {
    current = (current + 1) % NUM_RHYTHMS;
    stepIndex = 0;
    stepStart = now;
    Serial.print("Rhythm: ");
    Serial.println(rhythms[current].name);
  }

  if (now - stepStart >= stepMs) {
    stepStart = now;
    stepIndex = (stepIndex + 1) % rhythms[current].length;
  }

  // Light only the first 60% of each step so repeated hits look separate
  uint8_t hit = rhythms[current].steps[stepIndex];
  unsigned long gateMs = stepMs * 6 / 10;
  if (hit > 0 && now - stepStart < gateMs) {
    analogWrite(LED_PIN, hit == 2 ? ACCENT_BRIGHTNESS : SOFT_BRIGHTNESS);
  } else {
    analogWrite(LED_PIN, 0);
  }
}
