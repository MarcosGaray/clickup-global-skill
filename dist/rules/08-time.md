# Tiempo

> Reglas `TIME-01` a `TIME-12`.

## TIME-01 · El cronómetro nativo no se toca

ClickUp tiene **un solo cronómetro por usuario**. Iniciar uno detiene el anterior, sin aviso y sin posibilidad de recuperarlo.

El agente **nunca** inicia, detiene ni modifica el cronómetro nativo. Puede consultarlo, solo lectura, para informar.

## TIME-02 · Registro local primero, envío después

Cada sesión escribe su propio archivo:

```
%USERPROFILE%\.config\clickup-global-skill\time\<sesión>.json
```

Si la instalación viene de la versión anterior, se acepta la raíz heredada `%USERPROFILE%\.config\clickup-noc\` hasta completar la migración.

El envío a ClickUp es una **entrada manual** con inicio y fin explícitos. No crea, no detiene y no consulta el cronómetro.

Dos agentes pueden registrar en paralelo sin pisarse: el único estado compartido es la tarea, y eso ya está cubierto por permisos.

**Gate de permiso.** Antes de abrir una entrada se consulta la compuerta de escritura sobre la lista destino y la operación `time_tracking` (`scripts/check-write.ps1 -TargetId <lista> -Operation time_tracking`). Si la decisión es negativa, se pide autorización y se registra el permiso. Sin permiso ni dispensa explícita del usuario, no se abre la entrada ni se inicia el trabajo.

## TIME-03 · Cronómetro activo

Si al iniciar el trabajo hay un cronómetro nativo activo:

- Se informa en qué tarea está y cuánto lleva.
- **No se detiene.**
- **No se modifica.**

El cronómetro puede ser del usuario o de otro agente. En cualquiera de los dos casos, no es del agente que está operando.

## TIME-04 · Misma tarea: no se duplica

Si el cronómetro activo pertenece a la **misma tarea** que se va a registrar, no se crea entrada.

Se avisa: registrar tiempo en paralelo duplicaría el cómputo. La decisión de qué hacer es del usuario.

Tampoco se crea una entrada si la tarea ya tiene tiempo registrado y la nueva ventana se superpone. La fuente de verdad es la inspección de `TIME-10`.

## TIME-05 · Una entrada por fase

Fases canónicas: `planificacion`, `ejecucion`, `verificacion`.

Se aceptan como alias heredados `desarrollo` (equivale a `ejecucion`) y `pruebas` (equivale a `verificacion`). Las entradas históricas conservan su etiqueta; las nuevas usan la canónica.

Tipos de registro:

- `esfuerzo`: tiempo realmente trabajado. La fase es obligatoria.
- `ventana`: período transcurrido de un suceso real, sin fase. No implica que el agente haya trabajado todo ese lapso.

Una sola entrada activa por sesión. Al cambiar de fase se cierra la anterior y se abre la siguiente.

**Gate de cierre.** Al pasar a un estado terminal se cierra la última entrada y se envían todas las pendientes de la tarea. Sin al menos una entrada enviada o una dispensa explícita registrada en `## Evidencia`, la tarea no se cierra.

## TIME-06 · Las fechas salen del registro real

| Fecha | Origen |
|---|---|
| Fecha de planificación | Inicio de la entrada de planificación |
| Fecha de inicio de ejecución | Cambio a la fase de ejecución |
| Fecha de fin de ejecución | Cierre de la tarea |

La planificación puede empezar **antes de que la tarea exista**. En ese caso el inicio se guarda localmente con un identificador de trabajo y se usa al crear la tarea.

Prohibido usar el momento de creación de la tarea como inicio de planificación.

Los campos concretos dependen de la lista. Si existen `Fecha Planificación`, `Fecha Inicio Desarrollo` o `Fecha Fin Desarrollo`, se usan esos. Si no existen, se usan los campos de fecha disponibles que correspondan; no se inventan IDs ni nombres.

La deducción de `TIME-11` aplica solo a la tarea que se está creando o cerrando. No habilita un backfill masivo de tareas históricas.

## TIME-07 · Exactas, sin redondear

La duración registrada es la real, en milisegundos. Si se muestra en minutos, el redondeo es solo de presentación y no se guarda.

## TIME-08 · Entradas pendientes y confirmación

Al iniciar sesión se listan las entradas cerradas sin enviar, con tarea, fase y duración.

Se informan. En **modo plan**, la aprobación del plan confirma el envío de las entradas propuestas. En **modo ejecución sin plan**, la propuesta se aplica por defecto con un aviso de una línea y el usuario puede negarse. Si se niega, se escribe la dispensa.

