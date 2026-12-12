# Roadmap

## Etapa 1 — App de Mac + Google Drive ✅ (v0.1)

- Captura de zona o ventana con ⌘⇧8, subida automática a la carpeta `Screen Hoster` de Drive.
- Link público de imagen directa (`lh3.googleusercontent.com/d/<id>`) copiado al portapapeles.
- Errores visibles (notificación + ícono) y reintento.

## Etapa 2 — Links propios con Cloudflare Workers y dominio propio

**Por qué:** el link `lh3.googleusercontent.com` es largo, no es una función oficial de Google
(podría dejar de andar) y la vista previa en WhatsApp depende de lo que devuelva Google.

**Qué hacer:**

- Comprar un dominio corto (por ejemplo `shst.io`) y apuntarlo a Cloudflare.
- Un Cloudflare Worker que sirva `https://dominio/<slug>`:
  - Página HTML mínima que muestra solo la imagen, con etiquetas Open Graph
    (`og:image`, `og:title`) para que WhatsApp, iMessage y Slack muestren la vista previa.
  - `https://dominio/<slug>.png` devuelve la imagen directa, con caché en el borde de Cloudflare.
  - La imagen se busca en Drive (por ID) y se guarda en caché; o se copia a Cloudflare R2 para no
    depender de Drive al servirla.
- Tabla `slug → fileID` en Cloudflare KV o D1. Slugs cortos y difíciles de adivinar (por ejemplo 8 caracteres base62).
- La app de Mac, después de subir a Drive, registra el slug en el Worker (endpoint con token)
  y copia el link corto en lugar del de `lh3`.
- Poder borrar o desactivar un link desde el menú de la app.

## Etapa 3 — Versión paga

Ideas para convertirlo en producto:

- **Gratis:** links con el dominio de Screen Hoster, límite mensual de capturas y vencimiento a los 30 días.
- **Pago (suscripción):**
  - Dominio propio del usuario (`capturas.miempresa.com`).
  - Links sin vencimiento, protegidos con contraseña o que vencen cuando quieras.
  - Estadísticas de vistas por link.
  - Grabación de pantalla en video o GIF, anotaciones (flechas, texto, difuminado).
  - Historial con búsqueda y app para Windows.
- **Lo que hace falta:**
  - Verificación de la app OAuth en Google (para que no aparezca la pantalla de “app no verificada”).
  - Firma con Apple Developer ID y notarización (distribuir el `.dmg`), y actualizaciones automáticas (Sparkle).
  - Cuentas de usuario y cobro (Stripe o Lemon Squeezy).
  - Términos de uso, política de privacidad y moderación de contenido (las imágenes son públicas).
