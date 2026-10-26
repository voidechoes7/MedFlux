# QYNX QBank 0.7.7 — instrucciones sencillas

## Android y Windows

Instala la APK sobre la versión anterior, sin desinstalarla. Mantiene el identificador y la firma de QYNX.

En Windows 10/11 de 64 bits, extrae **todo** el ZIP y abre **QYNXQBank.exe**. Conserva juntas las DLL y la carpeta `data`. Es una distribución portátil: no necesita instalar un servidor ni tener claves de Supabase. No tiene firma comercial Authenticode.

Inicia sesión con el mismo correo y contraseña en ambos dispositivos. Tu cuenta conserva el historial sincronizado en el servidor. Guarda/sal de una sesión de preguntas antes de retomarla en el otro dispositivo y actualiza el dashboard. Evita contestar el mismo bloque simultáneamente en dos dispositivos. Se necesita internet.

En **Account → Devices & sessions** puedes cerrar una sesión, las otras o todas. Cerrar sesión o reinstalar no debe borrar el progreso sincronizado. Si hay un problema de conexión, primero vuelve a conectarte y actualiza; no reinicies el progreso.

El perfil, bienvenida por nombre y prueba de tres días forman parte de esta versión. La prueba pertenece a la cuenta y no se reinicia al cambiar de dispositivo. Tu cuenta de propietario conserva acceso de propietario.

## Lo que solo puedes hacer tú

Abre **Account → Users · Owner workspace** y verifica tu autenticador.

Desde ahí administras usuarios, recuperas progreso y creas respaldos generales. Las cuentas suscritas solo pueden usar las operaciones de estudio de su propia cuenta. El servidor vuelve a verificar identidad, sesión vigente y permisos; ocultar un botón no es la única protección.

## Recuperar el progreso de una sola persona

1. En Users selecciona al alumno y abre **Study progress & recovery**.
2. Revisa las fechas y las sesiones/respuestas de cada punto.
3. Elige un punto anterior al problema y pulsa **Restore missing history**.
4. Confirma y actualiza el dashboard de esa cuenta.

Para tu propio historial usa **My study progress & recovery**. Esto es independiente del respaldo general.

“Últimos 10 puntos” significa diez fotografías recientes del historial de **cada cuenta**. No significa diez usuarios ni diez días. Se crean en los eventos de estudio y recuperación definidos por el sistema; al aparecer un punto nuevo se retira el más antiguo. Puedes crear uno manual o exportarlo cifrado con una contraseña de respaldo separada de al menos 20 caracteres.

La restauración individual añade sesiones y respuestas faltantes. Conserva respuestas existentes y no cambia contraseñas ni suscripciones. Si la base completa desapareciera, los puntos guardados dentro de esa misma base también podrían perderse: para ese caso sirve la copia general independiente.

## Respaldo general manual

**Owner workspace → Encrypted general backup → Create encrypted backup**. Introduce el código actual de tu autenticador y elige dónde guardar el archivo `.asc`.

Comprueba que el archivo exista. Cancelar el selector no guarda una copia. La fecha en la app indica que el servidor generó la copia; no prueba por sí sola que se guardó en tu computadora. Se permite una copia manual cada diez minutos.

La copia contiene los datos de QYNX: cuentas con sus identificadores originales, identidades y hashes de contraseñas, perfiles, suscripciones, sesiones de estudio, respuestas, notas, marcadores, catálogo de referencias y definiciones de la base. Viaja ya cifrada.

No incluye archivos de Cloudflare, sesiones de acceso y tokens de renovación, secretos del autenticador, firma Android ni secretos/configuración del proveedor como claves API y SMTP. Es una recuperación lógica de QYNX, no una imagen física de todo Supabase.

## Respaldo semanal en tu computadora

La utilidad **QYNXBackup.exe** es diferente de QYNXQBank.exe. El paquete de respaldos es exclusivo tuyo; no lo distribuyas a alumnos.

1. Extrae el paquete **QYNX-Backup-Owner-0.7.7-Windows.zip** y abre QYNXBackup.exe.
2. En tu panel, abre **Encrypted general backup → Get one-time computer code** y verifica tu autenticador.
3. Pega el código completo en la utilidad. Caduca en diez minutos y solo funciona una vez.
4. Elige una carpeta privada y pulsa **Pair & enable weekly backup**.
5. Espera el mensaje de copia cifrada guardada y comprueba el archivo `.asc` en esa carpeta.

La utilidad revisa cada hora y al iniciar sesión si ya pasaron siete días desde el último archivo guardado correctamente. Eso no crea una copia por hora. Tu computadora debe estar encendida, conectada y con tu usuario Windows abierto. Si está apagada, lo intentará después; no es un respaldo que se ejecute con la computadora apagada.

