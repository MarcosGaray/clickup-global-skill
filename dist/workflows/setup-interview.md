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
> Son unos minutos, en 5 pasos cortos. Después podés cambiarlo cuando quieras.

## Reglas de la entrevista

1. **Un paso por vez.** No se avanza sin la confirmación del usuario sobre el paso actual.
2. **Se guarda después de cada paso** en `state.json`, agregando su id a `setup.pasos_completados`.
3. **No se escribe nada en ClickUp** durante la entrevista, salvo la lectura de prueba del paso 1.
4. **No se piden credenciales en el chat.** Si hace falta un token o una API key, se pide la ruta del archivo.
5. **Lo prescindible no frena la entrevista.** Si falla algo que no impide seguir (revisar el repo, Git, detalle de campos), se avisa en lenguaje llano y se continúa. Si falla algo que bloquea (conexión, identidad, zona horaria, lectura de prueba), se detiene y se explica el motivo sin mostrar errores crudos.
6. **Nunca se propone modificar el motor** para destrabar un paso. Se informa y se pide soporte.
7. **Identificadores por link o nombre.** Cuando se necesita un id, una ruta o un nombre exacto, se pide en texto libre ("pegame el link", "decime el nombre") y el agente lo resuelve. Si no lo resuelve, recién ahí pide ayuda. No se ofrecen opciones cerradas que obliguen a un turno extra.

## Cómo se comunica

- Cada paso se anuncia con su número y para qué sirve: `Paso 2 de 5 · Dónde trabajás`.
- **Lenguaje llano.** No se muestran nombres de scripts, archivos de configuración, endpoints, campos internos, códigos de error ni comandos. Sí se pueden nombrar **MCP**, **API key** y **token**, con una frase que explique qué son.
- Los mensajes usan ejemplos concretos: "pegame el link de la lista", "decime el nombre".
- Al cerrar cada paso, un resumen de una línea y la confirmación.
- Si algo no se pudo verificar: "no pude verificar X; lo vemos después", sin detalles técnicos.

## Pasos para el usuario

| Paso | Qué resuelve | Ids internos |
|---|---|---|
| 1 de 5 · Conectar ClickUp | Entorno, conector MCP, API key opcional y lectura de prueba | `entorno`, `mcp`, `api`, `lectura` |
| 2 de 5 · Dónde trabajás | Rol, áreas de trabajo y zonas sensibles | `rol`, `areas`, `sensibles` |
| 3 de 5 · Proyectos | Proyectos que registran tareas en ClickUp | `proyectos` |
| 4 de 5 · Permisos | Qué puede hacer el agente y dónde | `permisos` |
| 5 de 5 · Cierre | Resumen, verificación y cierre | `cierre` |

El estado sigue guardando los ids internos en el orden canónico:

```
entorno → mcp → api → lectura → rol → areas → sensibles → proyectos → permisos → cierre
```

El siguiente paso es **el primero de la lista que no esté en `pasos_completados`**. Si una versión nueva agrega un id, se ejecuta en el próximo arranque aunque el resto esté completo. Nunca se saltea en silencio. Al cerrar cada id: agregarlo a `pasos_completados` y actualizar `paso` con el id recién completado.

## Reconfigurar sin repetir todo

Si la configuración ya está completa y el usuario quiere cambiar algo:

> ¿Qué querés cambiar: áreas, permisos, zonas sensibles o proyectos?

Se ejecuta solo la parte pedida y se guarda. Reconfigurar **no borra permisos**: se revocan explícitamente. Si pide cambiar la conexión (MCP o API key), se ejecuta el paso 1.

---

## Paso 1 de 5 · Conectar ClickUp

> Paso 1 de 5 · Conectar ClickUp. Sirve para que pueda entrar a tu espacio.

### 1.1 · Entorno (id: `entorno`)

Lo resuelve el agente en silencio, sin preguntar y sin mostrar detalles técnicos. Detecta y confirma en una sola respuesta interna:

- Sistema operativo y versión de PowerShell.
- Directorio del motor instalado y directorio de configuración.
- Agente actual y su carpeta global de skills.
- Si existe `profile.json`: empresa, áreas y estado de configuración, y preguntar si se continúa o se reconfigura.

**Repositorio (interno).** Buscar la carpeta del repositorio en este orden: `source_repo` de la instalación actual en `state.instalaciones`; el directorio actual, si contiene `dist\MANIFEST.json` y `scripts\install.ps1`; preguntar al usuario la ruta. Si es el repositorio fuente, ejecutar `scripts\ensure-repo.ps1 -RepoRoot "<ruta>" -TargetDir "<motor>"`: instala Git si falta, trackea sin tocar archivos y no pisa un `origin` existente. Si falla, avisar en una línea y seguir.

