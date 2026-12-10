/*
  Touch Bloom  (W12)
  A flower of light controlled by four values from the ESP32.

    touch pad 1        -> number of petals
    touch pad 2        -> colour
    ultrasonic sensor  -> size of the bloom and length of the trails
                          (hand close: small bloom, long trails)
    light sensor       -> spin speed and twist (cover it to make it whirl)

  The ESP32 sends lines like "0,1000,412,87" at 115200 baud,
  every value between 0 and 1000.

  No board plugged in? The sketch runs in demo mode:
    mouse left/right = pad 1, hold the mouse button = pad 2,
    mouse up/down = distance, hold any key = cover the light sensor.
*/

import processing.serial.*;

// -1 picks the last port in the list (usually the ESP32).
// If that is the wrong one, look at the list printed in the console
// and put its number here.
final int PORT_INDEX = -1;
final int BAUD = 115200;

final int CHANNELS = 4;
final String[] LABELS = { "PAD 1  petals", "PAD 2  colour", "DISTANCE  size", "SHADE  spin" };

Serial port;
boolean live = false;

float[] target = new float[CHANNELS];   // newest values, 0.0-1.0
float[] val = new float[CHANNELS];      // eased values used for drawing

float angle = 0;

void setup() {
  size(900, 900);
  colorMode(HSB, 360, 100, 100, 100);
  background(0);
  textFont(createFont("Monospaced", 14));

  String[] ports = Serial.list();
  println("Serial ports:");
  printArray(ports);
  if (ports.length > 0) {
    int index = (PORT_INDEX >= 0 && PORT_INDEX < ports.length) ? PORT_INDEX : ports.length - 1;
    try {
      port = new Serial(this, ports[index], BAUD);
      port.bufferUntil('\n');
      live = true;
      println("Listening on " + ports[index]);
    }
    catch (Exception e) {
      println("Could not open " + ports[index] + ". Running in demo mode.");
      println("(Close the Arduino Serial Monitor: only one program can use the port.)");
    }
  } else {
    println("No serial ports found. Running in demo mode.");
  }
}

void serialEvent(Serial p) {
  try {
    String line = p.readStringUntil('\n');
    if (line == null) return;
    String[] parts = split(trim(line), ',');
    if (parts.length < CHANNELS) return;

    for (int i = 0; i < CHANNELS; i++) {
      float v = float(parts[i]);
      if (Float.isNaN(v)) return;
      target[i] = constrain(v / 1000.0, 0, 1);
    }
  }
  catch (Exception e) {
    // A garbled line now and then is normal. Skip it.
  }
}

void demoInput() {
  target[0] = constrain(mouseX / (float) width, 0, 1);
  target[1] = mousePressed ? 1 : 0;
  target[2] = constrain(1 - mouseY / (float) height, 0, 1);
  target[3] = keyPressed ? 1 : 0;
}

void draw() {
  if (!live) demoInput();
  for (int i = 0; i < CHANNELS; i++) {
    val[i] = lerp(val[i], target[i], 0.12);
  }

  float petalsF = lerp(3, 24, val[0]);
  int petals = round(petalsF);
  float spin = lerp(0.003, 0.09, val[3]);
  float twist = lerp(0.0, 0.9, val[3]);
  float hue = lerp(190, 400, val[1]) % 360;
  float bloom = lerp(0.45, 1.0, val[2]);
  float fade = lerp(4, 30, val[2]);     // low = long trails

  // Fade the last frame instead of clearing it, which leaves trails.
  noStroke();
  fill(0, 0, 0, fade);
  rect(0, 0, width, height);

  angle += spin;

  pushMatrix();
  translate(width / 2, height / 2 - 30);
  blendMode(ADD);
  int rings = 4;
  for (int r = 0; r < rings; r++) {
    float ringT = r / (float) (rings - 1);
    float radius = lerp(60, 330, ringT) * bloom;
    float petalLen = lerp(50, 120, ringT) * bloom;
    float petalWid = petalLen * lerp(0.5, 0.22, val[0]);
    float ringAngle = angle * (r % 2 == 0 ? 1 : -0.6) + ringT * twist * TWO_PI;
    float breathe = 1 + 0.08 * sin(frameCount * 0.04 + r);

    for (int i = 0; i < petals; i++) {
      float a = ringAngle + TWO_PI * i / petals;
      pushMatrix();
      rotate(a);
      translate(radius * breathe, 0);
      fill((hue + ringT * 50 + i * 2) % 360, lerp(55, 90, val[1]), 100, 22);
      ellipse(0, 0, petalLen, petalWid);
      fill((hue + ringT * 50) % 360, 20, 100, 60);
      ellipse(petalLen * 0.5, 0, 5, 5);
      popMatrix();
    }
  }
  blendMode(BLEND);
  popMatrix();

  drawHud();
}

void drawHud() {
  float h = 64;
  float y = height - h;
  noStroke();
  fill(0, 0, 6);
  rect(0, y, width, h);

  float colW = width / (float) CHANNELS;
  for (int i = 0; i < CHANNELS; i++) {
    float x = i * colW + 20;
    float w = colW - 40;
    fill(0, 0, 60);
    textAlign(LEFT, BASELINE);
    text(LABELS[i], x, y + 24);
    fill(0, 0, 20);
    rect(x, y + 36, w, 10, 5);
    fill(45, 70, 100);
    rect(x, y + 36, w * val[i], 10, 5);
  }

  fill(0, 0, 60);
  textAlign(RIGHT, BASELINE);
  text(live ? "ESP32 connected" : "demo mode (mouse)", width - 20, 24);
}
