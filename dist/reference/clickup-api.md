# Referencia de API

Endpoints y trampas conocidas. No es la especificación completa: para eso está la documentación oficial.

## Base

```
https://api.clickup.com/api/v2
```

Autenticación: encabezado `Authorization` con el token personal. El token no tiene permisos granulares: hereda todos los del usuario.

## Jerarquía

```
Workspace (team)  ->  Space  ->  Folder  ->  List  ->  Task
```

- **Workspace** y **team** son lo mismo: la UI dice workspace, la API dice team.
- **Folder** agrupa listas y no contiene tareas.
- **List** es la unidad de estados, campos y automatizaciones. Única ubicación válida de una tarea.

## Endpoints

| Acción | Endpoint |
|---|---|
| Workspace actual | `GET team` |
| Usuario | `GET user` |
| Tareas de una lista | `GET team/{team_id}/task?list_ids[]={list_id}&page=0&subtasks=true&include_closed=true` |
| Tarea puntual | `GET task/{task_id}` |
| Crear tarea | `POST list/{list_id}/task` |
| Actualizar tarea | `PUT task/{task_id}` |
| Establecer un campo | `POST task/{task_id}/field/{field_id}` |
| Lista | `GET list/{list_id}` |
| Campos de una lista, incluidos los heredados | `GET list/{list_id}/field` |
| Carpeta | `GET folder/{folder_id}` |
| Estados y campos | estados en `GET list/{list_id}`; campos en `GET list/{list_id}/field` |
| Comentarios | `GET task/{task_id}/comment` |

## Docs

ClickUp Docs **no vive en v2**. Usa v3:

| Acción | Endpoint |
|---|---|
| Listar documentos | `GET https://api.clickup.com/api/v3/workspaces/{workspace_id}/docs` |
| Documento | `GET https://api.clickup.com/api/v3/workspaces/{workspace_id}/docs/{doc_id}` |

`GET /api/v2/workspace/{workspace_id}/docs/{doc_id}` devuelve **404**. El cliente acepta una base distinta:

```powershell
Invoke-ClickUpApi -Method GET -BaseUrl (Get-ClickUpApiBaseV3) -Path "workspaces/$teamId/docs/$docId"
```

Paginación: 100 por página. Cortar en última página o con menos de 100.

## Trampas conocidas

### El endpoint de lista puede truncar

`GET list/{list_id}/task` puede devolver menos elementos y marcar última página antes de tiempo. Para inventarios usar siempre el endpoint de team con `list_ids[]`.

### Booleanos de query en minúscula

`include_closed=True` se interpreta como falso. Escribir `include_closed=true`.

### Los campos personalizados no se actualizan por `PUT task`

`PUT task/{id}` con `custom_fields` puede ignorar los valores sin error. Usar `POST task/{id}/field/{field_id}` por campo.

### Un campo de fecha no muestra la hora por defecto

El payload necesita declararlo:

```json
{ "value": 1796215500000, "value_options": { "time": true } }
```

`GET task` **no** devuelve `value_options`: que la hora se vea solo se confirma en la interfaz.

### El contenedor de elementos compartidos no aparece al listar spaces

`GET team/{id}/space` puede devolver una lista vacía aunque el usuario acceda a listas y carpetas. Resolver la jerarquía desde una lista o carpeta conocida hacia arriba.

**Carpeta sin listas.** `GET folder/{id}` puede devolver `lists: []` aunque la carpeta tenga listas. No asumir que está vacía. Último recurso: leer tareas del workspace (`GET team/{team_id}/task`) y agrupar por `list.id`. Es un camino de descubrimiento, no el normal: preferir siempre resolver desde una lista conocida.

**Acceso acotado a carpeta o lista (401/403).** `GET space/{id}/folder` puede devolver 401/403 aunque el usuario acceda a una carpeta o lista concreta. El código observado es `ACCESS_015`, pero no está en el catálogo público de errores: tratá cualquier 401/403 de space/folder como límite de acceso, no como token inválido. No listar spaces. Pedir la URL o el ID de la lista y resolver con `GET list/{id}` y `GET list/{id}/field`.

**El barrido de tareas no descubre listas vacías.** `GET team/{id}/task` devuelve tareas, no listas. Una lista compartida sin tareas no aparece. El barrido es un último recurso para encontrar tareas, no un método para descubrir listas. Si falta el ID, pedirlo.

### `GET list` no devuelve los campos personalizados

