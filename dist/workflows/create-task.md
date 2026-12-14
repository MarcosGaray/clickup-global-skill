# Crear una tarea

## Precondiciones

1. `setup.completo = true`.
2. `doctor.ps1` en verde.
3. Permiso `crear` vigente sobre la lista destino, confirmado con `scripts/check-write.ps1`.
4. La lista existe y pertenece a un área declarada.
5. Permiso `time_tracking` vigente sobre la lista destino. Si falta, se pide antes de crear; sin permiso ni dispensa explícita no se inicia el trabajo (`rules/08-time.md`).

Si falta cualquiera, no se crea.

## Pasos

### 1. Resolver la lista

La lista sale del perfil, no de una suposición. Si el usuario no dijo dónde, preguntar y ofrecer las listas del área correspondiente.

Nunca crear en la primera lista que aparezca.

### 2. Resolver el estado inicial

Del perfil del área: `estados.abierto`. Verificar que exista en la lista antes de usarlo.

### 3. Inspeccionar los campos de tiempo

Antes de crear, y una sola vez por lista en la sesión:

1. Leer los campos de la lista (`GET list/{id}/field` o `clickup_get_custom_fields`).
2. Filtrar los que puedan representar tiempo: tipo fecha/duración/estimación y nombres como `fecha`, `inicio`, `fin`, `duración`, `tiempo`, `hora`, `plazo` o `vencimiento`.
3. Registrar los campos nativos de la tarea: `time_estimate`, `time_spent`, `start_date`, `due_date`, `date_created`, `date_updated` y `date_closed`.
4. Revisar el time tracker: entradas propias de la tarea y cronómetro nativo, solo lectura.
5. Si un endpoint no está disponible, usar `time_spent` y el registro local, e informar la limitación.

No se codifican IDs ni nombres fijos. El inventario es por lista.

### 4. Armar el cuerpo

```
- [ ] Describir escenario y objetivo
- [ ] Planificar
- [ ] Implementar
- [ ] Verificar
- [ ] Documentar

## Escenario
## Objetivo
## Alcance
## Criterios de aceptación
## Evidencia
```

Sin contenido inventado. Lo que falta se deja como pendiente explícito, no como relleno.

### 5. Fechas

La fecha de planificación es el **inicio real del trabajo**, no el momento de creación:

1. Si hay una entrada de tiempo en fase `planificacion`, usar su inicio.
2. Si no, usar el momento actual.

Se escribe con hora y zona del usuario, en el campo de fecha que exista en la lista. Los campos de inicio y fin de ejecución quedan vacíos hasta que correspondan.

Si la tarea se crea después de haber planificado, vincular la entrada de tiempo a la tarea creada.

Si no hay una entrada `planificacion` abierta, abrirla antes de crear la tarea y vincularla al identificador creado. El registro de tiempo no es opcional.

### 6. Armar la propuesta de tiempo

Siempre, incluso si no hay datos, incluir en el plan:

```markdown
## Registro de tiempo propuesto
- Modo: cronometrado | deducido
- Campos detectados: <lista>
| Tipo | Fase | Inicio | Fin | Duración | Fuente | Confianza |
| esfuerzo | ejecucion | ... | ... | ... | ... | alta |
| ventana | — | ... | ... | ... | ... | media |
- Acción: crear N entradas manuales; no tocar el cronómetro nativo.
- Sin aprobación o sin datos: dispensa en ## Evidencia.
```

Reglas de la propuesta:

- `cronometrado`: la IA hace el ciclo completo y registra por fase desde el inicio real.
- `deducido`: el trabajo ya ocurrió o es un suceso. Se deduce de mensajes, capturas, logs o datos provistos (`rules/08-time.md`).
- Una `ventana` no lleva fase y no implica que el agente haya trabajado todo ese lapso.
- Sin inicio y fin explícitos no se inventa nada: se indica “sin datos suficientes”.
- Si la tarea ya tiene `time_spent > 0`, no se duplica: se informa y se propone corregir o complementar.
- Si el cronómetro nativo está activo en la misma tarea, no se registra: se avisa.

### 7. Mostrar y confirmar

Antes de escribir, mostrar:

- Nombre.
- Lista y área.
- Estado inicial.
- Responsable.
- Cuerpo completo.
- Propuesta de tiempo completa.

Una sola confirmación. Si el usuario cambia algo, se vuelve a mostrar el cuerpo completo.

En **modo ejecución sin plan**, la propuesta de tiempo se aplica por defecto después de crear la tarea, con un aviso de una línea. Si el usuario se niega, se escribe la dispensa.

### 8. Ejecutar y verificar

Crear la tarea. Leer la tarea creada y confirmar tres datos: identificador, estado y lista.

Después, si la propuesta fue aprobada o aplicada por defecto:

1. Registrar cada entrada con inicio y fin explícitos (`Register-ClickUpTimeEntry`).
2. Revisar el payload con `-DryRun`.
3. Enviar con `Send-ClickUpTimeEntry`.
4. Verificar el total en `## Evidencia`.

No se crean comentarios de confirmación.

## Qué no se hace

- No se crean tareas "de paso" para completar una estructura.
- No se crean subtareas sin pedido.
- No se asignan personas sin confirmación.
- No se pone estimación si el usuario no la dio.
- No se inventan horas, fuentes ni duraciones.
- No se usa el cronómetro nativo.

## Varias tareas

Si son más de tres, se muestra la lista completa primero y se confirma una sola vez. Cada tarea conserva su propio cuerpo y su propia propuesta de tiempo.
