# Releases

Cambios que se ven al usar la skill. El detalle técnico está en [CHANGELOG.md](CHANGELOG.md).

| Versión | Fecha | Lo más importante |
|---|---|---|
| 2.3.0 | 2026-12-28 | Entrevista en lenguaje llano, en 5 pasos y sin preguntas técnicas; actualización automática al iniciar sesión |
| 2.2.0 | 2026-12-26 | Formato de mensajes en ClickUp Chat documentado: negrita con `**texto**`, cursiva con `*texto*` |
| 2.1.0 | 2026-12-18 | Tiempo de documentación con agente IA como entrada aparte (nota `documentacion`) |
| 2.0.1 | 2026-12-14 | Corrige falso solapamiento con entradas legadas sin tarea |
| 2.0.0 | 2026-12-14 | Renombre a clickup-global-skill, tiempo genérico y migración automática |
| 1.8.0 | 2026-12-08 | Registro de tiempo obligatorio en el motor global |
| 1.7.0 | 2026-12-08 | Compuerta de escritura única para MCP y API |
| 1.6.0 | 2026-12-05 | Repo auto-trackeado, agentes genéricos y aviso de actualizaciones |
| 1.5.0 | 2026-12-05 | Instalación en otros agentes desde la configuración |
| 1.4.1 | 2026-12-05 | Bienvenida, cierre y esta página |
| 1.4.0 | 2026-12-05 | Reanudación por pasos y permisos por documento |
| 1.3.2 | 2026-12-05 | Extensiones sin límite de líneas |
| 1.3.1 | 2026-12-05 | Documentos en API v3 |
| 1.3.0 | 2026-12-04 | Zonas restringidas y documentación |
| 1.2.0 | 2026-12-04 | Registro de tiempo local |
| 1.1.0 | 2026-12-04 | Skills por proyecto |
| 1.0.0 | 2026-12-04 | Versión inicial |

## v2.3.0

- La entrevista de configuración se agrupa en 5 pasos en lenguaje llano: Conectar ClickUp, Dónde trabajás, Proyectos, Permisos y Cierre.
- Ya no pregunta por documentación ni páginas: se descubren al usarlas por primera vez (ahí se registra el documento y se pide el permiso para editar páginas).
- Zonas sensibles: una sola pregunta, sin clasificaciones técnicas.
- Permisos: opciones para marcar sobre las listas detectadas; archivar y eliminar siguen fuera de la entrevista.
- Si algo no se puede verificar, avisa en lenguaje llano y sigue; reconfigurar se hace por partes.
- Los ids internos del progreso y el orden canónico no cambian: la configuración existente se reanuda igual.
- Actualización automática al iniciar sesión: una tarea programada consulta el repositorio, baja los cambios y los instala en todos los agentes.

## v2.2.0

- La referencia de API documenta ClickUp Chat v3: listar canales, enviar mensajes, leer el detalle normalizado y probar por Self DM.
- Formato de texto en ClickUp Chat: `**texto**` es negrita (forma canónica), `*texto*` es cursiva, `__texto__` se normaliza a `**texto**`, `***texto***` a `**_texto_**`; `<b>` y `<strong>` se muestran literales.
- El orden de lectura de la skill indica dónde consultar el formato antes de escribir mensajes en Chat.

## v2.1.0

- Al registrar o documentar una tarea con agente IA se agrega una entrada manual de tiempo separada en la misma tarea con nota `documentacion`.
- La duración es palabras del prompt que explican la tarea y piden documentar × 5 s, más el tiempo real de acción del agente hasta terminar la documentación.
- Se conserva la precisión en segundos o milisegundos y se informa el desglose en `## Evidencia`.

## v2.0.1

- Corrige el falso solapamiento al registrar tiempo deducido cuando existen entradas legadas sin `task_id`.
- Las entradas sin tarea ya no bloquean el registro de otras tareas.

## v2.0.0

- La skill se llama `clickup-global-skill`. La actualización migra el motor, la configuración y todas las extensiones configuradas después de una única confirmación.
- El tiempo se adapta a cualquier área: fases `planificacion`, `ejecucion` y `verificacion`; tipos `esfuerzo` y `ventana`.
- Al crear o cerrar una tarea se inspeccionan los campos de tiempo y se propone el registro. En modo ejecución sin plan se aplica por defecto.
- El tiempo deducido sale de mensajes, capturas, logs o datos provistos, con fuente y confianza. Nunca se inventan horas.
- Las instalaciones y extensiones con el nombre anterior se aceptan como legado durante la transición.

## v1.8.0

- El tiempo se registra siempre: registro local por fase y entrada manual enviada al cerrar.
- Sin permiso `time_tracking` no se abre la entrada; sin entrada enviada ni dispensa explícita, no hay estado terminal.
- La evidencia incluye total y desglose por fase. Manifiesto de reglas 1.5.0.

## v1.7.0

- La compuerta de escritura es una sola para MCP y API: `scripts/check-write.ps1` responde permitido o denegado antes de mutar.
- Un permiso denegado detiene la operación; uno permitido no reemplaza la confirmación para eliminar o archivar.
- Sin hook del cliente, la compuerta es precondición y evidencia, no intercepción. Aplica a todos los canales.

## v1.6.0

- Si descargaste el ZIP, la configuración lo convierte en repo git y lo deja siguiendo el remoto; si falta Git, lo instala.
- La skill reconoce el agente y resuelve su carpeta; si no, te pregunta.
- Antigravity App y CLI tienen rutas propias.
- En espacios compartidos, si el Space no es accesible, pide la lista y sigue.
- Avisa si hay una versión nueva; la actualización la decidís vos.
- En Windows, cómo saltear ExecutionPolicy.

## v1.5.0

- Al terminar la configuración, ofrece instalar la misma skill en otros agentes.
- Comparte la configuración: no se duplica nada.
- Registra cada destino y actualiza todos juntos.

## v1.4.1

- Mensaje de bienvenida al configurar.
- Mensaje de cierre con invitación a dar feedback.
- Esta página.

## v1.4.0

- La configuración se retoma por pasos: un paso nuevo se ejecuta al actualizar.
- Los permisos de documentación van sobre el documento, no sobre listas.
- Migración automática de permisos y estado.
- El validador rechaza claves desconocidas.
- Varios skills en un proyecto: gana la extensión, sin preguntar.

## v1.3.2

- Las extensiones de proyecto ya no tienen límite de 60 líneas.

## v1.3.1

- Los documentos se validan con la API v3. Antes daban 404.

## v1.3.0

- Zonas restringidas: credenciales que no se leen ni se copian.
- Documentación en Docs, sin eliminación.
- El diagnóstico funciona sin token.
- Extensión obligatoria por proyecto.

## v1.2.0

- Registro de tiempo local. El agente no toca el cronómetro nativo.

## v1.1.0

- Precedencia por proyecto: cada repositorio puede tener su skill.
- Plantilla y script para crearla.

## v1.0.0

- Versión inicial: reglas, workflows, instalación, actualización y diagnóstico.

## Cómo actualizar

```powershell
git pull
scripts\update.ps1
```

Si hay reglas nuevas, el diagnóstico pide aceptarlas.
