# 🏛️ Arquitectura Técnica: Feed de Noticias WordPress (`/wp/`) y CMS Blindado de Portada (`/api/cms/`)

> **Proyecto / Nodo Resolve**: `United Way Chihuahua Web (DEV-UWCHIHUAHUA)` (`https://dev-uwchihuahua.dataholics.com.mx`)  
> **Fecha**: 26 de Noviembre de 2026  
> **Gobernanza de Marca**: [`MANUAL_MARCA_UNITED_WAY.md`](../marca/united-way/MANUAL_MARCA_UNITED_WAY.md) y [`07-guia-integridad-ux-ui-resolve.md`](./07-guia-integridad-ux-ui-resolve.md)  
> **Esquema de Base de Datos**: [`deploy_cms_portada.sql`](./deploy_cms_portada.sql)  
> **Tickets Asociados**: `TKT-052` al `TKT-061` (10 tickets atómicos)

---

## 1. Visión Arquitectónica Global (Aislamiento de Superficie de Ataque)

Para satisfacer simultáneamente la necesidad editorial del blog en WordPress (`/wp/`) y el requisito de **máxima seguridad en la portada institucional**, el sistema separa físicamente la superficie de publicación editorial (WordPress) de la superficie de gobierno de portada (Micro-API PHP/MySQL propia + React Admin):

```mermaid
flowchart TB
    subgraph PUBLIC["🌐 Frontend Público (React 19 + Vite + Tailwind v4)"]
        HOME["Portada (/)\nHeroRotor, ActionTriad, ImpactSelector,\nWaveStats, FeatureCampaign, CorporateRSE, NewsPreview"]
        FEED["Archivo de Noticias (/noticias/)"]
        POST["Vista Editorial de Nota (/noticias/:slug)"]
    end

    subgraph ADMIN["🔐 Consola Privada de Portada (noindex)"]
        LOGIN["Login Hardened + 2FA Obligatorio\n(/admin-portada/login)"]
        EDITOR["Editor Split-Screen + Guardrails de Marca\n+ Previsualización 1:1 Desktop/Móvil"]
        REVIEW["Bandeja Maker-Checker (2 Roles)\nComparativo En Vivo vs. Borrador + Rollback"]
    end

    subgraph BACKENDS["🛡️ Backends Aislados en el Servidor"]
        WP["WordPress Headless (/wp/)\nWP REST API: /wp/wp-json/wp/v2/*\n(Aislado: SIN acceso a la Portada)"]
        CMSAPI["Micro-API PHP 8+ (/api/cms/)\nPDO Prepared Statements + Argon2id + TOTP 2FA\nCookies HttpOnly/SameSite=Strict + CSRF + Rate Limit"]
        DB[("MySQL Dedicado CMS\ncms_users, cms_sessions,\ncms_home_revisions, cms_audit_logs")]
    end

    HOME -->|"GET /api/cms/home-published\n(fallback local siteData.ts)"| CMSAPI
    HOME -->|"GET /wp/wp-json/wp/v2/posts?per_page=3&_embed"| WP
    FEED -->|"GET /wp/wp-json/wp/v2/posts & /categories"| WP
    POST -->|"GET /wp/wp-json/wp/v2/posts?slug=..."| WP

    LOGIN --> CMSAPI
    EDITOR -->|"POST /api/cms/revisions/draft\nPOST /api/cms/media/upload"| CMSAPI
    REVIEW -->|"POST /api/cms/revisions/{id}/approve-publish (+2FA)\nPOST /api/cms/revisions/{id}/rollback (+2FA)"| CMSAPI
    CMSAPI --> DB
```

**Ventaja clave de seguridad**: Aunque algún día existiera una vulnerabilidad en un plugin de WordPress dentro de `/wp/`, **el atacante jamás tendría acceso ni credenciales ni permisos de escritura sobre la portada del sitio**, ya que la portada depende exclusivamente de `/api/cms/` y su propia base de datos con 2FA obligatorio y aprobación de 2 roles.

---

## 2. Módulo A: Noticias Conectadas a WordPress en `/wp/` (`TKT-052` – `TKT-055`)

