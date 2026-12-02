# 🛠️ Runbook de Infraestructura para Resolve: Creación, Instalación y Configuración de WordPress en `/wp/`

> **Proyecto / Nodo Resolve**: `United Way Chihuahua Web (DEV-UWCHIHUAHUA)` (`https://dev-uwchihuahua.dataholics.com.mx`)  
> **Responsable de Ejecución**: Agente / Equipo de Infraestructura y Backend en **Dataholics Resolve**  
> **Ticket Principal**: [`TKT-066`](../tickets/TKT-066.md) (prerrequisito de infraestructura conectado con [`TKT-052`](../tickets/TKT-052.md) – [`TKT-055`](../tickets/TKT-055.md))  
> **Fecha**: 27 de Noviembre de 2026

---

## 1. Instrucción Explícita para Resolve

> [!IMPORTANT]
> **WordPress NO existe todavía en el servidor.**  
> **Resolve debe encargarse de principio a fin** de:
> 1. Crear físicamente la subcarpeta `public_html/wp/` en el hosting de `dev-uwchihuahua.dataholics.com.mx`.
> 2. Crear una base de datos MySQL y usuario exclusivos para esta instancia de WordPress (aislados de la base de datos del CMS de Portada).
> 3. Descargar, instalar y configurar WordPress (`es_MX`) dentro de `/wp/`.
> 4. Configurar ambos archivos `.htaccess` (`/` raíz de React y `/wp/` de WordPress) para que convivan sin conflictos de rutas.
> 5. Dejar operativa la **WP REST API** (`/wp/wp-json/wp/v2/posts?_embed=1`), aplicar hardening de seguridad + `noindex` de pruebas y sembrar categorías y notas iniciales. *(Nota: Cualquier constructor visual opcional como Elementor se instalará manualmente después desde `/wp/wp-admin/`, por lo que NO forma parte de este ticket).*

---

## 2. Arquitectura de Directorios en el Servidor (`dev-uwchihuahua.dataholics.com.mx`)

```text
public_html/                                 <-- Raíz del subdominio (SPA React compilada)
├── index.html                               <-- Entrypoint de React Router
├── assets/                                  <-- Bundles JS/CSS e imágenes estáticas de React
├── .htaccess                                <-- Excluye /wp/ y /api/ antes del fallback SPA
├── api/
│   └── cms/                                 <-- Micro-API PHP aislada para el CMS de Portada (TKT-056..058)
├── uploads/
│   └── cms/                                 <-- Imágenes WebP del CMS de Portada (sin ejecución PHP)
└── wp/                                      <-- INSTANCIA COMPLETA DE WORDPRESS (Creada en TKT-066)
    ├── .htaccess                            <-- RewriteBase /wp/ + bloqueo xmlrpc.php y wp-config.php
    ├── wp-config.php                        <-- Credenciales BD dedicada + DISALLOW_FILE_EDIT + salts
    ├── wp-admin/                            <-- Panel editorial: https://dev-uwchihuahua.dataholics.com.mx/wp/wp-admin/
    ├── wp-includes/
    └── wp-content/
        ├── mu-plugins/
        │   └── uwch-headless-security.php   <-- Hardening REST API + soporte imagen destacada
        ├── plugins/                         <-- Limpio (sin plugins pesados preinstalados)
        ├── themes/                          <-- Tema estándar ligero de WP con post-thumbnails
        └── uploads/                         <-- Medios subidos en las notas de WordPress
```

---

## 3. Paso a Paso Obligatorio de Instalación para Resolve

### Paso 1: Provisión de Base de Datos MySQL Exclusiva
1. Crear una nueva base de datos MySQL/MariaDB con cotejamiento `utf8mb4_unicode_ci` (ej. `uwch_wp_dev`) y un usuario MySQL exclusivo con permisos únicamente sobre dicha base de datos.
2. **Prohibido reutilizar** la base de datos del CMS de Portada (`deploy_cms_portada.sql`) para mantener el aislamiento de seguridad entre WordPress y la portada institucional.
3. Definir prefijo de tablas no estándar: **`uwchwp_`** (nunca dejar `wp_`).

### Paso 2: Creación de `public_html/wp/` e Instalación de WordPress (`es_MX`)
Ejecutar vía **WP-CLI** (recomendado) o paquete oficial `es_MX`:
```bash
mkdir -p public_html/wp
cd public_html/wp

wp core download --locale=es_MX
wp config create \
  --dbname="<DB_NAME>" \
  --dbuser="<DB_USER>" \
  --dbpass="<DB_PASS>" \
  --dbhost="localhost" \
  --dbprefix="uwchwp_" \
  --charset="utf8mb4"

# Constantes de seguridad e identidad de URL en wp-config.php
wp config set WP_HOME "https://dev-uwchihuahua.dataholics.com.mx/wp" --type=constant
wp config set WP_SITEURL "https://dev-uwchihuahua.dataholics.com.mx/wp" --type=constant
wp config set DISALLOW_FILE_EDIT true --raw --type=constant
wp config set FS_METHOD "direct" --type=constant

# Instalar núcleo (sin indexar en buscadores durante fase de pruebas)
wp core install \
  --url="https://dev-uwchihuahua.dataholics.com.mx/wp" \
  --title="United Way Chihuahua — Noticias y Contenidos" \
  --admin_user="uwch_sysadmin" \
  --admin_password="<GENERAR_PASSWORD_24_CHARS_ALEATORIO>" \
  --admin_email="sistemas@dataholics.com.mx" \
  --skip-email

# Bloquear indexación en motores de búsqueda en el entorno dev
wp option update blog_public 0
wp option update timezone_string "America/Chihuahua"
wp option update date_format "j \\d\\e F \\d\\e Y"
```

