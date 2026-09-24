# Alimentación

## Implementado

- Pestaña Food → Alimentación. Ajustes sigue accesible desde Inicio.
- Diario por fecha local, comidas, cantidades, kcal/P/C/G, objetivos con vigencia,
  edición, copia a otra fecha y alimentos reutilizables. Se puede guardar una
  comida registrada como alimento. Comas decimales admitidas.
- Menú semanal (icono calendario), recetas por ingredientes/raciones y peso final
  cocinado opcional. Registrar una comida planificada permite ajustar la ración;
  planificar no suma ingesta. El ID del plan evita duplicar su registro. Se puede
  editar la planificación y copiar el menú a otra semana sin duplicarlo al reintentar.
- Lista de compra calculada para la semana, suma por nombre y unidad, marcado
  persistente y artículos manuales. Cambiar una cantidad vuelve a dejarla pendiente.
- Catálogo Open Food Facts por nombre/marca y cámara para códigos de barras, con
  entrada manual alternativa. Solo se importan productos con los cuatro valores
  nutricionales. El usuario revisa etiqueta, unidad y valores antes de guardar.
- Fotos de platos o etiquetas desde cámara/galería. Ingredientes editables,
  eliminación y adición manual antes de confirmar. Registro de todos los ingredientes
  en una única transacción, con IDs estables en reintentos y origen IA conservado.
- Evolución de peso y revisión de objetivos experimental y voluntaria. El motor
  requiere 21 días consecutivos completos, 10 pesajes que cubran al menos 19 días,
  y un objetivo manual inicial. Pausa ante datos insuficientes, ingestas extremas,
  cambios bruscos o ruido excesivo. No usa las kcal del entrenamiento/reloj.
- Privacidad por usuario mediante RLS, borrado en cascada al eliminar la cuenta,
  snapshots de nutrientes para preservar el histórico y paginación de históricos.

## Estado del servidor y configuración

Desplegado el 23 de septiembre de 2026 en `nfksfgmglsnvdjvllrdc` (lift_cycle).
Las cuatro migraciones siguientes se aplicaron en una única transacción y quedaron
registradas en `supabase_migrations.schema_migrations` con las versiones
`20260923150000`, `20260923160000`, `20260923170000` y `20260923180000`.
Las RPC previas `complete_workout` y `change_weight_units` ya estaban presentes.

Se verificaron las 10 tablas de alimentación con RLS habilitado. La función
`nutrition-assistant` está ACTIVE, versión 6, con verificación JWT habilitada:
OPTIONS devuelve 200 y POST sin credenciales devuelve 401. La versión inicial utilizaba una clave API. Ahora existe un puente OAuth
instalado en `openhands`; véase la sección siguiente para su estado y operación.

Migraciones aplicadas:

1. `20260923_150000_nutrition.sql`
2. `20260923_160000_meal_planning.sql`
3. `20260923_170000_nutrition_capture.sql`
4. `20260923_180000_nutrition_reviews.sql`

Para volver a desplegar `supabase/functions/nutrition-assistant/index.ts` en el mismo
proyecto Supabase desde una sesión autenticada de Supabase CLI:

```sh
supabase functions deploy nutrition-assistant --project-ref nfksfgmglsnvdjvllrdc
```

Alternativa de pago por uso (actualmente se usa OAuth): configurar
`OPENAI_API_KEY` como secreto de Edge Functions mediante el panel de
Supabase o un fichero local excluido de Git. Nunca incluirla en Flutter ni en el
repositorio. El modelo predeterminado es `gpt-4.1-mini`; puede cambiarse con el
secreto `NUTRITION_VISION_MODEL` a un modelo compatible con imágenes y Structured
Outputs. La función valida el JWT en Auth, limita tamaño/formato, valida la salida
numérica y permite hasta 20 intentos de análisis por usuario/día UTC. Los intentos
fallidos tras reservar cuota también cuentan. Ajustar este límite y el presupuesto
del proveedor según uso real. El catálogo no requiere clave de OpenAI.

En modo API las fotos se envían a OpenAI con `store:false`. En modo OAuth se
procesan mediante Codex CLI con sesiones efímeras y archivos temporales que se
borran al terminar. No se suben a Storage ni se guardan con el diario. Se muestra el envío en la interfaz. Esto no constituye una promesa
sobre retención operativa del proveedor.

