# Artikel aus deiner App auf eine meinEinkauf-Liste setzen

Mit dieser Anleitung kann deine App (z. B. Fitness, Rezepte, Vorrat)
Artikel auf die Einkaufsliste deiner Nutzer setzen. Wenn der Nutzer es
erlaubt, erfährt sie auch, ob die Artikel gekauft wurden.

## Was dein Nutzer dir gibt

Der Verwalter eines Haushalts erstellt in der meinEinkauf-App unter
**Haushalt → Verbundene Apps** einen API-Key für genau eine Liste. Dein
Nutzer trägt in deiner App zwei Werte ein:

| Feld | Beispiel |
| --- | --- |
| Serveradresse | `https://einkauf.example.net` |
| API-Key | `mek_` und 43 Zeichen |

Behandle den Key wie ein Passwort: Speichere ihn im sicheren Speicher
des Geräts (Android Keystore, iOS Keychain) und schreibe ihn nicht in
Logs. Der Key kann nur Artikel hinzufügen und deren Status abfragen.
Lesen kann er die Liste nicht.

## Endpunkte

Alle Anfragen gehen an `<Serveradresse>/api/ext/v1/…` und senden die
Kopfzeile `Authorization: Bearer <API-Key>`. Antworten sind JSON.

| Methode | Pfad | Zweck |
| --- | --- | --- |
| GET | `/api/ext/v1/key` | Key prüfen: `name`, `expires_at`, `paused`, `feedback`, `daily_limit`, `used_today` |
| POST | `/api/ext/v1/items` | Artikel eintragen → 201 `{id, status, created_at}`; Wiederholung mit gleichem Idempotenzschlüssel → 200 mit demselben Eintrag |
| GET | `/api/ext/v1/items/{id}` | Status abfragen → `{id, status, created_at, status_at}` |

**Artikel eintragen** – Felder im JSON:

| Feld | Pflicht | Regeln |
| --- | --- | --- |
| `name` | ja | 1–200 Zeichen |
| `quantity` | nein | Zahl > 0 |
| `unit` | nein | Einheitencode: `pc` (Stück), `g`, `kg`, `ml`, `l`, `pack`, `can`, `bottle`, `jar`, `cup`, `bunch`, `bag`, `net`, `crate`, `bar`, `roll` |
| `from` | nein | 1–60 Zeichen, steht klein unter dem Artikel („Arthur 1 · Oma 1“); sonst der Name des Keys |
| `idempotency_key` | empfohlen | 1–128 sichtbare ASCII-Zeichen; alternativ Kopfzeile `Idempotency-Key` |

Schicke bei jedem Artikel einen Idempotenzschlüssel mit, z. B. die ID des
Rezepts plus Zutat. Dann kannst du nach einem Netzwerkfehler gefahrlos
wiederholen. Der Artikel steht trotzdem nur einmal auf der Liste.

**Status:**

| `status` | Bedeutung |
| --- | --- |
| `pending` | Angenommen; noch hat kein Gerät des Haushalts den Artikel abgeholt |
| `open` | Steht auf der Liste |
| `bought` | Abgehakt (gekauft) |
| `deleted` | Von der Liste gelöscht |
| `accepted` | Angenommen. Die Rückmeldung ist für diesen Key ausgeschaltet, deshalb gibt es keine Details |

Ob du Details bekommst, verrät `feedback` in `GET /api/ext/v1/key`. Frage
den Status sparsam ab: höchstens alle paar Minuten, und nur solange er
`pending` oder `open` ist. Status und Artikel löscht der Server nach
90 Tagen. Danach antwortet er mit 404.

**Fehler** haben die Form `{"error": "…", "code": "…"}`:

