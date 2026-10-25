# QYNX 0.7.7 — Guía del propietario

## Instalar Android

Instala la APK sobre tu versión anterior sin desinstalarla. Inicia sesión con tu cuenta de propietario. Esta versión incluye las mejoras de 0.7.6: perfil, bienvenida, trial visible, sesiones entre dispositivos y recuperación individual.

## Tu propio progreso

Account → Users · Owner workspace → verifica tu autenticador → My study progress & recovery.

Es independiente del respaldo general. Puedes crear un punto o restaurar sesiones/respuestas faltantes de tu propia cuenta. Para un alumno, selecciona su cuenta y Study progress & recovery. La restauración individual no cambia suscripción ni contraseña y conserva respuestas existentes.

## Copia general manual

Users · Owner workspace → Encrypted general backup → Create encrypted backup → introduce el código actual del autenticador → elige dónde guardar el archivo .asc.

Comprueba que el archivo exista. Si cancelas el selector, no se guarda una copia. La fecha mostrada en el servidor indica generación; el archivo guardado confirma tu copia. Se permite una exportación manual cada 10 minutos.

El archivo contiene los datos de QYNX: cuentas con sus UUID originales, identidades de acceso, hashes de contraseñas, perfiles, suscripciones, respuestas, sesiones de estudio, notas, marcadores, catálogo de referencias y definiciones de tablas/funciones/permisos. No contiene archivos R2, tokens de sesiones Auth, secretos MFA, claves de firma Android ni secretos/configuración del proveedor (SMTP, claves API, etc.). El código y la configuración declarativa se conservan además en QYNX-Source-Recovery-0.7.7.zip.

Esto es un archivo lógico de recuperación de QYNX, no una imagen física de todo el servidor Supabase. Una recuperación completa exige un proyecto Supabase compatible, revisión técnica y configuración de los secretos del proveedor por separado. Se conservan los UUID; todos vuelven a iniciar sesión y el propietario vuelve a inscribir MFA si se reconstruye Auth.

## Clave privada de recuperación

Conserva QYNX-Recovery-Key-PRIVATE.asc y su contraseña, entregada por separado. Guarda la contraseña en tu gestor y una segunda copia protegida de la clave fuera de la computadora. La clave pública instalada solo permite cifrar. La privada y su contraseña nunca se suben a Supabase, GitHub o la APK.

Sin la clave privada y su contraseña no se pueden abrir estas copias. Un programa compatible con OpenPGP puede descifrarlas; la restauración completa debe probarse primero en un proyecto aislado. No restaures una base completa desde la app en producción.

## Copia semanal en Windows — configuración una sola vez

1. Extrae el paquete Windows en una carpeta privada y abre QYNXBackup.exe.
2. En Android abre Encrypted general backup → Get one-time computer code y verifica MFA.
3. Copia el código completo al campo de la utilidad. Caduca en 10 minutos y funciona una sola vez.
4. Elige tu carpeta y pulsa Pair & enable weekly backup.
5. Espera el mensaje de copia cifrada guardada y verifica el archivo .asc en esa carpeta.

La utilidad instala una tarea de tu usuario Windows que revisa cada hora si han pasado 7 días desde el último archivo guardado. La revisión horaria no crea una copia cada hora. También revisa al iniciar sesión. Si la computadora está apagada/sin internet, vuelve a intentarlo al ejecutarse después. Requiere Windows encendido, conectado y tu usuario con sesión abierta. Los errores nunca se presentan como un respaldo guardado.

Su autorización solo permite solicitar datos ya cifrados. No guarda contraseñas de Supabase ni la clave privada. La autorización local se protege con Windows DPAPI. No hay actualizaciones automáticas del código del helper desde GitHub. No se borran ni sobrescriben copias anteriores.

Para cancelar futuras copias, pulsa Revoke computer backup access en Android; para quitar la tarea local, elimina QYNXEncryptedWeeklyBackup en el Programador de tareas de Windows. Tus archivos se conservan.

## Límites de seguridad

El cifrado protege archivos robados sin la clave privada. No impide por sí mismo que un intruso con control administrativo de la base lea/borré datos activos, ni que malware en tu computadora borre archivos locales. Una segunda copia offline/disco externo protege frente a ese riesgo. Una pérdida entre respaldos puede perder cambios posteriores a la última copia.

Las copias generales no conceden permisos a los alumnos: el panel exige identidad del propietario, sesión vigente, membresía administrativa activa y MFA; cada exportación manual/pareo/revocación pide MFA reciente. Los códigos de pareo y autorizaciones se guardan como hashes en el servidor. La autorización del helper se puede revocar y está limitada a copias cifradas. La restauración individual y el cierre de sesiones de alumnos siguen separados del respaldo general.