### 2.1. Convivencia en Hosting (`.htaccess` Raíz)
Para que el enrutador SPA de React (`BrowserRouter`) no intercepte el panel ni la API de WordPress ni la Micro-API del CMS, el `.htaccess` en `public_html/` debe excluir explícitamente `/wp/` y `/api/`:

```apache
<IfModule mod_rewrite.c>
  RewriteEngine On
  RewriteBase /

  # 1. Excluir subcarpeta de WordPress (/wp/) y Micro-API del CMS (/api/)
  RewriteCond %{REQUEST_URI} ^/wp(/|$) [NC,OR]
  RewriteCond %{REQUEST_URI} ^/api(/|$) [NC]
  RewriteRule ^ - [L]

  # 2. Servir archivos y directorios físicos existentes
  RewriteCond %{REQUEST_FILENAME} -f [OR]
  RewriteCond %{REQUEST_FILENAME} -d
  RewriteRule ^ - [L]

  # 3. Fallback SPA hacia React
  RewriteRule ^ index.html [L]
</IfModule>
```

### 2.2. Servicio Centralizado `frontend/src/services/wpNewsService.ts`
- **Variable de entorno**: `VITE_WP_API_URL=/wp/wp-json/wp/v2` (configurable por ambiente en `.env.example`).
- **Endpoints consumidos**:
  1. `GET {VITE_WP_API_URL}/posts?_embed=1&per_page={n}&page={p}&categories={catId}&search={q}`
  2. `GET {VITE_WP_API_URL}/posts?slug={slug}&_embed=1`
  3. `GET {VITE_WP_API_URL}/categories?hide_empty=true&per_page=50`
- **Normalización Tipada (`NewsArticle`)**:
  - Extrae imagen destacada (`_embedded['wp:featuredmedia'][0].source_url`), autor (`_embedded.author[0].name`), categoría principal (`_embedded['wp:term'][0][0]`), fecha formateada en español de México (`es-MX`), tiempo estimado de lectura (`Math.max(1, Math.ceil(words / 220))`) y HTML del cuerpo.
- **Sanitización Estricta XSS**: Todo HTML proveniente de WordPress (`title.rendered`, `excerpt.rendered`, `content.rendered`) pasa obligatoriamente por **`DOMPurify.sanitize()`** antes de renderizarse, bloqueando `<script>`, `onerror`, `javascript:` y estilos inline destructivos.
- **Modo Fallback Automático (Demo Inmediata)**: Si `/wp/wp-json/wp/v2` devuelve `404`/`500` o aún no está instalado WordPress en el servidor, el servicio retorna automáticamente un catálogo enriquecido de notas completas tipadas (`MOCK_WP_ARTICLES`) con el mismo contrato `NewsArticle`, permitiendo al cliente navegar y validar **hoy mismo** tanto el feed `/noticias/` como la vista de lectura completa `/noticias/:slug`.

### 2.3. Anatomía UX/UI de la Vista Editorial de Nota (`/noticias/:slug`)
Manteniendo intactos `<Header />`, `<Footer />` y `<GivecloudModal />`:
1. **Cabecera Editorial (Fondo Navy `#21296B` o Blanco limpio con barra superior `#0044B5`)**:
   - Breadcrumb accesible: `Inicio / Noticias / {Categoría}`.
   - Badge de categoría con contraste WCAG AA/AAA verificado (`getContrastTextColor`).
   - Titular `H1` en **`Antonio Bold ALL-CAPS`** (`font-display uppercase`).
   - Metadatos: Fecha de publicación, Autor institucional (`Comunicación United Way Chihuahua`) y Tiempo estimado de lectura (`4 min de lectura`).
2. **Hero Fotográfico de Nota**:
   - Relación `aspect-[16/9]` con `object-cover object-[center_25%]` y pie de foto opcional (`figcaption` en `Palanquin`).
3. **Cuerpo de Lectura Editorial (`.uwch-article-prose`)**:
   - Ancho óptimo de lectura (`max-w-[740px]`, 65–75 caracteres por línea).
   - Tipografía **`Palanquin`** `18px`, `leading-[1.8]`, color `#221E1F` / `#646567`.
   - Mapeo estilizado de bloques Gutenberg de WordPress:
     - `h2` → `Antonio Bold ALL-CAPS` en `#21296B`.
     - `h3` → `Nunito Sans ExtraBold` en `#0044B5`.
     - `blockquote` → Borde izquierdo `4px solid #0044B5`, fondo `#EDE8DA` (Superficie Crema oficial), texto `#221E1F`.
     - `img` / `figure` → Bordes `rounded-2xl`, sombra sutil y `max-w-full h-auto`.
     - `a` → `#0044B5` subrayado con hover `#21296B`.
