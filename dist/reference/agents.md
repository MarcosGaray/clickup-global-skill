# Agentes y rutas de skills

La skill es genérica. El motor se instala en la carpeta global de skills del agente; la configuración es única y se comparte entre todos.

## Cómo reconocerse

1. Usar el propio contexto: nombre del agente, prompt de sistema, herramientas disponibles y la ruta desde la que se cargó esta skill.
2. Como respaldo, variables de entorno y procesos del entorno.
3. Si no hay certeza, preguntar: "¿Para qué agente querés configurar la skill?" Texto libre.

No inventar el agente ni la ruta. Una coincidencia dudosa se confirma con el usuario.

## Rutas por defecto (Windows)

| Agente | Nombre para `state.instalaciones` | Carpeta global de skills | Señal de reconocimiento |
|---|---|---|---|
| opencode | `opencode` | `%USERPROFILE%\.config\opencode\skill` | `OPENCODE_*`, sesión de opencode |
| Claude Code | `claude-code` | `%USERPROFILE%\.claude\skills` | `CLAUDECODE`, `CLAUDE_CODE_*` |
| Antigravity App | `antigravity-app` | `%USERPROFILE%\.gemini\config\skills` | App Antigravity |
| Antigravity CLI | `antigravity-cli` | `%USERPROFILE%\.gemini\skills` y `%USERPROFILE%\.gemini\antigravity-cli\skills` | CLI `agy` |
| Codex | `codex` | `%USERPROFILE%\.codex\skills` | `CODEX_HOME`, `CODEX_*` |
| Cursor | `cursor` | `%USERPROFILE%\.cursor\skills` | `CURSOR_*` |
| Gemini CLI | `gemini-cli` | `%USERPROFILE%\.gemini\skills` (alias `%USERPROFILE%\.agents\skills`) | CLI `gemini` |
| GitHub Copilot CLI | `copilot-cli` | `%USERPROFILE%\.copilot\skills` | Copilot CLI |
| Otro | libre | preguntar | sin señal conocida |

Notas:

- Antigravity App y CLI usan carpetas distintas. Si el usuario usa las dos, instalar en las dos.
- Gemini CLI y Antigravity CLI comparten `%USERPROFILE%\.gemini\skills`. Verificar cuál está en uso antes de asumir.
- Cursor también lee `%USERPROFILE%\.agents\skills`; la carpeta principal es `.cursor\skills`.
- En macOS o Linux el equivalente es `~`. La skill está pensada para Windows con PowerShell 5.1.
- Las rutas pueden cambiar entre versiones del agente. La tabla es una candidata, no una verdad eterna.

## Verificación antes de instalar

1. Confirmar la ruta con el usuario.
2. Si la carpeta no existe, pedir autorización antes de crearla.
3. Verificar que la carpeta contenga subcarpetas con `SKILL.md` o que sea la carpeta global declarada por el agente.
4. Instalar con `scripts\install.ps1 -TargetDir <ruta> -AgentName <nombre>`.
5. Reiniciar el agente.
6. Confirmar que la skill aparece y se puede invocar. Si no aparece, la ruta es incorrecta: preguntar.

## Configuración compartida

- `%USERPROFILE%\.config\clickup-global-skill\` es única para todos los agentes.
- El MCP se conecta aparte en cada agente.
- Instalar en otro agente no duplica `profile.json`, `grants.json` ni `state.json`.
