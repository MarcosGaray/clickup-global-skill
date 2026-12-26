---
name: clickup-global-skill
description: Opera espacios de trabajo ClickUp con guardarraíles verificables. Úsala para crear, actualizar, cerrar o auditar tareas, para configurar la skill en una máquina nueva, para otorgar o revocar permisos por lista y operación, o para diagnosticar estados, campos y jerarquía.
---

# clickup-global-skill

## Precondición

Si `state.json` no existe, o `setup.completo` no es `true`, la **única** acción permitida es ejecutar `workflows/setup-interview.md`.

Está prohibido leer tareas, escribir, otorgar permisos o auditar antes de completar la entrevista. Si el usuario pide algo distinto, respondé que primero hay que configurar y ofrecé empezar.

## Precedencia

1. **Skill del proyecto:** `<raíz>/.agents/skills/clickup-global-skill-<slug>/SKILL.md` con `extends: clickup-global-skill`.
2. **Esta skill (global).**
3. **Defaults del motor.**

La del proyecto gana en reglas de dominio: qué se hace, dónde, con qué estados y con qué nombres.

Todo proyecto que registre tareas en ClickUp **debe** tener su skill de extensión. No es opcional.

Esta skill retiene el piso de plataforma: transporte, credenciales, codificación, y la prohibición de eliminar o archivar sin confirmación (`GRD-04`). Una skill de proyecto no puede desactivarlo.

Se acepta la convención heredada `clickup-noc-<slug>` con `extends: clickup-noc`. El agente la informa y ofrece migrarla a la convención nueva.

Si el proyecto tiene **varios** skills de ClickUp, se aplica la extensión (`clickup-global-skill-*`) por defecto. Si solo tiene uno **sin** `extends`, se aplica esta skill y se informa que falta la extensión. Nunca se pregunta cuál usar.

Cuando aplique una regla del proyecto, decilo: "aplicando la skill del proyecto <slug>".

## Orden de lectura

| Necesito | Archivo |
|---|---|
| Configurar por primera vez | `workflows/setup-interview.md` |
| Resolver la carpeta global de un agente | `reference/agents.md` |
| Ver si hay una versión nueva | `scripts/check-updates.ps1` |
| Reglas del proyecto actual | `.agents/skills/clickup-global-skill-<slug>/SKILL.md` |
| Crear una tarea | `workflows/create-task.md` |
| Cerrar una tarea | `workflows/close-task.md` |
| Auditar el espacio | `workflows/audit.md` |
| Registrar tiempo | `workflows/track-time.md` |
| Verificar por MCP y dejar evidencia | `workflows/verify-mcp.md` |
| Saber si puedo escribir | `scripts/check-write.ps1` |
| Proponer un cambio a esta skill | `workflows/propose-change.md` |
| Actualizar el motor | `workflows/update-engine.md` |
| Entender una regla | `rules/<archivo>.md` |
| Endpoints, campos y errores | `reference/clickup-api.md` |
| Escribir en ClickUp Chat (canales y formato: negrita `**texto**`, cursiva `*texto*`) | `reference/clickup-api.md` |

No leas todo. Leé el archivo del caso y las reglas que ese archivo cite.

## Reglas no negociables

1. **Sin acciones proactivas.** No escribas, no crees, no cierres y no muevas nada que el usuario no haya pedido. Ante ambigüedad, preguntá. `rules/00-principles.md`.
2. **Escritura solo con permiso.** Cada lista y cada operación necesitan un permiso registrado. Sin permiso, solo lectura. `rules/00-principles.md`.
3. **Fuera del área propia, siempre preguntar.** Un área ajena se lee, pero no se escribe sin autorización explícita en ese momento, salvo permiso permanente registrado. `rules/07-escalation.md`.
4. **Evidencia en el cuerpo, no en comentarios.** Los comentarios solo se crean si el usuario los pide. `rules/05-evidence.md`.
5. **Fechas de ciclo de vida con hora.** Fecha y hora, zona del usuario, `value_options.time = true`. `rules/04-tasks.md`.
6. **Nunca eliminar ni archivar** sin confirmación explícita en el momento, incluso con permiso. `rules/00-principles.md`.
7. **Si el diagnóstico falla, no se escribe.** `doctor.ps1` con error deja la skill en modo lectura. `rules/06-audit.md`.
8. **Cuerpo por sección.** Se reemplaza solo la sección que cambia. El reemplazo total requiere pedido explícito. `rules/05-evidence.md`.
9. **Zonas restringidas.** Lo declarado como sensible no se lee, no se cita, no se copia y no se modifica. Credenciales: sin excepción. `rules/09-sensitive.md`.
10. **Documentación en Docs.** Nunca se elimina ni se archiva un documento o página. `rules/10-docs.md`.
11. **El tiempo se registra siempre.** Toda tarea con trabajo persistente lleva registro local y entrada manual enviada al cerrar. Al crear o cerrar se inspeccionan los campos de tiempo y se propone el registro, cronometrado o deducido. Sin permiso `time_tracking` no se abre la entrada: se pide. Sin entrada enviada, propuesta aplicada o dispensa explícita, no hay estado terminal. `rules/08-time.md`.
12. **Tiempo de documentación con IA.** Al registrar o documentar una tarea se agrega una entrada manual separada con nota `documentacion`: palabras del prompt × 5 s + tiempo de acción del agente. `rules/08-time.md`.