4. **Sidebar Sticky / Bloque de Conversión y Compartir**:
   - Botones para compartir (WhatsApp, LinkedIn, Facebook, X, Copiar enlace con toast en `#C6F7DA` / `#156B4C`).
   - Tarjeta de conversión institucional: botón **`DONAR AHORA`** (`#FD372C`, texto `#FFFFFF`) y **`ÚNETE COMO VOLUNTARIO`** (`#FFBA00`, texto `#221E1F`).
5. **Sección Inferior: 3 Notas Relacionadas** de la misma categoría + enlace de regreso a `/noticias/`.

### 2.4. Hardening de WordPress en `/wp/`
- Deshabilitar XML-RPC (`xmlrpc.php`), edición de archivos en dashboard (`DISALLOW_FILE_EDIT = true`), listado de directorios y enumeración de usuarios REST (`/wp/wp-json/wp/v2/users` bloqueado para anónimos).
- Agregar `<meta name="robots" content="noindex, nofollow">` y redirección del tema frontend de WordPress hacia `/noticias/` para que nadie navegue por accidente al tema genérico de WordPress.

---

## 3. Módulo B: CMS Blindado de Portada con Previsualización (`TKT-056` – `TKT-061`)

### 3.1. Controles de Seguridad (Defensa en Profundidad)

| Capa de Seguridad | Implementación Obligatoria |
| :--- | :--- |
| **1. Aislamiento Total** | Micro-API PHP 8.2+ dedicada en `/api/cms/` con base de datos MySQL propia e independiente de WordPress (`/wp/`). |
| **2. Autenticación + 2FA Obligatorio** | Contraseñas hasheadas con **`PASSWORD_ARGON2ID`** (o `PASSWORD_BCRYPT` cost 12). Segundo factor **2FA obligatorio** en cada inicio de sesión (TOTP compatible con Google Authenticator / Microsoft Authenticator, con respaldo OTP por correo corporativo). |
| **3. Sesiones Blindadas** | Token aleatorio criptográfico (`random_bytes(32)`) almacenado como hash SHA-256 en `cms_sessions`, entregado solo en cookie **`HttpOnly; Secure; SameSite=Strict`** (jamás en `localStorage`). Expiración por inactividad de 30 min. |
| **4. Protección CSRF** | Header obligatorio `X-CSRF-Token` validado con `hash_equals()` en toda petición `POST`/`PUT`/`PATCH`/`DELETE`. |
| **5. Rate Limiting y Anti-Brute-Force** | Máximo **5 intentos fallidos** en 15 minutos por IP o cuenta → bloqueo temporal exponencial (`locked_until`) + correo automático de alerta de seguridad a Dirección/TI. |
| **6. Control de 2 Roles (Maker-Checker)** | **`editor`**: crea, edita borradores, sube imágenes, previsualiza y envía a revisión (`pending_review`). **`admin`**: revisa el comparativo visual, **re-confirma su código 2FA** y publica (`published`) o revierte (`rollback`). |
| **7. Integridad de Datos y Cero XSS** | La API valida el `payload_json` contra un **esquema estricto de campos permitidos** (strings planos con límites de longitud, URLs validadas solo `https://` o rutas internas `/...`, colores restringidos a la paleta Pantone UWCH). **Rechaza HTML crudo y scripts.** |
| **8. Subida Segura de Imágenes** | Validación real de *magic bytes* (`finfo_file`), rechazo de `.svg`/`.php`/`.phtml`, re-codificación server-side a **WebP** (eliminando metadatos EXIF y cualquier payload embebido) y `.htaccess` en `/uploads/cms/` con `php_flag engine off` y `RemoveHandler .php`. |
| **9. Transacciones ACID + Rollback** | Toda publicación o rollback corre dentro de `BEGIN ... COMMIT` (con `ROLLBACK` automático ante excepciones), archiva la versión previa de forma inmutable y escribe en `cms_audit_logs` (*append-only*). |
| **10. Alertas Automáticas** | Cada publicación, rechazo o rollback dispara notificación SMTP a los correos configurados de Dirección y Comunicación con resumen de cambios, autor, aprobador y hora exacta. |