### Paso 3: Configuración de `.htaccess` Raíz y `.htaccess` de `/wp/`
1. **En `public_html/.htaccess` (Raíz del sitio React)**:
   Asegurar que las peticiones a `/wp/` y `/api/` **nunca** caigan en `index.html`:
   ```apache
   <IfModule mod_rewrite.c>
     RewriteEngine On
     RewriteBase /

     # No interceptar WordPress (/wp/) ni Micro-API (/api/) ni /uploads/
     RewriteCond %{REQUEST_URI} ^/wp(/|$) [NC,OR]
     RewriteCond %{REQUEST_URI} ^/api(/|$) [NC,OR]
     RewriteCond %{REQUEST_URI} ^/uploads(/|$) [NC]
     RewriteRule ^ - [L]

     # Archivos o carpetas reales
     RewriteCond %{REQUEST_FILENAME} -f [OR]
     RewriteCond %{REQUEST_FILENAME} -d
     RewriteRule ^ - [L]

     # SPA Fallback React Router
     RewriteRule ^ index.html [L]
   </IfModule>
   ```
2. **En `public_html/wp/.htaccess` (Subcarpeta WordPress)**:
   ```apache
   # Bloqueo estricto de XML-RPC y wp-config.php
   <FilesMatch "^(xmlrpc\.php|wp-config\.php)$">
     Require all denied
   </FilesMatch>

   # BEGIN WordPress
   <IfModule mod_rewrite.c>
     RewriteEngine On
     RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]
     RewriteBase /wp/
     RewriteRule ^index\.php$ - [L]
     RewriteCond %{REQUEST_FILENAME} !-f
     RewriteCond %{REQUEST_FILENAME} !-d
     RewriteRule . /wp/index.php [L]
   </IfModule>
   # END WordPress
   ```

### Paso 4: Permalinks, Limpieza Inicial y MU-Plugin de Seguridad
```bash
# Activar enlaces permanentes amigables (indispensable para /wp/wp-json/wp/v2/)
wp rewrite structure '/%postname%/' --hard
wp rewrite flush --hard

# Limpiar plugins y contenido basura por defecto (instalación 100% limpia y ligera)
wp plugin delete hello akismet
wp post delete 1 2 --force
```

Crear `public_html/wp/wp-content/mu-plugins/uwch-headless-security.php`:
```php
<?php
/**
 * Plugin Name: UWCH Headless Feed & Security Rules
 * Description: Habilita thumbnails en REST, bloquea enumeración anónima de usuarios y desactiva XML-RPC.
 */
defined('ABSPATH') || exit;

add_filter('xmlrpc_enabled', '__return_false');

add_action('after_setup_theme', function () {
    add_theme_support('post-thumbnails');
});

// Bloquear enumeración pública de usuarios en /wp-json/wp/v2/users
add_filter('rest_endpoints', function ($endpoints) {
    if (!is_user_logged_in()) {
        unset($endpoints['/wp/v2/users']);
        unset($endpoints['/wp/v2/users/(?P<id>[\d]+)']);
    }
    return $endpoints;
});
```
*(Nota importante de minuta: **NO** redirigir forzosamente las páginas individuales `/wp/{pagina}` hacia React, ya que Comunicación podrá publicar páginas puntuales maquetadas con Elementor bajo `dev-uwchihuahua.dataholics.com.mx/wp/{slug}`).*

### Paso 5: Siembra Inicial de Categorías Oficiales y 3 Entradas Reales
1. Crear las **6 categorías oficiales** en WordPress:
   - `Educación y Juventud` (`educacion-y-juventud`)
   - `Comunidad Saludable` (`comunidad-saludable`)
   - `Resiliencia Comunitaria` (`resiliencia-comunitaria`)
   - `Voluntariado` (`voluntariado`)
   - `Alianzas RSE` (`alianzas-rse`)
   - `Eventos con Causa` (`eventos-con-causa`)
2. Publicar **3 entradas iniciales con imagen destacada (`_thumbnail_id`)** sobre actividades reales de United Way Chihuahua (Torneo de Golf, Colecta Kórima, Robótica / Educación) para que el feed React (`NewsPreview`, `/noticias/` y `/noticias/:slug`) se hidrate en vivo desde `/wp/wp-json/wp/v2/posts?_embed=1` de inmediato.
3. Crear cuenta de rol `Editor` para el equipo de Comunicación (`comunicacion@uwchihuahua.org`) y reportar credenciales de acceso al cerrar el ticket en Resolve (nunca en el repositorio).

---

## 4. Checklist de Verificación Obligatoria Antes de Cerrar `TKT-066`

- [ ] `https://dev-uwchihuahua.dataholics.com.mx/` sigue cargando la SPA de React sin alteración.
- [ ] `https://dev-uwchihuahua.dataholics.com.mx/wp/wp-admin/` carga el login de WordPress con HTTPS y sin errores de redirección infinita.
- [ ] `https://dev-uwchihuahua.dataholics.com.mx/wp/wp-json/wp/v2/posts?_embed=1` responde `HTTP 200` con JSON válido y al menos 3 entradas con `wp:featuredmedia`.
- [ ] `https://dev-uwchihuahua.dataholics.com.mx/wp/wp-json/wp/v2/categories` responde `HTTP 200` con las 6 categorías institucionales.
- [ ] `https://dev-uwchihuahua.dataholics.com.mx/wp/wp-json/wp/v2/users` responde `404` / bloqueado para visitantes no autenticados.
- [ ] `https://dev-uwchihuahua.dataholics.com.mx/wp/xmlrpc.php` responde `403 Forbidden`.
- [ ] `blog_public = 0` verificado (`<meta name='robots' content='noindex, nofollow' />` activo en `/wp/`).
