#include <Arduino.h>

static uint8_t builtinLedPin()
{
#if defined(LED_BUILTIN)
  return LED_BUILTIN;
#else
  return 2;
#endif
}

void setup()
{
  pinMode(builtinLedPin(), OUTPUT);
  Serial.begin(115200);
  delay(200);
  Serial.println("Hola mundo (ESP32) - PlatformIO");
}

void loop()
{
  digitalWrite(builtinLedPin(), HIGH);
  Serial.println("LED ON");
  delay(300);

  digitalWrite(builtinLedPin(), LOW);
  Serial.println("LED OFF");
  delay(300);
}