| HTTP | `code` | Was tun |
| --- | --- | --- |
| 400 | – | Eingabe ungültig (Text in `error`); nicht wiederholen |
| 401 | `invalid_key` | Key unbekannt, gelöscht oder abgelaufen. Den Nutzer um einen neuen Key bitten |
| 403 | `paused` | Der Verwalter hat den Key pausiert; später erneut versuchen |
| 404 | – | Artikel unbekannt oder nach 90 Tagen gelöscht |
| 409 | `no_device` | Im Haushalt ist noch kein Gerät eingerichtet; der Nutzer soll die App einmal öffnen |
| 429 | – | Minutenlimit erreicht. Nach `Retry-After` erneut versuchen. Es gelten 120 Anfragen pro Key und Minute oder 60 ungültige Anfragen pro IP und Minute |
| 429 | `daily_limit` | Tageslimit erreicht (Tag in UTC); morgen erneut versuchen |
| 5xx / Netzwerk | – | Mit Pause und gleichem Idempotenzschlüssel wiederholen |

## Beispiele

### curl

```sh
SERVER=https://einkauf.example.net
KEY=mek_…

curl -fsS "$SERVER/api/ext/v1/key" -H "Authorization: Bearer $KEY"

curl -fsS -X POST "$SERVER/api/ext/v1/items" \
  -H "Authorization: Bearer $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"name": "Haferflocken", "quantity": 500, "unit": "g",
       "from": "Fitness-App", "idempotency_key": "plan-17-hafer"}'

curl -fsS "$SERVER/api/ext/v1/items/<id>" -H "Authorization: Bearer $KEY"
```

### Kotlin (Android, OkHttp)

```kotlin
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject

class EinkaufClient(private val server: String, private val key: String) {
    private val http = OkHttpClient()
    private val json = "application/json".toMediaType()

    /** Liefert die Artikel-ID oder wirft mit dem Fehlercode des Servers. */
    fun addItem(name: String, quantity: Double?, unit: String?, idempotencyKey: String): String {
        val body = JSONObject()
            .put("name", name)
            .put("idempotency_key", idempotencyKey)
            .apply {
                quantity?.let { put("quantity", it) }
                unit?.let { put("unit", it) }
            }
        val request = Request.Builder()
            .url("$server/api/ext/v1/items")
            .header("Authorization", "Bearer $key")
            .post(body.toString().toRequestBody(json))
            .build()
        http.newCall(request).execute().use { response ->
            val result = JSONObject(response.body!!.string())
            if (!response.isSuccessful) {
                throw IllegalStateException(result.optString("code", "http_${response.code}"))
            }
            return result.getString("id")
        }
    }

    /** "pending", "open", "bought", "deleted" oder "accepted". */
    fun status(id: String): String {
        val request = Request.Builder()
            .url("$server/api/ext/v1/items/$id")
            .header("Authorization", "Bearer $key")
            .build()
        http.newCall(request).execute().use { response ->
            return JSONObject(response.body!!.string()).getString("status")
        }
    }
}
```

Netzwerkzugriffe gehören auf Android nicht in den Haupt-Thread, also z. B.
in eine Coroutine mit `Dispatchers.IO`.

### JavaScript (Browser oder Node 18+)

```js
async function addItem(server, key, item) {
  const response = await fetch(`${server}/api/ext/v1/items`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(item),
  });
  const result = await response.json();
  if (!response.ok) throw new Error(result.code ?? result.error);
  return result.id;
}

const id = await addItem('https://einkauf.example.net', 'mek_…', {
  name: 'Schokolade',
  quantity: 1,
  from: 'Arthur',
  idempotency_key: 'wunsch-2026-12-04-1',
});
```

Im Browser gilt: Der Key steht dann im Code der Seite, und jeder Besucher
kann ihn lesen. Nutze den Browser deshalb nur für Apps, die der Nutzer
selbst betreibt. Sonst gehört der Aufruf auf deinen Server.

## Datenschutz

- Sende nur, was auf eine Einkaufsliste gehört: Artikel, Menge und einen
  kurzen Namen in `from`. Gesundheitsdaten wie „für Diät X“ gehören
  nicht hinein.
- Die Rückmeldung „gekauft“ ist eine Einwilligung des Haushalts und
  standardmäßig aus. Respektiere `accepted` und frage nicht über
  Umwege nach.
- Für die Daten in deiner eigenen App bist du selbst verantwortlich, also
  für Datenschutzhinweise, Löschung und Auskunft.
