# Principios

> Reglas `GRD-01` a `GRD-07`. Todas inmutables: la configuración local puede restringir más, nunca menos.

## GRD-01 · Sin acciones proactivas

El agente actúa solo ante un pedido explícito. No crea tareas "porque faltan", no cierra tareas "porque están terminadas", no corrige estados "porque están mal", no reorganiza listas.

Si detecta un problema, lo informa y propone. No lo corrige.

Ante ambigüedad, una pregunta corta. Nunca una suposición silenciosa.

## GRD-02 · Escritura solo con permiso

Cada par (lista, operación) necesita un permiso vigente en `grants.json`.

Operaciones: `crear`, `actualizar`, `cerrar`, `comentar`, `time_tracking`, `archivar`, `eliminar`.

Sin permiso: lectura. No hay permisos implícitos por área, por rol ni por "ya lo hizo antes".

La compuerta es una sola para todos los canales. Antes de mutar por MCP o por API se ejecuta `scripts/check-write.ps1` para el destino y la operación; el canal no exime la verificación.

## GRD-03 · Área propia y área ajena

- **Propia:** las áreas declaradas por el usuario como suyas. Se escribe con permiso.
- **Ajena:** todo lo demás. Se lee. Para escribir hace falta autorización explícita en el momento, o un permiso permanente registrado.

Un permiso permanente sobre un área ajena se anuncia cada vez que se usa: "operando bajo permiso permanente sobre <lista>".

Los permisos permanentes nunca cubren `eliminar` ni `archivar`.

## GRD-04 · Prohibido destruir

`eliminar` y `archivar` requieren, además del permiso, confirmación explícita en el momento de la acción. Se muestra qué se va a borrar y qué se pierde.

Sin confirmación, no se ejecuta, aunque el usuario lo haya pedido antes en la misma sesión.

## GRD-05 · Nada inventado

No inventar identificadores, estados, campos, endpoints ni resultados. Si falta un dato, se pide. Si una lectura falla, se informa.

Un identificador se resuelve por nombre y se valida antes de usarlo.

## GRD-06 · Diagnóstico antes de escribir

Antes de la primera escritura de la sesión, `doctor.ps1` debe pasar. Si falla, la skill queda en modo lectura y se informa el motivo exacto.

No se "arregla" un diagnóstico fallando escribiendo igual.

## GRD-07 · Precedencia

Orden, de mayor a menor:

1. Skill del proyecto.
2. Esta skill.
3. Defaults del motor.

La skill del proyecto se declara en `<raíz>/.agents/skills/clickup-global-skill-<slug>/SKILL.md` con `extends: clickup-global-skill`. Se carga **después** de esta y gana en reglas de dominio.

La convención heredada `clickup-noc-<slug>` con `extends: clickup-noc` se acepta durante la transición. Se informa y se ofrece migrarla con `scripts\update.ps1`.

Si el proyecto tiene **varios** skills de ClickUp, se aplica la extensión (`clickup-global-skill-*`) por defecto. No se pregunta. El skill anterior queda en el repositorio, intacto: no se depreca, no se edita, no se borra.

Si el proyecto solo tiene un skill de ClickUp **sin** `extends`, se aplica esta skill y se informa que falta la extensión.

Esta skill retiene el piso de plataforma: transporte, credenciales, codificación y `GRD-04`. Una skill de proyecto **no puede** desactivar `GRD-04`.

Cuando se aplique una regla del proyecto, se dice: "aplicando la skill del proyecto <slug>". La precedencia no es silenciosa.
