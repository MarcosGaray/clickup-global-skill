# Entrevista de configuración

Se ejecuta la primera vez y cada vez que `state.setup.completo` sea `false`. Es la **única** acción permitida hasta terminar.

## Mensaje de bienvenida

Se muestra una sola vez, al inicio de la primera configuración. Si `pasos_completados` ya tiene elementos, no se repite.

> Te voy a ayudar a configurar la skill de ClickUp.
>
> Sirve para que tu agente opere el espacio con reglas claras: hace lo que le pedís, pregunta antes de escribir, respeta las áreas donde no trabajás y deja registro de lo que hizo. No inventa datos ni actúa por su cuenta.
>
> Ventajas: permisos por lista y por acción, fechas con hora, tiempo registrado sin tocar tu cronómetro, y actualizaciones que no pisan tu configuración.
>
> Son unos minutos, en pasos cortos. Después podés cambiarlo cuando quieras.

## Reglas de la entrevista

1. **Un paso por vez.** No se avanza sin verificación del paso actual.
2. **Se guarda después de cada paso** en `state.json`, agregando su id a `setup.pasos_completados`.
3. **No se escribe nada en ClickUp** durante la entrevista, salvo la lectura de prueba del paso 2.
4. **No se piden credenciales en el chat.** Se pide la ruta del archivo.
5. **Si un paso falla, no se saltea.** Se explica el motivo y se detiene.
6. **Nunca se propone modificar el motor** para destrabar un paso. Se informa y se pide soporte.
7. **Preguntas abiertas para identificadores.** Cuando la respuesta esperada es un id, una ruta o un nombre exacto, preguntar en texto libre. No ofrecer opciones cerradas que obliguen a un turno extra.

## Estado y reanudación

No se usa un puntero único. Se usa una lista de pasos completados:

```json
"setup": {
  "entrevista_version": 2,
  "pasos_completados": ["entorno", "mcp", "api", "lectura", "rol", "areas"],
  "paso": "areas",
  "completo": false,
  "fecha": null
}
```

Orden canónico:

```
entorno → mcp → api → lectura → rol → areas → sensibles → proyectos → permisos → cierre
```

El siguiente paso es **el primero de la lista que no esté en `pasos_completados`**. Así, si una versión nueva agrega un paso, se ejecuta en el próximo arranque aunque el resto esté completo. Nunca se saltea en silencio.

Al cerrar cada paso: agregar su id a `pasos_completados` y actualizar `paso` con el id recién completado.

## Paso 0 · Entorno

Detectar y confirmar, en una sola respuesta:

- Sistema operativo y versión de PowerShell.
- Directorio del motor instalado.
- Directorio de configuración.
- Agente actual y su carpeta global de skills.
- Si existe `profile.json`: mostrar empresa, áreas y estado de configuración, y preguntar si se continúa o se reconfigura.

### Repositorio

Buscar la carpeta del repositorio en este orden:

1. `source_repo` de la instalación actual en `state.instalaciones`.
2. El directorio actual, si contiene `dist\MANIFEST.json` y `scripts\install.ps1`.
3. Preguntar al usuario la ruta.

