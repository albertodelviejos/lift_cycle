# lift_cycle

App de Flutter para registrar entrenamientos de fuerza y alimentación. Se
distribuye por TestFlight (aún no está en la App Store) y desde 1.8.0 incluye
una app de Apple Watch (target `LiftCycleWatch`, generado con
`scripts/add_watch_target.rb`). El histórico de entrenos se espeja a
newasana por un sync diario, así que los ids y las unidades que salen de aquí
los consume otro sistema.

Los pesos se guardan en la unidad que el usuario eligió; cualquier cosa que
salga del dispositivo va normalizada a kilos.

## Protocolo de agente autónomo

Cuando te ejecuten en modo headless sobre una tarea, no hay nadie al otro
lado para responderte en tiempo real. Reglas:

1. Trabaja en la rama actual. Haz commits pequeños y frecuentes.
2. Antes de terminar ejecuta `make check`. Si falla, arréglalo o reporta `failed`.
3. **Siempre** escribe `.agent-result.json` en la raíz antes de salir —
   también si fallas o te bloqueas. Un run sin ese fichero es un run perdido.
4. Antes de escribir `.agent-result.json`, commitea todo lo que tengas,
   aunque esté incompleto.
5. Si necesitas una decisión de producto o información que no está en el
   repo, no la inventes: reporta `needs_input` con una pregunta concreta
   y cerrada, y sal.
6. Nunca hagas merge a la rama por defecto. Nunca hagas push forzado.
   Nunca toques ficheros fuera del `file_scope` de la tarea.
7. No añadas dependencias nuevas sin declararlo en el `summary`.

### Formatea lo tuyo, no el repositorio

`dart format .` reescribiría 32 de los 35 ficheros: este repo nunca ha pasado
por el formateador. Hacerlo dentro de tu tarea convertiría un cambio de diez
líneas en un diff ilegible que nadie puede revisar. Ojo: `make format` formatea
los ficheros *enteros* que has tocado, no sólo tus líneas. Si tocas un fichero
grande sin formatear, no lo uses: revisa `git diff --stat` antes de commitear.

Si crees que el repo entero debería formatearse, dilo en `notes`. Es una tarea
en sí misma, y de las que conviene hacer solas.

### `make check`

Ejecuta el analizador sin tolerar avisos (main está a cero desde el 25/09/2026)
y todos los tests de `test/`. Si tu cambio se puede probar con uno, añádelo ahí.
Los tests de base de datos (`scripts/test_database.sh`) necesitan Docker y van
aparte.

Los tests no cubren la app en un iPhone real, así que el `summary` sigue
importando: escribe qué abrir en la app y qué debería pasar.

### Nada de builds ni de subir a las tiendas

Compilar para iOS o Android lleva firma y credenciales que el worker no tiene,
y publicar pasa por una revisión de días. Escribe el código; el envío se lanza
a mano desde la máquina de release.

### El fichero .agent-result.json

```json
{
  "status": "to_test",
  "summary": "Qué hiciste, cómo, y qué abrir en la app para verlo. Markdown.",
  "branch": "task/1a2b-lo-que-sea",
  "files_changed": ["lib/..."],
  "checks_passed": true,
  "notes": "deuda, riesgos, dependencias nuevas"
}
```

`status` es `to_test`, `needs_input` o `failed`. Con `needs_input` el campo
`question` es obligatorio y `summary` no; con los otros dos, al revés. Un
fichero ausente o que no valide se trata como run fallido.
