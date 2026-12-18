/*
  Air Synth  (W14)
  A one-voice French horn played with sensors on an ESP32.

  The ESP32 sends one line of five numbers, each 0-1000, at 115200 baud:

      pitch,bright,wobble,gate,octave
      e.g.  412,800,0,1000,0

    pitch    hand distance        -> which note plays (snapped to a pentatonic scale)
    gate     hand in range or not -> the note sounds only while a hand is over the sensor
    bright   light sensor         -> tone: dark = soft and round, light = brassy
    wobble   knob                 -> vibrato (how much, and how fast, the note wavers)
    octave   push button          -> jumps the note one octave up while pressed

  What you see is what you hear:
    height of the orb   = pitch (the note name is printed beside it)
    size                = loudness
    colour and glow     = tone brightness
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
final String[] LABELS = { "PITCH", "TONE", "VIBRATO", "GATE", "OCTAVE" };

// A minor pentatonic over two octaves, as MIDI note numbers.
final int[] SCALE = { 45, 48, 50, 52, 55, 57, 60, 62, 64, 67, 69 };
final String[] NOTE_NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };

Serial port;
boolean live = false;

float[] target = new float[CHANNELS];   // newest values, 0.0-1.0
float[] val = new float[CHANNELS];      // eased values

// ---------- the voice: a French horn ----------
// The horn is built from pure sine tones stacked on top of each other: the note
// itself plus its overtones. Three things make that stack sound like a horn:
//   1. Body: the overtones near BODY_HZ are the strongest whatever note is
//      played, and everything above fades quickly. That is the round, covered
//      colour of the horn's long tube and wide bell.
//   2. Bloom: when a note starts, the low overtones arrive first and the high
//      ones follow a moment later, so each note opens up. When it stops, the
//      high ones leave first. This is the main thing the ear hears as "brass".
//   3. Louder is brassier: the tone brightens as the note grows.
// It is one player, with no vibrato unless you turn the knob, in a hall.
final int PARTIALS = 16;
SinOsc[] horn = new SinOsc[PARTIALS];
Reverb hall;

// Knobs for the sound. Change these to taste.
final float HORN_VOLUME = 0.45;   // overall loudness, 0 to about 0.5
final float BODY_HZ     = 340;    // where the horn's tone is strongest
final float ATTACK_SEC  = 0.045;  // how fast the lowest tone of a note arrives
final float BLOOM       = 0.30;   // how much later each higher overtone arrives (0 = all at once)
final float RELEASE_SEC = 0.22;   // how long a note takes to fade
final float GLIDE_SEC   = 0.030;  // how long a slur between two notes takes
final float DRIFT       = 0.04;   // tiny human unsteadiness of pitch, in semitones (0 = none)
final float HALL_ECHO   = 0.22;   // amount of hall echo, 0 to 1

// The sound runs on its own fast clock (soundLoop, below), about 300 times a
// second, so loudness and pitch change smoothly instead of in 60 steps a second.
// draw() only says what it wants through these:
volatile float wantMidi = 57;       // the note to play
volatile float wantGate = 0;        // 1 = sound, 0 = silence
volatile float wantWobble = 0;      // knob, 0-1
volatile float wantBright = 0.6;    // light sensor, 0-1
// ...and soundLoop reports back what it is doing, for the picture:
volatile float freqNow = 220;
volatile float toneNow = 0;
volatile float vibratoDepth = 0;
float glideMidi = 57;

volatile float level = 0; // current loudness, 0.0-1.0 (eased, so notes fade in and out)
volatile float vibratoPhase = 0;
float demoBright = 0.6;
boolean latch = false;      // SPACE toggles: note stays on

void setup() {
  size(900, 700);
  colorMode(HSB, 360, 100, 100, 100);
  textFont(createFont("Monospaced", 14));

  for (int i = 0; i < PARTIALS; i++) {
    horn[i] = new SinOsc(this);
    horn[i].amp(0);
    horn[i].play();
  }
  try {
    hall = new Reverb(this);
    hall.room(0.85);
    hall.damp(0.7);
    hall.wet(HALL_ECHO);
    for (int i = 0; i < PARTIALS; i++) hall.process(horn[i]);
  }
  catch (Throwable t) {
    println("Hall echo is not available in this version of the Sound library. Playing without it.");
  }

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

  thread("soundLoop");          // start the sound's own fast clock
}

// How loud an overtone at this frequency is. Strongest at BODY_HZ, weaker
// below it, and fading above it: very fast when the tone is soft, less fast
// when it is brassy.
float hornGain(float hz, float tone) {
  if (hz > 8000) return 0;
  if (hz < BODY_HZ) return pow(hz / BODY_HZ, 1.3);
  return pow(BODY_HZ / hz, lerp(3.8, 1.9, tone));
}

// Runs for as long as the sketch does, on its own thread.
void soundLoop() {
  float[] gain = new float[PARTIALS];
  float[] env = new float[PARTIALS];    // each overtone has its own loudness curve
  int last = millis();
  while (true) {
    try {
      int now = millis();
      float dt = constrain((now - last) / 1000.0, 0.001, 0.05);
      last = now;
      float goal = wantGate;

      // A note that starts from silence begins on its own pitch; otherwise slur.
      if (env[0] < 0.02) glideMidi = wantMidi;
      glideMidi += (wantMidi - glideMidi) * (1 - exp(-dt / GLIDE_SEC));

      // Bloom: low overtones swell in first, high ones follow; highs fade first.
      for (int i = 0; i < PARTIALS; i++) {
        float seconds = (goal > env[i]) ? ATTACK_SEC * (1 + BLOOM * i) : RELEASE_SEC / (1 + 0.2 * i);
        env[i] += (goal - env[i]) * (1 - exp(-dt / seconds));
      }
      level = env[0];

      // Pitch: steady like a horn. The knob adds vibrato if you want it.
      vibratoDepth = wantWobble * 0.6;
      vibratoPhase += dt * (15 + wantWobble * 18);         // about 2 to 5 wavers a second
      float drift = (noise(now * 0.0012) - 0.5) * 2 * DRIFT;
      float hz = midiToFreq(glideMidi + sin(vibratoPhase) * vibratoDepth + drift);
      freqNow = hz;

      // Tone: the light sensor sets how brassy, and louder is brassier.
      float tone = constrain(wantBright * (0.45 + 0.55 * level), 0, 1);
      toneNow = tone;

      float sum = 0;
      for (int i = 0; i < PARTIALS; i++) {
        gain[i] = hornGain(hz * (i + 1), tone);
        sum += gain[i];
      }
      float scale = (sum > 0) ? HORN_VOLUME / sum : 0;
      for (int i = 0; i < PARTIALS; i++) {
        horn[i].freq(hz * (i + 1));
        horn[i].amp(scale * gain[i] * env[i]);
      }
      delay(3);
    }
    catch (Throwable t) {
      delay(20);   // never let a hiccup stop the sound
    }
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

  float goal = (latch || target[GATE] > 0.3) ? 1 : 0;

  // Hand the wishes to soundLoop, which makes the actual sound.
  wantMidi = midi;
  wantGate = goal;
  wantWobble = val[WOBBLE];
  wantBright = val[BRIGHT];
  float freq = freqNow;
  float tone = toneNow;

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

  drawHud(midi, freq, tone);
}

String noteName(int midi) {
  return NOTE_NAMES[midi % 12] + (midi / 12 - 1);
}

void drawHud(int midi, float freq, float tone) {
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
  text(noteName(midi) + "   " + nf(freq, 0, 1) + " Hz   tone " + int(tone * 100) + "%", 16, y0 + 78);
  textAlign(RIGHT, BASELINE);
  fill(0, 0, 60);
  text((latch ? "LATCHED   " : "") + (live ? "ESP32 connected" : "demo mode (mouse + keys)"), width - 16, y0 + 78);
}
