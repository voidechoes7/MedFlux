# QYNX QBank — Windows 0.7.7

1. Extrae TODO el ZIP en una carpeta privada y conserva juntos QYNXQBank.exe, las DLL y la carpeta data.
2. Abre QYNXQBank.exe e inicia sesión con el MISMO correo y contraseña de Android. No crees otra cuenta para migrar.
3. Tu historial, sesiones, respuestas, notas y marcadores sincronizados pertenecen a tu cuenta. Requiere internet; el banco no viene en el instalador.
4. Los alumnos tienen solo sus herramientas de estudio. El panel Users · Owner workspace exige tu cuenta de propietario y tu autenticador; el servidor vuelve a comprobar los permisos.
5. Account → Devices & sessions permite ver sesiones por plataforma y cerrar una, las demás o todas. Cerrar sesión no borra progreso.
6. Owner workspace → My study progress & recovery recupera tu propio historial. Selecciona una cuenta en Users para recuperar el historial de un alumno.
7. Owner workspace → Encrypted general backup genera un archivo cifrado con tu verificación MFA reciente. Guárdalo con el selector de archivos. Para abrirlo en una recuperación se necesita tu clave privada protegida y su contraseña entregadas por separado.

QYNXBackup.exe es una utilidad DIFERENTE y exclusiva del propietario para guardar una copia semanal cifrada en Windows. No es el cliente QBank para alumnos. Lee INSTRUCCIONES.txt de ese paquete para emparejarla una vez. La copia semanal requiere Windows encendido, conectado y tu usuario con sesión abierta.

La sesión se conserva mediante el almacenamiento seguro nativo de Windows, separado de las preferencias de apariencia. No hay claves administrativas, claves privadas de respaldo ni bases de preguntas en la distribución. Windows usa un backend nativo de video/audio que envía la autorización al mismo servidor privado.

No borres ni reinicies el progreso al cambiar de plataforma. Guarda/sal de un bloque antes de retomarlo en otro dispositivo y actualiza el dashboard. Evita responder simultáneamente el mismo bloque en dos dispositivos: el servidor conserva una respuesta confirmada por pregunta.

Esta distribución portátil no lleva un certificado comercial de firma Authenticode. Verifica que procede de tu entrega privada de QYNX y conserva el checksum. Las pruebas automatizadas nativas no sustituyen la aceptación con tus cuentas reales en dos dispositivos.