**Agente actual (interno).** Reconocerse por el propio contexto (nombre, prompt de sistema, herramientas, ruta de la skill). Resolver la carpeta global con `reference/agents.md`. Si se reconoce, verificar que el motor esté en su carpeta global y registrado en `state.instalaciones`; si no, proponer instalarlo con `<repo>\scripts\install.ps1 -TargetDir <ruta> -AgentName <nombre>` y confirmar la ruta. Si no se reconoce, preguntar en texto libre "¿Para qué agente querés configurar la skill?". No asumir por el sistema operativo, el directorio ni el nombre del equipo. Si la carpeta candidata no existe, no crearla a ciegas.

Lo único que ve el usuario: "Estoy corriendo en este equipo; ya ubiqué mi carpeta de trabajo." (y, si algo necesita confirmación, la pregunta puntual).

Al confirmar: `entorno`.

### 1.2 · Conector MCP (id: `mcp`)

Explicación en lenguaje llano:

> El MCP es el conector entre tu agente y ClickUp. Se autoriza una vez: vos iniciás sesión en ClickUp y aprobás el acceso. Yo no veo tu contraseña y lo podés revocar cuando quieras desde tu cuenta de ClickUp.

Después (interno):

1. Verificar que la herramienta MCP responde.
2. Leer la identidad: usuario, email y zona horaria.
3. Confirmar con el usuario que esa identidad es la correcta.
4. Si la zona horaria no es la esperada, **detenerse**: todas las fechas dependen de ella.

Al confirmar: `empresa.team_id` y `empresa.nombre`; `workspaces.principal` y `workspaces.habilitados`. Usuario, email y zona horaria van a la **evidencia**, no al perfil.

Paso completado: `mcp`.

### 1.3 · API key (opcional) (id: `api`)

Preguntar, sin presionar:

> El MCP alcanza para operar. Con tu API key personal (el token) sumás: fechas con hora, búsquedas grandes, registro de tiempo y un respaldo si el MCP agota su límite diario. El token tiene todos tus permisos y se guarda en un archivo de tu PC, fuera del repositorio. ¿Querés configurarla?

Si acepta (interno): pedir la ruta del archivo donde guardó su token personal (**nunca el token en el chat**); leer el archivo y validar con `GET user`; guardar el token en `%USERPROFILE%\.config\clickup-global-skill\token`; verificar que devuelve el mismo usuario que el MCP (si no coincide, detenerse); `canales.api = true`.
Si rechaza: `canales.api = false`. Se puede configurar después; no bloquea la entrevista.

Paso completado: `api`.

### 1.4 · Lectura de prueba (id: `lectura`)

Pedir al usuario:

> Pedime leer algo de tu espacio: una lista, una tarea, una carpeta. Pegame el link o decime el nombre.

Ejecutar la lectura y devolver **tres datos concretos**: nombre del elemento, ubicación y estado. No resumir ni interpretar.
Si falla: "No pude leerlo. ¿Probamos con otro?" y no se avanza.

Paso completado: `lectura`.

---

## Paso 2 de 5 · Dónde trabajás

> Paso 2 de 5 · Dónde trabajás. Sirve para saber en qué listas trabajás y qué no debo tocar.

### 2.1 · Rol (id: `rol`)

Pregunta única:

> ¿Trabajás en desarrollo de sistemas?

- **No:** se continúa con configuración de operación. Sin proyectos.
- **Sí:** se habilita la rama de proyectos.

Nunca se asume por el directorio, por el correo ni por el nombre del equipo.

Paso completado: `rol`.

### 2.2 · Áreas de trabajo (id: `areas`)

Objetivo: declarar qué áreas son propias y cuáles ajenas.

1. Ofrecer las listas que el agente puede ver, para marcar:

   > Estas son las listas que veo: <nombres>. ¿En cuáles trabajás vos?

   Si no hay listas visibles o son demasiadas, pedir link o nombre: "Pegame el link de una lista o decime su nombre."

2. Resolver cada una **desde la lista hacia arriba** (interno: leer la lista, su carpeta y su space; no listar spaces).
3. Confirmar el nombre visible de cada una.
4. Marcar `alcance: propia` o `ajena` y `uso: trabajo` o `uso: solicitudes`.
5. Para cada área propia, resolver estados y campos desde la lista real (interno).

Casos técnicos (interno):

- **Carpeta sin listas.** Si `GET folder` la devuelve sin listas, no asumir que está vacía. Último recurso: leer tareas del workspace y agrupar por `list.id`.
- **Acceso acotado (401/403).** No reintentar ni listar spaces. Pedir la URL o el ID de la lista concreta y continuar con `GET list/{id}` y `GET list/{id}/field`. Si no se puede leer, no declarar el área.
- **Lista vacía.** No aparece en el barrido `team/{id}/task`; si falta el ID, pedirlo.
- Prohibido inventar un área, una lista, un documento o un estado.

