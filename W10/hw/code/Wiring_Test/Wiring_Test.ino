/*
  WIRING TEST — Adafruit HUZZAH32 ESP32 Feather
  Upload this, open Serial Monitor at 115200, and check each part on its own.

  What you should see:
    - Onboard red LED (pin 13) blinks once a second  -> the board and upload work
    - Your LED (pin 27) blinks with it                -> LED + resistor wiring is OK
    - "knob" goes from about 0 to 4095 as you turn    -> potentiometer wiring is OK
    - "button" says PRESSED only while you hold it    -> button wiring is OK
*/

const int ONBOARD_LED = 13;
const int LED_PIN = 27;
const int BUTTON_PIN = 33;
const int POT_PIN = A2;   // GPIO 34

void setup() {
  pinMode(ONBOARD_LED, OUTPUT);
  pinMode(LED_PIN, OUTPUT);
  pinMode(BUTTON_PIN, INPUT_PULLUP);
  Serial.begin(115200);
  delay(500);
  Serial.println("Wiring test started");
}

void loop() {
  bool on = (millis() / 500) % 2;
  digitalWrite(ONBOARD_LED, on);
  digitalWrite(LED_PIN, on);

  Serial.print("knob: ");
  Serial.print(analogRead(POT_PIN));
  Serial.print("    button: ");
  Serial.println(digitalRead(BUTTON_PIN) == LOW ? "PRESSED" : "up");
  delay(100);
}
