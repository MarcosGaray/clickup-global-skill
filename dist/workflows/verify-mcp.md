# Verificación por MCP y evidencia

Cuando no hay token de API, el agente verifica con MCP y **registra lo verificado**. El diagnóstico no puede llamar al MCP, pero puede validar la evidencia.

## Cuándo se genera

- Al cerrar la entrevista de configuración, **obligatoria si no hay token**.
- Con token es opcional: sirve como rastro de auditoría y para detectar deriva.
- Cuando el diagnóstico avisa que la evidencia tiene más de 30 días.
- Cuando cambian áreas, listas, estados, campos o documentos.

## Qué se verifica

| Objeto | Datos |
|---|---|
| Identidad | Usuario, email y zona horaria |
| Workspace | Identificador y nombre |
| Cada lista de un área | Nombre, space, carpeta, estados y campos |
| Cada documento | Nombre y cantidad de páginas |

**No se verifica el contenido de una zona restringida.** Se confirma que existe por el listado, sin abrir la página.

## Formato

`%USERPROFILE%\.config\clickup-global-skill\evidence\mcp.json`

```json
{
  "schema_version": 1,
  "generated": "2026-12-04T18:30:00-03:00",
  "source": "mcp",
  "agent": "opencode",
  "user": {
    "id": "<id>",
    "username": "<usuario>",
    "email": "<email>",
    "timezone": "America/Buenos_Aires"
  },
  "workspace": { "id": "<team>", "name": "<nombre>" },
  "lists": [
    {
      "id": "<lista>",
      "name": "<nombre>",
      "space_id": "<space>",
      "folder_id": "<carpeta>",
      "statuses": ["<estado>"],
      "fields": ["<campo>"]
    }
  ],
  "docs": [
    { "id": "<doc>", "name": "<nombre>", "pages": 0 }
  ]
}
```

Solo identificadores y metadatos. Nunca contenido de tareas, páginas ni documentos.

## Cómo lo usa el diagnóstico

```
Con token    -> valida por API. La evidencia se ignora.
Sin token    -> valida la evidencia:
                - identidad y zona horaria
                - workspace declarado
                - cada lista del perfil aparece con sus estados y campos
                - cada documento aparece
                - antigüedad <= 30 días
Sin token y sin evidencia -> WARN. No bloquea, pero la entrevista no cierra.
```

## Reglas

- La evidencia se escribe al final, no durante.
- Si un dato no se pudo verificar, **no se escribe**. Es mejor una evidencia incompleta y un aviso que un dato inventado.
- Nunca se incluye el contenido de una zona restringida, ni siquiera su título si el usuario pidió no nombrarlo.
- La evidencia no se comparte, no se versiona y no sale de la máquina.
