#include <Arduino.h>

static const uint8_t kPins[] = {2, 3, 4, 5, 6, 7};
static const size_t kNumPins = sizeof(kPins) / sizeof(kPins[0]);

void setup()
{
  Serial.begin(115200);
  delay(200);
  Serial.println("hola desde automodel");

  for (size_t i = 0; i < kNumPins; i++) {
    pinMode(kPins[i], OUTPUT);
    digitalWrite(kPins[i], LOW);
  }
}

static void sweepOnce(uint16_t stepDelayMs)
{
  for (size_t i = 0; i < kNumPins; i++) {
    digitalWrite(kPins[i], HIGH);
    delay(stepDelayMs);
    digitalWrite(kPins[i], LOW);
  }

  for (size_t i = kNumPins; i-- > 0;) {
    digitalWrite(kPins[i], HIGH);
    delay(stepDelayMs);
    digitalWrite(kPins[i], LOW);
  }
}

void loop()
{
  sweepOnce(120);
  Serial.println("hola desde automodel");
  delay(300);
}