**Documentación y páginas.** En la entrevista **no se pregunta**. Se descubre al usarla la primera vez (ver "Documentación y páginas — descubrimiento al usarla").

Paso completado: `areas`.

### 2.3 · Zonas sensibles (id: `sensibles`)

Pregunta única:

> ¿Hay algún documento, página, carpeta o archivo con información sensible (contraseñas, claves de acceso, datos personales) que no quiera que lea, cite, copie ni modifique?

Si responde que sí (interno): pedir nombre y ubicación (link o nombre); resolver el identificador **sin abrir el contenido**; clasificar la clase por su cuenta (`credenciales`, `personal`, `contractual` u `otro`) sin preguntarla; registrar en `sensitive[]` con `id`, `tipo`, `clase`, `nombre` y `doc_id` si es una página.

Se explica al usuario en una línea: "Las credenciales no las leo nunca; el resto, solo con tu pedido explícito. Nunca las copio ni las modifico."

Si responde que no: `sensitive: []` y continuar.

Paso completado: `sensibles`.

---

## Paso 3 de 5 · Proyectos (id: `proyectos`)

> Paso 3 de 5 · Proyectos. Sirve para vincular los proyectos que registran tareas en ClickUp.

Preguntar:

> ¿Cuáles de tus proyectos registran tareas en ClickUp? Solo esos. Los proyectos sin registro en ClickUp no se configuran.

Para cada proyecto (interno):

1. Pedir la carpeta del proyecto ("¿En qué carpeta de tu PC está?"; aceptar link o ruta) y verificar que existe. Si no existe: avisar "lo registro y lo vemos cuando esté el proyecto".
2. Guardar `slug`, `root`, `area` y las listas asociadas.
3. **Crear la skill de extensión. Es obligatoria.**
   - Destino: `<repo>/.agents/skills/clickup-global-skill-<slug>/SKILL.md`.
   - Si ya existe y declara `extends: clickup-global-skill`, registrarla y no tocarla.
   - Si existe con el nombre heredado `clickup-noc-<slug>` y declara `extends: clickup-noc`, registrarla como legado y ofrecer migrarla con `scripts\update.ps1`.
   - Si no existe, crearla con `scripts\install-project.ps1` y pedir al usuario los identificadores. La entrevista no los inventa.
4. Si el proyecto ya tiene otro skill de ClickUp, informarlo. **No se modifica, no se depreca y no se borra.** La extensión se aplica por defecto.

Después, una línea: "Si más adelante sumás un proyecto, podés engancharlo a esta misma skill global. No hace falta reconfigurar nada."

Los directorios son de la máquina. No se sincronizan, no se publican, no se comparten.

Paso completado: `proyectos`.

---

## Paso 4 de 5 · Permisos (id: `permisos`)

> Paso 4 de 5 · Permisos. Sirve para decidir qué puede hacer el agente y dónde.

Para cada área propia, preguntar con opciones (multiple choice) en lenguaje natural:

> ¿Qué querés que pueda hacer en "<lista>"? Marcá todo lo que sí:
> - [ ] Crear tareas
> - [ ] Modificar tareas existentes
> - [ ] Cerrar tareas
> - [ ] Registrar tiempo
> - [ ] Comentar tareas (no recomendado: la evidencia va en el cuerpo de la tarea)
> - [ ] Nada por ahora

Cada opción corresponde a una operación interna: `crear`, `actualizar`, `cerrar`, `time_tracking`, `comentar`.

Si ya hay documentos declarados en el perfil, preguntar aparte:

> ¿Querés que pueda crear y editar páginas en "<documento>"?

Eso corresponde a `documentar`, siempre sobre el documento (`target_type: doc`); prohibido otorgarlo sobre listas como reemplazo.

`archivar` y `eliminar` no se ofrecen: se piden en el momento.
**Nunca se otorga un permiso sobre una zona restringida.** Si el usuario lo pide, se explica que está bloqueado por diseño.
Cada permiso se registra con fecha, motivo y alcance. Nunca se otorga por defecto.

Paso completado: `permisos`.

---

## Paso 5 de 5 · Cierre (id: `cierre`)

> Paso 5 de 5 · Cierre. Último chequeo y resumen.

1. **Resumen en lenguaje natural** antes de cerrar, con una sola confirmación:

   > Esto es lo que quedó: en "<lista>" puedo crear, modificar y cerrar; no puedo comentar ni borrar. Zonas sensibles: <…>. Proyectos: <…>. ¿Está bien?

   Si algo está mal, se corrige y se vuelve a mostrar.
