# Nesos

*Nesos* (νῆσος) in greco antico significa "isola": trasforma il notch del MacBook in una Dynamic Island.

## Installare
1. Scarica `Nesos.zip` dall'ultima [release](https://github.com/kristianrama/nesos/releases/latest) e spostala in **Applicazioni**.
2. Al primo avvio macOS avvisa che lo sviluppatore non è identificato (l'app non è notarizzata da Apple):
   click destro su Nesos › **Apri**, oppure Impostazioni di Sistema › Privacy e sicurezza › **Apri comunque**.
3. Concedi i permessi man mano che servono (tabella più sotto). Gli aggiornamenti arrivano da soli, sempre con conferma.

Serve un Mac con notch e macOS 14 o successivo; il vetro Liquid Glass richiede macOS 26.

## Cosa fa (v0.7)
- **Riposo**: invisibile, coincide col notch.
- **Musica in riproduzione** (Musica o Spotify): il notch si allarga con copertina ed equalizzatore colorati col tono della copertina.
- **Controlli musica**: casuale, indietro, play/pausa, avanti, ripeti (in Musica: spento → tutta la coda → un brano). Accesi prendono il colore della copertina.
- **Musica dai browser**: YouTube e SoundCloud in Safari, Chrome, Brave ed Edge, con copertina e controlli. Disattivabile dal click destro.
- **Timer e pomodoro**: conto alla rovescia nel notch (anello + tempo), nell'isola espansa timer grande con pausa/stop, suono e avviso a fine fase. Click destro › Timer, oppure il pulsante "Focus 25′".
- **Alimentatore collegato**: per 3 secondi fulmine pulsante + percentuale.
- **Custodia delle AirPods aperta** (vicino al Mac): animazione con modello e batterie, come sull'iPhone. Disattivabile dal click destro.
- **AirPods/cuffie Bluetooth collegate**: l'isola scende con icona animata, nome e anelli di batteria (sinistro, destro, custodia).
- **Evento tra meno di 10 minuti**: icona calendario + conto alla rovescia.
- **Hover sul notch**: si espande; da chiusa l'isola è nera, aperta il nero sfuma in vetro Liquid Glass trasparente con un velo arancione Golden Gate sul fondo (regolabile in Impostazioni › Generale › Vetro). Dentro trovi
  - a sinistra: brano, barra di avanzamento fluida, controlli (oppure orologio grande);
  - a destra: meteo, settimana centrata su oggi (oggi grande nel colore di sistema, gli altri giorni che sfumano), prossimo evento.
- **Impostazioni**: dall'icona nella barra dei menu (o click destro sull'isola › Impostazioni…). Sezioni: Generale, Musica, Timer e pomodoro, AirPods, HUD, Meteo e calendario.
- **HUD di volume e luminosità** (attivabile in Impostazioni › HUD): i tasti F1/F2, F10, F11/F12 mostrano livello e percentuale nel notch al posto del riquadro di sistema. Serve il permesso Accessibilità.
- **Aggiornamenti con conferma**, come CleonPDF: Nesos controlla le release su GitHub e chiede sempre prima di installare.

### Musica dai browser: impostazione da attivare una volta
I browser eseguono JavaScript da AppleScript solo se lo consenti:
- **Safari**: Impostazioni › Avanzate › "Mostra funzionalità per sviluppatori web", poi menu Sviluppo › **Consenti JavaScript dagli Apple Event**.
- **Chrome / Brave / Edge**: menu Visualizza › Sviluppatore › **Consenti JavaScript dagli Apple Event**.

