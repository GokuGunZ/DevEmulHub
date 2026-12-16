# DevEmulHub

**Developer Emulator Hub**: un'unica finestra desktop per provare le tue app in
sviluppo, con più branch affiancati e senza emulatore.

*A local Windows hub that builds several branches of your Flutter apps for the
web and keeps each one with its own session. Interface and docs are in Italian.*

Scegli un branch, l'hub lo compila per il web e lo apre. Ogni branch ha la sua
build, il suo login e la sua cache, che restano tra un avvio e l'altro: puoi
tenere `main` stabile accanto a `test` e a una feature, passando dall'uno
all'altro con un clic.

- **Branch affiancati**: quelli aperti restano caricati mentre passi a un altro.
- **Avviso di nuovi commit**, con aggiornamento in un clic.
- **Nessun impatto sul tuo repository**: l'hub lavora su una copia propria.
- **Solo in locale**: le app sono servite su `localhost`, non in rete.

## Requisiti

- Windows 10 o 11
- [Git](https://git-scm.com/download/win)
- [Flutter](https://docs.flutter.dev/get-started/install/windows), che include
  Dart, disponibile nel `PATH`
- [Google Chrome](https://www.google.com/chrome/)

L'app da provare deve supportare il web: `flutter build web` deve riuscire.

## Guida introduttiva

### 1. Installa

```powershell
git clone https://github.com/GokuGunZ/DevEmulHub.git
cd DevEmulHub
powershell -ExecutionPolicy Bypass -File install.ps1
```

Lo script compila l'hub nella cartella dati `%USERPROFILE%\DevEmulHub` e crea il
collegamento **DevEmulHub** sul desktop.

### 2. Configura un progetto

Nella cartella dati trovi `projects.example.json`. Copialo come `projects.json`
e lascia solo i tuoi progetti, ad esempio:

```json
[
  {
    "id": "my-app",
    "name": "My App",
    "type": "flutter",
    "source": "https://github.com/utente/my-app.git"
  }
]
```

| Campo | Obbligatorio | Significato |
|---|---|---|
| `id` | sì | Identificativo univoco: lettere minuscole, numeri e trattini. Non cambiarlo dopo, o l'hub lo tratta come un progetto nuovo. |
| `name` | no | Nome mostrato nell'hub. |
| `type` | sì | Tecnologia del progetto. Per ora solo `flutter`. |
| `source` | sì | URL Git oppure cartella di un repository locale. |
| `files` | no | File esclusi da Git ma necessari alla build, come `.env`: percorso nel progetto → file di origine sul tuo PC. |

Nei percorsi usa `/`, oppure `\\`. Il file viene letto all'avvio: dopo una
modifica chiudi e riapri l'hub.

**URL o cartella locale?** Con un URL vedi i branch pubblicati. Con una cartella
vedi anche i branch che esistono solo sul tuo PC. In entrambi i casi viene
compilato solo ciò che è committato. Per i repository privati servono credenziali
Git già salvate sul PC.

### 3. Apri il primo branch

1. Avvia **DevEmulHub** dal desktop.
2. Premi **+ Branch** accanto al progetto e scegli un branch.
3. Attendi la build: richiede qualche minuto, e il log è visibile mentre procede.

L'app si apre da sola. Quando arrivano nuovi commit compare un avviso: premi
**Aggiorna** per ricompilare. La versione precedente resta usabile durante la
build, e anche se fallisce.

## Da sapere

- **I dati remoti non sono isolati.** Due branch che usano lo stesso database
  scrivono sugli stessi dati.
- **La build esegue il codice del branch** sul tuo PC: aggiungi solo repository
  di cui ti fidi.
- **I file indicati in `files` possono finire nella build**, se l'app li include
  tra i suoi asset. Non condividere la cartella dati.
- **È una versione web**: plugin nativi, notifiche e accesso ai file possono
  comportarsi diversamente rispetto a un telefono.

## Problemi comuni

| Problema | Soluzione |
|---|---|
| "La porta ... è occupata o riservata da Windows" all'avvio | Chiudi il programma che la occupa, oppure reinstalla l'hub su un'altra porta: `install.ps1 -Port 9800`. I branch già aggiunti tengono la loro. |
| "Porta ... occupata o riservata" su un branch | Windows riserva blocchi di porte che cambiano nel tempo: riavvia il PC. Vedi quelli attuali con `netsh interface ipv4 show excludedportrange protocol=tcp`. |
| "File mancante" durante la build | Controlla i percorsi in `files`. |
| La build fallisce | Leggi il log, poi prova `flutter build web` su quel branch nel tuo progetto. |
| Un branch non compare | Premi **Controlla**. Con un URL, verifica che sia stato pubblicato. |
| L'installazione non riesce ad aggiornare | Chiudi l'hub e ripeti `install.ps1`. |

Per **aggiornare** l'hub: `git pull`, poi di nuovo `install.ps1`. Progetti, build
e sessioni restano. Per **disinstallarlo** elimina il collegamento e la cartella
dati.

## Come funziona

Nella cartella dati:

| Percorso | Contenuto |
|---|---|
| `projects.json` | I tuoi progetti |
| `state.json` | Versioni installate, gestito dall'hub |
| `repos\` | Copie Git dell'hub; l'origine viene solo letta |
| `work\` | Checkout usato per le build, una alla volta |
| `builds\` | Build pronte |
| `chrome-profile\` | Sessioni e cache |

Ogni branch ha una porta fissa di `localhost`. Il browser separa i dati per
indirizzo, quindi ognuno conserva i propri, anche se lo rimuovi e lo aggiungi di
nuovo.

## Sviluppo

```powershell
dart pub get
dart run bin/devemulhub.dart --no-browser
```

Poi apri `http://localhost:8800`. Con `--root=CARTELLA` e `--port=N` puoi usare
dati e porte separati da quelli dell'hub installato.

Il server è in Dart, senza dipendenze; l'interfaccia in `web/` è HTML, CSS e
JavaScript senza passaggi di build. Per supportare un'altra tecnologia, aggiungi
un `ProjectType` in `lib/src/project_type.dart`.

### Idee per le prossime versioni

- Aggiungere un progetto dall'interfaccia, incollando l'URL
- Creare da un branch un'app dedicata, con la sua icona
- Supportare altre tecnologie oltre a Flutter

## Licenza

Distribuito con licenza [MIT](LICENSE).