`GET list/{id}` trae estados pero no campos. Los campos, incluidos los heredados de carpeta, se leen con `GET list/{id}/field`. Los campos a nivel space pueden devolver 401 aunque la lista sea accesible: en ese caso se usa el endpoint de la lista.

### Codificación

Bytes UTF-8 con `charset=utf-8` al escribir; decodificación UTF-8 explícita al leer. Un texto con acentos guardado mal produce U+FFFD y es un dato corrupto.

### Límites

100 solicitudes por minuto en planes Business. El error incluye cuándo reintentar. Un reintento por operación.

### Docs en v3

La API de Docs no está en v2. `GET /api/v2/workspace/.../docs/...` devuelve 404 aunque el id exista. Usar `https://api.clickup.com/api/v3/workspaces/{workspace_id}/docs/{doc_id}`.

## Campos de fecha: qué guardar

| Dato | Origen |
|---|---|
| Fecha de planificación | Inicio de la planificación, con hora |
| Fecha de inicio de desarrollo | Paso a desarrollo, con hora |
| Fecha de fin de desarrollo | Cierre, con hora |
| Fecha de cierre automática | La plataforma. **No** es fuente de verdad |
## Tiempo

| Acción | Endpoint |
|---|---|
| Tarea con time_estimate y time_spent | `GET task/{task_id}` |
| Entradas de una tarea | `GET task/{task_id}/time` |
| Entradas del workspace | `GET team/{team_id}/time_entries` |
| Cronómetro nativo (solo lectura) | `GET team/{team_id}/time_entries/current` |
| Crear entrada manual | `POST team/{team_id}/time_entries` |

La entrada manual usa `tid`, `start`, `end`, `duration`, `description` y `billable`. `start` y `end` van en milisegundos. Se permiten ventanas pasadas.

`GET task` devuelve `time_estimate` y `time_spent` en milisegundos. `time_spent` es el agregado; no reemplaza el detalle de entradas.

`GET task/{id}/time` y `GET team/{id}/time_entries` pueden devolver 403 o vacío según permisos y plan. Si no hay acceso, usar `time_spent` y el registro local, e informar la limitación.

El cronómetro nativo nunca se inicia ni se detiene desde la skill. Solo se lee para detectar conflictos.

Los campos de tiempo de una lista se descubren con `GET list/{list_id}/field`. No se asumen nombres ni IDs: se filtran por tipo fecha/duración/estimación y por nombre relacionado.

## Chat (API v3) y formato de mensajes

El Chat no existe en API v2 (`/api/v2/workspaces/.../chat/...` devuelve 404). Usar `https://api.clickup.com/api/v3` con el mismo token personal en el header `Authorization` (crudo, sin `Bearer`).

| Acción | Endpoint |
|---|---|
| Listar canales | `GET /workspaces/{workspace_id}/chat/channels?types=CHANNEL&limit=100` |
| Enviar mensaje | `POST /workspaces/{workspace_id}/chat/channels/{channel_id}/messages` |
| Leer mensajes | `GET /workspaces/{workspace_id}/chat/channels/{channel_id}/messages?limit=10` |
| Detalle de un mensaje | `GET /workspaces/{workspace_id}/chat/messages/{message_id}` |
| Self DM | `POST /workspaces/{workspace_id}/chat/channels/direct_message` con `{ "user_ids": [] }` |

- `types` es sensible a mayúsculas: `CHANNEL`, `DM`, `GROUP_DM`.
- Enviar: `{ "type": "message", "content": "texto UTF-8" }`. El mensaje se publica como el usuario del token, no como bot.
- `GET .../chat/messages/{message_id}` devuelve el `content` **normalizado** por ClickUp: sirve para validar formato sin abrir la UI.

### Formato de texto

| Enviado en `content` | Normalizado por ClickUp | Render |
|---|---|---|
| `**texto**` | `**texto**` | **negrita** (forma canónica) |
| `*texto*` | `_texto_` | cursiva |
| `__texto__` | `**texto**` | negrita (normalizada a doble asterisco) |
| `***texto***` | `**_texto_**` | negrita + cursiva |
| `<b>texto</b>` / `<strong>texto</strong>` | sin cambios | literal; no es sintaxis de ClickUp |

- Para negrita usar siempre `**...**`; un asterisco simple `*...*` se renderiza en cursiva.
- Pruebas de formato: preferir Self DM; no publicar mensajes de prueba en canales de equipo sin pedido explícito y no borrar mensajes sin autorización.