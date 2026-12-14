# AGENTS.md — Mantenimiento de `clickup-global-skill`

> Este archivo es para agentes que **modifican** la skill. No es la skill.
> La skill que usa el operario es `dist/SKILL.md`.

## Qué es este repositorio

Un repositorio que **construye** una skill de ClickUp. No se usa directamente: se instala en la máquina del operario mediante `scripts/install.ps1`.

## Reglas de mantenimiento

1. **`dist/` es la única fuente de la skill.** Todo lo que el operario recibe vive ahí. Lo que está fuera de `dist/` es documentación, esquemas, tests o herramientas de publicación, y nunca se instala.
2. **La configuración del usuario no vive acá.** Vive en `%USERPROFILE%\.config\clickup-global-skill\`. Nunca agregues `profile.json`, `grants.json` ni `state.json` al repo, ni siquiera como ejemplo con datos reales.
3. **Cero datos reales.** Ningún identificador de space, carpeta, lista, campo u opción; ningún nombre de empresa; ningún token; ninguna ruta personal. Todo va como placeholder o como valor ficticio en `examples/`.
4. **No edites `dist/MANIFEST.json` a mano.** Se genera con `scripts/build-manifest.ps1`. Si lo editás, `scripts/release.ps1` falla.
5. **Toda regla nueva o modificada se declara en `dist/rules-manifest.json`**, con id estable y marca `inmutable` si el usuario no puede relajarla localmente.
6. **Si cambiás la forma de `profile.json`, subí `schema_version`** y escribí la migración aditiva en `scripts/update.ps1`. Nunca reescribas valores existentes.
7. **Si cambiás una regla de seguridad, subí la versión del manifiesto de reglas.** Eso obliga a los usuarios a re-aceptarla.

## Flujo de cambio

```
1. Editar en dist/ (o en schema/, docs/, tests/)
2. Actualizar CHANGELOG.md
3. Subir VERSION si corresponde
4. scripts/build-manifest.ps1
5. tests/run-tests.ps1
6. scripts/scan-secrets.ps1
7. scripts/release.ps1
```

Detalle completo en `docs/MAINTENANCE.md`.

## Lo que NO se hace

- No editar las copias instaladas en las carpetas globales de skills de los agentes. Se regeneran desde `dist/`.
- No copiar archivos de `dist/` a `schema/` ni al revés.
- No agregar dependencias externas: PowerShell 5.1 y nada más.
- No publicar sin `scan-secrets` limpio.

## Estructura

```
dist/        skill instalable (única fuente)
schema/      JSON Schema del perfil, estado y permisos
examples/    perfil ficticio
docs/        arquitectura y mantenimiento
scripts/     build, install, update, release, scan
tests/       pruebas de instalación, actualización y layout
reference/   material de consulta, no se instala
```
