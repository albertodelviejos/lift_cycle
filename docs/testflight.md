# Subir Lift Cycle a TestFlight

El workflow `.github/workflows/testflight.yml` ejecuta las pruebas Dart y SQL,
compila con Flutter 3.38.7 / Xcode 26.6 en macOS 26, firma un IPA y, si se solicita,
lo sube a App Store Connect. Guarda el IPA y los dSYM como artefactos durante 14 días.
Se ejecuta manualmente, no con cada push. No publica una versión en la App Store.

## Configuración inicial

El App ID y la ficha de App Store Connect deben usar **com.flutterlab.liftcycle**.
El App ID debe tener HealthKit habilitado. El proyecto contiene el target iOS
Runner; no contiene un target de Apple Watch para distribuir.

En GitHub → Settings → Environments, crear `testflight`. Añadir la variable:

| Variable | Contenido |
| --- | --- |
| `APPLE_TEAM_ID` | 3X7T7UA9D4 (FlutterLab OU) |

Y estos secretos (nunca subir los archivos al repo):

| Secreto | Contenido |
| --- | --- |
| `APPLE_CERT_P12` | Certificado **Apple Distribution con su clave privada**, exportado como `.p12` y codificado en base64 |
| `APPLE_CERT_PASSWORD` | Contraseña no vacía del `.p12` |
| `APPLE_PROVISIONING_PROFILE` | Perfil **App Store Connect** para el bundle ID, equipo y certificado anteriores; base64 del `.mobileprovision` |
| `APPLE_API_KEY` | Key ID de una API key de equipo de App Store Connect |
| `APPLE_API_ISSUER` | Issuer ID de la API key |
| `APPLE_API_KEY_P8` | Contenido íntegro del `.p8`, incluyendo encabezado y pie; sin codificar en base64 |

La API key debe tener acceso a la app y permiso para subir builds (Developer o
superior). Los tres secretos APPLE_API solo son necesarios cuando `upload=true`.
El certificado y perfil sí se necesitan para generar el IPA firmado.

Desde un Mac con los archivos, se pueden cargar sin pegarlos en el chat:

```sh
gh secret set APPLE_CERT_P12 --env testflight --repo albertodelviejos/lift_cycle < <(base64 -i distribution.p12)
gh secret set APPLE_CERT_PASSWORD --env testflight --repo albertodelviejos/lift_cycle
gh secret set APPLE_PROVISIONING_PROFILE --env testflight --repo albertodelviejos/lift_cycle < <(base64 -i appstore.mobileprovision)
gh secret set APPLE_API_KEY_P8 --env testflight --repo albertodelviejos/lift_cycle < AuthKey_KEYID.p8
gh secret set APPLE_API_KEY --env testflight --repo albertodelviejos/lift_cycle
gh secret set APPLE_API_ISSUER --env testflight --repo albertodelviejos/lift_cycle
gh variable set APPLE_TEAM_ID --env testflight --repo albertodelviejos/lift_cycle --body 3X7T7UA9D4
```

El pipeline comprueba equipo, bundle ID, caducidad, tipo de perfil y HealthKit.
Instala la firma en un keychain temporal y la elimina incluso si falla el build.
Las claves no se incluyen en los artefactos.

## Primera ejecución

1. Aplicar primero la migración de datos documentada en el README. Este workflow
   no modifica Supabase: el nuevo cliente depende de esas funciones SQL.
2. Subir estos cambios a GitHub y llevar el workflow a la rama por defecto para
   que aparezca la opción **Run workflow**.
3. Abrir Actions → TestFlight → Run workflow. Elegir una versión `MAJOR.MINOR.PATCH`
   válida para la ficha existente y un build entero de 1 a 9999 superior al último
   enviado. Por defecto `upload=false`: permite revisar el IPA antes de subirlo.
4. Para subir, ejecutar con `upload=true`. Si ya se subió ese build, usar un número
   nuevo; GitHub **Re-run** conserva los inputs y Apple rechazará un duplicado.
5. Tras la subida, esperar el procesamiento de Apple en App Store Connect →
   TestFlight. Completar la declaración de cifrado si Apple la solicita y asignar
   el build a un grupo de testers. Los testers externos pueden requerir Beta Review.

También se puede ejecutar con GitHub CLI una vez instalado el workflow:

```sh
gh workflow run testflight.yml --repo albertodelviejos/lift_cycle --ref main \
  -f version=1.0.1 -f build_number=2 -f upload=true
```

El `ios/Podfile.lock` está actualizado con la resolución del primer build firmado
correcto (1.0.1, build 14). Conservarlo actualizado al cambiar dependencias iOS.

## Validación local disponible en Linux

```sh
bash -n scripts/testflight.sh
python3 -m unittest discover -s scripts -p 'test_*.py'
make check
```

La compilación y firma reales requieren el runner macOS y las credenciales Apple;
estas comprobaciones no acreditan que un IPA se haya subido.

