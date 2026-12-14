# Tareas

> Reglas `TASK-01` a `TASK-06`.

## TASK-01 · Nombres

Sin prefijos entre corchetes. El contexto lo da la lista y el campo de área técnica.

Excepciones: fases y subfases con numeración (`F01 ·`, `F01.2 ·`) y tareas históricas que ya existen. No se renombran tareas ajenas para "normalizar".

## TASK-02 · Cuerpo estándar

Toda tarea nueva abre con una lista de verificación, antes de cualquier descripción:

```
- [ ] Describir escenario y objetivo
- [ ] Planificar
- [ ] Implementar
- [ ] Verificar
- [ ] Documentar
```

Después: escenario, objetivo, alcance, criterios de aceptación y evidencia. El detalle vive en el cuerpo, no en notas sueltas.

## TASK-03 · Fechas de ciclo de vida con hora

Todas las fechas de ciclo de vida se escriben con fecha **y** hora en la zona del usuario.

Un campo de fecha solo muestra la hora si el payload lo declara. El cliente de API ya lo hace:

```json
{ "value": 1796215500000, "value_options": { "time": true } }
```

Reglas:

- Al crear la tarea: fecha de planificación con la hora del momento.
- Al pasar a desarrollo: fecha de inicio de desarrollo.
- Al cerrar: fecha de fin de desarrollo.
- Nunca usar la fecha de cierre automática como fuente de verdad.
- No se hace backfill de fechas históricas sin pedido explícito. La deducción de `TIME-11` aplica solo a la tarea que se está creando o cerrando, no a un barrido de tareas viejas.

## TASK-04 · Estimación

Una sola estimación para todo el ciclo, en minutos. En estructuras con fases, el total va en la raíz y la suma de las fases debe coincidir.

## TASK-05 · Estados

Los estados válidos salen del perfil, nunca del texto de la regla. Antes de escribir un estado, verificar que exista en la lista.

Un estado terminal no se reabre sin pedido explícito.

## TASK-06 · Jerarquía

Máximo tres niveles: raíz, fase, subfase.

Una subfase existe como tarea propia solo si tiene responsable, fechas o estimación propias. Si es un paso menor, va como lista de verificación dentro de la fase.

No se anida un plan dentro de un frente ni de un backlog. No se crea una tarea en una carpeta: siempre en una lista.
