# Inicios de sesión

## Llaves de seguridad

Una llave de seguridad FIDO2 (YubiKey, Thetis o un modelo con huella dactilar como la YubiKey Bio)
puede iniciar su sesión, desbloquear la pantalla y aprobar `sudo` y las peticiones de administrador
en lugar de su contraseña:

```bash
ame security key
```

Elija **Add a fingerprint key** para un modelo con huella dactilar, de modo que la llave compruebe su
huella y no solo un toque. Antes, la llave necesita un PIN, y un modelo con huella dactilar, un dedo
registrado: configúrelos en Firefox, en `about:webauthn`, o con `ykman fido fingerprints add` en una
YubiKey Bio.
Registre una segunda llave de reserva. La llave o la contraseña, cualquiera de las dos por sí sola, basta: la
llave nunca es un paso más después de la contraseña.

En las pantallas de inicio de sesión y de bloqueo, escriba su contraseña como siempre: si es correcta, entra
al momento. Para usar la llave en su lugar, pulse Intro con el campo de la contraseña vacío: aparece *Toque su
llave de seguridad*, y un toque le da acceso. La misma línea sigue a una contraseña incorrecta cuando hay
conectada una llave registrada. Sin ninguna llave registrada conectada, nada la espera. `sudo` y las consolas
de texto piden primero la llave: con una llave registrada conectada muestran *Touch your security key* y
esperan el toque, o a que la llave se rinda, antes de la contraseña.

## Inicio de sesión con huella dactilar

En un equipo con lector de huellas, un dedo puede iniciar su sesión, desbloquear la pantalla y aprobar
`sudo` y las peticiones de administrador, y su contraseña sigue funcionando a la vez:

```bash
ame security fingerprint
```

**Add a finger** registra uno; registre un segundo de reserva. **Configuración › Sistema › Usuarios**
hace lo mismo en **Inicio de sesión con huella**. Dos cosas siguen pidiendo la contraseña: la frase
de contraseña del disco al arrancar, y el depósito de claves, que un inicio de sesión con el dedo deja
bloqueado hasta que una aplicación lo necesita. Los lectores que funcionan están en
[fprint.freedesktop.org](https://fprint.freedesktop.org/supported-devices.html).

## Control parental

Para la cuenta de un niño, conviértala en una cuenta estándar, no de administrador, en
**Configuración › Sistema › Usuarios**, y después abra **Control parental** desde la cuadrícula de
aplicaciones, o desde la página de esa cuenta en Configuración. Decide qué aplicaciones instaladas
puede abrir la cuenta, si puede instalar aplicaciones y hasta qué clasificación por edades y, desde
GNOME 50, cuánto tiempo al día puede usar el equipo y a partir de qué hora de la noche no puede.
Cuando se acaba el tiempo, la pantalla se bloquea.
