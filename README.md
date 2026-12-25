# Mac Optimizer

App per macOS 10.15 Catalina (e successivi) per far girare meglio Roblox su Mac con poca potenza.

## Scaricarla
1. Su GitHub apri **Actions → Compila app** e scegli l'ultima esecuzione riuscita.
2. In **Artifacts** scarica `MacOptimizer` ed estrai due volte (lo zip di GitHub contiene quello dell'app).
3. Sposta **Mac Optimizer** in Applicazioni.
4. La prima volta: **tasto destro → Apri → Apri**. L'app non è notarizzata da Apple, quindi il doppio clic viene bloccato.

## Compilarla sul Mac
Con i Command Line Tools di Xcode 12: `./build.sh`

## Cosa fa
- **Dashboard**: RAM, pressione memoria, swap, CPU, disco (SSD o HDD), temperatura.
- **Gioco e Roblox**: chiude le app scelte, avvia Roblox, tiene acceso lo schermo, test del ping, consigli grafici.
- **Processi**: mostra chi usa più RAM e permette di chiuderlo.
- **Fluidità**: riduce le animazioni di macOS, con ripristino dei valori precedenti.
- **Pulizia**: cache, log, file di Roblox, Cestino.
- **Avvio**: disattiva e riattiva i LaunchAgents.
- **Avanzate**: Spotlight, Time Machine, purge, GPU dedicata (richiedono la password).

## Cosa aspettarsi
Nessuna app aggiunge RAM o potenza. Il guadagno viene dal liberare risorse e abbassare la grafica di Roblox. Un SSD e più RAM contano più di qualsiasi software.

Spotlight, Time Machine e GPU restano come li imposti anche dopo aver chiuso l'app: ricordati di ripristinarli.
