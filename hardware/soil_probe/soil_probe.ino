// Bench setup: analog soil probe signal on A0, shared ground, board-rated power.
// LunCoSim performs site-specific calibration. This sketch exposes raw ADC counts.
void setup() {
  Serial.begin(115200);
}

void loop() {
  Serial.println(analogRead(A0));
  delay(500);
}