Nuevas dependencias directas: `image_picker` y `mobile_scanner`. Los permisos de
cámara/fototeca están declarados. Ejecutar `flutter pub get` y `pod install` en la
máquina de release para actualizar los pods antes de la compilación iOS. El
Podfile.lock está actualizado con la compilación firmada 1.1.0 (17) de macOS.

## Puente OAuth en openhands

El servicio `lift-cycle-nutrition.service` está instalado y habilitado en
`openhands` (192.168.1.210). Ejecuta `/opt/lift-cycle-nutrition/server.py`, basado
únicamente en la biblioteca estándar de Python, y escucha en `127.0.0.1:8787`.
Tailscale Funnel publica HTTPS en `https://openhands.taild59cf9.ts.net`.

Supabase tiene `NUTRITION_BRIDGE_URL` (incluye `/v1/responses`) y
`NUTRITION_BRIDGE_TOKEN`. El segundo es un secreto aleatorio independiente del
OAuth, guardado también en `/etc/lift-cycle-nutrition.env` con permisos 0600.
El token OAuth nunca se envía a Supabase ni a Flutter. La función conserva la
validación de usuario, la cuota diaria y la validación numérica del resultado.
Cuando se configura el puente, un fallo no deriva a la API de pago.

Codex CLI 0.156.1 reutiliza el inicio de sesión ChatGPT de root en esta máquina.
El servicio comparte esa sesión y depende de que siga vigente; cerrar sesión en
Codex afecta al escáner. No se copia `auth.json`. Para fotos el modelo lo selecciona Codex por defecto; el creador usa
`gpt-6-luna` con razonamiento bajo para limitar la latencia.
`NUTRITION_VISION_MODEL` solo aplica al modo API.
Se omiten configuración personal y reglas; se desactivan shell, navegación,
apps, plugins, hooks, subagentes e imágenes generadas; sandbox de solo lectura.
El proceso no recibe el secreto del puente. Una foto a la vez, máximo 5 MB,
timeout de 50 segundos, sin cola. Al estar ocupado, la app recibe un error y
puede reintentar. Consumo sujeto a los límites de la cuenta ChatGPT.

Operación (no mostrar el fichero de secretos en logs o chat):

```sh
systemctl status lift-cycle-nutrition
systemctl restart lift-cycle-nutrition
tailscale funnel status
# Actualizar el worker desde el repositorio:
install -m 644 scripts/nutrition_bridge/server.py /opt/lift-cycle-nutrition/server.py
systemctl restart lift-cycle-nutrition
# Pruebas sin consumir la suscripción:
python3 -m unittest discover -s scripts/nutrition_bridge -v
npx --yes deno test --allow-env supabase/functions/nutrition-assistant/index_test.ts
```

Verificación local real: etiqueta sintética de yogur por 100 g, 63 kcal,
3.8 g de proteína, 4.7 g de carbohidratos y 3.5 g de grasa; lectura correcta
mediante OAuth en unos 8 segundos. Tests: autenticación del puente, tamaños,
concurrencia, aislamiento de la invocación, borrado temporal y validación Edge.
Verificación externa completada: función desplegada ACTIVE versión 3, usuario
temporal autenticado → Supabase → HTTPS Funnel → Codex OAuth → valores correctos
de la etiqueta, en 9.9 segundos. POST público sin secreto devuelve 401. Los
usuarios temporales se eliminaron tras las pruebas. Hubo errores de conexión
durante la propagación inicial del DNS, ya resueltos. Falta probar una foto real
de un plato desde un dispositivo; esta etiqueta no valida la precisión de
estimaciones de cantidades o ingredientes.

