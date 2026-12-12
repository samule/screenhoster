# Screen Hoster

App de barra de menú para Mac: apretás **⌘⇧8**, elegís una zona o una ventana, y la captura
se sube sola a la carpeta **Screen Hoster** de tu Google Drive. El link para compartir
(WhatsApp, Slack, lo que sea) queda **copiado en el portapapeles**. El link abre solo la imagen,
sin la interfaz de Drive.

## Cómo funciona

1. **⌘⇧8** (o el menú → *Capturar y subir*) abre la captura de macOS, como ⌘⇧4:
   arrastrá para elegir una zona, o apretá **espacio** para elegir una ventana. **Esc** cancela.
2. La app sube el PNG a `Mi unidad/Screen Hoster` (la crea la primera vez).
3. Le pone al archivo el permiso “cualquier persona con el link puede ver”.
4. Copia el link `https://lh3.googleusercontent.com/d/<id>` y muestra una notificación.
   Si tocás la notificación, se abre el link.

Si la subida falla, el ícono muestra ⚠️, aparece una notificación con el error y la captura
queda guardada en la Mac para que la reintentes desde el menú (*Reintentar la subida que falló*).

El menú también tiene: copiar el último link, las últimas 10 capturas (clic = copiar link),
abrir la carpeta en Drive, iniciar o cerrar sesión, y abrir la app al iniciar sesión en la Mac.

### Permisos

La app pide solo el permiso **`drive.file`** de Google: puede ver y modificar **únicamente los
archivos y carpetas que ella misma crea**. No puede leer el resto de tu Drive.
El token queda guardado en el Llavero de macOS.

## Instalación (una sola vez)

### 1. Crear las credenciales en Google Cloud (unos 5 minutos)

Google exige que cada app que usa Drive tenga su propio “cliente OAuth”. Es gratis.

1. Entrá a <https://console.cloud.google.com/> y creá un proyecto nuevo (por ejemplo, `Screen Hoster`).
2. **APIs y servicios → Biblioteca** → buscá **Google Drive API** → **Habilitar**.
3. **Google Auth Platform** (o *Pantalla de consentimiento de OAuth*):
   - Tipo de usuario: **Externo**. Nombre de la app: `Screen Hoster`. Poné tu email como soporte y contacto.
   - En **Acceso a datos** agregá el permiso `.../auth/drive.file`.
   - En **Público** apretá **Publicar app** (pasa a *En producción*). Como `drive.file` no es un
     permiso sensible, Google no pide verificación.
     > Si la dejás en modo *Prueba*, la sesión vence cada 7 días y tenés que volver a iniciar sesión.
4. **Clientes → Crear cliente** → tipo **App de escritorio** → nombre `Screen Hoster Mac`.
5. Copiá el **Client ID** y el **Client secret**.

### 2. Compilar e instalar la app

Hacen falta las herramientas de línea de comandos de Xcode (no hace falta Xcode completo):

```bash
xcode-select --install
```

Después, desde la carpeta del repo:

```bash
./scripts/build-app.sh
```

```bash
cp -R build/ScreenHoster.app /Applications/
```

```bash
open /Applications/ScreenHoster.app
```

### 3. Primer uso

1. La app te pide el Client ID y el Client secret: pegalos y apretá **Guardar**.
2. Se abre el navegador para autorizar a Screen Hoster en tu cuenta de Google. Como la app
   no está verificada, Google puede mostrar “Google no verificó esta app”: tocá
   **Avanzado → Ir a Screen Hoster**. (Es tu propia app, con tu propio proyecto.)
3. La primera vez que captures, macOS pide el permiso de **Grabación de pantalla**. Activalo en
   *Configuración del Sistema → Privacidad y seguridad → Grabación de pantalla* y volvé a abrir la app.
4. Si querés, activá *Abrir al iniciar sesión en la Mac* desde el menú.

> Cada vez que recompiles la app, macOS puede preguntarte si Screen Hoster puede usar sus datos
> del Llavero (porque la firma cambia). Tocá **Permitir siempre**.

## Estructura del código

| Archivo | Qué hace |
|---|---|
| `Sources/ScreenHoster/AppDelegate.swift` | Menú, atajo de teclado y el flujo capturar → subir → link |
| `Sources/ScreenHoster/Screenshot.swift` | Llama a `screencapture -i` de macOS |
| `Sources/ScreenHoster/GoogleAuth.swift` | OAuth de Google (PKCE + redirección a 127.0.0.1) |
| `Sources/ScreenHoster/LoopbackServer.swift` | Servidor local que recibe la respuesta de Google |
| `Sources/ScreenHoster/DriveClient.swift` | Carpeta, subida y permiso público en Drive API v3 |
| `Sources/ScreenHoster/HotKey.swift` | Atajo global ⌘⇧8 (Carbon, sin permiso de Accesibilidad) |
| `Sources/ScreenHoster/Notifier.swift` | Notificaciones |
| `scripts/build-app.sh` | Compila y arma `ScreenHoster.app` |

Lo que viene después está en [ROADMAP.md](ROADMAP.md).
