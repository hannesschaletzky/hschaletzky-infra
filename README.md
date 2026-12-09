# hschaletzky-infra

Alles, was bei Hetzner läuft, als Code: Server, Firewall und DNS mit OpenTofu, darauf Docker Compose mit Caddy davor.

```
                    ┌───────────────────────────── Hetzner (CX23, Ubuntu 24.04) ──────────────────────────────┐
 Internet ──443──▶  │  caddy  ── TLS, HTTP/3, HSTS, Logs (14 Tage)                                            │
                    │    ├── hschaletzky.com                              → hschaletzky:3000                  │
                    │    ├── www.hschaletzky.com                          → Weiterleitung auf hschaletzky.com │
                    │    ├── tischlerei-mustermann.hschaletzky.com        → tischlerei:80                     │
                    │    ├── vorher.tischlerei-mustermann.hschaletzky.com → tischlerei-maengel:80 (ohne HSTS) │
                    │    ├── sv-musterstadt.hschaletzky.com               → sv-musterstadt:80                 │
                    │    ├── physio-musterfrau.hschaletzky.com            → physio-musterfrau:80              │
                    │    ├── quarantine.hschaletzky.com                   → quarantine:3000 (SQLite-Volume)   │
                    │    ├── focus.hschaletzky.com                        → focus:3000 (SQLite-Volume)        │
                    │    ├── blog.hschaletzky.com                         → blog:80                           │
                    │    ├── monitor.hschaletzky.com                      → beszel:8090 (Server-Monitoring)   │
                    │    ├── stats.hschaletzky.com                        → plausible:8000 (+ /js, /api/event │
                    │    │                                                     über hschaletzky.com)            │
                    │    ├── fraktion-braeune.de (+ www → Weiterleitung)  → fraktion-braeune:80               │
                    │    ├── beach.hschaletzky.com                        → beachvolleyball:80                │
                    │    ├── <slug>.preview.hschaletzky.com               → /srv/previews/<slug> (Dateien)    │
                    │    └── pipeline.hschaletzky.com                     → hschaletzky-pipeline:3000         │
                    │                                                        └─ Netz "db" (intern) → postgres │
                    └─────────────────────────────────────────────────────────────────────────────────────────┘
            ▲ ghcr.io Images                     ▲ ssh deploy@server deploy <dienst>
            └──────────── GitHub Actions (pro Website-Repo) ──────┘
```

| Datei                          | Zweck                                                                                         |
| ------------------------------ | --------------------------------------------------------------------------------------------- |
| `tofu/server.tf`               | Server, feste IPv4/IPv6, Cloud-Firewall (22, 80, 443 TCP/UDP), Admin-SSH-Key                  |
| `tofu/dns.tf`                  | Zone `hschaletzky.com` inklusive Microsoft-365-Mail                                           |
| `tofu/dns-fraktion-braeune.tf` | Zone `fraktion-braeune.de` (Spaßprojekt, Mail weiter bei Strato)                              |
| `tofu/uptime.tf`               | Externe Erreichbarkeit: 7 Monitore bei UptimeRobot, Alarm per Pushover und E-Mail             |
| `tofu/cloud-init.yaml`         | Einrichtung beim ersten Start: Updates, Docker, Benutzer, SSH-Härtung, fail2ban               |
| `tofu/terraform.tfstate`       | State, mit AES-GCM verschlüsselt                                                              |
| `compose.yml`                  | Alle Dienste. Eine neue Website = ein neuer Eintrag hier                                      |
| `caddy/Caddyfile`              | Domains → Container, Zertifikate automatisch via Let's Encrypt                                |
| `scripts/deploy.sh`            | Einziger Befehl, den GitHub Actions auf dem Server ausführen darf, mit Rechtetabelle pro Repo |
| `scripts/deploy-keys.sh`       | Deploy-Schlüssel pro Repo erzeugen, auf den Server bringen, als GitHub-Secret setzen          |
| `tofu/keys/deploy/`            | Öffentliche Deploy-Schlüssel, einer pro Repo (`<repo>.pub`)                                   |
| `scripts/push-secrets.sh`      | Secrets aus dem Schlüsselbund nach `/opt/infra/secrets/` (per Admin-SSH)                      |
| `scripts/admin-ssh.sh`         | Admin-SSH der lokalen Skripte über den Bitwarden-SSH-Agent                                    |
| `previews/`                    | Blog-Previews pro Branch, nur auf dem Server (gitignored, angelegt von deploy.sh)             |

