// PATTERN 1 - MORSE CODE: "HELLO WORLD!" (Adafruit HUZZAH32 ESP32 Feather)
// Knob (A2): speed. Button (33): pause / resume. LED on pin 27.

const int LED_PIN = 27;
const int BUTTON_PIN = 33;
const int POT_PIN = A2;

const char* MESSAGE = "HELLO WORLD!";

const char* MORSE_LETTERS[26] = {
  ".-", "-...", "-.-.", "-..", ".", "..-.", "--.", "....", "..", ".---",
  "-.-", ".-..", "--", "-.", "---", ".--.", "--.-", ".-.", "...", "-",
  "..-", "...-", ".--", "-..-", "-.--", "--.."
};
const char* MORSE_DIGITS[10] = {
  "-----", ".----", "..---", "...--", "....-",
  ".....", "-....", "--...", "---..", "----."
};

// Positive = LED on for that many units, negative = LED off
const int MAX_STEPS = 200;
int8_t steps[MAX_STEPS];
int numSteps = 0;

int currentStep = 0;
unsigned long stepStart = 0;
bool paused = false;
unsigned long pausedElapsed = 0;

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

void addStep(int8_t value) {
  if (numSteps < MAX_STEPS) steps[numSteps++] = value;
}

void buildSequence(const char* msg) {
  numSteps = 0;
  for (int i = 0; msg[i] != '\0'; i++) {
    char c = toupper(msg[i]);
    if (c == ' ') {
      if (numSteps > 0) steps[numSteps - 1] = -7;   // word gap
      continue;
    }
    const char* code = NULL;
    if (c >= 'A' && c <= 'Z') code = MORSE_LETTERS[c - 'A'];
    else if (c >= '0' && c <= '9') code = MORSE_DIGITS[c - '0'];
    else if (c == '!') code = "-.-.--";
    if (code == NULL) continue;

    for (int j = 0; code[j] != '\0'; j++) {
      addStep(code[j] == '.' ? 1 : 3);   // dot or dash
      addStep(-1);                       // gap inside letter
    }
    steps[numSteps - 1] = -3;            // letter gap
  }
  if (numSteps > 0) steps[numSteps - 1] = -7;  // pause before repeating
}

void startStep() {
  digitalWrite(LED_PIN, steps[currentStep] > 0 ? HIGH : LOW);
  stepStart = millis();
}

void setup() {
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  Serial.begin(115200);
  buildSequence(MESSAGE);
  Serial.print("Sending: ");
  Serial.println(MESSAGE);
  startStep();
}

void loop() {
  unsigned long unitMs = map(analogRead(POT_PIN), 0, 4095, 400, 40);

  if (buttonPressed()) {
    paused = !paused;
    if (paused) {
      pausedElapsed = millis() - stepStart;   // remember where we were
      digitalWrite(LED_PIN, LOW);
      Serial.println("Paused");
    } else {
      stepStart = millis() - pausedElapsed;   // continue from same spot
      digitalWrite(LED_PIN, steps[currentStep] > 0 ? HIGH : LOW);
      Serial.println("Resumed");
    }
  }

  if (paused) return;

  unsigned long duration = (unsigned long)abs(steps[currentStep]) * unitMs;
  if (millis() - stepStart >= duration) {
    currentStep = (currentStep + 1) % numSteps;
    if (currentStep == 0) Serial.println("Sending: HELLO WORLD!");
    startStep();
  }
}
