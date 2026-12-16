# Nesos

*Nesos* (νῆσος) in greco antico significa "isola": trasforma il notch del MacBook in una Dynamic Island.

## Cosa fa (v0.4)
- **Riposo**: invisibile, coincide col notch.
- **Musica in riproduzione** (Musica o Spotify): il notch si allarga con copertina ed equalizzatore colorati col tono della copertina.
- **Alimentatore collegato**: per 3 secondi fulmine pulsante + percentuale.
- **Custodia delle AirPods aperta** (vicino al Mac): animazione con modello e batterie, come sull'iPhone. Disattivabile dal click destro.
- **AirPods/cuffie Bluetooth collegate**: l'isola scende con icona animata, nome e anelli di batteria (sinistro, destro, custodia).
- **Evento tra meno di 10 minuti**: icona calendario + conto alla rovescia.
- **Hover sul notch**: si espande con
  - a sinistra: brano, barra di avanzamento fluida, controlli (oppure orologio grande);
  - a destra: meteo, settimana con i giorni che hanno eventi, prossimo evento.
- **Click destro sull'isola espansa**: "Avvia al login" ed "Esci".

## Compilare
Serve Xcode o i Command Line Tools (`xcode-select --install`).

```bash
cd Nesos
./build.sh
open build/Nesos.app
```

## Permessi richiesti
| Permesso | Perché |
|---|---|
| Automazione → Musica / Spotify | leggere il brano e play/pausa/avanti/indietro |
| Calendari | leggere gli eventi (sola lettura, resta in locale) |
| Posizione | meteo; le coordinate sono arrotondate a ~1 km prima di inviarle |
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
- Geocoding Apple (`CLGeocoder`): nome della città, solo se usi la posizione.
- URL della copertina Spotify (`i.scdn.co`), solo con Spotify.

Verifica: `grep -rn "URLSession\|CLGeocoder\|NSAppleScript\|EKEventStore\|IOPS" Sources/`

## Processi esterni
- `/usr/bin/osascript`: solo come riserva, se il motore AppleScript interno non riesce a compilare gli script.
- `/usr/sbin/system_profiler SPBluetoothDataType -json`: lanciato solo alla connessione di cuffie Bluetooth, per leggere le batterie.

## Debug
```bash
log stream --predicate 'process == "Nesos"' --level info
```

## Limiti noti
- Apertura custodia: il segnale Bluetooth non dice di chi sono le AirPods. Scatta solo con segnale molto forte (circa mezzo metro), ma accanto a qualcuno può scattare per le sue. Il formato non è documentato da Apple.
- Musica solo da Musica e Spotify (`MediaRemote` è bloccato per le app di terze parti da macOS 15.4).
- Niente HUD di volume/luminosità.
- L'animazione AirPods parte quando il Mac passa l'audio alle cuffie: se si collegano all'iPhone e non al Mac, non scatta.