## Prinzip

- **Der Server ist austauschbar.** Alles steckt in diesem Repo und in den Images. Die IP-Adressen sind eigene
  Ressourcen und bleiben bei einem Neuaufbau (`tofu apply -replace=hcloud_server.web`) erhalten.
- **Jede Website ist ihr eigenes Repo** mit Dockerfile und Workflow. Der Workflow baut ein Image nach `ghcr.io`
  und ruft danach `ssh deploy@server deploy <dienst>` auf.
- **Jedes Repo hat einen eigenen Deploy-Schlüssel, und der kann nur das Nötigste.** In `authorized_keys` ist
  jeder per `command="deploy.sh <repo>"` und `restrict` festgelegt: keine Shell, kein Forwarding. Die Tabelle
  `rechte` in `deploy.sh` bestimmt, was `<repo>` darf (meist nur `deploy <eigener-dienst>`; dieses
  Repo nur `sync`). Ein geleakter Schlüssel betrifft so nur sein eigenes Repo.
  Das Blog hat zwei: `hschaletzky-blog` (nur `deploy blog`) liegt im GitHub-Environment `Production`, das
  nur `main` nutzen darf; `hschaletzky-blog-preview` (nur Previews) ist Repo-Secret für alle Branches.
  Beide heißen `DEPLOY_SSH_KEY`, das Environment-Secret überdeckt das Repo-Secret.
  `ssh deploy@server rechte` zeigt, was ein Schlüssel darf.
- **Änderungen an Compose oder Caddy** werden per `sync.yml` ausgerollt: `git pull`, `up -d`, `caddy reload`.
- **Änderungen an `tofu/`** laufen lokal mit `tofu/run.sh apply`. Danach den State committen.

## Ersteinrichtung

### 1. Zugänge

- Hetzner Console → _Sicherheit → API-Tokens_ → Token mit **Lesen & Schreiben** erstellen.
- Eine lange Passphrase für den State erzeugen (mind. 16 Zeichen). Beides kommt in den Passwortmanager.

### 2. Schlüssel

Der Admin-Schlüssel entsteht in der Bitwarden-App und bleibt dort: neuer Eintrag vom Typ
„SSH-Schlüssel“ (ED25519) mit dem Namen `hschaletzky-ssh-admin` im Ordner `fl_hschaletzky`. In den
Einstellungen „SSH-Agent aktivieren“ einschalten und die Autorisierung auf „Immer“ stellen: Der
private Teil liegt so nie als Datei auf der Platte, und jede Benutzung braucht eine Bestätigung.
Den öffentlichen Teil aus dem Eintrag nach `tofu/keys/admin.pub` kopieren.

Die lokalen Skripte binden `scripts/admin-ssh.sh` ein und melden sich darüber am Agent an. Für den
Login von Hand in `~/.ssh/config`:

```
Host hschaletzky_com
  HostName <ipv4>
  User hannes
  IdentityFile <Pfad zum Repo>/tofu/keys/admin.pub
  IdentityAgent ~/.bitwarden-ssh-agent.sock
  IdentitiesOnly yes
```

Deploy-Schlüssel entstehen pro Repo mit `scripts/deploy-keys.sh` (siehe 5.), sobald der Server läuft. Die
öffentlichen Teile unter `tofu/keys/deploy/` nimmt cloud-init bei einem Neuaufbau automatisch mit.

### 3. Anlegen

