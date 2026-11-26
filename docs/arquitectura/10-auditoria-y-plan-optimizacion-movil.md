# 📱 Auditoría Visual y Plan de Optimización Móvil Urgente (`360px` – `430px`)

> **Proyecto / Nodo Resolve**: `United Way Chihuahua Web (DEV-UWCHIHUAHUA)` (`https://dev-uwchihuahua.dataholics.com.mx`)  
> **Viewport Auditado en Vivo**: `390×844` (iPhone 14/15 — ancho útil `375.2px`)  
> **Prioridad**: 🔴 **CRÍTICA / URGENTE**  
> **Tickets de Remediación**: `TKT-062`, `TKT-063`, `TKT-064` y `TKT-065`

---

## 1. Hallazgos Reales Comprobados en el Sitio en Vivo (`390×844`)

| # | Severidad | Componente / Ruta | Fallo Comprobado en Móvil | Causa Raíz en el Código en Vivo | Ticket |
| :---: | :---: | :--- | :--- | :--- | :---: |
| **1** | 🔴 **CRÍTICA** | `Header.tsx` (Todas las vistas) | El botón hamburguesa (`Abrir menú` / `X`) queda **partido por la mitad fuera de la pantalla** (`x = 361..401px` en viewport de `390px`) y no abre al tocar su centro. | En una sola fila se colocan: logo `min-w-[190px]` + `ÚNETE` (`67px`) + `DONAR` (`72px`) + botón menú (`40px`) + gaps = **`401px`**. | [`TKT-062`](../tickets/TKT-062.md) |
| **2** | 🔴 **CRÍTICA** | `Header.tsx` + `InternalHero` + `HeroRotor` | El `<header>` fijo mide **`136.8px`** en móvil (el TopBar hace *wrap* a 2 filas), **tapa por completo el Breadcrumb** y corta a la mitad el badge superior en `/nuestro-impacto/`, `/donacion/` y rutas internas. | `<main>` tiene `pt-0`, `HeroRotor` tiene `pt-[88px]` e `InternalHero` `pt-[100px]`, todos menores a los `136.8px` del header fijo. | [`TKT-062`](../tickets/TKT-062.md) |
| **3** | 🔴 **CRÍTICA** | `/donacion/` (`DonacionPage`) | El botón activo **"DONACIÓN MENSUAL RECURRENTE"** y el botón principal **"Continuar a Pasarela Segura Givecloud ($500 MXN)"** son **rectángulos blancos invisibles** (texto blanco sobre fondo blanco). | El código usa clases inexistentes `bg-pillar-red` y `shadow-pillar-red/20` en lugar del token real `bg-brand-red` (`#FD372C`). | [`TKT-063`](../tickets/TKT-063.md) |
| **4** | 🔴 **ALTA** | `/donacion/` (`InternalHero`) | Imagen de fondo del hero rota (`net::ERR_BLOCKED_BY_ORB`). | URL externa `images.unsplash.com/photo-1532629345422-7515f3d16bb7` bloqueada por ORB. | [`TKT-063`](../tickets/TKT-063.md) |
| **5** | 🟠 **ALTA** | `CorporateRSE.tsx` (Portada) | El botón **`AGENDAR REUNIÓN CON UNITED WAY →`** mide `360.2px` dentro de una tarjeta de `343px` y **se sale físicamente por izquierda y derecha de la tarjeta blanca**. | Clases `whitespace-nowrap` + `tracking-[2px]` + `px-6` impiden el salto de línea en móvil. | [`TKT-064`](../tickets/TKT-064.md) |
| **6** | 🟠 **ALTA** | `CorporateRSE.tsx` (Co-Branding) | 1) Se filtró copy técnico interno al sitio público (`"CO-BRANDING NORMADO (SECCIÓN 11 • LÁMINA 1) / Paridad de altura exacta..."`). 2) En la tarjeta de **`SAFRAN AEROSYSTEMS`**, el texto pega contra el borde derecho sin margen. | El lockup 35 años + línea divisoria + texto horizontal compiten en `340px` sin `min-w-0` ni escala móvil. | [`TKT-064`](../tickets/TKT-064.md) |
| **7** | 🟠 **ALTA** | `HeroRotor.tsx`, `ImpactSelector.tsx`, `FeatureCampaign.tsx` | 1) Hero tapa su foto de fondo y trunca los 4 tabs inferiores (`EVENTO INSIGNIA CON C...`). 2) El círculo de `ImpactSelector` corta la descripción (`"...desde la primera..."`) y su SVG mide `w-[420px]`. 3) La foto de `FeatureCampaign` corta cabezas dejando solo torsos y piernas. | Diseño pensado solo para desktop (`w-[420px]`, `w-[260px]` con `line-clamp-3`, sin split foto-arriba/texto-abajo en móvil). | [`TKT-064`](../tickets/TKT-064.md) |
| **8** | 🟡 **MEDIA** | Menú Móvil + Vistas Internas (`360px`–`430px`) | El drawer móvil rebasa `844px` sin scroll interno cómodo dejando `Contacto` y `DONAR AHORA` ocultos; paddings excesivos (`py-20`, `p-8`) y touch targets menores a `44px`. | Falta `max-h-[calc(100dvh-68px)] overflow-y-auto` en el drawer y escala responsive de espaciados y botones. | [`TKT-062`](../tickets/TKT-062.md) / [`TKT-065`](../tickets/TKT-065.md) |

---

## 2. Estándar Móvil Obligatorio (Criterios de Cierre QA)

Todo ticket móvil debe verificarse en **3 anchos reales**: `360×800` (Android estándar), `390×844` (iPhone 14/15) y `430×932` (iPhone Plus/Pro Max):
1. **Cero desbordamiento horizontal**: `document.documentElement.scrollWidth <= window.innerWidth` en el 100% de las rutas y sin elementos hijos con `rect.right > window.innerWidth`.
2. **Header móvil limpio y compacto (`≤ 72px`)**: Logo proporcional + 1 CTA compacto (`DONAR`) + botón hamburguesa `44×44px` completamente dentro del viewport con margen derecho ≥ `12px`.
3. **Cero traslape de Header**: El contenido superior (Breadcrumb, Eyebrow y `H1`) inicia con al menos `20px` libres debajo del `<header>` fijo.
4. **Cero botones invisibles o sin contraste**: Cumplimiento estricto WCAG 2.1 AA/AAA (`#FD372C` con `#FFFFFF`; `#FFBA00` con `#221E1F`; `#0044B5`/`#21296B` con `#FFFFFF`).
5. **Touch Targets ≥ `44×44px`** en todos los botones, enlaces de menú, tabs y controles interactivos.
6. **Cero copy técnico interno** expuesto al usuario final.
