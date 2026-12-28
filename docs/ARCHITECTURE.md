# Arquitectura

## Principio

Motor y configuración viven en árboles separados. La actualización solo sabe tocar uno.

```
Instalación (motor, reemplazable; una por agente)
  <carpeta global de skills del agente>\clickup-global-skill\
    SKILL.md
    rules/
    workflows/
    areas/_template.md
    scripts/
      ensure-git.ps1
      ensure-repo.ps1
      check-updates.ps1
    reference/
      agents.md
    rules-manifest.json
    MANIFEST.json
    REPOSITORY
    VERSION

Configuración (usuario, intocable)
  %USERPROFILE%\.config\clickup-global-skill\
    profile.json
    grants.json
    state.json
    proposals/
    pending_registry/
    _conflicts/
```

`MANIFEST.json` declara qué archivos pertenecen al motor, con su hash. Lo que no está en el manifiesto no se lee, no se escribe y no se borra durante una actualización. La separación es estructural: aunque el manifiesto estuviera mal armado, la configuración está en otra carpeta y en otro árbol.

## Manifiesto

```json
{
  "version": "1.0.0",
  "generated": "2026-12-04T12:00:00-03:00",
  "files": {
    "SKILL.md": "sha256...",
    "rules/00-principles.md": "sha256..."
  }
}
```

- Lo genera `scripts/build-manifest.ps1`. Nunca se edita a mano.
- Se genera antes de publicar y se instala junto con el motor.
- No se incluye a sí mismo.

## Algoritmo de actualización

```
1. Leer VERSION y MANIFEST.json instalados.
2. Comparar cada archivo del manifiesto viejo contra su hash en disco.
   - Si difiere: el usuario lo editó. Copiarlo a _conflicts/<archivo>.<timestamp>.
3. Borrar del destino los archivos que estaban en el manifiesto viejo y no están en el nuevo.
4. Copiar los archivos nuevos.
5. Escribir MANIFEST.json y VERSION nuevos.
6. Migrar profile.json de forma aditiva (solo agrega claves con default).
6b. Si la versión cambia el nombre o la convención de extensiones, migrar instalaciones, configuración y extensiones configuradas.
7. Comparar rules-manifest.json contra las reglas aceptadas en state.json.
   - Regla nueva o modificada: exigir aceptación antes de habilitar escrituras.
8. Actualizar motor.ultimo_chequeo y motor.version_remota para no avisar de la versión recién instalada.
9. Ejecutar doctor. Si falla, la skill queda en modo lectura.
```

## Agentes

La skill es genérica. El motor se instala en la carpeta global de skills del agente; la configuración es única y se comparte.

- `state.instalaciones[]` registra agente, `target_dir`, versión, `source_repo` y `source_remote`.
- El agente se reconoce por su contexto y, como respaldo, por variables de entorno. Si no hay certeza, pregunta.
- Las rutas candidatas y las señales están en `dist/reference/agents.md`. Se prueban, nunca se asumen.
- `update.ps1` sin argumentos actualiza todas las instalaciones registradas.

## Repositorio y actualizaciones

- `dist/REPOSITORY` declara el remoto canónico.
- `ensure-git.ps1` instala Git si falta (winget o MinGit portable).
- `ensure-repo.ps1` detecta clon o descarga, inicializa `.git` si hace falta y deja la rama siguiendo `origin` sin tocar el working tree. Nunca hace `pull`.
- `check-updates.ps1` consulta `VERSION` remota y guarda `motor.ultimo_chequeo`. Intervalo: 24 horas.
- El aviso de versión nueva no actualiza: la actualización se ejecuta solo con pedido explícito y sigue `workflows/update-engine.md`.
- `scripts/auto-update.ps1` (herramienta del repo): lo ejecuta la tarea programada `ClickUp-GlobalSkill-AutoUpdate` (al iniciar sesión) que registra `install.ps1`. Consulta el repositorio (`git fetch`), baja los cambios en avance rápido y ejecuta `scripts/update.ps1` sin argumentos para actualizar todas las instalaciones. No acepta reglas nuevas por su cuenta. Log: `%USERPROFILE%\.config\clickup-global-skill\logs\auto-update.log`.
- `scripts/install-autoupdate-task.ps1` registra o elimina (`-Unregister`) la tarea y deja el lanzador silencioso `<config>\auto-update.vbs`.

## Migración de esquema

- `profile.json` tiene su propio `schema_version`, independiente de la versión del motor.
- Una migración **solo agrega** claves con valores por defecto. Nunca reescribe un valor existente.
- Si el perfil es más nuevo que el motor, el motor se niega a ejecutar y lo informa. No hay downgrade silencioso.

## Migración de nombre

La versión 2.0.0 renombra la skill de `clickup-noc` a `clickup-global-skill`.

- La configuración se copia de `%USERPROFILE%\.config\clickup-noc\` a `%USERPROFILE%\.config\clickup-global-skill\` sin borrar la anterior.
- Las instalaciones registradas con el nombre viejo se copian al directorio hermano nuevo y se vuelven a registrar.
- Cada extensión de `profile.proyectos[]` se renombra y se actualiza en su frontmatter (`name`, `extends`, `requires`).
- Se reemplazan las referencias al nombre anterior; el contenido de dominio no se reescribe.
- La migración es idempotente y se puede previsualizar con `update.ps1 -DryRun`.
- Las referencias viejas se aceptan como legado durante la transición.

## Manifiesto de reglas

```json
{
  "version": "1.0.0",
  "rules": [
    {
      "id": "GRD-01",
      "file": "rules/00-principles.md",
      "title": "Sin acciones proactivas",
      "immutable": true,
      "since": "1.0.0"
    }
  ]
}
```

- `id` es estable entre versiones. No se reutiliza.
- `immutable: true` significa que la configuración local no puede relajarla. Puede restringir más, nunca menos.
- Cambiar la versión del manifiesto obliga a re-aceptar.

## Capas y precedencia

```
skill del proyecto  >  skill global  >  defaults del motor
```

- La skill del proyecto vive en `<repo>/.agents/skills/clickup-global-skill-<slug>/` y declara `extends: clickup-global-skill`.
- La convención heredada `clickup-noc-<slug>` con `extends: clickup-noc` se acepta durante la transición y se migra con `update.ps1`.
- Gana en reglas de dominio: qué se hace, dónde, con qué estados y con qué nombres.
- La global retiene el piso de plataforma: transporte, credenciales, codificación y `GRD-04`.
- Una skill de ClickUp sin `extends` no se mezcla: se pregunta.

## Por qué dos árboles
| Escenario | Sin separación | Con separación |
|---|---|---|
| Actualizar el motor | Riesgo de pisar configuración | Imposible: otra carpeta |
| Desinstalar y reinstalar | Se pierde la configuración | La configuración sobrevive |
| Editar una regla a mano | Se pierde en el próximo update | Se respalda en `_conflicts/` |
| Instalar en otro agente | Se duplica la configuración | Se comparte la configuración; el motor es una copia |
| Versionar el repo | Aparecen datos reales | Cero datos reales |