Fuentes: [Codex en automatización](https://learn.chatgpt.com/docs/non-interactive-mode),
[configuración](https://learn.chatgpt.com/docs/config-file/config-reference),
[Tailscale Funnel](https://tailscale.com/docs/features/tailscale-funnel).

## Alcance del ajuste experimental

Es un estimador propio, no el algoritmo de MacroFactor ni un modelo clínicamente
validado. Usa una regresión lineal de peso en 21 días y la aproximación de 7700
kcal/kg para balance energético. Líquidos, glucógeno y composición corporal pueden
sesgarlo. Mantiene proteína y grasa, ajusta carbohidratos y limita cada propuesta
a ±150 kcal, con guardas de producto de 1500–5000 kcal (no rangos individualizados).
El ritmo se limita al menor entre lo elegido, 0.5% del peso semanal y distancia
al objetivo. Se requiere aceptación explícita; no cambia metas en segundo plano.
Solo se acepta una revisión cada siete días, con transacción e idempotencia.
El usuario puede mantener objetivos manuales. Requiere evaluación longitudinal
antes de considerarlo calibrado o equivalente a una herramienta comercial.

## Comprobaciones

```sh
make check
scripts/test_database.sh
npx --yes deno test --allow-env supabase/functions/nutrition-assistant/index_test.ts
```

Los tests cubren raciones, snapshots, unidades, productos incompletos, validación,
reintentos, paginación, respuestas obsoletas tras cerrar sesión, interacción
plan→registro, RLS entre usuarios, cuotas, revisiones y borrado de cuenta. Las
pruebas de Edge Functions simulan los proveedores y nunca gastan saldo.

Antes del release, comprobar en dispositivos iOS/Android: permisos denegados,
cámara, galería, lectura de códigos, foto real tras configurar la clave, vuelta
tras llevar la app a segundo plano, carga de foto tras una interrupción Android,
falta de red al guardar, y acceso a Ajustes. Validar con etiquetas conocidas
valores por 100 g/100 ml y porciones; los datos de Open Food Facts son comunitarios.

## Referencias

- [Visión en OpenAI](https://developers.openai.com/api/docs/guides/images-vision).
- [Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs).
- [GPT-4.1 mini](https://developers.openai.com/api/docs/models/gpt-4.1-mini).
- [API de Open Food Facts, condiciones y límites](https://openfoodfacts.github.io/openfoodfacts-server/api/).
- [MacroFactor: registro parcial](https://help.macrofactorapp.com/en/articles/241-what-is-partial-logging).
- [NIDDK: modelo dinámico de cambio de peso](https://www.niddk.nih.gov/-/media/Files/BWP/Hall_Lancet_Web_Appendix.pdf).

## Creador de dieta y chat

Acceso desde el icono de asistente de Alimentación o del menú semanal. La primera
visita abre un formulario: objetivo, alergias/intolerancias, alimentos preferidos
y excluidos, comidas/horarios, presupuesto, tiempo/equipamiento, otras necesidades
y objetivo energético opcional. Los dos primeros campos son obligatorios; escribir
«ninguna» cuando corresponda. Las preferencias se conservan entre semanas y se
pueden editar. El chat usa esas preferencias, los objetivos guardados y el menú
real de la semana. Los mensajes posteriores permiten cambiar platos, raciones,
días o el objetivo solicitado. Cambiar las preferencias persistentes se hace en
«Editar mis necesidades»; las peticiones del chat se conservan en su conversación
semanal (últimos 40 mensajes), no se convierten silenciosamente en preferencias
para todas las semanas.

Cada respuesta puede incluir una propuesta revisable con recetas, ingredientes,
cantidades, totales diarios y un objetivo opcional. Una propuesta pendiente puede
refinarse conversando antes de aceptarla. «Aplicar al menú» sustituye solo los
huecos día/comida mostrados, guarda las recetas y actualiza la compra calculada.
El diario no se modifica. Un objetivo nuevo solo se propone por petición explícita
o al crear una dieta inicial con kcal explícitas; se aplica desde hoy o desde el
inicio de la semana elegida si es futura, conservando objetivos anteriores.

Migración `20260923_190000_diet_chat.sql`, aplicada y registrada en producción
como `20260923190000`: preferencias privadas, conversaciones
por usuario/semana, propuestas, versión y RPC de lectura/aceptación. La aceptación
es atómica e idempotente. Una huella del menú, objetivos y preferencias impide
sobrescribir cambios manuales hechos después de generar la propuesta. Los mensajes
usan IDs de petición estables ante errores de red. Solo el usuario autenticado
puede acceder a sus datos; se eliminan en cascada al borrar su cuenta.

El modo `diet_chat` de la función usa el mismo puente OAuth, ahora también con
entrada de texto. No da herramientas al modelo ni permite que aplique cambios por
su cuenta. Reutiliza el límite de **20 peticiones diarias combinado entre fotos y
chat**; los fallos tras reservar cuota cuentan. Máximo 21 recetas, 28 cambios de
comida por propuesta y 3000 caracteres por petición. El puente sigue atendiendo
una solicitud a la vez: fotos con timeout de 50 s y chat de 110 s. La función espera
hasta 120 s al proveedor y el cliente hasta 145 s. Las respuestas estructuradas se
validan tanto en la función como en PostgreSQL. La coherencia y exactitud
nutricionales estimadas requieren revisión; la validación no certifica alergias,
porciones ni una dieta clínica personalizada.

Pruebas adicionales: `test/diet_test.dart`, `test/diet_integrity.sql`,
`supabase/functions/nutrition-assistant/diet_test.ts` y el modo texto del puente.
Cubren formulario obligatorio, vista previa sin escritura, cambio de un hueco,
escalado de raciones, idempotencia, conflicto con edición manual, RLS y conservación
del diario. El pipeline TestFlight ejecuta también los tests del puente y Edge.

Para días completos, el servidor calcula las kcal a partir de los ingredientes y
ajusta las raciones al objetivo conocido. Nunca escala un reemplazo parcial como
si fuera una dieta de todo el día. Los macros se calculan a partir de esas raciones;
no se garantiza que coincidan exactamente con cada objetivo de macronutriente.

Prueba real del 23/09/2026 con una cuenta temporal (eliminada al terminar):
creación de 21 comidas/7 días y 8 recetas en 44 s; los totales calculados quedaron
entre 2199 y 2200 kcal por día para un objetivo de 2200. Una segunda petición cambió
solo la cena del lunes en 11.5 s, sin alterar las otras 20 comidas ni el diario.
Se comprobó que antes de aceptar no existían planes, que aceptar dos veces no
duplicaba nada y que la propuesta se recuperaba de la conversación persistida.

Cliente enviado a TestFlight como **1.2.0 (18)** el 23/09/2026.
[Pipeline correcto](https://github.com/albertodelviejos/lift_cycle/actions/runs/35895646147),
con 22 tests Flutter, 6 tests Edge, 3 tests del puente y suite SQL. Apple confirmó
`UPLOAD SUCCEEDED`; su procesamiento y la disponibilidad para testers son posteriores.
El escáner anterior también se verificó de extremo a extremo con una etiqueta
tras desplegar el modo chat.

## Objetivo calculado por la app · 1.3.0

El formulario de dieta ya no solicita calorías. `Alimentación → Objetivo de
calorías` permite guardar peso objetivo (siempre kg), ritmo y actividad de respaldo;
usa el peso más reciente de los últimos 30 días, convirtiendo libras cuando procede.
La pantalla enlaza con Perfil para completar fecha de nacimiento, altura, sexo
utilizado por la ecuación y peso. El cálculo se limita a adultos que activan esta
opción. Crear una dieta sin objetivo abre este paso después de las preferencias.

HealthKit: permisos READ de energía basal y activa, además de peso, grasa y pasos.
Se consultan estadísticas acumuladas nativas, sin sumar muestras solapadas ni volver
a añadir pasos o entrenamientos. Se requieren al menos 7 días de los últimos 14,
uno en los últimos 3, excluyendo hoy, valores ausentes y días con menos del 85 % de
cobertura de intervalos de energía basal. La cobertura es una unión de intervalos,
no una suma por fuente; es una heurística de calidad, no prueba de uso continuo del
reloj. Los límites numéricos descartan valores extremos. Se respetan días locales
de 23/25 horas. Apple no revela al cliente la denegación de permisos READ: solicitud
completada no implica datos concedidos. Los totales diarios se guardan en una tabla
privada con RLS; no se guardan muestras crudas de energía.

Sin datos suficientes se usa Mifflin–St Jeor con un factor de actividad elegido por
el usuario (1.2/1.4/1.6/1.8). Referencias:
[Mifflin et al., 1990](https://pubmed.ncbi.nlm.nih.gov/2305711/?dopt=Abstract),
[energía basal de HealthKit](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/basalenergyburned),
[autorización de HealthKit](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data).
La ecuación no infiere un sexo desconocido; con energía Health suficiente no lo
necesita. El ritmo se limita a 0.5 % del peso semanal y la conversión inicial usa
la aproximación de 7700 kcal/kg del estimador previo. El intervalo 1500–5000 kcal
es un límite del producto, no un rango clínico personalizado. Macros iniciales:
proteína 1.6 g/kg y grasa 0.8 g/kg, cada una con techo del 35 % de energía, resto
carbohidratos; conserva objetivos positivos existentes dentro de esos techos.

Al abrir Alimentación se revisa como máximo cada 7 días. Si se conectó Health en
este dispositivo, lee de nuevo los datos en primer plano, sin nueva solicitud de
permisos. Si hay 21 días completos de ingesta y suficientes pesajes estables, usa
el estimador experimental existente; después de adoptar esa fuente, los datos
insuficientes congelan el objetivo en vez de sustituirlo por la ecuación inicial.
El servidor serializa revisiones por cuenta y limita variaciones semanales a
±150 kcal, recalculando carbohidratos. Cambiar explícitamente la configuración
recalcula desde hoy y sustituye objetivos manuales futuros; conserva el histórico.
Un objetivo nuevo invalida propuestas de menú pendientes. No reescribe comidas
aceptadas: pide un ajuste en el chat para regenerarlas con el nuevo objetivo.

El chat recibe el objetivo calculado y la configuración, pero no puede escribir
objetivos automáticos: la función fuerza `goal=null` y PostgreSQL rechaza respuestas
que intenten hacerlo. Los días completos se escalan al objetivo de la app. La
revisión manual anterior sigue disponible solo para cuentas sin modo automático.

Migración `20260923_200000_automatic_nutrition.sql`, desplegada y registrada como
`20260923200000`; función `nutrition-assistant` desplegada con esta protección.
Pruebas: ecuación y dirección del peso, ausencia/solapamiento/cobertura de datos,
edad y entradas no finitas, formulario a 320 px, bloqueo semanal, coherencia de
macros, RLS y protección del objetivo frente al modelo. La lectura HealthKit real,
el selector de permisos y su cobertura necesitan comprobación en iPhone.

Verificación real tras el despliegue (cuenta temporal eliminada): el servidor
conservó el objetivo automático de 2230 kcal, generó 21 comidas/7 días en 46 s
(2229–2231 kcal por día) y cambió una sola cena en 15 s. La aceptación mantuvo
las otras 20 comidas, el objetivo y el diario, sin duplicar al reintentar.
`make check`: 28 tests correctos y los 17 avisos preexistentes del analizador.
Suite SQL y 7 tests Edge correctos.

Cliente **1.3.0 (19)** enviado a TestFlight el 23/09/2026, commit `7d28063`.
[Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/35901037160)
y `UPLOAD SUCCEEDED` confirmado por Apple. Función `nutrition-assistant` ACTIVE v7.
El procesamiento de Apple y la disponibilidad para testers son posteriores.
Aviso no bloqueante del envío: el mínimo iOS 14 deberá subir a iOS 15 para nuevos
envíos a partir de primavera de 2027; no afecta a esta subida.

## Aclaraciones del chat y diagnóstico de errores · 23/09/2026

El servidor ya no trata una respuesta sin cambios de comidas como un día completo,
aunque el modelo repita fechas en `complete_days`. Las preguntas previas sin cambios
ni objetivo no se envían como una propuesta de dieta pendiente. Las instrucciones
explican cómo interpretar respuestas cortas a preguntas sobre alergias sin borrar
las restricciones existentes ni repetir preguntas ya respondidas. Se pide una
salida más compacta para las semanas completas.

Los fallos de validación tienen respuesta 422 y un diagnóstico con código estático
+ ID de petición, sin registrar conversación, datos de salud ni salida del modelo.
Un timeout del puente tiene un mensaje propio, conservando el menú. Dos tests
nuevos cubren aclaraciones con fechas espurias y rechazo seguro de propuestas
inválidas sin atribuirlas a la conexión. Suite Edge: 9 tests correctos;
`make check`: 28 tests Flutter y los 17 avisos previos.

La secuencia de una aclaración seguida de «No» se probó de extremo a extremo en
una cuenta temporal y se guardó en 7 segundos. Se eliminó la cuenta de prueba.
El mensaje genérico original no se reprodujo exactamente; durante el diagnóstico
sí apareció un timeout al intentar crear toda la semana. La corrección está en la
función del servidor y no requiere una nueva build de iOS. No se aplicó ningún
menú ni se modificó la conversación de la cuenta real.

## Ficha de comidas del menú · 1.4.0

Pulsar una comida en Menú semanal abre una ficha de lectura con fecha, tipo de
comida, raciones, nutrientes totales, ingredientes y cantidades, preparación y
consejos de técnica según los ingredientes. Las cantidades son las ya escaladas
para esa comida; abrir la ficha no añade nada al diario. Los botones de registrar,
editar planificación y eliminar conservan sus acciones.

`nutrition_plans.instructions` conserva la preparación como parte de la comida:
planificación manual, vista previa de dieta, aceptación del chat y copia semanal
la transportan. Cambiar o borrar la receta original no altera el menú. La migración
`20260924_090000_meal_details.sql` recupera recetas anteriores solo cuando coinciden
usuario, nombre, ingredientes, unidades y cantidades escaladas, y no hay distintas
preparaciones candidatas. Desplegada como `20260924090000`: las 28 comidas existentes
quedaron con preparación. Si una comida antigua no tiene un origen identificable,
la ficha indica que no hay preparación guardada en lugar de inventarla.

El asistente recibe instrucciones para dar 2–3 pasos breves y un consejo técnico,
sin ingredientes adicionales ni cantidades fijas que contradigan el escalado.
La ficha añade consejos locales condicionales (arroz, pasta, plancha, patatas o pan)
que no requieren llamadas de IA al abrirla ni cambian ingredientes o calorías.

Verificación: 28 tests Flutter, 9 tests Edge y suites SQL correctos. La prueba de
interfaz cubre abrir la ficha a 320 px con texto ampliado, leer cantidades sin
reescalarlas, preparación y consejos, volver y registrar una ración real. SQL
comprueba la preparación al aceptar dietas, borrar recetas y copiar semanas.

Prueba real tras el despliegue: 21 comidas/8 recetas generadas en 48.2 s, todas con
preparación persistida al aceptar; cambio de una cena en 10.6 s sin modificar las
otras comidas ni el objetivo de 2230 kcal. La primera prueba de texto más extenso
agotó el timeout; el formato final solicita JSON compacto e instrucciones de hasta
350 caracteres por receta. La cuenta temporal se eliminó al terminar.

Cliente **1.4.0 (20)** enviado a TestFlight el 24/09/2026, commit `da60e5d`.
[Pipeline completado](https://github.com/albertodelviejos/lift_cycle/actions/runs/35967159781)
con `UPLOAD SUCCEEDED` confirmado por Apple. El ajuste posterior de brevedad del
servidor está en `536d455` y ya está desplegado. Pendiente el procesamiento de Apple.
Persiste el aviso no bloqueante sobre subir el mínimo iOS 14 a iOS 15 en 2027.


### Adaptación del menú al progreso (1.5.0)

El chat revisa el objetivo automático al abrirse (también se revisa al abrir
Alimentación), con la misma cadencia semanal y los mismos requisitos del
estimador existente. La tarjeta «Adaptación según tu evolución» muestra la
fuente, fecha y ritmo observado cuando está disponible; sin historial suficiente
identifica el objetivo como estimación inicial. El cálculo guarda ahora el ritmo
observado y la ingesta media, sin cambiar el algoritmo ni sus límites.

«Adaptar menú a mi progreso» prepara una propuesta con el objetivo actual,
preferencias, recetas y contexto del cálculo. El servidor normaliza las calorías
de los días completos; los macros alimentarios siguen siendo aproximados.
Solo modifica días posteriores a hoy sin ingesta registrada. La propuesta se
revisa y aplica mediante el flujo existente; actualiza recetas, cantidades y
lista de compra, nunca registra comida ni modifica el objetivo desde la IA.
Una propuesta pendiente debe aplicarse o descartarse antes de iniciar otra.
La marca de adaptación se conserva al revisarla por chat. Al aplicar, la base de
datos comprueba de nuevo que las fechas siguen siendo futuras y sin registros,
además del control existente de cambios en menú/objetivos/preferencias.

La revisión es en primer plano; no hay ejecución semanal en segundo plano ni
cambios silenciosos del menú. En domingo se puede seleccionar la semana siguiente.
La RPC `nutrition_logged_dates` devuelve exclusivamente fechas de la cuenta
actual, con RLS, sin enviar el diario alimentario al modelo.

Validación: 29 pruebas Flutter, 10 de Edge y todas las suites SQL de integridad.

Prueba real del 24/09/2026 con cuenta sintética: menú de 21 comidas a 2100 kcal,
objetivo automático de 2230 kcal, viernes ya registrado. El asistente propuso
6 comidas para sábado/domingo en 16,6 s; ambos días quedaron a 2230 kcal (tolerancia
5 kcal). Antes de aceptar no se alteró ningún plan. Tras aplicar, las otras
15 comidas y el único registro del diario permanecieron intactos. Cuenta temporal
eliminada. Migración `20260924120000` registrada y función desplegada en producción.


### Corrección del ajuste por chat (24/09/2026)

La normalización dependía de `complete_days` declarado por el modelo. Una
revisión de calorías seguida de cambios en snacks podía quedar como ajustes
parciales sin equilibrar el día; la respuesta del chat anunciaba el objetivo
pero los totales guardados no coincidían. Ahora, con objetivo automático, los
días afectados cuyo menú resultante contiene desayuno, comida y cena se
recalculan aunque falte esa etiqueta. Las comidas conservadas se materializan
en la propuesta para que vista previa y persistencia tengan las mismas cantidades.
Los días parciales no se amplían artificialmente a un día completo.

Las revisiones de una propuesta pendiente conservan sus otros cambios, evitando
perder el ajuste semanal al modificar después los helados. Se compactan recetas
reutilizadas antes de validar y se normaliza la cantidad irrelevante de una
eliminación. Los fallos de validación exponen un código estático sin datos personales.

Comprobaciones: reproducción de los totales de la semana real (solo lectura),
29 pruebas Flutter y 13 de Edge. Prueba real con cuenta temporal: ajustar 7 días
a 2230 kcal, luego dejar helado lunes/miércoles/viernes sin aplicar aún; ambas
propuestas y el menú finalmente aplicado cumplieron el objetivo (tolerancia 5 kcal)
y conservaron 24 comidas. La cuenta de prueba se eliminó. Se observaron respuestas
variables del modelo (una sin cambios y otra inválida); la validación mantiene el
menú intacto en esos casos. El arreglo de cálculo está en el servidor y no necesita
nuevo build de iOS. Los menús ya aceptados requieren una nueva propuesta y aceptación.


Después de detectar que el chat del usuario había guardado una respuesta con
`changes: []` para «ajusta la dieta a 2700 kcal», el servidor añade una ruta
determinista para peticiones explícitas de ajuste de dieta/calorías con objetivo
automático: toma el menú actual de esa semana y crea cambios de raciones para
cada día con desayuno, comida y cena. No depende de que el modelo devuelva slots;
si no hay suficientes comidas completas, conserva el chat normal. El cambio sigue
siendo una propuesta con vista previa y aceptación explícita.

### Menú diario en Alimentación

La pestaña Diario muestra primero el menú planificado para la fecha seleccionada
(hoy al abrir la pantalla), con calorías y macros por comida y el total del menú.
Cada comida abre sus ingredientes y preparación. Si ese día no tiene menú, ofrece
un acceso directo al plan semanal.

### Rachas y recordatorios

El inicio muestra los días consecutivos con entreno completado y con al menos una
comida registrada. En Ajustes se pueden activar recordatorios locales separados:
entreno a las 20:00 y registro de comidas a las 21:00. Solo se avisa si ese día
todavía no hay actividad registrada; el dispositivo programa las próximas tres
semanas y renueva el calendario al abrir la app o guardar/corregir registros.
Cliente 1.7.0 (23) enviado a TestFlight el 24/09/2026.
