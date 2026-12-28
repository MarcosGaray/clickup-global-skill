# Mantenimiento

Procedimiento para cambiar la skill sin romper instalaciones existentes.

## Antes de tocar nada

1. Leer `AGENTS.md`.
2. Leer `docs/ARCHITECTURE.md` si el cambio afecta el manifiesto, el esquema o las reglas.
3. Verificar que el repo esté limpio (`git status`).

## Cambio de contenido sin impacto estructural

Ejemplos: corregir una explicación, mejorar un workflow, ajustar un mensaje.

```powershell
# 1. editar en dist/
# 2. agregar entrada en CHANGELOG.md
scripts\build-manifest.ps1
tests\run-tests.ps1
scripts\scan-secrets.ps1
```

Subir `VERSION` en el mismo commit. Un cambio de contenido es un cambio de parche o menor.

## Cambio de regla

1. Editar el archivo en `dist/rules/`.
2. Actualizar el `title` o la descripción en `dist/rules-manifest.json` si cambió el sentido.
3. Si es una regla nueva, agregarla con `id` nuevo y `since` de la versión que la introduce.
4. Subir `version` del manifiesto de reglas. Eso fuerza re-aceptación en las máquinas instaladas.
5. Entrada en `CHANGELOG.md` con tipo `regla`.

**Nunca** cambiar el sentido de una regla sin subir la versión del manifiesto: los usuarios quedan operando con una aceptación que ya no corresponde.

## Cambio de esquema del perfil

1. Editar `schema/profile.schema.json`.
2. Subir `schema_version` en el schema y en el ejemplo.
3. Escribir la migración en `scripts/update.ps1`: solo agrega claves con default.
4. Agregar un test en `tests/run-tests.ps1` que migre un perfil de la versión anterior.
5. Entrada en `CHANGELOG.md` con tipo `esquema`.

**Prohibido** en una migración: renombrar, borrar o reinterpretar valores existentes. Si hace falta, se agrega una clave nueva y se deja la vieja como obsoleta por al menos una versión.

## Cambio de script

1. Editar en `dist/scripts/` (si lo usa el operario) o en `scripts/` (si es herramienta del repo).
2. Los scripts de `dist/` no pueden depender de archivos fuera de `dist/`.
3. Los scripts del repo no pueden depender de la configuración del usuario.
4. **Todo `.ps1` va en UTF-8 con BOM.** PowerShell 5.1 lee los archivos sin BOM como ANSI y corrompe los acentos al parsear: una comparación con `"planificación"` falla aunque el dato sea correcto. El test de layout lo verifica.
5. Correr `tests/run-tests.ps1`.

## Soporte de agentes

- Las rutas por defecto y las señales de reconocimiento viven en `dist/reference/agents.md`.
- La skill es genérica: el agente se reconoce o pregunta. No agregar lógica por agente en los scripts.
- Si un agente cambia su carpeta global, actualizar la referencia y el paso 1 (entorno) / paso de otros agentes de `setup-interview.md`.
- `install.ps1` es un copiador genérico: recibe `-TargetDir` y `-AgentName`, no detecta agentes por sí solo.
- Antigravity tiene dos superficies: App (`~/.gemini/config/skills`) y CLI (`~/.gemini/skills`, `~/.gemini/antigravity-cli/skills`). No mezclarlas.

## Repositorio y actualizaciones

- `dist/REPOSITORY` contiene el remoto canónico. Si cambia el repositorio, actualizarlo.
- `ensure-git.ps1` no debe requerir administrador: winget primero, MinGit portable como respaldo.
- `ensure-repo.ps1` no hace `pull`, `checkout`, `commit` ni `push`. No debe pisar un `origin` existente.
- `check-updates.ps1` consulta `VERSION` remota con HTTP, sin token. El intervalo es de 24 horas.
- El aviso de versión nueva no actualiza. La actualización sigue siendo explícita.
- Probar `ensure-repo` contra un repo bare local; no depender de la red en tests.

## Migración de nombre o de esquema de extensiones