Al cerrar una tarea no puede quedar ninguna entrada cerrada sin enviar: se envían en la misma sesión.

## TIME-09 · El tiempo se registra siempre

Toda tarea con trabajo persistente lleva registro por fase y entrada manual enviada al cerrar.

Sin permiso `time_tracking` no se abre la entrada: se pide. Sin entrada enviada ni dispensa explícita, no hay estado terminal.

## TIME-10 · Inspección de los campos de tiempo

Cada vez que se crea una tarea, y antes de cerrarla, se inventaría el tiempo disponible de esa tarea:

1. Nativos: `time_estimate`, `time_spent`, `start_date`, `due_date`, `date_created`, `date_updated` y `date_closed`.
2. Campos personalizados de la lista: todos los de tipo fecha, duración, estimación o nombre relacionado (`fecha`, `inicio`, `fin`, `duración`, `tiempo`, `hora`, `plazo`, `vencimiento`).
3. Time tracker: entradas propias de la tarea y cronómetro nativo (solo lectura).

Los campos se descubren por lista y se cachean durante la sesión. No se codifican IDs ni nombres fijos.

Si un endpoint de entradas no está disponible, se usa `time_spent` y el registro local, y se informa la limitación.

## TIME-11 · Tiempo deducido de la evidencia

Aplica a tareas cuyo trabajo ya ocurrió antes de que el agente empiece a cronometrar: incidentes, eventos, reportes, reuniones o tareas genéricas.

Fuentes, en orden de prioridad:

1. Timestamps explícitos en el cuerpo o en el plan.
2. Mensajes y sus fechas.
3. Capturas: nombre del archivo, metadatos o reloj visible.
4. Logs o telemetría citados como fuente.
5. Datos provistos por el usuario.

`date_created` y `date_updated` se usan solo como respaldo para el trabajo del agente, nunca para la ventana del suceso.

Cada entrada lleva fase (si es esfuerzo), inicio, fin, duración exacta, fuente y confianza (`alta`, `media`, `baja`).

Prohibido inventar. Sin inicio y fin explícitos no se crea la entrada: se propone “sin datos suficientes” y se pide el dato.

Límites: máximo 24 horas por entrada, sin solapamiento con otras entradas de la tarea, sin duplicar si ya hay tiempo registrado. Si el suceso dura más de 24 horas, se divide por día o se pide confirmación.

La deducción no es obligatoria. Si el usuario rechaza, se escribe `Tiempo: dispensa (motivo)` en `## Evidencia` y no se inventan duraciones.

## TIME-12 · Tiempo de documentación con agente IA

Aplica a toda tarea registrada o documentada por un agente de IA en cualquier lista del workspace.

Además de la entrada de tiempo de ejecución de la tarea, se registra una **entrada manual separada** en la misma tarea con descripción exacta `documentacion`. No reemplaza ni modifica la entrada de tiempo de la tarea.

Fórmula:

- `P` = cantidad de palabras de los prompts del usuario que explican la tarea y piden registrarla o documentarla. Si hay varios prompts en el mismo registro, se suman todas las palabras.
- `T_palabras = P × 5 s`.
- `T_agente = t_fin_documentación − t_inicio_prompt`: tiempo real desde el envío del primer prompt (o inicio de la planificación) hasta el cierre de la última respuesta que deja la documentación terminada, incluyendo planificación, ejecución y verificación.
- `T_documentación = T_palabras + T_agente`.

Registro:

- Entrada manual, nunca cronómetro nativo.
- Inicio = `t_inicio_prompt`; fin = inicio + `T_documentación`.
- Descripción/nota exacta: `documentacion`.
- Conservar la precisión en segundos o milisegundos con el canal que la preserve (API v2 de time entries). No redondear el valor guardado.
- Si el usuario dispensa esta entrada, dejar `Documentación: dispensa (motivo)` en `## Evidencia`.

En `## Evidencia` se registra el desglose: `P` palabras, tiempo de palabras, tiempo del agente, total documentación e ID de la entrada de ClickUp.

## Evidencia del tiempo

El cuerpo de la tarea incluye, en `## Evidencia`, el total registrado y el desglose por fase o ventana con los identificadores de las entradas de ClickUp. También indica el modo (`cronometrado` o `deducido`) y la fuente cuando corresponde.

La entrada de documentación (`TIME-12`) se informa aparte con `P`, tiempo de palabras, tiempo del agente e ID de ClickUp.

Si el usuario dispensa el registro, se escribe `Tiempo: dispensa (motivo)` con sus palabras.

Sin ese bloque la tarea no se considera documentada, aunque el estado permita cerrarla.
