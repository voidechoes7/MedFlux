# QYNX 0.7.9: acceso y recuperación

## Alumnos

1. Crear una cuenta con correo y contraseña de 12 caracteres o más. El correo identifica la cuenta; no se verifica su propiedad y no se envían códigos ni enlaces.
2. Generar y guardar la clave privada de recuperación en un gestor de contraseñas. Confirmar que quedó guardada. No compartirla con el propietario ni con otros alumnos.
3. Solicitar autorización al propietario. La cuenta permanece pendiente y todavía no tiene acceso al banco.
4. El propietario entrega un código de trial personal. Canjearlo en esa misma cuenta inicia 72 horas consecutivas. El código funciona una vez y caduca siete días después de emitirse.
5. Registrar otra cuenta no inicia otro trial. El propietario debe reconocer a la persona antes de aprobarla. Este control limita el acceso de estudio; no demuestra identidad ni impide todos los registros falsos.

Forgot password? requiere correo, clave privada y contraseña nueva. La recuperación cambia la clave y cierra las sesiones QYNX anteriores. Guardar la nueva clave y confirmarla al volver a iniciar sesión, con “I already saved a recovery key”. Si la operación se interrumpe, esperar cinco minutos antes de reintentar con la clave original. Si se pierde tanto la contraseña como la clave, no existe recuperación automática por correo.

Account → Manage student recovery key permite generar una sustituta con la contraseña actual. La anterior deja de funcionar. No se guardan claves de recuperación en texto claro en el servidor. Quien tenga la clave y el correo puede recuperar la cuenta: debe protegerse como una contraseña.

## Propietario

Owner workspace conserva el autenticador de dos pasos. Trial requests muestra las nuevas inscripciones y permite aprobarlas, emitir o sustituir un código, o rechazarlas. El código aparece una vez: copiarlo y entregarlo por un canal privado al alumno correspondiente. No confundirlo con el código de recuperación del alumno.

Las solicitudes se actualizan cada 15 segundos mientras el panel está activo. Hay aviso dentro del panel cuando aparece una nueva. No se han configurado notificaciones push con la aplicación cerrada.

Los trials ya iniciados y los accesos pagados anteriores conservan sus fechas. El canje no reinicia trials usados ni sustituye accesos pagados. Las operaciones de acceso personalizado siguen disponibles al propietario.

La recuperación pública de alumnos excluye la cuenta propietaria, administradores activos y cuentas con MFA verificado. No desactiva factores ni cambia los métodos de recuperación del propietario. Los respaldos generales mantienen su cifrado y verificación MFA reciente.

## Capturas

Android activa FLAG_SECURE en la ventana de la aplicación. Windows aplica WDA_EXCLUDEFROMCAPTURE y comprueba el resultado al crear su ventana; si Windows no permite la protección, la ventana no se abre. Windows 10 anterior a 2004 puede mostrar la ventana negra en las capturas en lugar de excluirla.

Estas medidas bloquean las capturas y grabaciones compatibles con el sistema. No garantizan impedir herramientas que eludan el sistema, dispositivos modificados ni fotografías tomadas con otra cámara. No son una garantía absoluta contra la copia del contenido.

## Activación

La configuración de Supabase debe tener Confirm email desactivado para que el registro nuevo produzca una sesión sin correo. Aplicar primero la migración de invitaciones/recuperación y desplegar el Worker API 16. La app 0.7.9 debe estar instalada para usar este flujo. Las cuentas antiguas sin confirmar necesitan revisión individual; no se confirman masivamente.
