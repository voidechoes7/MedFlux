# QYNX: revisión de seguridad y alojamiento — 17 de noviembre de 2026

## Resultado y alcance

Se revisaron los dos clientes web públicos, la implementación desplegada del Worker, controles de base de datos, exposición de R2, cachés y pruebas de autorización. No se encontró una ruta pública sin autenticación hacia preguntas o administración en las comprobaciones realizadas. Esto no es una garantía de ausencia de vulnerabilidades, una auditoría completa de dependencias Flutter o una prueba de penetración independiente.

Los dos enlaces sirven la misma versión 75cfab56eedf0d9b. El SHA-256 de main.dart.js coincide en ambos: f69cc985b9e2d8e2c770b0f686e20b2f69e7929a159450c21d4ed3aa23533454. No se detectaron formatos de claves privilegiadas sb_secret ni JWT service_role en los archivos descargados para esta revisión. Una clave publishable de Supabase es pública por diseño y no concede acceso administrativo.

## Evidencias

- Worker frontend Cloudflare: sin bindings de base de datos, secretos ni R2.
- R2 qynx-content-dev: acceso r2.dev desactivado y sin dominios públicos personalizados.
- 22 tablas QYNX con RLS; cero privilegios directos SELECT, INSERT, UPDATE, DELETE o TRUNCATE para anon/authenticated. La vista de catálogo usa security_invoker y no permite lectura directa.
- 31 firmas RPC QYNX sin EXECUTE para anon/authenticated. No hay funciones SECURITY DEFINER públicas ejecutables por esos roles en el esquema public.
- Auth verifica el token con Supabase y comprueba session_id contra la sesión activa. El propietario requiere coincidencia con OWNER_USER_ID, aal2 verificado y registro administrativo activo. CORS es una barrera del navegador, no sustituye esos controles.
- Pruebas HTTP reales: /v1/me, /v1/admin/users y /v1/admin/passkeys/status devuelven 401 sin sesión; un token inventado devuelve 401; un Origin no permitido devuelve 403.
- El contenido exige acceso vigente y pertenencia al bloque. La base de datos limita cada bloque a 1–40 preguntas. Las pruebas cubren identidad de otra cuenta, expiración/revocación, claves de medios, secretos de exportación, modo examen y separación de permisos de administrador.
- 114 pruebas del backend pasaron; las pruebas de rutas también se ejecutaron contra el módulo descargado del Worker desplegado. 26 pruebas de caché, actualización y reparación táctil de la PWA pasaron.
- La PWA conserva sólo cachés de código/interfaz; solicitudes con autorización, API y multimedia se excluyen de la caché pública. El cliente mantiene preguntas e imágenes temporalmente en memoria con una concesión corta. No se escribe un paquete de preguntas desde QynxApi.
- Cloudflare sirve HTML y revisión como no-store, service worker como no-cache y código con revisión como immutable. Se verificaron HSTS, nosniff, DENY, no-referrer y la política parcial frame/object/base de CSP. Esta CSP no constituye una política completa contra XSS.
- npm audit sobre las dependencias de producción del Worker no informó vulnerabilidades conocidas. Esto no cubre todo el ecosistema móvil/desktop.

## Riesgos y pendientes

1. Un suscriptor puede copiar contenido autorizado, capturar pantalla con medios externos o automatizar lecturas sucesivas. No se detectó un límite acumulado diario en qynx_create_filtered_block. Existen límites por petición, tamaño de bloque, autorización y rate limiting, pero no equivalen a impedir la reconstrucción gradual desde una cuenta válida. La revisión no realizó extracción masiva de preguntas reales ni cambió cuotas del producto.
2. El dispositivo recibe texto e imágenes para mostrarlos y bytes multimedia para reproducirlos. HTTPS, no-store y memoria temporal no permiten prometer «nada se descarga» ni borrado absoluto de RAM, swap o dispositivos comprometidos. Tampoco un APK ofrece esa garantía.
3. Supabase informa que breached-password protection está desactivada. Permanece pendiente en la configuración de Auth; ver https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection .
4. Los 22 avisos INFO de RLS sin políticas corresponden al diseño de acceso exclusivo del servidor; no se deben resolver concediendo acceso a alumnos.
5. No se probó una sesión real de alumno/propietario ni Face ID en un iPhone físico durante esta revisión. Las pruebas de autorización usan identidades y contenido sintéticos; las pruebas públicas reales no requieren credenciales.

## Sites y dirección oficial

Conocer el enlace de Sites no concede identidad de propietario. Los dos clientes usan la misma API con las mismas comprobaciones. Conviene usar https://qynx-pwa-web.voidrunner-812.workers.dev/ como dirección oficial y conservar Sites sólo durante aceptación/rollback. Después puede restringirse al propietario o retirarse. Esta revisión no cambió su audiencia ni eliminó la publicación.

## Windows 0.9.0

Se preparó una interfaz con navegación permanente para ventanas de al menos 1080 píxeles lógicos, columna central de lectura y una galería adaptable y buscable que expone las 37 paletas. Se corrigió la restauración de paletas guardadas que no pertenecían al subconjunto Signature. La preparación de Windows conserva credenciales en almacenamiento del sistema, la API autenticada y exclusión de captura compatible con Windows.

El auditor de publicación ahora rechaza además archivos de banco/medios, .env, SQL, mapas de depuración y JWT service_role. Tres pruebas locales del auditor pasaron. La entrega ejecutable depende de la compilación y pruebas nativas de GitHub Actions; no sustituir un artefacto nuevo por un ejecutable anterior.

## Precios verificados

- Archivos estáticos de Workers: solicitudes gratis e ilimitadas, sin coste adicional de almacenamiento de assets.
- API Workers Free: 100000 solicitudes/día y límite de CPU de 10 ms por invocación. No es una cuota de usuarios; las cuentas y productos comparten los límites correspondientes.
- Workers Paid: mínimo USD 5/mes; incluye 10 millones de solicitudes y 30 millones de ms de CPU al mes; excedentes USD 0.30/millón de solicitudes y USD 0.02/millón de ms de CPU.
- R2 Standard: gratis 10 GB-mes, 1 millón de operaciones A y 10 millones de operaciones B al mes. Excedentes: USD 0.015/GB-mes, USD 4.50/millón A y USD 0.36/millón B; sin cargos de egress. Hay redondeo de unidades. Supabase y compilaciones GitHub son independientes.
- La conexión OAuth no tiene permiso de facturación, por lo que no se verificó el plan contratado, factura ni consumo acumulado real. No se contrató ningún plan de pago ni dominio.

Fuentes: https://developers.cloudflare.com/workers/platform/pricing/ ; https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/ ; https://developers.cloudflare.com/r2/pricing/ .
