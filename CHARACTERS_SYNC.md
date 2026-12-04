# Characters sync — f-list.net & wolfery.com (Ronda 24, punto G)

**Fecha:** 2026-12-03 — **Worker 4, ronda 24 (FluffyHoof)**
**Repo:** `~/workspace/e1547-derpibooru-fork`, rama `master`
**Archivo de investigación previo (no modificado):**
`~/workspace/goals/e1547-derpibooru-philomena-adapter/hidden_files/round24-f-list-wolfery-research.md`

Sincronización de campos seguros de perfil (nombre, especie, género,
descripción, avatar) desde sitios de roleplay a la galería local de
personajes (`StudioCharacter`). Solo lectura en remoto, vista previa
antes de sobrescribir, credenciales transitorias que nunca se guardan.
Nada de contenido NSFW explícito: los kinks de f-list no se leen ni se
guardan por construcción, y los tags de rol de Wolfery solo se muestran
en la vista previa, nunca se escriben en el personaje.

---

## 1. Verificación en vivo (hecha antes de escribir el cliente)

Todo verificado con `curl` / handshake WebSocket crudo / probe Dart
desde este entorno, 2026-12-03 ~18:00–18:10 CST.

### 1.1 f-list.net — VERIFICADO, con un giro respecto a la investigación

| Hallazgo | Estado |
|---|---|
| `POST https://www.f-list.net/json/getApiTicket.php` responde JSON (`{"error":"Login Failed. …"}` con credenciales falsas) | **Verificado: el endpoint existe** |
| `getCharacterData.php`, `getCharacterList.php`, `getMappingList.php` (POST y GET, con y sin `.php`, más `getCharacterInfo`, `getAccountCharacters`, `get_character_data`, `character-data`) | **Verificado: todos 404.** Las rutas inferidas de los nombres de función de eribo NO existen. La vía JSON API no se implementa; no inventar endpoints. |
| `GET https://www.f-list.net/c/taiji/` sin login ni cookie | **200, 82 KB: interstitial de aviso 18+** (título `F-list - Warning`, cookie `warning=1`, Max-Age 86400). No es el perfil. |
| `GET https://www.f-list.net/c/taiji/` con cookie `warning=1` | **200, ~200 KB: el perfil completo renderiza sin login.** Nombre, infotags, descripción, avatar y pestaña Images (4). |
| Estructura del perfil (para el parser) | **Verificada:** infotags `<span class="taglabel">Gender</span>: Male` (statbox) y `<span class="taglabel">Gender:</span> Male` (pestaña Info); descripción en `#tabs-1 .FormattedBlock` con `<br />` y entidades HTML (`&#039;`, `&amp;`); avatar `<img src="https://static.f-list.net/images/avatar/taiji.png" width="100" height="100"/>`; imágenes de la galería NO están en el HTML estático (se cargan por JS con `Character_displayImages()`). |
| Host de avatar | **Verificado:** `https://static.f-list.net/images/avatar/<nombre>.png` |

**Consecuencia de diseño:** la v1 de f-list NO usa login ni la JSON API:
lee la página pública del perfil con la cookie `warning=1`. El ticket
(`getApiTicket.php`) queda documentado pero sin uso hasta que alguien
con cuenta real descubra las rutas reales de datos de personaje (si
es que existen bajo otro path).

### 1.2 wolfery.com — transporte VERIFICADO, flujo SIN VERIFICAR end to end

| Hallazgo | Estado |
|---|---|
| `wss://api.wolfery.com` con `Origin: https://wolfery.com` | **Verificado: `101 Switching Protocols`** (handshake WebSocket crudo con curl). El endpoint acepta upgrades. |
| `wss://api.test.mucklet.com` | **403 Forbidden** al upgrade desde este entorno: el servidor de pruebas no sirve para probar desde aquí. |
| Probe Dart (`dart:io` WebSocket) a prod | Timeout a los 20 s (el proxy de egress de este VM no deja completar el handshake por esa vía); el handshake crudo con curl sí llegó a 101. Inconcluso por la vía Dart, no por el servidor. |
| Flujo Resgate (`auth.login` con `base64(sha256(pass))`, `call.core.getPlayer`, `get core.char.<id>.details`) | **NO verificado end to end:** no había cuenta real de Wolfery disponible. Implementado siguiendo el ejemplo oficial del autor en el foro y los logs reales del cliente, con manejo defensivo de las dos formas de respuesta (`result.rid` + `get`, o modelo directo). Hay que probarlo con una cuenta real antes de darlo por bueno. |
| Resolución de `rid` de imagen (`core.char.img.…`) a URL | **Sin verificar.** El rid se expone en el resultado (`imageRid`) y se avisa en la vista previa; no se inventa ninguna URL. |
| Si leer `details` exige `controlChar` + `wakeup` | **Sin verificar.** La implementación prueba primero la lectura directa y NO despierta al personaje: si el servidor lo exige, el error se muestra en vez de despertar nada en silencio. |

