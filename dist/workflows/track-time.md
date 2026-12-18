# Registrar tiempo

## Regla base

El agente **no usa el cronómetro nativo** de ClickUp. Es único por usuario: arrancar uno detiene el anterior, sin aviso. Si dos agentes o una persona lo usan, el registro se pierde.

El agente registra **localmente** y envía **entradas manuales** por API.

## Modelo

| Concepto | Valores | Uso |
|---|---|---|
| Fase | `planificacion`, `ejecucion`, `verificacion` | Etapa del trabajo. Obligatoria para `esfuerzo`. |
| Fase heredada | `desarrollo`, `pruebas` | Se aceptan y se normalizan a `ejecucion` y `verificacion`. |
| Tipo | `esfuerzo` | Tiempo realmente trabajado. |
| Tipo | `ventana` | Período transcurrido de un suceso. No lleva fase. |

## Cuándo se registra

| Momento | Acción |
|---|---|
| Antes de crear la tarea | Verificar `time_tracking`, inspeccionar campos y abrir `planificacion` |
| Empieza la planificación | Abrir entrada `planificacion` |
| Pasa a ejecución | Cerrar `planificacion`, abrir `ejecucion`, escribir fecha de inicio |
| Pasa a verificación | Cerrar `ejecucion`, abrir `verificacion` |
| Cierra la tarea | Cerrar la última, escribir fecha de fin, enviar |
| El usuario lo pide | Cerrar y enviar lo que esté abierto |
| La tarea ya ocurrió | Deducir y proponer entradas (`esfuerzo` y/o `ventana`) |
| Se registra o documenta una tarea con IA | Agregar una entrada manual separada con nota `documentacion` (`TIME-12`) |

## Inspección de los campos de tiempo

Antes de crear o cerrar, inventariar:

```powershell
. dist\scripts\ClickUpConfig.ps1
. dist\scripts\ClickUpApi.ps1
. dist\scripts\ClickUpTime.ps1

Get-ClickUpTaskTimeInventory -TaskId '<id>' -ListId '<lista>'
```

Devuelve:

- `time_estimate_ms` y `time_spent_ms` nativos.
- `start_date`, `due_date`, `date_created`, `date_updated`, `date_closed`.
- `date_fields`: campos de la lista de tipo fecha o con nombre relacionado.
- `entries`: entradas propias de la tarea.
- `native_timer`: cronómetro nativo, solo lectura.
- `warnings`: endpoints no disponibles.

Por MCP, el equivalente es `clickup_get_task`, `clickup_get_custom_fields` y `clickup_get_time_entries`. Si no hay token, se usa MCP y se informa que no se pudo leer el detalle de entradas.

## Modos de registro

### Cronometrado

La IA desarrolla el ciclo completo. Se abre una entrada al empezar y se cierra al cambiar de fase o al terminar. Es el modo de la extensión de desarrollos.

### Deducido

El trabajo ya ocurrió antes de que el agente empezara a cronometrar, o la tarea es un suceso. Se deduce de la evidencia.

Fuentes, en orden:

1. Timestamps explícitos en el cuerpo o en el plan.
2. Mensajes y sus fechas.
3. Capturas: nombre, metadatos o reloj visible.
4. Logs o telemetría citados.
5. Datos provistos por el usuario.

Cada entrada lleva `source` y `confidence` (`alta`, `media`, `baja`). Sin inicio y fin explícitos no se crea nada: se informa “sin datos suficientes”.

Una tarea de incidente o evento puede llevar dos entradas:

| Tipo | Fase | Qué representa |
|---|---|---|
| `ventana` | — | Duración real del suceso, según la evidencia. |
| `esfuerzo` | `ejecucion` | Trabajo del agente para analizar, documentar o cerrar. |

### Documentación con agente IA

Al registrar o documentar una tarea con un agente IA se agrega, además de la entrada de ejecución de la tarea, una entrada manual separada con nota `documentacion` (`TIME-12`):

- `T_palabras = P × 5 s`, donde `P` son las palabras de los prompts del usuario que explican la tarea y piden registrarla o documentarla (se suman todos los prompts del mismo registro).
- `T_agente = t_fin_documentación − t_inicio_prompt`: tiempo real desde el envío del primer prompt o inicio de la planificación hasta la última respuesta que deja la documentación terminada.
- `T_documentación = T_palabras + T_agente`.
- Inicio = envío del primer prompt; fin = inicio + `T_documentación`; descripción exacta `documentacion`.
- Precisión en segundos o milisegundos; no redondear. No tocar el cronómetro nativo.
- En `## Evidencia` incluir `P`, tiempo de palabras, tiempo del agente, total e ID de la entrada.

