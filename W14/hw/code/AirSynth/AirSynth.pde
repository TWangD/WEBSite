/*
  Air Synth  (W14)
  A one-voice synthesizer played with sensors on an ESP32.

  The ESP32 sends one line of five numbers, each 0-1000, at 115200 baud:

      pitch,bright,wobble,gate,octave
      e.g.  412,800,0,1000,0

    pitch    hand distance        -> which note plays (snapped to a pentatonic scale)
    gate     hand in range or not -> the note sounds only while a hand is over the sensor
    bright   light sensor         -> filter: dark = muffled, light = bright and buzzy
    wobble   knob                 -> vibrato (how much, and how fast, the note wavers)
    octave   push button          -> jumps the note one octave up while pressed

  What you see is what you hear:
    height of the orb   = pitch (the note name is printed beside it)
    size                = loudness
    colour and glow     = filter brightness
    wavy outline        = vibrato

  No board plugged in? Demo mode:
    mouse up/down = pitch, mouse left/right = vibrato,
    hold the mouse button = play, UP/DOWN arrow keys = brightness,
    hold O = octave up.

  With or without the board: press SPACE to latch the note on or off.
  Handy for a drone, and for testing when the distance sensor misbehaves.

  Needs the Sound library: Sketch > Import Library > Manage Libraries > "Sound".
*/

import processing.serial.*;
import processing.sound.*;

// -1 picks the last port in the list. If that is the wrong one, read the
// list printed in the console and put its number here.
final int PORT_INDEX = -1;
final int BAUD = 115200;

final int CHANNELS = 5;
final int PITCH = 0, BRIGHT = 1, WOBBLE = 2, GATE = 3, OCTAVE = 4;
final String[] LABELS = { "PITCH", "BRIGHT", "VIBRATO", "GATE", "OCTAVE" };

// A minor pentatonic over two octaves, as MIDI note numbers.
final int[] SCALE = { 45, 48, 50, 52, 55, 57, 60, 62, 64, 67, 69 };
final String[] NOTE_NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };

Serial port;
boolean live = false;

float[] target = new float[CHANNELS];   // newest values, 0.0-1.0
float[] val = new float[CHANNELS];      // eased values

SawOsc saw;       // the main voice
SinOsc sub;       // a soft octave below, for body
LowPass filter;

float level = 0;          // current loudness, 0.0-1.0 (eased, so notes fade in and out)
float vibratoPhase = 0;
float demoBright = 0.6;
boolean latch = false;      // SPACE toggles: note stays on

void setup() {
  size(900, 700);
  colorMode(HSB, 360, 100, 100, 100);
  textFont(createFont("Monospaced", 14));

  saw = new SawOsc(this);
  sub = new SinOsc(this);
  filter = new LowPass(this);
  saw.amp(0);
  sub.amp(0);
  saw.play();
  sub.play();
  filter.process(saw);
  filter.freq(800);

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
  target[PITCH] = constrain(1 - mouseY / (float) height, 0, 1);
  target[WOBBLE] = constrain(map(mouseX, 100, width - 60, 0, 1), 0, 1);
  target[GATE] = mousePressed ? 1 : 0;
  if (keyPressed && key == CODED) {
    if (keyCode == UP) demoBright = min(1, demoBright + 0.01);
    if (keyCode == DOWN) demoBright = max(0, demoBright - 0.01);
  }
  target[BRIGHT] = demoBright;
  target[OCTAVE] = (keyPressed && (key == 'o' || key == 'O')) ? 1 : 0;
}

void keyPressed() {
  if (key == ' ') latch = !latch;
}

float midiToFreq(float midi) {
  return 440.0 * pow(2, (midi - 69) / 12.0);
}

