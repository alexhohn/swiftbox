# Homebox API — écarts avec l'OpenAPI / differences from the OpenAPI spec

Constatés sur un serveur Homebox réel (build nightly, commit `4d19c9e4`, novembre 2026 ; dernière release annoncée : v0.27.1).
Observed against a real Homebox server (nightly build, Nov 2026; latest release advertised: v0.27.1).

| Point | Swagger | Réalité / Actual | Géré dans HomeboxKit |
|---|---|---|---|
| `POST /v1/users/login` → `token` | string | Préfixé `"Bearer "` | `TokenResponse.rawToken` retire le préfixe ; le Keychain stocke le jeton brut |
| `GET /v1/users/refresh` | réponse vide | `{"raw", "attachmentToken", "expiresAt"}` — clé `raw`, **sans** `Bearer`, expiration 7 jours (vs 28 avec `stayLoggedIn`) | `RefreshResponse` |
| Horodatages | `string` | RFC 3339, fraction de seconde variable (0–9 chiffres), décalage `+01:00` | décodeur ISO 8601 tolérant |
| Dates (`purchaseDate`, `warrantyExpires`, `soldDate`) | `string` | `"YYYY-MM-DD"` ou `""` si vide | `CalendarDay?` (`""` → `nil`) |
| `assetId` | `string` | `"000-003"`, `""` si absent ; au-delà de 999 999 : `"123-4567"` | `AssetID?` |
| `TagSummary.parentId` | nullable | UUID nul `00000000-…` au lieu de `null`, même pour une étiquette enfant | UUID nul → `nil` |
| `APISummary.versions` | array | `null` | optionnel |
| `EntityListResult.page` | integer | `-1` si `page` non fourni | — |
| `parent` imbriqué dans une liste | `EntitySummary` | sans `entityType` | optionnel |
| `latest.date` | string | format Go (`2026-10-23 18:27:49 +0000 UTC`), pas RFC 3339 | gardé en `String` |
| Erreurs | `validate.ErrorResponse` | `{"error": "..."}` (401 : `"unauthorized"`) | `APIErrorBody` |
| Pièces jointes | — | `?access_token=<attachmentToken>` (le jeton de session est refusé en query) | `APIClient.attachmentURL` |
| Tableaux en query (`tags`, `parentIds`…) | array | clés répétées `tags=a&tags=b` | `EntityQuery` |
| `GET /v1/assets/{id}` | — | `{"page":-1,"pageSize":-1,"total":N,"items":[…]}` ; `id` accepte `000-123` ou `123` ; asset inconnu → 200 avec `items: []` (pas 404) | `APIClient.entities(assetID:)` |
| Étiquettes QR | — | `<base>/a/000-123` (asset), `<base>/item/<uuid>`, `<base>/location/<uuid>` ; `<base>` = URL configurée du serveur, peut contenir un chemin | `ScannedCode.parse` |
| Étiquettes (`/v1/tags`) | — | `POST`/`PUT` renvoient `TagOut` (champs de `TagSummary` + `parent`, `children`) ; `PUT` remplace tout (`name`, `description`, `color`, `icon`, `parentId`) ; `DELETE` → 204 ; `color` libre, `""` si aucune | `TagCreate`, `TagUpdate(tag:)` |
| Tags d'un objet | — | `PATCH /v1/entities/{id}` avec `tagIds` : absent = inchangé, `[]` = tout retirer | `APIClient.setTags` |
| Recherche `q` | — | porte aussi sur les noms d'étiquettes et les valeurs des champs personnalisés | — |
| Champs personnalisés (`fields`) | — | `{id, type: text\|number\|boolean\|time, name, textValue (≤ 500), numberValue (entier), booleanValue}` ; pas de `timeValue` dans l'API ; l'app web n'affiche que `textValue` ; aucun ordre stocké : renvoyés dans l'ordre de création ; envoyés via `PUT /v1/entities/{id}` (sans `id` = création, absent = suppression) ; `POST /v1/entities` ne les accepte pas | `CustomFieldValue`, `EntityUpdate.setFields` |
| Pièces jointes | — | types `photo`, `manual`, `receipt`, `warranty`, `attachment` (+ `thumbnail` généré par le serveur) ; envoi multipart (`file`, `name`, `type`, `primary`) ; `PUT …/attachments/{id}` `{type, title, primary}` change le type et la photo principale (le titre est ignoré ; `primary` n'est gardé que pour une photo et retire l'étoile des autres) ; `DELETE` → 204 ; `GET` renvoie le fichier avec son `Content-Type` | `AttachmentKind`, `AttachmentUpdate`, `downloadAttachment` |
| Achat / garantie / vente | — | `purchasePrice`, `purchaseFrom`, `purchaseDate`, `lifetimeWarranty`, `warrantyExpires`, `warrantyDetails`, `soldDate`, `soldPrice`, `soldTo`, `soldNotes` (pas de `purchaseTime` / `soldTime` dans l'API) ; écrits via `PUT`, pas via `POST /v1/entities` | `EntityUpdate`, `WarrantyStatus` |
| Devise | — | `GET /v1/groups` → `currency` en majuscules (`USD` par défaut) | `HomeboxGroup` |
| Garanties dans les listes | — | `GET /v1/entities` ne renvoie pas `warrantyExpires` et ne sait pas filtrer dessus ; `GET /v1/entities/export` (CSV) contient `HB.warranty_expires`, `HB.lifetime_warranty` et `HB.url` (`<base>/item/<uuid>`, ou `/item/<uuid>` sans base connue) | `WarrantyRow.parse(csv:)` |
| Erreurs | — | 401 → `HomeboxError.unauthorized` (l'app tente `GET /v1/users/refresh` une fois, puis renvoie à la connexion) ; 403 / 404 / 5xx → `.server(status:)` ; pas de connexion → `.network` (`isOffline`). Les GET sont réessayés deux fois (502/503/504 et erreurs réseau, attente exponentielle) ; jamais les écritures | `HomeboxError.kind`, `RetryPolicy` |
| `GET /v1/products/search-from-barcode` | `data` (commentaire Swagger) | paramètre réel `productEAN` (`schema:"productEAN"`) ; **204 sans corps** quand aucun fournisseur ne connaît le code | `APIClient.productSearch`, liste vide dans `send` |
| QR code d'un objet | `GET /v1/qrcode?data=…` nécessaire | l'app génère le code localement avec `CIQRCodeGenerator` : même affichage en démo, hors ligne, et derrière un proxy qui n'expose pas cet endpoint | `QRCodeImage.make(from:)` |
| `POST /v1/notifiers/test` | `?url=` (commentaire Swagger) | corps JSON `{"url":"…"}` (`adapters.Action`) ; query vide → **422** `url is required` | `APIClient.testNotifier` |
| URL d'un notificateur (`POST/PUT /v1/notifiers`, `test`) | — | validation `shoutrrr` : un `https://…` nu est refusé (**422**, champ `url`) ; un webhook HTTP(S) doit être `generic+https://…` (ou `generic://…`) | `NotifierURL.normalized` |

Umbrel : `http://nas.local:7745/api/v1/status` répond par une redirection 302 vers `nas.local:2000/app-auth` (proxy d'authentification Umbrel). Le client détecte ce cas (`HomeboxError.notHomeboxAPI`).

Pièces jointes : `imageId` = id de la photo principale, `thumbnailId` = id de sa miniature (WebP), présent seulement dans les listes, pas dans `GET /v1/entities/{id}`. L'objet `thumbnail` imbriqué dans `attachments[]` est une entité ent brute en **snake_case** (`created_at`, `mime_type`, `edges`), contrairement au reste de l'API ; HomeboxKit l'ignore.

## Disposable test server

`scripts/test-server.sh` builds the backend from a local clone of
sysadminsmedia/homebox (`HOMEBOX_REPO`, default `~/Documents/Code/homebox`)
and starts it on http://localhost:7799, in the background. SQLite database,
uploads, API-key pepper and log live in `$HOMEBOX_REPO/.tmp-testserver`
(excluded from git through `.git/info/exclude`). Register a throwaway account
with `POST /api/v1/users/register`, then run the opt-in live tests:

    HOMEBOX_IT_URL=http://localhost:7799 HOMEBOX_IT_USER=… HOMEBOX_IT_PASSWORD=… swift test --filter "Live server"

They create items, maintenance entries and imported rows: never point them
at a real server.

## CSV import and export

- `GET /v1/entities/export`: CSV with every entity, locations included (rows
  with a `/location/…` URL). Columns `HB.*`.
- `POST /v1/entities/import`: multipart field `csv`, answers 204 with no
  counts. The separator is the first of `,` or tab found in the header line;
  a one-column file is refused. Every row must be as wide as the header.
  Locations (`HB.location`, `A / B`) and tags (`HB.tags` or `HB.labels`,
  `;`-separated) are created when missing. A row whose `HB.import_ref` was
  imported before updates that item instead of creating one.
- The app checks the file on the device first (`CSVImportPreview`) and
  compares `totalItems` from `GET /v1/groups/statistics` before and after.

## Statistics

- `GET /v1/groups/statistics`: `totalItems`, `totalLocations`, `totalTags`,
  `totalItemPrice` (purchase price × quantity), `totalWithWarranty`.
- `GET /v1/groups/statistics/locations` and `/tags`: `[{id, name, total}]`,
  purchase price *not* multiplied by quantity, items counted under their
  direct location only. Both answer `null` instead of `[]` when empty.
- `GET /v1/groups/statistics/purchase-price?start=YYYY-MM-DD&end=YYYY-MM-DD`:
  `{valueAtStart, valueAtEnd, start, end, entries:[{date, value, name}]}`.
  Omitted dates default to the last month. `valueAtStart`/`valueAtEnd` use
  `valueAtStart`/`valueAtEnd` keys (not `priceAtStart`/`priceAtEnd` as the Go
  field names suggest).
- `GET /v1/reporting/bill-of-materials`: `text/csv`, a flat list of every item
  and its components. Requires a tenant (`X-Tenant`), so it is group-scoped.

## Collections (X-Tenant)

- `GET /v1/groups/all`: every collection (group) the user belongs to.
- Any request can carry `X-Tenant: <group id>` (or `?tenant=` in the query,
  used for attachment URLs). Without it the server uses the user's default
  group. A group the user is not in is refused.
- `POST /v1/groups {name}` creates a group and adds the creator to it.
- `GET /v1/currencies` returns `[{name, code, local, symbol, decimals}]`.
  `PUT /v1/groups {name, currency}` renames the group selected by `X-Tenant`
  and refuses an unsupported currency (**422**, field `currency`).
  `DELETE /v1/groups` deletes that group and refuses to remove a user's last
  one (**400**). The server reassigns the members' default group in the same
  transaction.

## Profile and security

- `GET /v1/users/self` and `PUT /v1/users/self`: the latter only accepts
  `{name, email}` and returns `{"item": User}`.
- `PUT /v1/users/self/change-password` takes `{current, new}` and answers 204.
  The Swagger comment says `/v1/users/change-password`, but the registered
  route is `/v1/users/self/change-password`. The server keeps the current
  session and revokes the other ones.
- `POST /v1/users/logout/all` answers 204 and revokes the other sessions.
- `GET/POST /v1/users/self/api-keys` and
  `DELETE /v1/users/self/api-keys/{id}`: list items have no `token`; the raw
  token is returned only by the 201 creation response.

## Several accounts in the app

Each saved account has its own Keychain item (`app.swiftbox.session`,
account = its ID) and its own cache folder,
`SwiftBoxCache/accounts/<id>[/<collection>]`. The account from before this
change keeps the ID `default` and its old `SwiftBoxCache/<server>` folder for
its default collection, so changes it queued offline are not lost.