### 3.2. Flujo de Estados Maker-Checker (2 Roles)

```mermaid
stateDiagram-v2
    [*] --> draft: Editor crea o edita borrador
    draft --> draft: Guardar cambios + Previsualización 1:1
    draft --> pending_review: Editor envía a aprobación
    pending_review --> rejected: Admin rechaza con comentarios
    rejected --> draft: Editor ajusta borrador
    pending_review --> published: Admin aprueba + Re-confirma 2FA (Transacción ACID)
    published --> archived: Al publicarse nueva versión o Rollback
    archived --> published: Admin ejecuta Rollback + 2FA (Clona snapshot)
```

### 3.3. Contrato de Endpoints de `/api/cms/`

| Método | Ruta | Rol | CSRF / 2FA | Descripción |
| :---: | :--- | :---: | :---: | :--- |
| `GET` | `/api/cms/home-published` | Público | No | Devuelve JSON publicado de portada (`ETag` + `Cache-Control: public, max-age=60`). |
| `POST` | `/api/cms/auth/login` | Público | Rate Limit | Valida email + contraseña Argon2id; devuelve `challengeToken` para paso 2FA. |
| `POST` | `/api/cms/auth/verify-2fa` | Challenge | 2FA | Valida código 6 dígitos TOTP/OTP; setea cookie `HttpOnly` + devuelve `csrfToken`. |
| `GET` | `/api/cms/auth/me` | Autenticado | Cookie | Retorna usuario activo, rol y `csrfToken` vigente. |
| `POST` | `/api/cms/auth/logout` | Autenticado | CSRF | Revoca sesión en MySQL y expira cookie. |
| `GET` | `/api/cms/revisions` | `editor`/`admin` | Cookie | Lista borradores, pendientes de aprobación e historial publicado/archivado. |
| `GET` | `/api/cms/revisions/{id}` | `editor`/`admin` | Cookie | Obtiene detalle completo del `payload_json` de una revisión. |
| `POST` | `/api/cms/revisions/draft` | `editor`/`admin` | CSRF | Crea o actualiza borrador validando esquema estricto y guardrails de marca. |
| `POST` | `/api/cms/revisions/{id}/submit` | `editor`/`admin` | CSRF | Cambia a `pending_review` y notifica por correo a los aprobadores `admin`. |
| `POST` | `/api/cms/revisions/{id}/approve-publish` | **`admin`** | **CSRF + 2FA** | Publica en transacción ACID, archiva anterior, registra auditoría y notifica. |
| `POST` | `/api/cms/revisions/{id}/reject` | **`admin`** | CSRF | Devuelve a `rejected` con `review_notes` obligatorias. |
| `POST` | `/api/cms/revisions/{id}/rollback` | **`admin`** | **CSRF + 2FA** | Clona y republica una revisión histórica en 1 clic (ACID + auditoría + alerta). |
| `POST` | `/api/cms/media/upload` | `editor`/`admin` | CSRF | Sube imagen, valida *magic bytes*, convierte a WebP y devuelve URL segura. |
| `GET` | `/api/cms/audit-logs` | **`admin`** | Cookie | Consulta bitácora inmutable de acciones, IPs y diffs. |

### 3.4. Bloques Editables de la Portada en el Editor Visual (`/admin-portada`)
El editor se estructura en un layout **Split-Screen** (Panel Izquierdo de edición con *guardrails* de marca / Panel Derecho con **Previsualización Real 1:1** usando los mismos componentes React del sitio público + selector `Desktop 1440px` / `Tablet 768px` / `Móvil 390px` + botón **"Abrir Previsualización Pantalla Completa"**):
1. **Hero Rotor Dinámico** (hasta 4 slides activos, reordenables):
   - Eyebrow, Título (`Antonio ALL-CAPS`, máx. 70 caracteres), Subtítulo (máx. 180 caracteres), Texto y destino del CTA, Color de acento (selector restringido a la paleta Pantone oficial con cálculo automático de contraste WCAG), Imagen + **Control interactivo de Encuadre Facial (`object-position`: `center 20%` / `center 25%` / `center 50%`)**.