## Antes de abrir una entrada

```
1. Leer el cronómetro nativo. Solo lectura.
2. ¿Activo en la misma tarea?
   - Sí: no registrar. Avisar que duplicaría el cómputo.
3. ¿Activo en otra tarea?
   - No tocarlo. Registrar local igual.
4. Compuerta: check-write.ps1 -TargetId <lista> -Operation time_tracking -Json
5. Abrir la entrada local o registrar la deducida.
```

Si la compuerta niega, no se abre la entrada ni se inicia el trabajo: se pide autorización y se registra el permiso. La única excepción es una dispensa explícita del usuario, que se escribe en `## Evidencia`.

## Comandos

```powershell
. dist\scripts\ClickUpConfig.ps1
. dist\scripts\ClickUpApi.ps1
. dist\scripts\ClickUpTime.ps1

# Cronometrado: abrir planificación (la tarea puede no existir todavía)
Start-ClickUpTimeEntry -WorkId 'propuesta-x' -Phase planificacion -Description 'Planificación'

# Cambio de fase
Stop-ClickUpTimeEntry
Start-ClickUpTimeEntry -TaskId '<id>' -ListId '<lista>' -Phase ejecucion -Description 'Implementación'

# Deducido: registrar una ventana cerrada
Register-ClickUpTimeEntry -TaskId '<id>' -ListId '<lista>' `
  -RecordType ventana -Start '2026-12-11T10:28:58-03:00' -End '2026-12-11T11:31:49-03:00' `
  -Description 'Ventana del suceso' -Source 'log de monitoreo' -Confidence alta -DryRun

# Deducido: esfuerzo del agente
Register-ClickUpTimeEntry -TaskId '<id>' -ListId '<lista>' -Phase ejecucion `
  -Start '2026-12-11T12:31:27-03:00' -End '2026-12-11T12:35:56-03:00' `
  -Description 'Análisis y documentación' -Source 'creación/edición de la tarea' -Confidence media

# Revisar y enviar
Send-ClickUpTimeEntry -Id '<id>' -DryRun
Send-ClickUpTimeEntry -Id '<id>'
```

## Propuesta en el plan

En **modo plan** se incluye siempre el bloque “Registro de tiempo propuesto”, aunque no haya datos. La aprobación del plan confirma la creación y el envío.

En **modo ejecución sin plan** la propuesta se aplica por defecto después de crear la tarea, con un aviso de una línea. Si el usuario se niega, se escribe `Tiempo: dispensa (motivo)`.

## Fechas

- `Fecha Planificación` = inicio de la entrada de planificación. Si la tarea no existe, se usa el inicio guardado con el identificador de trabajo.
- `Fecha Inicio Desarrollo` o `Fecha Inicio Ejecución` = cambio a la fase de ejecución.
- `Fecha Fin Desarrollo` o `Fecha Fin Ejecución` = cierre de la tarea.

Los campos concretos dependen de la lista. Nunca se usa el momento de creación de la tarea como inicio de planificación.

## Pendientes

Al iniciar sesión:

```powershell
Get-ClickUpPendingTimeEntries
```

Se informan con tarea, fase, tipo y duración. En modo plan se confirman con el plan; en ejecución sin plan se envían por defecto, salvo negativa.

## Gate de cierre

Una tarea no pasa a estado terminal sin al menos una entrada enviada o una dispensa explícita en `## Evidencia`.

Al cerrar:

1. Cerrar la entrada activa.
2. Enviar todas las entradas cerradas de la tarea.
3. Escribir en `## Evidencia` el total, el desglose por fase o ventana y los identificadores de ClickUp.

Si el usuario dispensa el registro, se escribe `Tiempo: dispensa (motivo)` y no se inventan duraciones.

## Errores

| Error | Causa | Qué hacer |
|---|---|---|
| Ya hay una entrada activa | Se abrió otra sin cerrar | Cerrar la anterior |
| La entrada no tiene tarea | Se planificó antes de crear la tarea | Vincular la tarea y reintentar |
| Sin permiso `time_tracking` | Falta el permiso en la lista | Pedir autorización y registrarla |
| Cronómetro activo en la misma tarea | El usuario está cronometrando | No registrar; avisar |
| La ventana se solapa | Ya hay una entrada en ese rango | Revisar y corregir la ventana |
| Ventana mayor a 24 h | El suceso dura más de un día | Dividir por día o pedir confirmación |
| Fin anterior al inicio | Fechas invertidas | Corregir la fuente |