Si una versión cambia el nombre de la skill o la convención de extensiones:

1. Subir la versión mayor en `VERSION`.
2. Documentar la migración en `CHANGELOG.md`, `RELEASES.md` y `workflows/update-engine.md`.
3. Implementar la migración en `scripts/update.ps1`: instalaciones, configuración y `profile.proyectos[]`.
4. Probar con una instalación y una extensión ficticias: migración, idempotencia, `-DryRun`, proyecto inexistente y `requires` mayor.
5. Mantener las referencias viejas como legado durante al menos una versión.

## Publicación

```powershell
scripts\release.ps1 -Version 1.1.0
```

Hace, en orden:

1. Verifica layout: `dist/`, `schema/`, `VERSION`, `CHANGELOG.md`.
2. Escanea secretos y datos reales.
3. Regenera el manifiesto.
4. Corre los tests.
5. Falla si el manifiesto no coincide con `dist/`.

Después: commit, tag `vX.Y.Z`, push. El tag es lo que consumen los usuarios.

## Skills de proyecto

Cada repositorio de desarrollo puede tener su propia skill, que complementa a la global:

```
<repo>/.agents/skills/clickup-global-skill-<slug>/SKILL.md
```

Reglas:

- Declara `extends: clickup-global-skill`, `project: <slug>` y `requires: ">=x.y.z"`.
- Sin límite de líneas. Lo que importa es que sea un delta coherente, no una copia.
- No puede desactivar `GRD-04`.
- Se crea con `scripts\install-project.ps1 -ProjectRoot <ruta> -Slug <slug>`.
- `doctor` la valida cuando el proyecto está registrado en el perfil.

Si un repositorio tiene un skill de ClickUp sin `extends`, `doctor` avisa: no se mezclan.

## Errores frecuentes
| Síntoma | Causa | Corrección |
|---|---|---|
| `release.ps1` falla por drift | Se editó `dist/` después de generar el manifiesto | Volver a correr `build-manifest.ps1` |
| `doctor` rechaza una regla | Regla en `rules/` sin entrada en el manifiesto | Agregarla al manifiesto |
| Usuarios con escrituras bloqueadas tras actualizar | Subió la versión del manifiesto de reglas | Es lo esperado: deben re-aceptar |
| Se perdió una configuración | Se escribió dentro de `dist/` | Recuperar desde `_conflicts/` o desde el backup del usuario |
| El instalador pisa archivos | Se modificó `install.ps1` sin respetar el manifiesto | Revisar `scripts/update.ps1` |
| No se reconoce el agente | No hay señal clara en el entorno | Preguntar para qué agente configurar y resolver la ruta con `reference/agents.md` |
| Git no está instalado | `ensure-git.ps1` no pudo con winget ni con MinGit | Revisar red/permisos; instalar Git manualmente y volver a ejecutar |
| PowerShell bloquea los scripts | ExecutionPolicy restrictiva | `-ExecutionPolicy Bypass -NoProfile`; si es Group Policy, IT |
| No aparece el aviso de versión nueva | Throttle de 24 h o sin conexión | Revisar `state.motor.ultimo_chequeo`; forzar con `check-updates.ps1 -Force` |

## Checklist de release

- [ ] `CHANGELOG.md` actualizado con el tipo correcto.
- [ ] `RELEASES.md` tiene la sección `## v<versión>`, en lenguaje llano.
- [ ] `VERSION` coincide con la última entrada del changelog.
- [ ] `schema_version` subido si cambió el perfil.
- [ ] Versión del manifiesto de reglas subida si cambió una regla.
- [ ] `dist/REPOSITORY` apunta al remoto correcto.
- [ ] `dist/reference/agents.md` revisado si cambió una ruta de agente.
- [ ] `build-manifest.ps1` ejecutado al final.
- [ ] `tests/run-tests.ps1` en verde, incluidos `ensure-repo` y `check-updates`.
- [ ] `scan-secrets.ps1` limpio.
- [ ] Sin identificadores reales en `examples/` ni en `docs/`.
