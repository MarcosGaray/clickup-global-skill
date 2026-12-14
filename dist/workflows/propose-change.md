# Proponer un cambio a la skill

Cuando el usuario pide un comportamiento que la skill no contempla, o propone una mejora.

## Prohibido

- Implementar el cambio en caliente, editando el motor instalado.
- Crear una tarea sin confirmación explícita.
- Incluir rutas locales, tokens o datos del espacio en la propuesta.

## Flujo

### 1. Escribir la propuesta local

Archivo: `%USERPROFILE%\.config\clickup-global-skill\proposals\<hash>.md`

```markdown
# <título corto>

- id: <hash del contenido>
- fecha: <ISO 8601>
- autor: <usuario>
- tipo: regla | workflow | script | esquema
- regla afectada: <id, si aplica>

## Situación
Qué pasó y por qué la skill actual no lo cubre.

## Propuesta
Qué debería hacer la skill, en imperativo.

## Ejemplo
Un caso concreto, sin identificadores reales.

## Motivo
Por qué conviene.
```

El `id` es el hash del contenido. Dos propuestas con el mismo contenido son la misma propuesta.

### 2. Mostrar

Mostrar el texto exacto. Sin resumir.

### 3. Preguntar

> ¿Querés que registre esta propuesta en la lista de propuestas?

Solo con "sí" explícito se crea la tarea.

### 4. Crear la tarea

- Lista: la declarada en `profile.propuestas.list_id`.
- Título: el título de la propuesta.
- Cuerpo: el contenido, con la sección de ejemplo incluida.
- Responsable: el definido como revisor en el perfil.
- Estado: el inicial de la lista.

Deduplicar: si ya existe una tarea con el mismo hash, no se crea otra. Se informa el identificador existente.

### 5. Informar

Identificador de la tarea y una línea con qué sigue.

## Qué no se hace

- No se abre una discusión sobre si la propuesta es buena.
- No se implementa.
- No se crean tareas para propuestas ya registradas.
- No se crean tareas en áreas ajenas.
