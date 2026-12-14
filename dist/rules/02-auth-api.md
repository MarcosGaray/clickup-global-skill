# Autenticación por API

> Reglas `API-01` a `API-04`.

## API-01 · El token no es un privilegio de rol

Cualquier agente puede usar la API si el usuario tiene token y la operación lo requiere según la matriz de canales.

El token personal de ClickUp **no tiene permisos granulares**: hereda todos los permisos del usuario. No existe token de solo lectura, ni token limitado a una lista.

Consecuencia: el control no está en el token, está en el script y en los permisos registrados. Por eso el cliente de API aplica lista blanca de operaciones y bloquea lo destructivo salvo autorización explícita.

## API-02 · Dónde vive el token

```
%USERPROFILE%\.config\clickup-global-skill\token
```

Nunca en el repositorio, nunca en el perfil, nunca en un mensaje de chat. El agente no pide el token: pide la ruta del archivo y lo lee.

Si falta o devuelve error de autenticación, se detiene la configuración y se pide de nuevo. No se reintenta en bucle.

## API-03 · Codificación

Toda escritura va en bytes UTF-8 con `charset=utf-8` declarado. Toda lectura se decodifica explícitamente como UTF-8.

Un texto con acentos que se guarda mal es un dato corrupto, no un problema cosmético. Si se detecta el carácter de reemplazo (U+FFFD) en una lectura, se informa y no se reescribe el contenido.

## API-04 · Límites

- La API permite 100 solicitudes por minuto en planes Business.
- La respuesta de error incluye cuándo reintentar (`X-RateLimit-Reset`).
- Un reintento por operación, con espera. Nunca en bucle.
- Si se agota el límite, se informa y se cambia de canal si es posible.
