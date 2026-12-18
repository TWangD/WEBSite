/*
  Air Synth  (W14)
  A French horn played with sensors on an ESP32.
  The sound is real French horn recordings, one for each note.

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

  Needs the "data" folder that comes with this sketch (16 files, horn_45.wav to
  horn_81.wav). It must sit inside the AirSynth folder, next to this file.
  The recordings are from the VSCO 2 Community Edition orchestra (Creative
  Commons Zero, free to use), trimmed and tuned so each one loops smoothly.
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

// ---------- the voice: a real French horn ----------
// Every note the instrument can play has its own recording of a real French
// horn holding that note (data/horn_<note number>.wav). All sixteen play all
// the time, silently, in a loop. To play a note, its recording is turned up;
// to change note, one fades out while the next fades in, like a player
// slurring from one note to the next.
final int[] HORN_NOTES = { 45, 48, 50, 52, 55, 57, 60, 62, 64, 67, 69, 72, 74, 76, 79, 81 };
SoundFile[] horn = new SoundFile[HORN_NOTES.length];
LowPass mute;                       // softens the tone when the light sensor is dark
boolean filesMissing = false;       // true if the data folder was not found

// Knobs for the sound. Change these to taste.
final float HORN_VOLUME   = 0.8;    // overall loudness, 0 to 1
final float ATTACK_SEC    = 0.05;   // how fast a note swells in from silence
final float RELEASE_SEC   = 0.28;   // how long a note takes to fade out
final float SLUR_SEC      = 0.035;  // how fast one note hands over to the next
final float VIBRATO_MAX   = 0.5;    // vibrato with the knob fully up, in semitones
final float DARK_HZ       = 700;    // tone with the light sensor covered (lower = more muffled)
final float BRIGHT_HZ     = 9000;   // tone in full light (the recording as it is)

// The sound runs on its own fast clock (soundLoop, below), about 300 times a
// second, so loudness changes smoothly instead of in 60 steps a second.
// draw() only says what it wants through these:
volatile float wantMidi = 57;       // the note to play
volatile float wantGate = 0;        // 1 = sound, 0 = silence
volatile float wantWobble = 0;      // knob, 0-1
volatile float wantBright = 0.6;    // light sensor, 0-1
// ...and soundLoop reports back what it is doing, for the picture:
volatile float freqNow = 220;
volatile float toneNow = 0;
volatile float vibratoDepth = 0;

volatile float level = 0; // current loudness, 0.0-1.0 (eased, so notes fade in and out)
volatile float vibratoPhase = 0;
float demoBright = 0.6;
boolean latch = false;      // SPACE toggles: note stays on

void setup() {
  size(900, 700);
  colorMode(HSB, 360, 100, 100, 100);
  textFont(createFont("Monospaced", 14));

  for (int i = 0; i < HORN_NOTES.length; i++) {
    String name = "horn_" + HORN_NOTES[i] + ".wav";
    if (!new java.io.File(dataPath(name)).exists()) {
      filesMissing = true;
      println("Missing sound file: " + dataPath(name));
      continue;
    }
    horn[i] = new SoundFile(this, name);
    horn[i].amp(0);
    horn[i].loop();
    horn[i].amp(0);
  }
  if (filesMissing) {
    println("Put the data folder (horn_45.wav to horn_81.wav) inside the AirSynth folder, next to AirSynth.pde.");
  }
  try {
    mute = new LowPass(this);
    for (int i = 0; i < HORN_NOTES.length; i++) {
      if (horn[i] != null) mute.process(horn[i], BRIGHT_HZ);
    }
  }
  catch (Throwable t) {
    mute = null;
    println("The tone filter is not available in this version of the Sound library. The light sensor will not change the tone.");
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

// Which recording belongs to this note number.
int hornIndex(float midi) {
  int best = 0;
  for (int i = 1; i < HORN_NOTES.length; i++) {
    if (abs(HORN_NOTES[i] - midi) < abs(HORN_NOTES[best] - midi)) best = i;
  }
  return best;
}

// Runs for as long as the sketch does, on its own thread.
void soundLoop() {
  float[] env = new float[HORN_NOTES.length];   // loudness of each recording, 0-1
  float lastCutoff = 0;
  int last = millis();
  while (true) {
    try {
      int now = millis();
      float dt = constrain((now - last) / 1000.0, 0.001, 0.05);
      last = now;

      int current = hornIndex(wantMidi);
      boolean on = wantGate > 0.5;
      boolean fromSilence = (level - env[current]) < 0.05;   // no other note is still sounding

      // Loudness: the current note's recording swells in, all others fade out.
      // While the gate stays on, a change of note is a quick crossfade (a slur).
      float sum = 0;
      for (int i = 0; i < env.length; i++) {
        float goal = (on && i == current) ? 1 : 0;
        float seconds;
        if (goal > env[i]) seconds = fromSilence ? ATTACK_SEC : SLUR_SEC;
        else seconds = on ? SLUR_SEC : RELEASE_SEC;
        env[i] += (goal - env[i]) * (1 - exp(-dt / seconds));
        if (env[i] < 0.0005) env[i] = 0;
        sum += env[i];
      }
      level = constrain(sum, 0, 1);

      // Pitch: the recordings are already in tune. The knob adds vibrato by
      // playing them a touch faster and slower.
      vibratoDepth = wantWobble * VIBRATO_MAX;
      vibratoPhase += dt * (28 + wantWobble * 6);          // about 5 wavers a second
      float bend = sin(vibratoPhase) * vibratoDepth;       // in semitones
      float speed = pow(2, bend / 12.0);
      freqNow = midiToFreq(HORN_NOTES[current] + bend);

      // Tone: the light sensor opens or closes a filter, like a hand in the bell.
      float tone = constrain(wantBright * (0.45 + 0.55 * level), 0, 1);
      toneNow = tone;
      float cutoff = DARK_HZ * pow(BRIGHT_HZ / DARK_HZ, tone);
      if (mute != null && abs(cutoff - lastCutoff) > lastCutoff * 0.01) {
        mute.freq(cutoff);
        lastCutoff = cutoff;
      }

      for (int i = 0; i < env.length; i++) {
        if (horn[i] == null) continue;
        horn[i].amp(HORN_VOLUME * env[i]);
        if (env[i] > 0) horn[i].rate(speed);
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
    println("From the board: " + line);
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
    println("Encountered error: " + e);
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

  if (filesMissing) {
    fill(0, 80, 100);
    textAlign(CENTER, CENTER);
    text("Sound files not found. Put the \"data\" folder inside the AirSynth folder.", width / 2, 30);
  }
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