---

## 2. Qué se implementó

### Archivos nuevos

- **`lib/studio/data/character_profile_sync.dart`** — todo el sync.
  Sin tocar `tag_sync.dart` (solo se reutiliza su estilo: excepción
  propia, mensajes legibles, user agent de navegador).
  - `CharacterProfileSyncException`, `CharacterProfileSyncResult`
    (`name`, `species`, `description`, `genderIdentity`, `sexuality`,
    `pronouns`, `lore`, `images`, `tags` solo-preview, `imageRid`,
    `source`, `link`) y `applyTo(StudioCharacter)` — solo rellena
    campos no vacíos; las imágenes nuevas se añaden sin reemplazar
    las locales; los tags nunca se aplican.
  - **f-list:** `parseFListProfileLink`, `fListProfileUrl`,
    `parseFListCharacterHtml` (package:html, con los selectores
    verificados en §1.1), `syncFListCharacterFromLink` (Dio, cookie
    `warning=1`). Detecta la página de aviso y el 404 con errores
    legibles. No deserializa kinks en ningún punto.
  - **wolfery:** `wolferyPasswordHash` (SHA-256 puro en Dart —
    `crypto` es solo dependencia transitiva y el lint
    `depend_on_referenced_packages` prohíbe importarlo; no se tocó
    `pubspec.yaml`), `parseWolferyPlayerModel`,
    `parseWolferyCharacterDetails`, `WolferyResgateClient` (cliente
    RES mínimo sobre `dart:io` WebSocket: `auth` / `call` / `get`,
    timeout 30 s, errores legibles), `listWolferyOwnCharacters`,
    `syncWolferyCharacter`. Sin dependencias nuevas.
- **`lib/studio/widget/profile_sync.dart`** —
  `showCharacterProfileSyncDialog`: diálogo con pestañas F-List /
  Wolfery, fetch, lista de personajes propios de Wolfery, y
  **vista previa de los campos importados** (con aviso de revisar la
  descripción, que puede ser 18+) antes de Apply. La contraseña de
  Wolfery va en un campo `obscureText`, solo vive en el controlador
  del diálogo y nunca se guarda.
- **`test/studio/data/character_profile_sync_test.dart`** — 13 tests
  (ver §4). Sin llamadas reales ni credenciales: fixture HTML con la
  estructura real de f-list, vectores SHA-256 estándar, fixtures de
  modelos Wolfery, y un servidor WebSocket Resgate falso en
  `localhost` (dart:io) para probar el cliente.

### Archivos modificados

- **`lib/studio/data/data.dart`** — exporta `character_profile_sync.dart`.
- **`lib/studio/widget/widget.dart`** — exporta `profile_sync.dart`.
- **`lib/studio/widget/editor.dart`** — sección «Profile sync» con
  botón «Sync from f-list / Wolfery»: abre el diálogo y rellena los
  controladores con lo confirmado (el guardado sigue siendo manual
  con el botón de siempre).
- **`lib/studio/widget/detail.dart`** — tarjeta «Profile sync» con el
  mismo diálogo; al confirmar aplica `result.applyTo(character)` y
  guarda vía `CharacterRepository.update`.

### No tocado (a propósito)

`tag_sync.dart`, adaptadores de fuentes, presets, feeds, páginas
útiles, resto de studio, `pubspec.yaml` / `pubspec.lock`, `tool/`,
`PHILOMENA.md`. Sin migraciones de base de datos: el origen del
perfil no se persiste en columna propia en esta ronda (la
investigación lo dejaba para una migración posterior; el resultado
lleva `source`/`link` en memoria y la vista previa lo muestra).

---

## 3. Límites conocidos

1. **f-list, JSON API:** solo `getApiTicket.php` existe de lo probado.
   Si Okami quiere sync con login (p. ej. personajes no listados o
   con sesión), hacen falta las rutas reales, que no se pudieron
   descubrir sin acceso al código de eribo (repo en 404).
