# Changelog

Formato: [Keep a Changelog](https://keepachangelog.com/es/1.1.0/). Versionado semántico.

Tipos de cambio: `motor`, `regla`, `esquema`, `seguridad`, `script`, `docs`.

## [2.3.0] - 2026-12-28

### script
- `scripts/auto-update.ps1`: consulta el repositorio (`git fetch`), baja los cambios en avance rápido y ejecuta `scripts/update.ps1` para actualizar todas las instalaciones registradas en `state.json` (todos los agentes). Deja log en `%USERPROFILE%\.config\clickup-global-skill\logs\auto-update.log`. No acepta reglas nuevas ni toca la configuración.
- `scripts/install-autoupdate-task.ps1`: crea el lanzador silencioso `<config>\auto-update.vbs` y registra la tarea programada `ClickUp-GlobalSkill-AutoUpdate` (al iniciar sesión del usuario). Con `-Unregister` la elimina.
- `scripts/install.ps1`: registra la tarea al instalar; nuevo parámetro `-SkipAutoUpdateTask` para pruebas.

### docs
- `workflows/setup-interview.md`: entrevista reescrita en lenguaje llano y agrupada en 5 pasos para el usuario (Conectar ClickUp, Dónde trabajás, Proyectos, Permisos, Cierre). Los ids internos y el orden canónico de `setup.pasos_completados` no cambian.
- Ya no pregunta por documentación ni páginas: se descubren al usarlas la primera vez y ahí se registra el documento y se pide el permiso `documentar`.
- Zonas sensibles con una sola pregunta (sin clasificación técnica); permisos con opciones para marcar sobre las listas detectadas (multiple choice); identificadores por link o nombre; lo prescindible no frena la entrevista; reconfiguración por partes; anexo técnico aparte.
- `docs/MAINTENANCE.md`: referencia actualizada a los pasos de `setup-interview.md`.

## [2.2.0] - 2026-12-26

### docs
- `reference/clickup-api.md`: nueva sección de ClickUp Chat API v3 (canales, envío, lectura y detalle) y tabla de formato normalizado por ClickUp: `**texto**` es negrita, `*texto*` pasa a `_texto_` (cursiva), `__texto__` se normaliza a `**texto**`, `***texto***` a `**_texto_**` y `<b>/<strong>` quedan literales.
- `SKILL.md`: acceso directo en el orden de lectura y matriz de canales para mensajes de Chat con formato; prueba de formato recomendada por Self DM.

## [2.1.0] - 2026-12-18

### regla
- `TIME-12`: al registrar o documentar una tarea con agente IA se agrega una entrada manual separada con nota `documentacion`; duración = palabras de los prompts que explican y piden documentar × 5 s + tiempo real desde el envío del prompt hasta el fin de la documentación.
- Manifiesto de reglas 1.7.0 con `TIME-12`.

### docs
- `SKILL.md`, `rules/08-time.md`, `workflows/track-time.md` y `RELEASES.md` actualizados con el tiempo de documentación.

## [2.0.1] - 2026-12-14

### script
- `Find-ClickUpTimeOverlap` solo considera entradas con el mismo `task_id`. Las entradas legadas sin tarea ya no producen falsos solapamientos al registrar tiempo deducido.
- Test de regresión con una entrada legada sin `task_id`, `id` ni `state`.

### docs
- `RELEASES.md`: entrada 2.0.1.

## [2.0.0] - 2026-12-14

### motor
- La skill pasa a llamarse `clickup-global-skill` (antes `clickup-noc`). Se actualizan repo, instalación, configuración, variables de entorno, esquemas y documentación.
- Migración automática de la configuración legada a `%USERPROFILE%\.config\clickup-global-skill\`, sin borrar la anterior.
- La actualización migra todas las instalaciones registradas y todas las extensiones de `profile.proyectos[]`: renombra carpetas, actualiza `name`, `extends: clickup-global-skill` y `requires`, conserva el contenido de dominio y respalda el `SKILL.md` original.
- `update.ps1` acepta `-DryRun` y `-Json`, es idempotente y reporta omitidos y conflictos.
- Se aceptan las rutas, variables y extensiones heredadas `clickup-noc` durante la transición.

### regla
- `TIME-10`: al crear o cerrar una tarea se inventarían los campos de tiempo nativos, los campos de fecha/duración de la lista, las entradas y el cronómetro nativo.
- `TIME-11`: tiempo deducido de la evidencia (mensajes, capturas, logs o datos provistos), con fuente, confianza, máximo de 24 horas y sin solapamientos.
- `TIME-05`: fases canónicas `planificacion`, `ejecucion`, `verificacion`; `desarrollo` y `pruebas` quedan como alias. Tipos `esfuerzo` y `ventana`.
- `TIME-08` y `TIME-09`: el plan aprobado confirma el envío; en modo ejecución sin plan la propuesta se aplica por defecto, salvo negativa. Se documenta `TIME-09`, que faltaba en el archivo.
- Manifiesto de reglas 1.6.0 con `TIME-10` y `TIME-11`.

### script
- `ClickUpTime.ps1`: fases genéricas, `Register-ClickUpTimeEntry` con inicio/fin explícitos, `Get-ClickUpTaskTimeInventory`, validación de ventanas y solapamientos, y store schema 2 compatible con el 1.
- `check-updates.ps1` informa `cambio_mayor` y `renombre_requerido`.
- `doctor.ps1` acepta extensiones heredadas y avisa la migración.
- `install.ps1`, `install-project.ps1` y la plantilla usan la convención nueva.

### docs
- `SKILL.md`, reglas, workflows y referencia de API actualizados al modelo genérico y al nombre nuevo.
- `README.md`, `WELCOME.md`, `AGENTS.md`, `docs/ARCHITECTURE.md` y `docs/MAINTENANCE.md` con rutas y flujo de migración.

## [1.8.0] - 2026-12-08

### regla
- Regla no negociable 11: el tiempo se registra siempre; gate de permiso `time_tracking` antes de abrir la entrada y gate de cierre sin entradas ni dispensa.
- `TIME-02`, `TIME-05` y `TIME-08` exigen compuerta de permiso, envío en la misma sesión y bloque de tiempo en `## Evidencia`.
- Manifiesto de reglas 1.5.0 con `TIME-09`, que declara la regla 11 y obliga a re-aceptarla.

### docs
- `create-task.md`, `close-task.md`, `track-time.md` y `audit.md` incorporan los gates y los controles de auditoría.

## [1.7.0] - 2026-12-08

### seguridad
- Compuerta de escritura única: `Get-ClickUpWriteDecision` decide sin canal, sin red y sin excepciones; `Assert-ClickUpWriteAllowed` pasa a ser su envoltorio.
- `check-write.ps1`: contrato JSON, salida 0/1/2, varios destinos y `-ResolveTaskList` opcional para resolver la lista desde una tarea.
- Regla `AUTH-04`: la compuerta se consulta antes de mutar por MCP. Manifiesto de reglas 1.4.0.

### script
- `check-write.ps1` nuevo. No lee ni escribe la configuración; solo decide.

### docs
- SKILL.md, GRD-02 y los flujos de crear, cerrar y registrar tiempo usan la compuerta real. Se elimina la referencia a `Test-ClickUpGrant`, que no existía.
- Se declara el límite: sin hook pre-tool del cliente la compuerta es precondición y evidencia, no intercepción.

## [1.6.0] - 2026-12-05

### motor
- Paso 0: detecta si la carpeta es un clon o una descarga; si falta Git, lo instala; trackea el repo con `origin` sin tocar archivos.
- La skill se autorreconoce por agente y resuelve su carpeta global; si no puede, pregunta.
- Antigravity: rutas correctas para App y CLI.
- Acceso acotado: 401/403 en space/folder se resuelve desde la lista; no se listan spaces.
- Aviso de versión nueva cada 24 horas, sin actualizar solo.

### esquema
- `state.instalaciones[]`: `source_repo` y `source_remote`.
- `state.motor`: `ultimo_chequeo` y `version_remota`.

### script
- `ensure-git.ps1`: instala Git con winget o MinGit portable si falta.
- `ensure-repo.ps1`: detecta clon o descarga y deja la rama siguiendo `origin`.
- `check-updates.ps1`: compara la versión instalada con la remota.
- `install.ps1 -SourceRepo`; `Set-ClickUpInstallation` preserva versión y origen.
- `update.ps1` actualiza el estado del chequeo y conserva el origen.

### docs
- `reference/agents.md` con rutas y señales por agente.
- README: instalación por agente, ZIP auto-track y ExecutionPolicy.
- `reference/clickup-api.md`: ACCESS_015 y listas vacías.

## [1.5.0] - 2026-12-05

### motor
- Paso 8 opcional: instalar la misma skill en otros agentes, en bucle y sin límite.
- Detección de la carpeta global de skills, con verificación de compatibilidad (`SKILL.md`).
- Si la carpeta no existe, se pide la ruta; no se crea a ciegas.

### esquema
- `state.instalaciones[]` con agente, ruta y versión.

### script
- `install.ps1 -AgentName` registra el destino.
- `update.ps1` sin argumentos actualiza todas las instalaciones registradas.
- `doctor` compara versiones entre destinos y avisa si alguna quedó atrás.

## [1.4.1] - 2026-12-05

### motor
- Mensaje de bienvenida al inicio de la configuración, con objetivo y ventajas.
- Mensaje de cierre con invitación a dar feedback al creador.

### docs
- `RELEASES.md` con el detalle de cambios por versión.
- `release.ps1` valida que exista la sección de la versión en `RELEASES.md`.
- Enlaces desde `README.md` y `WELCOME.md`.

## [1.4.0] - 2026-12-05

### esquema
- Permisos v2: `target_id` + `target_type` (`list` | `doc`). `list_id` queda obsoleto y se conserva por compatibilidad.
- Estado: `entrevista_version` y `pasos_completados`.

### motor
- La entrevista reanuda por pasos completados, no por un puntero único. Un paso nuevo se ejecuta en el próximo arranque.
- La identidad se guarda en la evidencia, no en el perfil.
- `documentar` se otorga sobre el documento, no sobre listas.
- Resumen antes del cierre y preguntas abiertas para identificadores.
- Evidencia obligatoria sin token; opcional con token.

### script
- `Add-ClickUpGrant` y `Assert-ClickUpWriteAllowed` aceptan `-TargetId` y `-TargetType`.
- Migración automática de permisos v1 y de estado anterior.
- El validador rechaza claves desconocidas.
- `doctor` detecta permisos sobre zonas restringidas por destino y permisos `documentar` sobre documentos no declarados.

### docs
- `SKILL.md` alineado con `GRD-07`: varios skills, gana la extensión; no se pregunta.
- Referencia: carpeta que devuelve listas vacías y camino de descubrimiento.

## [1.3.2] - 2026-12-05

### regla
- Se elimina el límite de 60 líneas para las skills de extensión de proyecto. El requisito real es que declaren `extends: clickup-global-skill` y no dupliquen la skill global; la extensión puede ser tan larga como necesite el dominio.

### script
- `doctor.ps1`: deja de fallar por longitud de la skill de extensión.
- `install-project.ps1` y la plantilla de proyecto: sin mención al máximo de líneas.
- `tests/run-tests.ps1`: ahora exige que una extensión larga sea aceptada.

### docs
- `docs/MAINTENANCE.md`: regla de extensión actualizada.

## [1.3.1] - 2026-12-05

### script
- `ClickUpApi.ps1`: parámetro `-BaseUrl` y helper `Get-ClickUpUri`. Acepta rutas relativas con base configurable y URLs absolutas.
- `doctor.ps1`: la validación de documentos usa la API v3 (`workspaces/{id}/docs/{doc}`). Antes usaba v2 y devolvía 404 con documentos válidos.
- Test de construcción de URL: v2 por defecto, v3 explícito y query en minúscula.

### docs
- Endpoints de Docs en v3 y la trampa documentada en `reference/clickup-api.md`.

## [1.3.0] - 2026-12-04

### regla
- `SEC-01` a `SEC-05`: zonas restringidas. Credenciales sin excepción; el resto con pedido explícito y doble confirmación.
- `DOC-01` a `DOC-04`: la documentación vive en Docs, nunca se elimina y se escribe con permiso `documentar`.
- `ESC-06`: ante un error, el agente nunca propone ni modifica el motor.
- `GRD-07` actualizado: con varios skills en el proyecto se aplica la extensión por defecto; el skill previo queda intacto.

### motor
- Entrevista: paso 1.5 (ofrecer token de API), paso 4 (documentación), paso 4.5 (zonas restringidas), paso 5 (extensión obligatoria), cierre con evidencia.
- `verify-mcp.md`: formato de la evidencia que el agente registra al verificar por MCP.

### esquema
- `areas[].uso`, `docs[]`, `sensitive[]`.
- Nueva operación de permiso `documentar`.

### script
- `doctor` funciona con token o sin token. Sin token valida la evidencia MCP y no falla.
- `doctor` exige la skill de extensión en cada proyecto registrado.
- `doctor` detecta permisos vigentes sobre zonas restringidas.
- `doctor` valida documentos por API o por evidencia.
- La puerta de escritura bloquea cualquier destino declarado como zona restringida.

### docs
- `SEC`, `DOC` y el modo sin token documentados en `SKILL.md`.

## [1.2.0] - 2026-12-04

### regla
- `TIME-01` a `TIME-08`: el agente nunca usa el cronómetro nativo de ClickUp.
- Registro local por sesión y envío como entrada manual por API.
- Si hay un cronómetro activo en la misma tarea, no se registra tiempo para no duplicar.
- Una entrada por fase: planificación, desarrollo, pruebas.
- La fecha de planificación sale del inicio real del trabajo, no de la creación de la tarea.
- Duraciones exactas, sin redondeo.

### motor
- Sección de tiempo en `SKILL.md` y fila propia en la matriz de canales.
- `create-task.md` usa el inicio de la entrada de planificación.
- `close-task.md` cierra y envía el tiempo antes de la fecha de fin.

### esquema
- Bloque `time` en el perfil, con mínimo registrable y fases.

### script
- `ClickUpTime.ps1`: iniciar, cerrar, enviar, listar pendientes y leer el cronómetro nativo.
- `doctor` informa entradas sin enviar, entradas activas y cronómetro nativo activo.

### docs
- `workflows/track-time.md` con el procedimiento completo.
- `WELCOME.md` con el resumen para personas.

## [1.1.0] - 2026-12-04

### regla
- `GRD-07 · Precedencia`: skill del proyecto > skill global > defaults.
- La skill del proyecto se declara con `extends: clickup-global-skill`, no supera 60 líneas y no puede desactivar `GRD-04`.
- La precedencia se anuncia: "aplicando la skill del proyecto <slug>".

### motor
- Sección de precedencia en `SKILL.md`, antes de cualquier lectura.
- La entrevista registra qué proyectos tienen skill propia y no la crea sin pedido.

### esquema
- `proyectos[].skill` en el perfil.

### script
- `doctor` valida la skill de proyecto: `extends`, `requires`, tamaño y coherencia con el perfil.
- `doctor` avisa si hay un skill de ClickUp en el proyecto sin `extends`: no se mezcla.
- `install-project.ps1` escribe el esqueleto de skill de proyecto.

### docs
- Plantilla de skill de proyecto en `templates/project-skill/`.

## [1.0.0] - 2026-12-04

### motor
- Versión inicial de la skill: precondición de configuración, matriz de canales, rutas de lectura progresiva.

### regla
- Ocho reglas base con identificadores estables y manifiesto propio.
- Sin acciones proactivas; escritura solo con permiso explícito por lista y operación.
- Área propia con lista blanca; área ajena solo con autorización y anuncio.
- Evidencia en el cuerpo de la tarea, comentarios solo a pedido.
- Fechas de ciclo de vida con hora.
- Merge de cuerpo por sección.

### esquema
- Contrato de `profile.json`, `state.json` y `grants.json`, versión 1.

### script
- Cliente de API con guardas de transporte, UTF-8 explícito, paginación por endpoint de team y fechas con hora.
- Instalación, actualización por manifiesto, diagnóstico y escaneo de secretos.

### seguridad
- Separación estructural entre motor y configuración.
- El motor nunca escribe dentro de la configuración.
- La configuración puede restringir más que el motor, nunca menos.