2. **Tríada de Acción (`ActionTriad`)**: Textos y enlaces de las 3 tarjetas (Donar / Voluntariado / Empresas).
3. **Selector de Pilares (`ImpactSelector`)**: Descripciones cortas, cifras destacadas y fotos de los 4 pilares.
4. **Cifras de Impacto (`WaveStats`)**: Los 4 KPIs anuales (cifra + etiqueta + subtítulo) y periodo fiscal.
5. **Campaña Destacada (`FeatureCampaign`) y Bloque Corporativo (`CorporateRSE`)**: Textos clave, campaña activa y listado de aliados.

> [!IMPORTANT]
> **Resiliencia Total en Producción**: La portada pública (`/`) consume `GET /api/cms/home-published` a través de `frontend/src/services/cmsApi.ts`. Si el API llegara a estar temporalmente inaccesible, la portada renderiza instantáneamente el snapshot tipado por defecto (`siteData.ts`) sin mostrar pantalla en blanco ni errores al visitante.

---

## 4. Desglose de los 10 Tickets Atómicos Generados (`TKT-052` – `TKT-061`)

| Folio | Bloque | Tipo | Alcance Atómico |
| :---: | :--- | :---: | :--- |
| **[`TKT-052`](../tickets/TKT-052.md)** | Noticias WP (`/wp/`) | `INFRA/API` | Exclusión `.htaccess` para `/wp/` y `/api/` + servicio `wpNewsService.ts` (WP REST API + DOMPurify + fallback demo). |
| **[`TKT-053`](../tickets/TKT-053.md)** | Noticias WP (`/wp/`) | `FEAT/UI` | Vista de archivo y feed `/noticias/` (buscador, filtros por categoría WP, paginación) y conexión real de `NewsPreview` en Portada. |
| **[`TKT-054`](../tickets/TKT-054.md)** | Noticias WP (`/wp/`) | `FEAT/UI` | Vista editorial de lectura de nota `/noticias/:slug` (estilo Gutenberg UWCH, protección facial, compartir, CTA y relacionadas). |
| **[`TKT-055`](../tickets/TKT-055.md)** | Noticias WP (`/wp/`) | `SEO/SEC` | Metadatos dinámicos por nota (Open Graph / título) y guía + configuración de hardening para WordPress en `/wp/`. |
| **[`TKT-056`](../tickets/TKT-056.md)** | CMS Portada | `DB/BACKEND` | Esquema MySQL [`deploy_cms_portada.sql`](./deploy_cms_portada.sql) y capa de autenticación hardened en `/api/cms/` (Argon2id, 2FA TOTP/OTP, HttpOnly, CSRF, Rate Limit). |
| **[`TKT-057`](../tickets/TKT-057.md)** | CMS Portada | `BACKEND/SEC` | Endpoints Maker-Checker (`/api/cms/revisions/*`), validación JSON Schema, transacciones ACID, Rollback 1 clic, `audit_logs` y alertas SMTP. |
| **[`TKT-058`](../tickets/TKT-058.md)** | CMS Portada | `BACKEND/SEC` | Endpoint de subida segura `/api/cms/media/upload` (magic bytes, conversión WebP, bloqueo PHP en `/uploads/cms/`). |
| **[`TKT-059`](../tickets/TKT-059.md)** | CMS Portada | `FEAT/FRONTEND` | Cliente `cmsApi.ts` e hidratación dinámica de la Portada (`/`) desde `GET /api/cms/home-published` con fallback resiliente a `siteData.ts`. |
| **[`TKT-060`](../tickets/TKT-060.md)** | CMS Portada | `FEAT/UI` | Consola `/admin-portada` (noindex): Login 2FA + Editor Visual Split-Screen con guardrails de marca, selector facial y Previsualización 1:1 (Desktop/Móvil + Fullscreen). |
| **[`TKT-061`](../tickets/TKT-061.md)** | CMS Portada | `FEAT/UI` | Flujo de aprobación de 2 roles (Bandeja Pendientes con comparativo En Vivo vs. Borrador, confirmación 2FA al publicar, Historial/Rollback y Visor de Auditoría). |