2. **f-list, imágenes:** solo el avatar. La galería del perfil se
   carga por JS; importarla exigiría llamar al endpoint AJAX que usa
   `Character_displayImages()` (sin verificar) o un WebView.
3. **f-list, descripción 18+:** la descripción se importa como texto
   plano tal cual, solo tras vista previa con aviso. No hay filtro de
   contenido: el usuario decide.
4. **wolfery, sin verificar con cuenta real:** todo el flujo Resgate
   (login, `getPlayer`, `details`, y si `details` necesita despertar
   al personaje) está implementado pero sin probar contra producción.
   Primera prueba con cuenta real: si falla, el mensaje de error dirá
   qué paso falló.
5. **wolfery, imagen por rid:** sin resolver a URL; el `imageRid` se
   muestra en la vista previa para no perder el dato.
6. **wolfery, solo personajes propios:** no hay búsqueda por nombre
   ni URL pública; es un límite de la API, no de la implementación.
7. **wolfery, web:** usa `dart:io` WebSocket, así que no funciona en
   build web. f-list (Dio) sí.
8. **Sin persistencia del origen:** tras aplicar, el personaje no
   guarda de dónde vino el perfil (no hay `profile_source` /
   `profile_link` en la tabla). Un re-sync pide el enlace de nuevo.

---

## 4. Verificación

- `flutter analyze` en los 7 archivos tocados: **sin issues**.
- `dart format` en los Dart cambiados no generados: **5 archivos
  reformateados** (los 2 nuevos de lib, editor, detail, test).
- `flutter test test/studio/data/character_profile_sync_test.dart`:
  **17 tests nuevos, todos pasan** (parseo de enlaces f-list,
  parseo HTML con fixture de la estructura real, warning/404/sin
  datos, garantía sin-kinks, `applyTo`, vectores SHA-256, modelos
  Wolfery, y cliente Resgate contra servidor WebSocket falso en
  localhost).
- `flutter test test/studio/data/character_test.dart`: **13 tests,
  todos pasan** (suite existente de personajes, sin cambios).
- `flutter test test/studio` (todo el modo studio): **233 pasan,
  2 fallan** — los 2 fallos son `feed_parser_test.dart`
  (`parseFeedXml`, RSS/Flayrah), área de feeds de otro worker de
  la ronda, sin relación con este cambio (no se tocó ningún
  archivo de feeds).
- No se corrió `build_runner` (prohibido) ni se hizo push.
- Nota de entorno: `/tmp` es un tmpfs de 512 MB y se llenó con los
  temporales de los `flutter test` paralelos de la ronda (eso
  dejó colgados los primeros intentos: compilador parado y
  `No space left on device`). Los tests pasaron al correr con
  `TMPDIR=/home/hatch/.tmp-flutter` (disco overlay, 7.5 GB).

---

## 5. Checks de mapping que habría que añadir

(Para el parent agent: añadir a `tool/philomena_mapping_check.py` y
documentar en `PHILOMENA.md`. Este worker no tocó esos archivos por
la regla de coordinación.)

1. **f-list link parse:** `parseFListProfileLink` acepta
   `https://www.f-list.net/c/taiji`, `https://f-list.net/c/taiji/`,
   `…/c/sabrina%20lunus` → `sabrina lunus`; rechaza `…/c/`, la raíz
   y otros hosts. (Cubierto por test.)
2. **f-list HTML fixture:** el parser lee `Gender`/`Species`/
   `Orientation`/`Pronouns` del statbox y de la pestaña Info,
   la descripción de `#tabs-1 .FormattedBlock` con `<br />` y
   entidades, y el avatar 100×100 (no el de personajes
   relacionados). (Cubierto por test con la estructura real.)
3. **f-list warning/404:** la página de aviso 18+ y el 404 dan
   errores legibles distintos, no un resultado vacío. (Cubierto.)
4. **f-list sin kinks:** el resultado nunca contiene texto de kinks
   aunque la página los tenga; el parser no tiene ningún selector
   sobre ellos. (Cubierto por test.)
5. **f-list sin datos seguros:** un perfil sin campos importables
   lanza excepción en vez de devolver un resultado vacío. (Cubierto.)
6. **wolfery password hash:** `wolferyPasswordHash('')` y `('abc')`
   coinciden con los vectores SHA-256 estándar en base64 (con `=`
   final). (Cubierto por test.)
7. **wolfery player/details:** `parseWolferyPlayerModel` y
   `parseWolferyCharacterDetails` mapean los campos del §2.8 de la
   investigación; el `rid` de imagen queda en `imageRid`, nunca se
   inventa una URL. (Cubierto por test.)
