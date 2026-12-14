---
name: clickup-global-skill-<slug>
description: Reglas de ClickUp del proyecto <nombre>. Complementa a clickup-global-skill y prevalece en reglas de dominio.
extends: clickup-global-skill
project: <slug>
requires: ">=2.0.0"
---

# ClickUp — <nombre>

## Alcance

- Área del perfil: `<area>`
- Listas: `<lista>`

## Reglas del proyecto

- <qué se crea, en qué lista y con qué estado inicial>
- <qué convención de nombres se usa>
- <qué responsable se asigna>

## Qué no se hace acá

- <prohibiciones locales>

## Diferencias con la skill global

- <solo lo que cambia; si una regla global aplica igual, no se repite>

<!--
No repetir reglas de la skill global.
No incluir tokens, credenciales, rutas personales ni identificadores de otras áreas.
Una skill de proyecto no puede desactivar GRD-04 (eliminar o archivar sin confirmación).
-->