Si la carpeta tiene `dist\MANIFEST.json` y `scripts\install.ps1`, es el repositorio fuente. Ejecutar:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<motor>\scripts\ensure-repo.ps1" -RepoRoot "<ruta>" -TargetDir "<motor>"
```

- Si no hay Git, el script lo instala sin preguntar (winget o MinGit portable).
- Si la carpeta es una descarga, la trackea con `origin`; no hace `pull` ni toca archivos.
- Si ya es un clon, no cambia el `origin` existente.
- Si falla, informar el motivo y seguir. No bloquear la configuración.

### Agente actual

Reconocerse por el propio contexto: nombre del agente, prompt de sistema, herramientas y la ruta desde la que se cargó esta skill. Como respaldo, variables de entorno. Resolver la carpeta global con `reference/agents.md`.

- Si el agente se reconoce: verificar que el motor actual esté en su carpeta global y registrado en `state.instalaciones`. Si no está, proponer instalarlo ahí con `<repo>\scripts\install.ps1 -TargetDir <ruta> -AgentName <nombre>` y confirmar la ruta antes de escribir.
- Si no se reconoce: preguntar en texto libre "¿Para qué agente querés configurar la skill?". No asumir por el sistema operativo, por el directorio ni por el nombre del equipo.
- Si la carpeta candidata no existe, no crearla a ciegas: pedir confirmación.

Reconfigurar **no borra permisos**. Los permisos se revocan explícitamente.

Al confirmar: `entorno`.

## Paso 1 · Conectar el MCP

Objetivo: que el usuario entienda qué autoriza y por qué.

Explicación mínima, en lenguaje llano:

> El MCP es un conector entre tu agente y ClickUp. Se autoriza una vez con OAuth2: vos iniciás sesión en ClickUp y aprobás el acceso. El agente recibe un permiso temporal y no ve tu contraseña. Podés revocarlo cuando quieras desde tu cuenta de ClickUp.

Después:

1. Verificar que la herramienta MCP responde.
2. Leer la identidad: usuario, email y zona horaria.
3. Confirmar con el usuario que esa identidad es la correcta.
4. Si la zona horaria no es la esperada, **detenerse**. Todas las fechas dependen de ella.

Al confirmar:

- `empresa.team_id` y `empresa.nombre` en el perfil.
- `workspaces.principal` y `workspaces.habilitados` en el perfil.
- Usuario, email y zona horaria en la **evidencia**, no en el perfil. El perfil no tiene campos de identidad.

Paso completado: `mcp`.

## Paso 1.5 · Canal API (opcional)

Preguntar, sin presionar:

> El MCP alcanza para operar. La API suma: fechas con hora, barridos de más de 20 tareas, verificación masiva, registro de tiempo y respaldo cuando el MCP agota su límite diario. El costo: el token tiene todos tus permisos y hay que guardarlo en un archivo fuera del repositorio. ¿Querés configurarlo?

Si acepta:

1. Pedir la ruta del archivo donde guardó su token personal. **Nunca el token en el chat.**
2. Leer el archivo y validar con `GET user`.
3. Guardar el token en `%USERPROFILE%\.config\clickup-global-skill\token`.
4. Verificar que devuelve el mismo usuario que el MCP. Si no coincide, detenerse.
5. `canales.api = true`.

Si rechaza: `canales.api = false`.

El token se puede configurar después; no bloquea la entrevista.

Paso completado: `api`.

## Paso 2 · Lectura de prueba

Objetivo: probar identidad, workspace y permisos en una sola operación, sin dejar rastro.

Pedir al usuario:

> Pedime leer algo del espacio. Cualquier cosa que veas: una lista, una tarea, una carpeta.

Ejecutar la lectura y devolver **tres datos concretos**: nombre del elemento, ubicación y estado. No resumir ni interpretar.

Si la lectura falla: no se avanza. Se informa el error exacto.

Paso completado: `lectura`.

## Paso 3 · Rol

Pregunta única:

> ¿Trabajás en desarrollo de sistemas?

- **No:** se continúa con configuración de operación. Sin proyectos.
- **Sí:** se habilita la rama de proyectos.

Nunca se asume por el directorio, por el correo ni por el nombre del equipo.

Paso completado: `rol`.

## Paso 4 · Áreas de trabajo

Objetivo: declarar qué áreas son propias y cuáles ajenas.

1. Pedir al usuario que indique las carpetas o listas donde trabaja habitualmente.
2. Resolver cada una **desde la lista hacia arriba**: leer la lista, obtener su carpeta y su space. No listar spaces.
3. Confirmar el nombre visible de cada una.
4. Marcar `alcance: propia` o `ajena` y `uso: trabajo` o `uso: solicitudes`.
5. Para cada área propia, resolver estados y campos desde la lista real.

**Carpeta sin listas.** Si `GET folder` devuelve la carpeta sin listas, no asumir que está vacía. Último recurso: leer tareas del workspace y agrupar por `list.id`. Documentado en `reference/clickup-api.md`.

**Acceso acotado a carpeta o lista (401/403).** Si `GET space` o `GET folder` devuelve 401/403 (por ejemplo, `ACCESS_015`), no reintentar ni listar spaces. Pedir al usuario la URL o el ID de la lista concreta y continuar con los endpoints de lista: `GET list/{id}` y `GET list/{id}/field`. Si la lista no se puede leer, no declarar el área.

**Lista vacía.** Una lista compartida sin tareas no aparece en el barrido `team/{id}/task`. Ese barrido devuelve tareas, no listas: no usarlo para descubrir listas. Si falta el ID, pedirlo.

**Documentación.** Preguntar aparte:

> ¿Hay una carpeta, sección o documento específico donde se registra documentación del equipo?

Si responde que sí:

- Si es un **documento de ClickUp**: registrar en `docs[]` con `id`, `nombre` y `uso: documentacion`. No se lee el contenido en este paso, solo el título y la cantidad de páginas.
- Si es una **lista**: registrarla como área con `uso: trabajo` y marcar en el nombre que es documentación.

Prohibido inventar un área, una lista, un documento o un estado. Si no se puede leer, no se declara.

Paso completado: `areas`.

## Paso 4.5 · Zonas restringidas

Preguntar de forma directa:

> ¿Hay algún archivo, página, carpeta o documento con información sensible (contraseñas, claves, accesos, datos personales) que el agente no deba leer, citar, copiar ni modificar?

Si responde que sí, para cada objeto:

1. Pedir el nombre y la ubicación.
2. Resolver el identificador **sin abrir el contenido**.
3. Registrar en `sensitive[]`: `id`, `tipo`, `clase`, `nombre` y `doc_id` si es una página.
4. Confirmar la clase: `credenciales`, `personal`, `contractual` u `otro`.

Reglas que se explican al usuario en este paso:

- Credenciales: no se leen nunca, ni con autorización.
- Las demás: solo con pedido explícito y doble confirmación.
- Nunca se copian fuera de ClickUp.
- Nunca se modifican ni se eliminan.

Si responde que no, dejar `sensitive: []` y continuar.

Paso completado: `sensibles`.

## Paso 5 · Proyectos

Preguntar:

> ¿Cuáles de tus proyectos registran tareas en ClickUp? Solo esos. Los proyectos sin registro en ClickUp no se configuran.

Para cada proyecto elegido:

1. Pedir el directorio local. Verificar que existe.
2. Guardar `slug`, `root`, `area` y las listas asociadas.
3. **Crear la skill de extensión. Es obligatoria.** No hay opción de dejarlo sin vincular.
   - Destino: `<repo>/.agents/skills/clickup-global-skill-<slug>/SKILL.md`.
   - Si ya existe y declara `extends: clickup-global-skill`, registrarla y no tocarla.
   - Si existe con el nombre heredado `clickup-noc-<slug>` y declara `extends: clickup-noc`, registrarla como legado y ofrecer migrarla con `scripts\update.ps1`.
   - Si no existe, crearla con `scripts\install-project.ps1` y pedir al usuario los identificadores. La entrevista no los inventa.
4. Si el proyecto ya tiene otro skill de ClickUp, informarlo. **No se modifica, no se depreca y no se borra.** La extensión se aplica por defecto.

Después, una línea:

> Si más adelante sumás un proyecto, podés engancharlo a esta misma skill global. No hace falta reconfigurar nada.

Los directorios son de la máquina. No se sincronizan, no se publican, no se comparten.

Si un directorio no existe, se advierte: el proyecto queda registrado pero el diagnóstico lo marcará hasta que el repo esté clonado.

Paso completado: `proyectos`.

## Paso 6 · Permisos iniciales

Preguntar, uno por uno, qué quiere habilitar. Nunca otorgar por defecto.

| Operación | Destino | Pregunta |
|---|---|---|
| `crear` | lista | ¿Querés que pueda crear tareas en `<lista>`? |
| `actualizar` | lista | ¿Querés que pueda modificar tareas existentes? |
| `cerrar` | lista | ¿Querés que pueda cerrar tareas? |
| `comentar` | lista | ¿Querés que pueda comentar? (por defecto no) |
| `time_tracking` | lista | ¿Querés que registre tiempo en tareas de desarrollo? |
| `documentar` | documento | ¿Querés que pueda crear o actualizar páginas en `<documento>`? |
| `archivar` | — | No se ofrece. Se pide en el momento. |
| `eliminar` | — | No se ofrece. Se pide en el momento. |

Cada permiso se registra con fecha, motivo y alcance.

`documentar` se otorga **sobre el documento**, con `target_type: doc`. Si no hay documentos declarados, no se ofrece. Prohibido otorgarlo sobre listas como reemplazo.

**Nunca se otorga un permiso sobre una zona restringida.** Si el usuario lo pide, se explica que está bloqueado por diseño.

Paso completado: `permisos`.

## Paso 7 · Cierre

1. **Mostrar un resumen** antes de escribir: áreas con sus listas, documentos, zonas restringidas, proyectos y permisos. Una sola confirmación. Si algo está mal, se corrige y se vuelve a mostrar.
2. **Evidencia.** Sin token es obligatoria: escribir `%USERPROFILE%\.config\clickup-global-skill\evidence\mcp.json` con usuario, zona horaria, workspace, listas con estados y campos, y documentos. Con token es opcional y sirve de auditoría. Formato en `verify-mcp.md`.
3. Ejecutar `doctor.ps1`.
4. Si falla por algo corregible (un id mal copiado, un estado inexistente), corregir **la configuración**, nunca el motor.
5. Si falla por otra causa, informar y pedir soporte. No se marca completo.
6. Si pasa, escribir `setup.completo = true`, `setup.fecha` y agregar `cierre`.
7. Informar en tres líneas: áreas configuradas, permisos otorgados, cómo se revoca un permiso.
8. Recordar una sola cosa: la skill no va a actuar sin pedido.

## Paso 8 · Otros agentes (opcional)

Se ejecuta una sola vez, después de marcar `cierre` y antes del mensaje de cierre.

> ¿Usás otro agente además de este? Puedo instalar la misma skill ahí.
> Comparte tu configuración: no se duplica ni se vuelve a configurar.
> Podés sumar todos los que quieras.

Por cada agente, en bucle hasta que el usuario diga que no hay más:

1. Preguntar cuál es. Texto libre, sin opciones cerradas.
2. Reconocer el agente y resolver su carpeta global de skills con `reference/agents.md`.
   - Si no se reconoce, preguntar la ruta.
   - Las rutas de la tabla son candidatas: se prueban, nunca se asumen.
3. Verificar la carpeta:
   - Si existe y contiene subcarpetas con `SKILL.md`, es compatible: proponerla.
   - Si existe pero no tiene `SKILL.md`, no asumir: preguntar.
   - Si no existe, no crearla a ciegas: pedir la ruta y confirmar antes de crearla.
4. Confirmar la ruta antes de escribir.
5. Verificar que el agente lea `SKILL.md`. Si no, avisar que no es compatible y no instalar.
6. Instalar: `<repo>\scripts\install.ps1 -TargetDir <ruta> -AgentName <nombre>`.
7. Queda registrado en `state.instalaciones` con `source_repo` y `source_remote`.
8. Aclarar tres cosas:
   - El MCP se conecta aparte en ese agente.
   - El token y el perfil son los mismos.
   - Hay que reiniciarlo para que descubra la skill.
9. Preguntar si hay otro más. Repetir.

Las rutas por defecto y las señales de reconocimiento están en `reference/agents.md`. No se asume el agente por el sistema operativo, por el directorio ni por el nombre del equipo. Si hay duda, se pregunta.

Sin límite de agentes. Se deduplica por ruta: si ya está registrada, se informa y no se reinstala.

Después, `scripts\update.ps1` sin argumentos actualiza todas las instalaciones registradas.

## Mensaje de cierre

Se muestra una sola vez, al marcar `cierre`.

> Listo. La skill quedó configurada.
>
> Gracias por usarla. Si ves algo que se puede mejorar o que no te cerró, dale el aviso al creador. Todo feedback constructivo es tenido en cuenta.
>
> La skill revisa si hay una versión nueva una vez al día y te avisa. No actualiza sola: la actualización la decidís vos.

Si el usuario responde con una mejora, seguir `propose-change.md`. El mensaje visible no promete cambios inmediatos.

## Migración de perfiles anteriores

Si `setup.pasos_completados` no existe, derivarlo de `setup.paso`:

| `paso` anterior | `pasos_completados` |
|---|---|
| `no_iniciado` | `[]` |
| `mcp_ok` | `entorno, mcp` |
| `api_ok` | `entorno, mcp, api` |
| `lectura_ok` | `entorno, mcp, api, lectura` |
| `rol` | `... lectura, rol` |
| `areas` | `... rol, areas` |
| `sensibles` | `... areas, sensibles` |
| `proyectos` | `... sensibles, proyectos` |
| `completo` | todos |

Con `entrevista_version` menor que la vigente, se re-ejecutan solo los pasos que falten.