void draw() {
  if (!live) demoInput();
  for (int i = 0; i < CHANNELS; i++) {
    val[i] = lerp(val[i], target[i], 0.2);
  }

  // ---------- sound ----------
  int step = constrain(int(val[PITCH] * SCALE.length), 0, SCALE.length - 1);
  int midi = SCALE[step] + (target[OCTAVE] > 0.5 ? 12 : 0);

  vibratoPhase += 0.25 + val[WOBBLE] * 0.3;              // about 2 to 5 wobbles a second
  float vibratoDepth = val[WOBBLE] * 0.6;                // up to 0.6 of a semitone
  float freq = midiToFreq(midi + sin(vibratoPhase) * vibratoDepth);

  float cutoff = 200 * pow(30, val[BRIGHT]);             // 200 Hz (dark) to 6000 Hz (bright)

  float goal = (latch || target[GATE] > 0.3) ? 1 : 0;
  level = lerp(level, goal, goal > level ? 0.25 : 0.06); // quick attack, slow release

  saw.freq(freq);
  saw.amp(level * 0.5);
  sub.freq(freq / 2);
  sub.amp(level * 0.25);
  filter.freq(cutoff);

  // ---------- picture ----------
  noStroke();
  fill(230, 40, 8, 25);            // fade the last frame for a soft trail
  rect(0, 0, width, height);

  float top = 70, bottom = height - 130;

  // One line per note of the scale, like a ladder.
  for (int i = 0; i < SCALE.length; i++) {
    float y = map(i + 0.5, 0, SCALE.length, bottom, top);
    boolean current = (i == step);
    stroke(0, 0, current ? 70 : 22);
    strokeWeight(current ? 2 : 1);
    line(60, y, width - 20, y);
    noStroke();
    fill(0, 0, current ? 95 : 45);
    textAlign(LEFT, CENTER);
    text(noteName(SCALE[i] + (target[OCTAVE] > 0.5 ? 12 : 0)), 16, y);
  }

  // The orb.
  float x = (60 + width - 20) / 2.0;               // centred on the ladder
  float y = map(step + 0.5, 0, SCALE.length, bottom, top);
  float hue = lerp(250, 40, val[BRIGHT]);          // dark = blue, bright = warm yellow
  float radius = 26 + level * 60;

  blendMode(ADD);
  noStroke();
  for (int g = 4; g >= 1; g--) {                   // glow grows with brightness
    fill(hue, 70, 100, 4 + val[BRIGHT] * 8);
    ellipse(x, y, radius * 2 + g * 26 * (0.3 + val[BRIGHT]), radius * 2 + g * 26 * (0.3 + val[BRIGHT]));
  }
  blendMode(BLEND);

  fill(hue, 75, 35 + level * 65);
  stroke(hue, 40, 100);
  strokeWeight(2);
  beginShape();                                    // outline wavers with the vibrato
  for (int i = 0; i < 60; i++) {
    float a = TWO_PI * i / 60;
    float r = radius + sin(a * 6 + vibratoPhase) * vibratoDepth * 18;
    vertex(x + cos(a) * r, y + sin(a) * r);
  }
  endShape(CLOSE);

  drawHud(midi, freq, cutoff);
}

String noteName(int midi) {
  return NOTE_NAMES[midi % 12] + (midi / 12 - 1);
}

void drawHud(int midi, float freq, float cutoff) {
  float h = 100;
  float y0 = height - h;
  noStroke();
  fill(230, 30, 6);
  rect(0, y0, width, h);

  float colW = width / (float) CHANNELS;
  for (int i = 0; i < CHANNELS; i++) {
    float x = i * colW + 16;
    float w = colW - 32;
    fill(0, 0, 60);
    textAlign(LEFT, BASELINE);
    text(LABELS[i], x, y0 + 26);
    fill(0, 0, 20);
    rect(x, y0 + 36, w, 10, 5);
    fill(45, 70, 100);
    rect(x, y0 + 36, w * val[i], 10, 5);
  }

  fill(0, 0, 80);
  textAlign(LEFT, BASELINE);
  text(noteName(midi) + "   " + nf(freq, 0, 1) + " Hz   filter " + int(cutoff) + " Hz", 16, y0 + 78);
  textAlign(RIGHT, BASELINE);
  fill(0, 0, 60);
  text((latch ? "LATCHED   " : "") + (live ? "ESP32 connected" : "demo mode (mouse + keys)"), width - 16, y0 + 78);
}
