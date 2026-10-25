# QYNX QBank 0.7.2: revisión de seguridad

La revisión cubrió el código activo de la aplicación, las rutas del servidor, los permisos de la base de datos, el acceso a preguntas e imágenes y el instalador Android. Incluye pruebas automáticas y pruebas transaccionales en la base de datos; no equivale a una prueba de penetración independiente ni a una instalación física en tu teléfono.

## Acceso y administración

- Las 13 tablas privadas tienen protección por filas y no conceden lectura ni escritura directa a usuarios anónimos o registrados. Ninguna función privilegiada pública puede ser ejecutada directamente por esos usuarios.
- El servidor comprueba la identidad autenticada, la sesión exacta y su vigencia. Un token de una sesión cerrada no basta para seguir usando QYNX.
- El panel de usuarios requiere tu identidad de propietario, el registro de administrador activo y la verificación del autenticador. Modificar la interfaz o el cuerpo de una petición no permite convertirse en propietario.
- Se probaron una cuenta nueva con 72 horas de prueba, su aparición en el directorio, el rechazo de un intento de autorizarse a sí misma, los planes manuales de 1/3/6 meses y la revocación. Las cuentas temporales se eliminaron al revertir la prueba; no se modificó el acceso ni el progreso de usuarios reales.
- La prueba no se reinicia al volver a iniciar sesión o resetear el progreso. El vencimiento se decide con la hora del servidor. Son 72 horas continuas desde el primer inicio de sesión, no tres días laborables.

## APK, credenciales y contenido

La APK no incluye el banco completo de preguntas, los archivos privados de imágenes ni la clave administrativa del servidor, tu contraseña, la semilla de tu autenticador o la clave privada de firma. La URL del proyecto y la clave **publicable** de Supabase sí pueden verse: identifican el servicio público de inicio de sesión y no son credenciales de administración.

La sesión del dispositivo se guarda cifrada con el almacenamiento protegido de Android. La actualización conserva la sesión anterior y elimina su copia antigua solamente después de verificar la copia cifrada. También se desactivan las copias de seguridad de la aplicación y el tráfico sin HTTPS. La compilación es de producción y tiene ofuscación; los símbolos de depuración se conservan fuera de la APK.

Las preguntas y las imágenes se solicitan al servidor con autorización de cuenta y bloque. Las respuestas y las imágenes exclusivas de la explicación permanecen ocultas hasta que corresponda revelarlas. Se mantiene una caché temporal en memoria para navegar con rapidez y se limpia al abandonar el estudio, pasar a segundo plano o perder el acceso. Solo se guarda localmente información de posición/tiempo, no el contenido del banco.

## Comprobaciones y límites

Pasaron 42 pruebas del servidor, 24 del cliente y 3 de conversión de contenido. Las pruebas incluyen examen/tutor, cierre de sesión con examen protegido, reanudación y reloj, filtros subjects/systems, exhibits, imágenes de explicación, almacenamiento de sesión y estilos de lectura. La consulta de las 109 dependencias resueltas no encontró avisos conocidos en OSV en ese momento; eso no demuestra ausencia total de vulnerabilidades.

Ninguna APK puede hacerse imposible de inspeccionar. Un usuario autorizado con un dispositivo comprometido puede capturar contenido que legítimamente recibe para estudiar. La ofuscación y el cifrado local no sustituyen la autorización del servidor. Las capturas de pantalla siguen habilitadas para las pruebas que pediste.

**Ajuste pendiente:** el servicio de autenticación tiene desactivada la detección de contraseñas filtradas. No puede activarse con las herramientas de base de datos disponibles en esta conexión. Debe habilitarse en la configuración de contraseñas de Supabase cuando esté disponible para el proyecto: [documentación oficial](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection).

La firma y el identificador Android se conservan para actualizar sobre la 0.7.1 sin desinstalar. La validación final del archivo y sus huellas queda registrada en `releases/android/0.7.2.json`.