Nesos legge solo le schede di youtube.com e soundcloud.com (l'indirizzo delle altre schede viene confrontato e scartato, mai salvato).

### Durate del pomodoro
```bash
defaults write com.kristianrama.nesos focusMinutes -int 25
defaults write com.kristianrama.nesos shortBreakMinutes -int 5
defaults write com.kristianrama.nesos longBreakMinutes -int 15
```

## Aggiornamenti e release
Nesos legge `https://api.github.com/repos/kristianrama/nesos/releases/latest`. **Con il repo privato GitHub risponde 404**
e l'aggiornamento automatico non trova nulla: serve un repo pubblico (come CleonPDF).

Per pubblicare una versione:
1. aumenta `CFBundleShortVersionString` in `Resources/Info.plist` e fai il commit;
2. `./release.sh` compila, crea `Nesos.zip` + `Nesos.zip.sha256`, chiede conferma, poi crea tag e release con `gh`.

Prima di installare, Nesos verifica: SHA-256 dello zip, identificativo e versione dell'app, firma valida e
**stesso firmatario** dell'app attuale (con il certificato `Nesos Dev` gli aggiornamenti arrivano firmati come le tue build).
L'app viene sostituita dove si trova: conviene tenerla in `/Applications`.

## Compilare
Serve Xcode o i Command Line Tools (`xcode-select --install`).

```bash
cd Nesos
./build.sh      # crea ~/Library/Caches/Nesos/build.noindex/Nesos.app (fuori da iCloud e da Spotlight)
./install.sh    # la copia in /Applications e la riapre
```

## Permessi richiesti
| Permesso | Perché |
|---|---|
| Automazione → Musica / Spotify / browser | leggere il brano e play/pausa/avanti/indietro |
| Calendari | leggere gli eventi (sola lettura, resta in locale) |
| Posizione | meteo; le coordinate sono arrotondate a ~1 km prima di inviarle |
| Accessibilità | solo se attivi l'HUD: intercettare i tasti volume e luminosità |
| Bluetooth | riconoscere l'apertura della custodia delle AirPods (solo ascolto, nessuna connessione) |

### Permessi che restano tra una build e l'altra
Con la firma ad-hoc ogni build è un'app "nuova" per macOS, che richiede i permessi.
Crea una volta un certificato di firma personale (resta solo nel tuo portachiavi):
Accesso Portachiavi › menu Accesso Portachiavi › Assistente Certificato › Crea un certificato…
Nome `Nesos Dev`, Tipo identità "Radice autofirmata", Tipo certificato "Firma codice".
Da lì in poi `build.sh` lo usa da solo.
Se un permesso è finito in uno stato strano:
```bash
tccutil reset AppleEvents com.kristianrama.nesos
tccutil reset Calendar com.kristianrama.nesos
```

### Meteo senza dare la posizione
```bash
defaults write com.kristianrama.nesos weatherLat -float 41.90
defaults write com.kristianrama.nesos weatherLon -float 12.50
defaults write com.kristianrama.nesos weatherPlace "Roma"
```

## Traffico di rete (tutto qui)
- `api.open-meteo.com`: meteo ogni 30 minuti (coordinate arrotondate).
- Geocoding Apple (`CLGeocoder`): nome della città dalla posizione, o coordinate della città fissa.
- `api.github.com` e `github.com`: controllo aggiornamenti (all'avvio e una volta al giorno, disattivabile) e download dopo la tua conferma.
- URL della copertina Spotify (`i.scdn.co`), solo con Spotify.
- Copertina dei video dai browser (`i.ytimg.com`, `i1.sndcdn.com` e simili), solo con musica dal browser.

Verifica: `grep -rn "URLSession\|CLGeocoder\|NSAppleScript\|EKEventStore\|IOPS\|CGEvent.tapCreate\|Process()" Sources/`

## Processi esterni
- `/usr/bin/ditto`, `/usr/bin/codesign`: solo durante un aggiornamento che hai confermato (estrazione e verifica della firma).
- `/usr/bin/osascript`: solo come riserva, se il motore AppleScript interno non riesce a compilare gli script.
- `/usr/sbin/system_profiler SPBluetoothDataType -json`: lanciato solo alla connessione di cuffie Bluetooth, per leggere le batterie.

## Debug
```bash
log stream --predicate 'process == "Nesos"' --level info
```

## Limiti noti
- HUD luminosità: usa DisplayServices, un framework privato di Apple caricato a runtime. Se un aggiornamento di macOS lo cambia, i tasti luminosità tornano al riquadro di sistema.
- Apertura custodia: il segnale Bluetooth non dice di chi sono le AirPods. Scatta solo con segnale molto forte (circa mezzo metro), ma accanto a qualcuno può scattare per le sue. Il formato non è documentato da Apple.
- Musica solo da Musica e Spotify (`MediaRemote` è bloccato per le app di terze parti da macOS 15.4).
- Niente HUD di volume/luminosità.
- L'animazione AirPods parte quando il Mac passa l'audio alle cuffie: se si collegano all'iPhone e non al Mac, non scatta.
