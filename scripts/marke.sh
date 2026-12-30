#!/usr/bin/env bash
# Alles, was dieses Infra-Repo von den anderen unterscheidet. schluesselbund.sh, deploy-keys.sh und admin-ssh.sh
# sind in allen Infra-Repos gleich und lesen die Werte hier. Keine Geheimnisse.
# shellcheck disable=SC2034  # wird von den einbindenden Skripten benutzt

# Name des Repos und des Schlüsselbunds (~/Library/Keychains/<name>.keychain-db)
INFRA_NAME=hschaletzky-infra
# GitHub-Organisation der Repos, die deployen dürfen
GITHUB_ORG=hschaletzky
# Ordner für die Kopie des Schlüsselbunds
BITWARDEN_ORDNER=fl_hschaletzky
# So beginnen die Einträge im Schlüsselbund; andere Namen gehen auch, dann kommt ein Hinweis mit EINTRAG_FORM
EINTRAG_PRAEFIXE=(hschaletzky-)
EINTRAG_FORM="'hschaletzky-<bereich>-<name>'"