Den Infra-Schlüsselbund anlegen und Token und Passphrase einmalig hineinlegen (siehe [Secrets](#secrets)).
`setzen` fragt verdeckt nach dem Wert, so landet nichts in der Shell-History:

```sh
scripts/schluesselbund.sh einrichten
scripts/schluesselbund.sh setzen hschaletzky-hcloud-token
scripts/schluesselbund.sh setzen hschaletzky-tofu-passphrase
scripts/schluesselbund.sh setzen hschaletzky-uptimerobot-api-key
```

`tofu/run.sh` liest beide beim Aufruf aus und reicht alle Argumente an `tofu` weiter:

```sh
tofu/run.sh init
tofu/run.sh apply
git add . && git commit -m "Infrastruktur angelegt" && git push
```

cloud-init braucht danach etwa drei Minuten. Login: `ssh hschaletzky_com`.

### 4. Nameserver bei Strato

Die Ausgabe `nameserver` bei Strato als externe Nameserver für `hschaletzky.com` eintragen. Die Zone enthält
bereits alle bisherigen Einträge (Mail, SPF, DMARC, Autodiscover, Google-Verifizierung); `hschaletzky.com` zeigt
weiterhin auf Vercel. Prüfen: `dig +short NS hschaletzky.com` und `dig +short MX hschaletzky.com`.

### 5. GitHub

In **jedem** Website-Repo und in diesem Repo: Environment `production` mit den Secrets

| Secret               | Inhalt                                         |
| -------------------- | ---------------------------------------------- |
| `DEPLOY_HOST`        | `tofu output -raw ipv4`                        |
| `DEPLOY_SSH_KEY`     | `scripts/deploy-keys.sh neu <repo> production` |
| `DEPLOY_KNOWN_HOSTS` | Ausgabe von `ssh-keyscan -t ed25519 <ipv4>`    |

`deploy-keys.sh neu` erzeugt den Schlüssel, trägt ihn auf dem Server ein, testet ihn, setzt das Secret und
löscht den privaten Teil lokal. Danach `tofu/keys/deploy/<repo>.pub` committen und für ein neues Repo die
Rechte in der Tabelle `rechte` in `scripts/deploy.sh` eintragen. Verdacht auf ein Leck: einfach `neu` erneut
aufrufen, der alte Schlüssel ist damit sofort ungültig.

Pakete auf ghcr.io sind zunächst privat. Entweder unter _Package settings → Change visibility_ auf **public** stellen
(empfohlen, die Images enthalten nichts Geheimes) oder auf dem Server einmal anmelden:
`echo <PAT mit read:packages> | sudo -u deploy docker login ghcr.io -u hannesschaletzky --password-stdin`.

### 6. hschaletzky.com umziehen

Sobald der `hschaletzky`-Container läuft (`docker compose ps`), in `tofu/terraform.tfvars`
`hschaletzky_auf_server = true` setzen und `tofu apply`. Damit zeigen A und AAAA auf den Server.

## Alltag

```sh
# Status und Logs
ssh hannes@<server> 'cd /opt/infra && docker compose ps'
ssh hannes@<server> 'cd /opt/infra && docker compose logs -f --tail=100 tischlerei'

# Rollback auf einen früheren Commit (jedes Image ist zusätzlich mit dem Git-SHA getaggt)
ssh hannes@<server> 'cd /opt/infra && TISCHLEREI_TAG=<sha> docker compose up -d tischlerei'
```

## Blog-Previews

Der Blog (privates Repo `hschaletzky-blog`) bekommt für jeden Branch außer `main` eine eigene Vorschau unter
`https://<slug>.preview.hschaletzky.com`. Der Slug ist der Branch-Name ohne `claude/`, klein, nur `a-z0-9-`,
höchstens 40 Zeichen.

- **Kein Image, keine Registry.** Der Workflow baut die Seite und schickt sie als tar über die Deploy-SSH:
  `tar -czf - -C dist . | ssh deploy@server preview <slug>`. Unveröffentlichte Entwürfe landen so nie auf ghcr.io.
- **deploy.sh** prüft den Slug, entpackt nach `previews/<slug>` (GNU tar lehnt `..` und absolute Pfade ab,
  Symlinks werden gelöscht, höchstens 200 MB, höchstens 20 Previews) und tauscht erst nach erfolgreichem
  Entpacken aus.
- **Caddy** bekommt pro Preview eine Datei `caddy/previews/<slug>.caddy` mit `import preview <slug>`, danach
  `caddy reload`. Zertifikate gibt es damit nur für Previews, die existieren: kein On-Demand-TLS, kein
  DNS-Plugin. DNS: ein Wildcard-Eintrag `*.preview`.
- Previews senden `X-Robots-Tag: noindex` und zeigen einen Vorschau-Banner.
- **Aufräumen:** Wird der Branch gelöscht (automatisch nach dem Merge), ruft der Workflow
  `preview-remove <slug>` auf.

## Secrets

Dienste mit Zugangsdaten bekommen sie als **Compose-Secrets**: Dateien unter `/opt/infra/secrets/`
(gitignored, Verzeichnis `0700`), im Container unter `/run/secrets/<name>`, gelesen über
`*_FILE`-Variablen. Sie tauchen damit weder in `docker inspect` noch in der Prozessumgebung auf,
und jeder Container sieht nur seine eigenen.

Quelle der Wahrheit ist ein **eigener macOS-Schlüsselbund** nur für diese Infrastruktur
(`~/Library/Keychains/hschaletzky-infra.keychain-db`, verwaltet mit `scripts/schluesselbund.sh`).
Er hat ein eigenes Passwort und sperrt sich nach 5 Minuten ohne Zugriff und beim Ruhezustand; macOS
fragt dann beim nächsten Zugriff nach dem Passwort. Der Anmelde-Schlüsselbund wäre dagegen offen,
solange man angemeldet ist, und jedes Programm unter dem eigenen Nutzer könnte still mitlesen. Das
Passwort des Schlüsselbunds und eine Kopie jedes Werts liegen im Passwortmanager; die Kopien legt
`sichern` an und hält sie aktuell.

**Neues Secret:** `scripts/schluesselbund.sh setzen hschaletzky-<name>` legt den Wert an und kopiert
ihn gleich nach Bitwarden (fragt nach dem Master-Passwort). Dasselbe macht `push-secrets.sh --generate`
für Passwörter, die es selbst erzeugt. Schlägt die Kopie fehl, bleibt der Wert im Schlüsselbund und
ein Hinweis nennt den Befehl zum Nachholen.

| Befehl                                       | Wirkung                                                                                |
| -------------------------------------------- | -------------------------------------------------------------------------------------- |
| `scripts/schluesselbund.sh einrichten`       | Schlüsselbund anlegen, Sperre setzen                                                   |
| `scripts/schluesselbund.sh setzen <eintrag>` | Wert anlegen oder ersetzen, danach automatisch `sichern`                               |
| `scripts/schluesselbund.sh liste`            | Namen der Einträge, keine Werte                                                        |
| `scripts/schluesselbund.sh sperren`          | sofort sperren                                                                         |
| `scripts/schluesselbund.sh sichern`          | alle Einträge nach Bitwarden kopieren (Ordner `fl_hschaletzky`, braucht `bw` und `jq`) |

`scripts/push-secrets.sh` überträgt alle Werte per
Admin-SSH, mit `--generate` erzeugt es fehlende Datenbank-Passwörter vorher. Nach einem
Server-Neuaufbau genügt ein Aufruf. Der Deploy-Schlüssel hat mit Secrets nichts zu tun.

**Wichtig:** Fehlt eine Secret-Datei, bricht `sync` ab. Secrets also immer **vor** dem Push einer
Compose-Änderung übertragen, die sie braucht.

## Bewerbungs-Pipeline (Postgres)

`hschaletzky-pipeline` ist der einzige Dienst mit Datenbank. Postgres hängt nur im internen Netz
`db`, ohne veröffentlichten Port. Zwei Rollen:

| Rolle             | Secret               | Wer                                               |
| ----------------- | -------------------- | ------------------------------------------------- |
| `pipeline`        | `pipeline_db_owner`  | Postgres-Ersteinrichtung und `pipeline-migrate`   |
| `pipeline_app`    | `pipeline_db_app`    | die App; nur Daten lesen und schreiben, kein DDL  |
| `pipeline_backup` | `pipeline_db_backup` | der Backup-Dienst; nur lesen, Sitzungen read-only |

`deploy.sh` führt vor jedem Deploy der App (und bei `sync`) `pipeline-migrate` aus: Migrationen und
Rechte der App-Rolle, idempotent. Das Passwort der App-Rolle ändern: neuen Wert in den Schlüsselbund,
`push-secrets.sh`, Deploy. Das Owner-Passwort gilt nur bei der Ersteinrichtung des Volumes; später
per `ALTER ROLE pipeline PASSWORD '...'` ändern und danach das Secret aktualisieren.

### Ersteinrichtung (Reihenfolge beachten)

1. `scripts/push-secrets.sh --generate`
2. Im Repo `hschaletzky-pipeline` das Environment `production` mit den drei `DEPLOY_*`-Secrets anlegen
   und pushen. Der Build legt das Image an; der erste Deploy-Schritt scheitert noch (Dienst nicht in
   der Allowlist), das ist erwartet.
3. Paket `hschaletzky-pipeline` auf ghcr.io auf **public** stellen, sonst scheitert jeder `sync`.
4. Dieses Repo pushen (`sync` startet Postgres, migriert, startet die App), dann
   `tofu/run.sh apply` für den DNS-Eintrag und den State committen.
5. Im Pipeline-Repo den Deploy erneut ausführen.

Anmeldung und Tokens kommen von `hschaletzky-auth` (nächster Abschnitt). Die Pipeline prüft Tokens
nur und hat keine eigenen OAuth-Zugangsdaten.

## Login für Connectoren (hschaletzky-auth)

`auth.hschaletzky.com` ist der OAuth-Server für alle MCP-Connectoren: GitHub-Login, nur für die
GitHub-IDs in `ALLOWED_GITHUB_USER_IDS`. Er stellt JWT-Access-Tokens aus, je Token für genau einen
Dienst aus `RESOURCES`. Die Dienste prüfen sie selbst gegen die öffentlichen Schlüssel
(`/api/auth/jwks`, intern über `http://hschaletzky-auth:3000` abgerufen).

Eigene Datenbank `auth-postgres` im internen Netz `auth-db`, Rollen wie bei der Pipeline
(`auth` für Migrationen, `auth_app` für die App). Sie enthält nur kurzlebigen Zustand und wird
**bewusst nicht gesichert**: Geht sie verloren, in claude.ai die Connectoren neu verbinden.

**Neuen Dienst anbinden:** URL in `RESOURCES` ergänzen (Komma-getrennt), dieses Repo pushen.

### Ersteinrichtung

1. GitHub OAuth App anlegen (_Settings → Developer settings → OAuth Apps_), Callback
   `https://auth.hschaletzky.com/api/auth/callback/github`. Client-ID und -Secret in den
   Schlüsselbund (`hschaletzky-auth-github-client-id`, `hschaletzky-auth-github-client-secret`).
2. `scripts/push-secrets.sh --generate`
3. Repo `hschaletzky-auth`: Environment `production` mit den `DEPLOY_*`-Secrets, pushen, Paket auf
   ghcr.io auf **public** stellen.
4. Dieses Repo pushen (`sync`), dann `tofu/run.sh apply` für `auth.hschaletzky.com` und den State
   committen.

## Backups

Der Dienst `backup` ([backup/](backup/)) sichert täglich um 03:00 UTC:

- die Pipeline-Datenbank (`pg_dump`, Custom-Format, mit der Rolle `pipeline_backup`)
- die SQLite-Volumes von `quarantine` und `focus` (`sqlite3 .backup`, konsistent im laufenden Betrieb)
- Plausible: Konten und Einstellungen (`pg_dump` von `plausible-db`) und die Besuche (ClickHouse, pro
  Tabelle Schema, Daten im Format Native und Zeilenzahl, als tar). Zurückspielen: Plausible frisch starten
  (die Migrationen legen das Schema an), Tabellen leeren, Daten per `INSERT … FORMAT Native` laden;
  `backup-restore.sh test` zeigt die Befehle.

Alles wird mit [age](https://age-encryption.org) für einen **öffentlichen** Schlüssel verschlüsselt
([backup/age-recipients.txt](backup/age-recipients.txt)): Der Server kann seine Backups schreiben,
aber nicht lesen. Der private Schlüssel liegt nur im Passwortmanager und im Infra-Schlüsselbund
(`hschaletzky-backup-age`). Klartext entsteht nur im RAM (tmpfs).

Ziel ist eine Hetzner Storage Box in fsn1, also nicht im Rechenzentrum des Servers
([tofu/backup.tf](tofu/backup.tf)):

| Ebene                         | Aufbewahrung | Wer kann löschen                                         |
| ----------------------------- | ------------ | -------------------------------------------------------- |
| `backups/daily/<Zeitpunkt>/`  | 30 Tage      | der Backup-Dienst (Unterkonto, nur aus dem Hetzner-Netz) |
| Snapshots der Box (04:00 UTC) | 10 Tage      | nur über die Hetzner-API, nicht vom Server aus           |

Wird der Server übernommen und `backups/` geleert, bleiben die Snapshots. Nach jedem erfolgreichen
Lauf schreibt der Dienst einen Zeitstempel; `https://pipeline.hschaletzky.com/health` zeigt dessen
Alter (`backup.ageHours`). Liegt es über 26 Stunden, ist ein Lauf ausgefallen.

```sh
scripts/backup-restore.sh list          # Stände auf der Box
scripts/backup-restore.sh test          # Restore-Test: neuester Stand in Wegwerf-Postgres/-ClickHouse
scripts/backup-restore.sh fetch [STAND] # entschlüsselt nach ~/hschaletzky-restore/<STAND>/

# Auf dem Server: sofort sichern, Logs
docker compose run --rm backup now
docker compose logs backup
```

**Ernstfall Pipeline:** `fetch`, dann `pipeline.dump` auf den Server kopieren und mit
`docker compose exec -T postgres pg_restore -U pipeline -d pipeline --clean --if-exists < pipeline.dump`
einspielen, danach `deploy.sh sync` (setzt Rollen und Rechte neu). SQLite: App stoppen, Datei ins
Volume kopieren (Eigentümer 1000), `-wal`/`-shm` daneben löschen, App starten.

### Ersteinrichtung

1. `tofu/run.sh apply` (Storage Box, Unterkonto, Snapshot-Plan)
2. age-Schlüssel erzeugen: privater Teil in Passwortmanager und Infra-Schlüsselbund
   (`hschaletzky-backup-age`), öffentlicher Teil nach `backup/age-recipients.txt`
3. `scripts/push-secrets.sh --generate` (Passwort der Backup-Rolle)
4. `scripts/backup-ssh-key.sh` (Schlüssel auf dem Server erzeugen, beim Unterkonto hinterlegen)
5. Pipeline-Version mit Backup-Rolle deployen, dann dieses Repo pushen (`sync`)
6. Auf dem Server `docker compose run --rm backup now`, am Mac `scripts/backup-restore.sh test`

Nach einem Server-Neuaufbau: Schritte 3–5.

## Neue Website hinzufügen

1. Dockerfile und `deploy.yml` in das neue Repo (Vorlage: `tischlerei-mustermann`), der letzte Schritt lautet `deploy <name>`
2. Dienst in `compose.yml`, Domain in `caddy/Caddyfile`, Name in die Allowlist von `scripts/deploy.sh`
3. DNS-Eintrag in `tofu/dns.tf`, `tofu/run.sh apply`, State committen, pushen, fertig
