# Actualizar el motor

## Cuándo

Cuando el usuario lo pide explícitamente, incluso si la skill acaba de avisar que hay una versión nueva. Nunca de forma automática, nunca en medio de una tarea.

## Aviso de versión nueva

`scripts\check-updates.ps1` compara la versión instalada con la remota. Si hay una nueva, la skill avisa y pregunta. El aviso no actualiza nada: la actualización se ejecuta solo con confirmación.

Si el resultado trae `cambio_mayor = true` o `renombre_requerido = true`, se aplica la migración por cambio de nombre.

## Qué se reemplaza y qué no

| Se reemplaza | No se toca |
|---|---|
| `SKILL.md`, `rules/`, `workflows/`, `areas/`, `scripts/`, `reference/` | `profile.json` |
| `rules-manifest.json`, `MANIFEST.json`, `VERSION` | `grants.json` |
| | `state.json` |
| | `proposals/`, `_conflicts/`, `time/` |

La separación es estructural: la configuración vive en otra carpeta.

## Pasos

### 1. Verificar el estado

- `git status` limpio en el repositorio de la skill.
- Si la carpeta no es un repositorio git, ejecutar `scripts\ensure-repo.ps1 -RepoRoot <ruta>` antes de continuar. No seguir si falla.
- Sin tareas en curso que dependan del motor actual.

### 2. Traer la versión nueva

```powershell
git pull
```

### 3. Previsualizar

```powershell
scripts\update.ps1 -DryRun
```

Mostrar al usuario:

- Versión actual y nueva.
- Instalaciones que se crean, actualizan o migran.
- Configuración que se migra.
- Extensiones que se renombran y actualizan.
- Conflictos y proyectos omitidos.

Pedir una única confirmación.

### 4. Ejecutar la actualización

```powershell
scripts\update.ps1
```

El script:

1. Detecta instalaciones con el nombre anterior y las migra.
2. Compara cada archivo del motor instalado contra el manifiesto viejo.
3. Si alguno fue editado a mano, lo copia a `_conflicts/` y avisa.
4. Borra los archivos que ya no existen en la versión nueva.
5. Copia los nuevos.
6. Migra la configuración a la raíz nueva sin borrar la anterior.
7. Migra el perfil de forma aditiva.
8. Actualiza todas las extensiones configuradas en `profile.proyectos[]`.
9. Compara el manifiesto de reglas.

### 5. Reglas nuevas

Si el manifiesto de reglas subió de versión, el script lo informa y la skill queda en **modo lectura**.

Mostrar al usuario:

- Qué reglas cambiaron.
- Qué implican.

Pedir aceptación explícita. Si rechaza, la skill queda en lectura hasta que acepte.

Nunca se acepta en nombre del usuario.

### 6. Diagnóstico

```powershell
doctor.ps1
```

Si falla, la skill queda en lectura y se informa el error exacto.

### 7. Informar

- Versión anterior y nueva.
- Archivos reemplazados.
- Configuración: sin cambios o migrada.
- Instalaciones actualizadas.
- Extensiones migradas, omitidas y conflictos.
- Reglas: sin cambios, o aceptadas.

## Migración por cambio de nombre

Se dispara cuando `check-updates.ps1` informa `cambio_mayor` o `renombre_requerido`, o cuando la instalación usa el nombre anterior.

1. Informar en una sola pantalla: versión actual, versión nueva, nombre nuevo, rutas nuevas, instalaciones por agente y extensiones configuradas que se migrarán.
2. Pedir **una única confirmación**. Sin confirmación no se escribe.
3. Ejecutar `scripts\update.ps1 -DryRun` y mostrar el plan exacto.
4. Ejecutar `scripts\update.ps1`.
5. El script debe encargarse de todo:
   - instalar el motor nuevo en `...\skill\clickup-global-skill` en **cada instalación registrada**;
   - migrar `%USERPROFILE%\.config\clickup-noc\` a `%USERPROFILE%\.config\clickup-global-skill\`, conservando `profile.json`, `grants.json`, `state.json`, token, evidencia, propuestas, conflictos y registros de tiempo;
   - actualizar `state.instalaciones` y `state.motor`;
   - recorrer **todas las extensiones configuradas** en `profile.proyectos[]` y, por cada una:
     - renombrar `.agents/skills/clickup-noc-<slug>` a `.agents/skills/clickup-global-skill-<slug>`;
     - actualizar `name`, `extends: clickup-global-skill` y `requires: >=2.0.0`;
     - reemplazar las referencias al nombre anterior (`clickup-noc`, rutas, variables y enlaces) sin reescribir el contenido de dominio;
     - respaldar el `SKILL.md` original antes de editarlo;
     - actualizar `profile.proyectos[].skill` al nombre nuevo;
   - no degradar un `requires` mayor al nuevo;
   - no detenerse si un proyecto no existe en esta máquina: informar y continuar con el resto;
   - ser idempotente: una segunda ejecución no debe duplicar ni renombrar de nuevo.
6. Ejecutar `doctor.ps1` y verificar que cada extensión migrada declare `extends: clickup-global-skill` y una versión compatible.
7. Informar: motor actualizado, configuración migrada, instalaciones actualizadas, extensiones migradas, omitidas y conflictos.
8. Conservar la carpeta y la configuración viejas como respaldo hasta confirmación explícita de borrado.
9. Si el manifiesto de reglas cambió, pedir aceptación antes de volver a escribir.

## Si algo sale mal

La configuración no se borra en ningún paso. Para volver atrás:

```powershell
git checkout v<version-anterior>
scripts\install.ps1 -Force
```

La configuración vieja queda en `%USERPROFILE%\.config\clickup-noc\` y la nueva en `%USERPROFILE%\.config\clickup-global-skill\`. Los archivos editados a mano quedan en `_conflicts/`.
