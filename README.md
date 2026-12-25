# Mac Optimizer

App per macOS 10.15 Catalina (e successivi) per far girare meglio Roblox su Mac con poca potenza.

## Scaricarla
1. Scarica [MacOptimizer.dmg](https://github.com/joscuola11-gif/Mac-Optimizer/releases/download/v1.4/MacOptimizer.dmg).
2. Apri il DMG e trascina **Mac Optimizer** in Applicazioni.
3. La prima volta: **tasto destro → Apri → Apri**. L'app non è notarizzata da Apple, quindi il doppio clic viene bloccato.

## Windows
Scarica [PCOptimizer.exe](https://github.com/joscuola11-gif/Mac-Optimizer/releases/download/v1.4/PCOptimizer.exe) (Windows 10 e 11, nessuna installazione). L'app non è firmata: se compare SmartScreen scegli **Ulteriori informazioni → Esegui comunque**.

Ha dashboard, monitor con barretta in gioco, Modalità gioco, processi, fluidità, pulizia, avvio automatico e il controllo del Mac. Non include l'emulatore Android.

## Controllare il Mac dal PC
1. Sul Mac: **Controllo remoto** → accendi, e dai i permessi Registrazione schermo e Accessibilità (poi riapri l'app).
2. Sul PC: **Controllo remoto** → scrivi indirizzo e codice → **Collegati**.

Il controllo è spento a ogni avvio, il codice cambia ogni volta, la connessione è cifrata (AES-256 con HMAC), funziona solo in rete locale o VPN, e sul Mac resta un avviso rosso con il pulsante **Interrompi**. Dopo 5 codici sbagliati si spegne.

## Compilarla sul Mac
Con i Command Line Tools di Xcode 12: `./build.sh`

## Cosa fa
- **Dashboard**: RAM, pressione memoria, swap, CPU, disco (SSD o HDD), temperatura.
- **Monitor**: grafici di CPU, RAM e temperatura, con una barretta in alto al centro che compare quando apri Roblox.
- **Gioco e Roblox**: chiude le app scelte, avvia Roblox, tiene acceso lo schermo, test del ping, consigli grafici.
- **Android 10**: scarica l'emulatore ufficiale di Google e crea un solo dispositivo con Play Store. Pesante: consigliati almeno 8 GB di RAM.
- **Processi**: mostra chi usa più RAM e permette di chiuderlo.
- **Fluidità**: riduce le animazioni di macOS, con ripristino dei valori precedenti.
- **Pulizia**: cache, log, file di Roblox, Cestino.
- **Avvio**: disattiva e riattiva i LaunchAgents.
- **Avanzate**: Spotlight, Time Machine, purge, GPU dedicata (richiedono la password).

## Cosa aspettarsi
Nessuna app aggiunge RAM o potenza. Il guadagno viene dal liberare risorse e abbassare la grafica di Roblox. Un SSD e più RAM contano più di qualsiasi software.

Spotlight, Time Machine e GPU restano come li imposti anche dopo aver chiuso l'app: ricordati di ripristinarli.
