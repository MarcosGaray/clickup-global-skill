# Auditoría

## Cuándo

Solo a pedido del usuario o al cerrar un ciclo de trabajo acordado. Nunca por iniciativa propia.

## Cómo

Una lectura paginada por lote. No una lectura por tarea.

Paginación: 100 por página, cortar en última página o con menos de 100.

## Qué se revisa

| Control | Qué se reporta |
|---|---|
| Tareas cerradas sin fecha de fin | Lista, identificador y nombre |
| Tareas en curso sin responsable | Lista, identificador y nombre |
| Tareas sin estimación | Cantidad y listas afectadas |
| Nombres con prefijos prohibidos | Identificador y nombre actual |
| Estados inexistentes en la lista | Estado encontrado y dónde |
| Duplicados por título | Pares de identificadores |
| Fechas de ciclo de vida sin hora | Identificador y campo |
| Tareas cerradas sin tiempo ni dispensa | Lista, identificador y nombre |
| Tareas activas sin entrada de tiempo abierta | Lista, identificador y nombre |
| Entradas deducidas sin fuente o confianza | Identificador de tarea y entrada |
| Ventanas sin evidencia verificable | Identificador de tarea y rango |
| Tiempo registrado sin `time_tracking` vigente | Lista y permiso faltante |
| Listas sin permiso `time_tracking` | Lista y área |

## Cómo se reporta

Primero el resumen numérico. Después los hallazgos, agrupados por tipo, con identificador y nombre. Nada más.

No se corrige nada. No se propone corregir en la misma respuesta, salvo que el usuario lo pida.

## Qué no es una auditoría

- Revisar una tarea puntual.
- Leer una lista para responder una pregunta.
- "Detectar oportunidades de mejora".

## Frecuencia

Sin automatización. Sin tareas programadas. Sin recordatorios.