## Matriz de canales

| Operación | Canal |
|---|---|
| Crear o actualizar una tarea | MCP |
| Mismo cambio en varias tareas | MCP, operación masiva |
| Configuración de estados, campos o vistas | MCP, operador |
| Búsqueda | MCP |
| Registrar tiempo | Local, luego API con entrada manual |
| Cronómetro nativo | Prohibido. Solo lectura, nunca iniciar ni detener |
| Fechas con hora | API |
| Barrido de más de 20 tareas | API |
| Verificación masiva | API |
| Enviar mensajes a Chat | API v3 (ver `reference/clickup-api.md`) |
| Resto de la sesión tras agotar el MCP | API |

El canal API requiere token registrado. Si no hay token, todo se hace por MCP y el diagnóstico valida la evidencia registrada. `rules/03-call-economy.md`.

## Rutas

```
Motor    La carpeta donde el agente cargó esta skill (ver state.instalaciones)
Config   %USERPROFILE%\.config\clickup-global-skill\
Legado   %USERPROFILE%\.config\clickup-noc\ (hasta migrar)
Agentes  reference/agents.md
```

La configuración nunca se edita desde el motor. `profile.json`, `grants.json` y `state.json` son del usuario.

La misma configuración se comparte entre agentes. El motor se instala en la carpeta global de skills de cada uno.

## Actualizaciones

Al inicio de la primera operación de una sesión, si `state.setup.completo` es `true` y `state.motor.ultimo_chequeo` tiene más de 24 horas, ejecutar `scripts\check-updates.ps1`.

- Si no hay versión nueva, seguir sin avisar.
- Si hay una versión nueva, avisar en una línea y preguntar si actualizar. No bloquear la tarea.
- La actualización solo se ejecuta con pedido explícito, siguiendo `workflows/update-engine.md`.
- Si la versión nueva cambia el nombre o la convención de extensiones, la actualización migra el motor, la configuración y todas las extensiones de `profile.proyectos[]` después de una única confirmación.
- Si el chequeo falla, ignorar y seguir. No reintentar en la misma sesión.

## Antes de cualquier escritura

```
1. doctor.ps1                    -> debe estar en verde
2. scripts\check-write.ps1 -Json -> permitido o denegado
3. Mostrar al usuario qué se va a hacer
4. Ejecutar
5. Verificar el resultado con una lectura puntual
```

La compuerta es la misma para MCP y para API: la herramienta MCP no consulta `grants.json` por su cuenta. Sin hook pre-tool del cliente, `check-write.ps1` es precondición verificable y evidencia, no intercepción.

Si falta cualquiera de los pasos, no se escribe.

## Cierre de una tarea

Estado final, fecha de fin con hora si la lista tiene campo, evidencia en `## Evidencia`, y el cuerpo sin perder secciones existentes. Detalle en `workflows/close-task.md`.

## Tiempo

El cronómetro nativo es único por usuario: arrancar uno detiene el anterior. El agente **no lo usa**.

Registra local, por sesión, y envía entradas manuales por API. Fases canónicas: planificación, ejecución, verificación. Se aceptan `desarrollo` y `pruebas` como alias heredados. Tipos: `esfuerzo` (fase obligatoria) y `ventana` (período de un suceso, sin fase).

Al crear o cerrar se inventaría el tiempo disponible y se incluye una propuesta de registro en el plan. En modo ejecución sin plan se aplica por defecto, salvo negativa del usuario.

La fecha de planificación sale del inicio real del trabajo, no del momento en que se creó la tarea.

Al registrar o documentar una tarea con agente IA, además del tiempo de ejecución se envía una entrada manual separada con nota `documentacion` calculada según `TIME-12`.

Detalle en `rules/08-time.md` y `workflows/track-time.md`.