2. **Evidencia (interno).** Sin token es obligatoria: `%USERPROFILE%\.config\clickup-global-skill\evidence\mcp.json` con usuario, zona horaria, workspace, listas con estados y campos, y documentos. Con token es opcional. Formato en `verify-mcp.md`.
3. Ejecutar `doctor.ps1` (interno). Si falla por algo corregible (un id mal copiado, un estado inexistente), corregir **la configuración**, nunca el motor. Si falla por otra causa, informar y no marcar completo.
4. Si pasa: `setup.completo = true`, `setup.fecha` y agregar `cierre`.
5. Informar en tres líneas: "Listo: <n> áreas configuradas, <n> permisos otorgados. Para revocar un permiso, pedime 'revocá <permiso>'."
6. Recordar una sola cosa: "La skill no va a actuar sin pedido."

## Paso opcional · Otros agentes

Se ejecuta una sola vez, después de marcar `cierre`. No lleva id.

> ¿Usás otro agente además de este? Puedo instalar la misma skill ahí. Comparte tu configuración: no se duplica ni se vuelve a configurar.

Por cada agente, en bucle hasta que el usuario diga que no hay más:

1. Preguntar cuál es. Texto libre, sin opciones cerradas.
2. Resolver su carpeta global de skills con `reference/agents.md`. Las rutas de la tabla son candidatas: se prueban, nunca se asumen.
3. Verificar la carpeta: si existe y contiene subcarpetas con `SKILL.md`, proponerla; si existe pero no tiene `SKILL.md`, preguntar; si no existe, pedir la ruta y confirmar antes de crearla.
4. Instalar con `<repo>\scripts\install.ps1 -TargetDir <ruta> -AgentName <nombre>`. Queda registrado en `state.instalaciones`.
5. Aclarar tres cosas: el MCP se conecta aparte en ese agente; el token y el perfil son los mismos; hay que reiniciarlo para que descubra la skill.
6. Preguntar si hay otro más. Repetir.

Sin límite de agentes. Se deduplica por ruta. Después, `scripts\update.ps1` sin argumentos actualiza todas las instalaciones registradas.

## Mensaje de cierre

Se muestra una sola vez, al terminar.

> Listo. La skill quedó configurada.
>
> Gracias por usarla. Si ves algo que se puede mejorar o que no te cerró, dale el aviso al creador. Todo feedback constructivo es tenido en cuenta.
>
> La skill revisa si hay una versión nueva una vez al día y te avisa. No actualiza sola: la actualización la decidís vos.

Si el usuario responde con una mejora, seguir `propose-change.md`. El mensaje visible no promete cambios inmediatos.

## Documentación y páginas — descubrimiento al usarla

La entrevista ya no pregunta por documentos ni páginas. Se registran cuando el usuario los usa por primera vez:

1. Cuando el usuario pide documentar (crear o editar una página) o menciona un documento, pedir link o nombre: "Pegame el link del documento o decime cómo se llama".
2. Resolver el documento **sin leer el contenido**: solo título y cantidad de páginas. Si es una página, resolver a qué documento pertenece. Si la documentación vive en una lista, registrarla como área con `uso: trabajo` y un nombre que indique que es documentación.
3. Registrar en `docs[]` del perfil: `{ "id": "<doc>", "nombre": "<nombre visible>", "uso": "documentacion" }`.
4. Preguntar una sola vez: "¿Querés que pueda crear y editar páginas en <documento>?" Si acepta, otorgar `documentar` con `target_type: doc`; si no, queda solo lectura.
5. Si el documento ya estaba declarado, no se vuelve a preguntar.

Prohibido inventar un documento: si no está declarado, no se escribe.

## Anexo técnico (para curiosos)

Solo se muestra si el usuario lo pide. No forma parte del flujo de la entrevista.

- Todo lo que se guarda vive en `%USERPROFILE%\.config\clickup-global-skill\`: `state.json` (progreso), `profile.json` (empresa, áreas, zonas sensibles, proyectos, documentos), `grants.json` (permisos) y `token` (API key, opcional).
- La verificación final es `scripts\doctor.ps1`; si falla, se corrige la configuración, nunca el motor.
- El repo fuente se detecta con `dist\MANIFEST.json` y `scripts\install.ps1`.
- La API key (token) se guarda en un archivo local, fuera del repositorio; nunca en `profile.json` ni en el chat.
- Para instalar en otro agente: `scripts\install.ps1 -TargetDir <ruta> -AgentName <nombre>`; para actualizar todas las instalaciones: `scripts\update.ps1`.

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