Fuentes oficiales: [firma en GitHub Actions](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications),
[release iOS de Flutter](https://docs.flutter.dev/deployment/ios),
[SDK mínimo de Apple](https://developer.apple.com/news/?id=ueeok6yw),
[subida a App Store Connect](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds).

## Reutilización de FlutterLab

Los nombres de secretos coinciden con `FlutterLabTeam/orbits`. El certificado
Apple Distribution y la API key de equipo pueden reutilizarse si permiten
esta app. El perfil de ORBITS (`ie.orbits.app`) **no sirve** para Lift Cycle: se
necesita uno para `com.flutterlab.liftcycle`, con HealthKit.

GitHub no permite descargar los valores de secretos existentes. Deben cargarse
desde los archivos originales o el gestor de secretos del equipo. Este repo
pertenece a `albertodelviejos`, por lo que no hereda los secretos ni el runner
privado de la organización FlutterLabTeam. El pipeline usa un runner macOS
hospedado y fija un Xcode estable, evitando depender del runner de ORBITS.

## Subida 1.1.0 (17)

Versión **1.1.0 (17)** enviada el 23/09/2026, con alimentación y escáner OAuth.
[Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/35890099610):
pruebas, compilación y firma correctas; Apple confirmó `UPLOAD SUCCEEDED`.
`ios/Podfile.lock` procede del artefacto firmado de esa ejecución. El procesamiento
y la disponibilidad para testers se gestionan después en App Store Connect.

## Subida 1.2.0 (18)

**1.2.0 (18)** enviada el 23/09/2026: creador de dieta con formulario, chat semanal,
propuestas revisables y ajuste calculado de raciones.
[Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/35895646147):
Apple confirmó `UPLOAD SUCCEEDED`. Sin nuevas dependencias nativas respecto al build 17.

## Subida 1.5.0 (21)

Enviada el 24/09/2026: adaptación del menú al objetivo calculado a partir del
progreso, explicación del origen del objetivo y protección de días registrados.
[Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/35976171744),
código `add9350`: comprobaciones, firma y compilación correctas. Apple confirmó
`UPLOAD SUCCEEDED` a las 08:44 UTC. El procesamiento posterior depende de Apple.
La advertencia de versión mínima de iOS para primavera de 2027 sigue siendo
no bloqueante; no hay nuevas dependencias nativas.

## Subida 1.6.0 (22)

Enviada el 24/09/2026: el apartado Alimentación muestra el menú y sus macros
para el día seleccionado, hoy por defecto, con acceso al detalle de cada comida.
[Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/36018636448):
Apple confirmó `UPLOAD SUCCEEDED` a las 15:22 UTC. El procesamiento posterior
depende de Apple. Sin nuevas dependencias nativas.

## Subida 1.7.0 (23)

Enviada el 24/09/2026: incluye rachas consecutivas de entreno y registro de comidas,
más recordatorios locales optativos a las 20:00 y 21:00. [Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/36022701934);
las comprobaciones, compilación y firma pasaron, y Apple confirmó `UPLOAD SUCCEEDED`.
El procesamiento y la disponibilidad para testers dependen de Apple. `ios/Podfile.lock`
se actualizó con las nuevas dependencias iOS.

## App de Apple Watch (desde 1.8.0)

El IPA incluye `LiftCycleWatch` (`com.flutterlab.liftcycle.watchkitapp`, watchOS 10+),
embebida en `Runner.app/Watch`. Su perfil de App Store lo obtiene
`scripts/ensure_watch_profile.py` con la API key del pipeline: reutiliza un perfil
activo «Lift Cycle Watch App Store…» firmado con el mismo certificado o crea uno.
Si la API key perdiera acceso a Certificates, Identifiers & Profiles, crea el perfil
a mano y guárdalo en base64 en el secreto `APPLE_WATCH_PROVISIONING_PROFILE`.

El target se genera con `ruby scripts/add_watch_target.rb` (gema `xcodeproj`); el
script es idempotente y mantiene fuera del Watch los ajustes de iOS que este
proyecto define a nivel de proyecto. El workflow `watch-build.yml` compila sin
firmar para detectar errores de Swift que las comprobaciones de Linux no ven.
Build firmado verificado el 25/09/2026 (1.8.0 build 24, sin subir).

## Subida 1.8.0 (25)

Chat de comidas, entrenos sin cobertura con borrador y cola, temporizador de
descanso con notificación, sugerencia de progresión, programa inicial para cuentas
nuevas, repetir comidas del día anterior, icono propio y la primera app de Apple
Watch. [Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/36148584201):
`UPLOAD SUCCEEDED`, Delivery UUID f824f4eb-b86f-4716-8eec-9c3fb081e7eb. El build 24
se firmó pero Apple lo rechazó al subir por faltar las frases de Salud en el
Info.plist del Watch; nunca llegó a TestFlight.