8. **wolfery Resgate (local):** el cliente lista personajes y lee
   detalles contra un servidor falso, y un login wrong da error
   legible. (Cubierto por test; NO es verificación contra
   producción — esa queda pendiente con cuenta real.)
9. **applyTo:** solo rellena campos no vacíos, añade imágenes sin
   duplicar ni borrar las locales, y nunca toca los tags.
   (Cubierto por test.)
10. **Pendiente (manual, con cuenta real):** login Wolfery real →
    `getPlayer` → `details` de un personaje propio; y comprobar si
    `details` exige `controlChar`/`wakeup`. Anotar el resultado
    aquí cuando se haga.

---

## 6. Propuestas: herramientas de roleplay / escritura en el modo Characters

**NO construidas en esta ronda — solo propuestas para que Okami elija.**
Ordenadas por valor probable; el esfuerzo es orientativo
(S = días, M = 1–2 semanas, L = más).

### A. Fichas de roleplay por personaje (M)
Una «RP sheet» por personaje, separada de la descripción: géneros y
ambientaciones preferidas, largo de post preferido, ritmo de respuesta,
zona horaria / disponibilidad, idiomas, y **límites SFW** (temas que no
se quieren rolear). f-list y Wolfery ya piden estos datos en sus
perfiles (infotags de f-list, «about» de Wolfery), así que el sync de
esta ronda podría alimentarla en el futuro. Explícitamente fuera: las
listas de kinks — no se importan ni se guardan.

### B. Seguimiento de sesiones y partners de RP (M)
Log de escenas activas: partner, personaje usado, personaje del otro,
fecha de inicio, último intercambio, estado (activa / en pausa /
terminada) y notas. Con recordatorio suave si una sesión lleva días
sin respuesta. Es lo que más echan en falta quienes rolean por chat
(f-list es sobre todo F-Chat; Wolfery es juego en vivo).

### C. Historias y capítulos ligados a personajes (M)
Capítulos con orden, estado (borrador / publicado) y enlace a la
publicación donde se publicó, reutilizando el `tagLink` que ya existe.
El campo `stories` actual es un solo texto; esto lo convertiría en
una lista gestionable, con contador de palabras por capítulo.

### D. Relaciones entre personajes (S)
Grafo ligero: por personaje, a quién conoce y cómo (amigo, familia,
pareja, rival, mentor…). Se muestra en el detalle y permite navegar
de un personaje a otro. Encaja con el lore que ya existe (`lore`).

### E. Línea de tiempo / lore por personaje (S–M)
Eventos con fecha (aunque sea ficticia) y descripción, ordenados, para
contar la historia del personaje. Wolfery y f-list no lo dan, pero es
el complemento natural del campo `lore`.

### F. Plantillas de inicio: intros y starter posts (S)
Fragmentos reutilizables por personaje: presentación corta, primer
post típico, descripción «al mirarlo» (como el `desc` de Wolfery).
Se podrían exportar como texto para pegar en F-Chat o Wolfery.

### G. Modo sesión de escritura (S)
Vista sin distracciones para escribir capítulos: contador de
palabras, objetivo diario y guardado automático como borrador.
Reutiliza los campos `stories`/`lore` sin tocar el resto.

### H. Exportar / importar ficha como JSON (S)
Exportar un personaje (campos + imágenes por URL) a JSON e
importarlo de vuelta, compatible en espíritu con el «F-List
Character Exporter» (userscript que exporta perfiles f-list a
JSON/ZIP). Sirve para respaldo y para compartir fichas.

### I. Historial de cambios tras cada sync (S)
Cada sync guarda qué campos cambiaron y cuándo (antes/después),
para poder deshacer un import que salió mal. Hoy `applyTo` no
deja rastro.

### J. Galería de imágenes del perfil f-list (S–M, con verificación)
Hoy solo se importa el avatar; la pestaña Images del perfil carga
por JS. Verificar el endpoint AJAX que usa y, si es estable,
importar la galería completa como imágenes URL del personaje.

### K. (No propuesto) Buscador de partners / directorio público
No se propone: implicaría listar personajes ajenos y choca con la
privacidad de ambas plataformas (Wolfery ni siquiera tiene
perfiles públicos).

**Sugerencia de orden si Okami quiere empezar por algo:** A + D
(ficha RP y relaciones) primero — son el núcleo y alimentan el resto
— y luego B (sesiones) y C (capítulos).