También puedes usar **Create encrypted copy now**. El acceso de la utilidad solo sirve para descargar copias cifradas; no permite modificar usuarios ni leer la base sin cifrar. Se protege localmente con Windows DPAPI. No contiene la clave privada para abrir los respaldos.

Para desconectar una computadora pulsa **Revoke computer backup access** en tu panel. Para quitar la tarea local, elimina **QYNXEncryptedWeeklyBackup** del Programador de tareas de Windows. Los archivos ya guardados se conservan. La utilidad no borra ni sobrescribe copias anteriores y no descarga actualizaciones automáticas desde GitHub.

El paquete incluye **QYNX-Source-Recovery-0.7.7.zip**, con el código y configuración declarativa de esta versión, sin credenciales privadas ni registros reales de usuarios.

## Tu clave privada y su contraseña

Conserva **QYNX-Recovery-Key-PRIVATE.asc** y **QYNX-Recovery-Passphrase-PRIVATE.txt**, entregados por separado. Guarda la contraseña en tu gestor y una copia protegida de la clave fuera de esta computadora. No los subas a GitHub ni los distribuyas con la app.

Se necesitan ambos para abrir las copias generales. No los necesitas para generar nuevas copias. Si pierdes ambos, no podremos abrir esos respaldos. Guarda además una copia de los respaldos cifrados en un disco externo desconectado para protegerte de borrados o malware en la computadora.

## Si desapareciera la base completa

La recuperación general requiere intervención técnica: abrir una copia con tu clave privada y contraseña, preparar un proyecto Supabase compatible y vacío, restaurar primero en ese entorno aislado y comprobar cuentas/progreso antes de cambiar producción. Se mantienen los identificadores originales. Todos vuelven a iniciar sesión; el propietario vuelve a configurar su autenticador si se reconstruye Auth. Los secretos y ajustes del proveedor se reconfiguran por separado.

No se incluye un botón para sobrescribir toda la base en producción. La utilidad de restauración se niega a restaurar sobre cuentas y tablas de aplicación que ya tengan datos. La pérdida máxima depende de la última copia disponible: una copia semanal no recupera cambios posteriores a ella.

Esta primera versión admite hasta 32 MiB de datos por exportación antes de comprimir y 10 MiB de archivo cifrado. Si el historial crece hasta superar ese límite, la exportación falla y conserva las copias anteriores; habrá que ampliar el mecanismo de respaldo. Revisa que se sigan guardando archivos nuevos.

## Seguridad y límites verificados

La revisión de “secret leakage” es un control preventivo para impedir publicar credenciales. No equivale por sí sola a una filtración. La revisión de estos cambios no encontró claves privadas de recuperación, firma Android ni claves privilegiadas de Supabase en el código distribuible.

Se comprobó un único administrador activo, RLS en las tablas QYNX y ausencia de permisos directos de alumnos sobre tablas y funciones de respaldo. El panel exige identidad del propietario, sesión activa y MFA. Crear copias generales, emparejar o revocar una computadora exige además MFA reciente. Los códigos y autorizaciones de respaldo se guardan como hashes en la base.

El cifrado protege una copia robada sin la clave privada. No evita que un intruso con credenciales administrativas de Supabase modifique la base activa, ni que alguien que controle GitHub cambie código futuro. Mantén MFA en esos servicios y conserva una segunda copia offline.

**Ajuste adicional pendiente:** Supabase indica que la detección de contraseñas previamente filtradas está desactivada. Activa **Leaked password protection** en los ajustes de Auth si tu plan lo permite. [Instrucciones oficiales](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection).

La revisión automática impidió exportar la base real a este entorno fuera del flujo MFA de la app. La recuperación se comprobó con datos ficticios; crea tu primera copia real desde tu panel y guárdala directamente en tu computadora.

## Pruebas realizadas

Pasaron 67 pruebas del servidor y 46 pruebas Flutter, además del análisis del cliente. Se probó cifrar, descifrar y restaurar datos ficticios en PostgreSQL 17 en una base separada y vacía, conservando identificadores y recuentos; también se comprobaron el emparejamiento de un solo uso, su revocación y el rechazo de restauraciones sobre datos existentes.

## Primera comprobación con tus dispositivos

Inicia sesión en Android y Windows con la misma cuenta, termina una sesión corta, actualiza el otro dispositivo y compara el historial. Luego comprueba Devices & sessions, el cierre de una sesión y un respaldo manual. Las pruebas automatizadas no sustituyen esta aceptación con tus cuentas reales y tus dispositivos.
