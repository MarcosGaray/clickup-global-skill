# clickup-global-skill

Skill genérica de ClickUp para agentes. Operatoria segura, permisos explícitos y actualizaciones que no tocan tu configuración.

¿Primera vez? Empezá por [`WELCOME.md`](WELCOME.md): qué cubre y para qué sirve, en lenguaje llano.

¿Qué cambió? Ver [`RELEASES.md`](RELEASES.md).

## Qué resuelve

- Un agente que **pregunta antes de escribir** y no actúa por iniciativa propia.
- Permisos por **lista y operación**, otorgados uno por uno.
- **Evidencia en el cuerpo** de la tarea, no en comentarios.
- Fechas de ciclo de vida **con hora**.
- Actualizaciones que **reemplazan el motor** y dejan intacta tu configuración.
- La misma configuración en **varios agentes**: opencode, Claude Code, Antigravity, Codex, Cursor, Gemini CLI y Copilot CLI.

## Requisitos

- Windows con PowerShell 5.1 o superior.
- Git. Si no está instalado, la configuración inicial lo instala sola (winget o MinGit portable).
- Un workspace de ClickUp con acceso por MCP o por token personal de API.

## Instalación

```powershell
git clone https://github.com/MarcosGaray/clickup-global-skill.git clickup-global-skill
cd clickup-global-skill
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1 -TargetDir "$env:USERPROFILE\.config\opencode\skill\clickup-global-skill" -AgentName opencode
```

También podés descargar el ZIP y descomprimirlo. La configuración inicial detecta que no es un repositorio git, lo trackea con `origin` y, si falta Git, lo instala. No hace `pull` ni toca tus archivos.

El ejemplo usa opencode. Para otro agente, usá su carpeta global de skills. Las candidatas para opencode, Claude Code, Antigravity, Codex, Cursor, Gemini CLI y Copilot CLI están en [`dist/reference/agents.md`](dist/reference/agents.md). Si el agente no se reconoce, te pregunta.

Después, pedile a tu agente:

> Ayudame a configurar la skill que está en `C:\ruta\a\clickup-global-skill`.

El agente ejecuta la entrevista: conecta el MCP, verifica una lectura, define áreas y permisos. Hasta que la entrevista no termina, la skill no escribe nada.

### Si PowerShell bloquea los scripts

Los agentes y las herramientas externas pueden invocar PowerShell sin perfil. Usá siempre:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1 ...
```

Si el archivo vino de internet y Windows lo bloqueó:

```powershell
Unblock-File .\scripts\install.ps1
```

`Bypass` no gana contra una política impuesta por Group Policy. En ese caso hay que pedirle a IT que habilite la ejecución.

## Actualización

```powershell
cd clickup-global-skill
git pull
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\update.ps1
```

El motor se reemplaza. Tu configuración se conserva; si la versión nueva cambia la raíz de configuración, se migra sin borrar la anterior. Si editaste un archivo del motor a mano, se respalda en `_conflicts/` antes de continuar.

Al instalar se registra la tarea programada de Windows `ClickUp-GlobalSkill-AutoUpdate`: se ejecuta al iniciar sesión, consulta el repositorio, baja los cambios y los instala en todos los agentes registrados. Deja el resultado en `%USERPROFILE%\.config\clickup-global-skill\logs\auto-update.log`. Para quitarla: `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-autoupdate-task.ps1 -Unregister`.

La skill también consulta si hay una versión nueva una vez al día y te avisa. Cuando el cambio es de nombre mayor, la actualización migra el motor, la configuración y todas las extensiones configuradas en `profile.proyectos[]` después de una única confirmación.

## Dónde vive tu configuración

```
%USERPROFILE%\.config\clickup-global-skill\
  profile.json     empresa, áreas, listas, proyectos
  grants.json      permisos otorgados
  state.json       estado de la configuración, reglas e instalaciones
```

Fuera de todo repositorio. Nunca se sincroniza. Nunca se versiona.

## Para agentes

- Operar: `dist/SKILL.md`.
- Resolver la carpeta global de cada agente: `dist/reference/agents.md`.
- Mantener este repositorio: `AGENTS.md` y `docs/MAINTENANCE.md`.

## Estado

El motor se actualiza por manifiesto y vive en la carpeta global de cada agente. La configuración es única y vive fuera del repositorio.
