# Pulso

Versión personal modificada de [OpenStrap Edge](https://github.com/OpenStrap/edge)
(commit f1bfd8d), modificada el 26-12-2026. Licencia AGPL-3.0, como el original.
No es oficial ni está avalada por OpenStrap ni por WHOOP.

## Qué cambia

- Portada: la recuperación manda, con su nota dentro de un anillo grande; debajo, esfuerzo y sueño.
- Escala de 91 marcas para la recuperación, cifras en Newsreader (licencia OFL) y paleta cálida.
- Estrés del día: calma, activado y alto, minuto a minuto, comparado contigo mismo. Mide activación del cuerpo, no emociones, y no envía avisos (`lib/stress/activation.dart`).
- "¿Qué era?": un toque para decir si un momento activado fue estrés, café, calor u otra cosa.
- Tu plan de hoy: proteína que falta, días entrenados y hora límite para acostarte según lo primero de mañana.
- Diario: peso (con foto a la báscula, que el iPhone lee y tú confirmas), comidas y fotos por día. Las fotos no salen del teléfono ni van en la exportación .db.
- Icono propio.
- Tema casi negro, y modo oscuro por defecto (se puede cambiar en Ajustes).
- La app se llama "Pulso" en la pantalla de inicio.
- Compilación propia para iPhone (`.github/workflows/pulso-ios.yml`), sin claves privadas.

No se toca el Bluetooth, la base de datos ni los cálculos originales.
El estrés del día se calcula al abrir la pantalla con las curvas ya guardadas.

Si algún día la distribuyes, TRADEMARKS.md exige quitar también el nombre y el
logo de OpenStrap que siguen apareciendo dentro de la app.

