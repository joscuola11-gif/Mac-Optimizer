using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

namespace PCOptimizer
{
    public static class Program
    {
        [STAThread]
        public static void Main(string[] args)
        {
            var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
            app.Resources.MergedDictionaries.Add(Ui.Resources);
            app.DispatcherUnhandledException += (s, e) =>
            {
                MessageBox.Show(e.Exception.Message, "PC Optimizer");
                e.Handled = true;
            };
            var window = new MainWindow();
            // Va detto esplicitamente: la barretta viene creata prima e altrimenti risulterebbe lei la principale.
            app.MainWindow = window;
            // Usato solo in CI: salva un'immagine di ogni pagina.
            if (args.Length == 2 && args[0] == "--snapshot") window.Snapshot(args[1]);
            else app.Run(window);
        }
    }

    public sealed class MainWindow : Window
    {
        private readonly StackPanel page = new StackPanel { Margin = new Thickness(24, 0, 24, 8) };
        private readonly TextBlock heading = Ui.Label("", 24, Ui.TextMain, true);
        private readonly TextBlock message = Ui.Label("", 12);
        private readonly List<RadioButton> nav = new List<RadioButton>();
        private readonly List<double> cpuHistory = new List<double>(), ramHistory = new List<double>();
        private readonly List<CleanCategory> categories = CleanCategory.Defaults();
        private readonly HashSet<int> skipped = new HashSet<int>(), chosen = new HashSet<int>();
        private readonly Overlay overlay = new Overlay();
        private double cpu, ramUsed, ramTotal = 1;
        private bool robloxWasRunning, keepAwake;
        private Action tick = () => { };

        private readonly Dictionary<string, Action> pages;

        public MainWindow()
        {
            Title = "PC Optimizer";
            Width = 980;
            Height = 700;
            MinWidth = 860;
            MinHeight = 600;
            Background = Ui.Background;
            FontFamily = new FontFamily("Segoe UI");
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Resources.MergedDictionaries.Add(Ui.Resources);

            pages = new Dictionary<string, Action>
            {
                { "Dashboard", Dashboard }, { "Monitor", Monitor }, { "Gioco e Roblox", Game },
                { "Controllo remoto", Remote }, { "Processi", Processes }, { "Fluidità", Fluidity },
                { "Pulizia", Cleaning }, { "Avvio", StartupPage }
            };

            var side = new StackPanel { Margin = new Thickness(10, 20, 10, 0) };
            var brand = Ui.Label("PC Optimizer", 17, Ui.TextMain, true);
            brand.Margin = new Thickness(12, 0, 0, 16);
            side.Children.Add(brand);
            foreach (var entry in pages)
            {
                var name = entry.Key;
                var item = new RadioButton { Content = name, Style = (Style)Ui.Resources["Nav"] };
                item.Checked += (s, e) => Show(name);
                nav.Add(item);
                side.Children.Add(item);
            }

            heading.Margin = new Thickness(24, 22, 24, 14);
            message.Margin = new Thickness(12, 8, 12, 8);
            var main = new DockPanel();
            DockPanel.SetDock(heading, Dock.Top);
            var footer = new Border { Background = Ui.Sidebar, Child = message };
            DockPanel.SetDock(footer, Dock.Bottom);
            main.Children.Add(heading);
            main.Children.Add(footer);
            main.Children.Add(new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Content = page });

            var root = new DockPanel();
            var sidebar = new Border { Background = Ui.Sidebar, Width = 190, Child = side };
            root.Children.Add(sidebar);
            root.Children.Add(main);
            Content = root;

            Sample();
            nav[0].IsChecked = true;
            var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
            timer.Tick += (s, e) => Sample();
            timer.Start();
            Closed += (s, e) => overlay.Close();
        }

        private void Sample()
        {
            cpu = Metrics.Cpu();
            Metrics.Memory(out ramUsed, out ramTotal);
            Push(cpuHistory, cpu);
            Push(ramHistory, ramUsed / ramTotal);
            overlay.Set(cpu, ramUsed / ramTotal);
            bool roblox = Games.RobloxRunning;
            if (roblox != robloxWasRunning && Overlay.Automatic)
            {
                if (roblox) overlay.Show(); else overlay.Hide();
            }
            robloxWasRunning = roblox;
            tick();
        }

        private static void Push(List<double> list, double value)
        {
            list.Add(value);
            if (list.Count > 60) list.RemoveAt(0);
        }

        private void Show(string name)
        {
            heading.Text = name;
            page.Children.Clear();
            message.Text = "";
            tick = () => { };
            pages[name]();
        }

        private void Add(string title, params UIElement[] children) { page.Children.Add(Ui.Card(title, children)); }

        private bool Confirm(string question)
        {
            return MessageBox.Show(this, question, "PC Optimizer", MessageBoxButton.OKCancel) == MessageBoxResult.OK;
        }

        private void Dashboard()
        {
            var grid = new Grid { Margin = new Thickness(0) };
            var rings = new Ring[3];
            var captions = new TextBlock[3];
            var titles = new[] { "Memoria RAM", "Processore", "Disco" };
            for (int i = 0; i < 3; i++)
            {
                grid.ColumnDefinitions.Add(new ColumnDefinition());
                rings[i] = new Ring();
                captions[i] = Ui.Label("", 12, Ui.TextDim);
                captions[i].HorizontalAlignment = HorizontalAlignment.Center;
                captions[i].Margin = new Thickness(0, 10, 0, 0);
                var card = Ui.Card(titles[i], rings[i], captions[i]);
                card.Margin = new Thickness(i == 0 ? 0 : 8, 0, i == 2 ? 0 : 8, 16);
                Grid.SetColumn(card, i);
                grid.Children.Add(card);
            }
            page.Children.Add(grid);
            Action update = () =>
            {
                double free, total;
                Metrics.Disk(out free, out total);
                rings[0].Set(ramUsed / ramTotal);
                rings[1].Set(cpu);
                rings[2].Set(1 - free / total);
                captions[0].Text = (int)(100 * ramUsed / ramTotal) + "% — " + Metrics.Bytes(ramUsed) + " di " + Metrics.Bytes(ramTotal);
                captions[1].Text = (int)(cpu * 100) + "% di carico";
                captions[2].Text = Metrics.Bytes(free) + " liberi";
            };
            update();
            tick = update;
            Add("Il tuo PC",
                Ui.Row("Processore", Metrics.CpuName(), null),
                Ui.Row("Sistema", Environment.OSVersion.VersionString, null),
                Ui.Row("Core logici", Environment.ProcessorCount.ToString(), null));
        }

        private void Monitor()
        {
            var cpuText = Ui.Label("", 13);
            var ramText = Ui.Label("", 13);
            var cpuChart = new Chart(cpuHistory, Ui.Accent);
            var ramChart = new Chart(ramHistory, Ui.Accent2);
            Add("Barretta in gioco",
                Ui.Row("Mostrala quando apri Roblox", "In alto al centro. Lascia PC Optimizer aperto o ridotto a icona.",
                       Ui.Switch(Overlay.Automatic, on =>
                       {
                           Overlay.Automatic = on;
                           if (on && Games.RobloxRunning) overlay.Show();
                       })),
                Ui.Buttons(Ui.Button("Mostra / nascondi ora", () => { if (overlay.IsVisible) overlay.Hide(); else overlay.Show(); })),
                Ui.Note("Per gli FPS attiva le statistiche sulle prestazioni dentro Roblox. La temperatura non è inclusa: su Windows servirebbe un driver."));
            Add("CPU", cpuText, cpuChart);
            Add("RAM", ramText, ramChart);
            Action update = () =>
            {
                cpuText.Text = (int)(cpu * 100) + "%";
                ramText.Text = (int)(100 * ramUsed / ramTotal) + "%";
                cpuChart.InvalidateVisual();
                ramChart.InvalidateVisual();
            };
            update();
            tick = update;
        }

        private void Game()
        {
            var rows = new List<UIElement> { Ui.Note("Chiude con garbo le app selezionate, tiene acceso lo schermo e avvia Roblox. Alcune (come Discord) si riducono nell'area di notifica.") };
            var apps = Games.OpenApps();
            Func<Process, bool> selected = p => chosen.Contains(p.Id) || (Games.IsHeavy(p) && !skipped.Contains(p.Id));
            foreach (var app in apps)
            {
                var current = app;
                rows.Add(Ui.Row(app.ProcessName, "", Ui.Switch(selected(app), on =>
                {
                    if (on) { chosen.Add(current.Id); skipped.Remove(current.Id); }
                    else { skipped.Add(current.Id); chosen.Remove(current.Id); }
                })));
            }
            rows.Add(Ui.Buttons(Ui.Button("Avvia Modalità gioco", () =>
            {
                var close = apps.Where(selected).ToList();
                if (!Confirm("Chiuderò " + close.Count + " app. Salva il lavoro aperto.")) return;
                foreach (var p in close) try { p.CloseMainWindow(); } catch (InvalidOperationException) { }
                KeepAwake(true);
                bool started = Games.LaunchRoblox();
                Show("Gioco e Roblox");
                message.Text = started ? "Roblox è in avvio." : "Roblox non è installato.";
            }), Ui.Button("Aggiorna elenco", () => Show("Gioco e Roblox"), true)));
            Add("Modalità gioco", rows.ToArray());

            Add("Alimentazione",
                Ui.Row("Prestazioni elevate", "Più FPS sui portatili, più consumo.", Ui.Switch(Games.PowerBoosted, on =>
                {
                    message.Text = Games.SetPower(on) ? "Piano energetico aggiornato." : "Questo PC non permette di cambiare piano.";
                })),
                Ui.Row("Schermo sempre acceso", "", Ui.Switch(keepAwake, KeepAwake)));

            var ping = Ui.Note("Il lag di rete non dipende dal PC.");
            Add("Connessione", ping, Ui.Buttons(Ui.Button("Prova il ping", async () =>
            {
                ping.Text = "Test in corso…";
                try
                {
                    var reply = await new Ping().SendPingAsync("www.roblox.com", 4000);
                    ping.Text = reply.Status == IPStatus.Success ? "Ping " + reply.RoundtripTime + " ms" : "Nessuna risposta.";
                }
                catch (Exception) { ping.Text = "Nessuna risposta."; }
            }, true)));
        }

        private void KeepAwake(bool on)
        {
            keepAwake = on;
            Native.SetThreadExecutionState(on ? 0x80000003u : 0x80000000u);
        }

        private void Remote()
        {
            const string key = @"HKEY_CURRENT_USER\Software\PCOptimizer";
            var address = new TextBox { Text = Registry.GetValue(key, "MacAddress", "") as string ?? "", Width = 260, HorizontalAlignment = HorizontalAlignment.Left };
            var code = new TextBox { Width = 260, HorizontalAlignment = HorizontalAlignment.Left, CharacterCasing = CharacterCasing.Upper };
            var status = Ui.Note("");
            Button connect = null;
            connect = Ui.Button("Collegati al Mac", async () =>
            {
                var host = address.Text.Trim();
                var secret = code.Text;
                if (host.Length == 0 || secret.Trim().Length < 8) { status.Text = "Scrivi indirizzo e codice."; return; }
                connect.IsEnabled = false;
                status.Text = "Collegamento…";
                var client = new RemoteClient();
                try
                {
                    await Task.Run(() => client.Connect(host, 5959, secret));
                    Registry.SetValue(key, "MacAddress", host);
                    status.Text = "Collegato.";
                    code.Text = "";
                    new RemoteWindow(client, host).Show();
                }
                catch (Exception e)
                {
                    client.Dispose();
                    status.Text = "Non riuscito: " + (e is AggregateException ? e.InnerException.Message : e.Message);
                }
                connect.IsEnabled = true;
            });
            Add("Controlla il tuo Mac",
                Ui.Note("Sul Mac apri Mac Optimizer → Controllo remoto e accendilo. Qui scrivi quello che vedi lì."),
                Ui.Note("Indirizzo del Mac (per esempio 192.168.1.20)"), address,
                Ui.Note("Codice"), code, Ui.Buttons(connect), status);
            Add("Note",
                Ui.Note("Mac e PC devono essere sulla stessa rete (o sulla stessa VPN, per esempio Tailscale). La connessione è cifrata."),
                Ui.Note("Con “Ctrl = Cmd” acceso, Ctrl+C e Ctrl+V funzionano come su Windows. I simboli seguono il layout di tastiera impostato sul Mac."));
        }

        private void Processes()
        {
            string[] keep = { "explorer", "dwm", "csrss", "wininit", "winlogon", "services", "lsass", "smss", "fontdrvhost",
                "sihost", "ctfmon", "taskhostw", "runtimebroker", "shellexperiencehost", "startmenuexperiencehost",
                "searchhost", "searchapp", "audiodg", "svchost", "conhost", "pcoptimizer" };
            int session = Process.GetCurrentProcess().SessionId;
            var rows = new List<UIElement> { Ui.Note("I processi più pesanti. Chiudi solo quelli che riconosci."),
                Ui.Buttons(Ui.Button("Aggiorna", () => Show("Processi"), true)) };
            var list = Process.GetProcesses()
                .Where(p => p.SessionId == session && !keep.Contains(p.ProcessName.ToLower()))
                .OrderByDescending(p => p.WorkingSet64).Take(25);
            foreach (var process in list)
            {
                var current = process;
                rows.Add(Ui.Row(process.ProcessName, Metrics.Bytes(process.WorkingSet64), Ui.Button("Chiudi", () =>
                {
                    if (!Confirm("Chiudere " + current.ProcessName + "? I dati non salvati andranno persi.")) return;
                    string result = "Chiuso.";
                    try { current.Kill(); current.WaitForExit(2000); }
                    catch (Exception e) { result = e.Message; }
                    Show("Processi");
                    message.Text = result;
                }, true)));
            }
            Add("Chi sta usando la RAM", rows.ToArray());
        }

        private void Fluidity()
        {
            var rows = new List<UIElement> { Ui.Note("Ogni modifica si può annullare: il valore precedente viene salvato.") };
            foreach (var tweak in Tweak.All)
            {
                var current = tweak;
                rows.Add(Ui.Row(tweak.Title, tweak.Detail, Ui.Switch(tweak.Applied, on => current.Set(on))));
            }
            rows.Add(Ui.Buttons(
                Ui.Button("Attiva tutte", () => { Tweak.All.ForEach(t => t.Set(true)); Show("Fluidità"); }),
                Ui.Button("Ripristina tutto", () => { Tweak.All.ForEach(t => t.Set(false)); Show("Fluidità"); }, true)));
            Add("Effetti e gioco", rows.ToArray());
        }

        private void Cleaning()
        {
            var rows = new List<UIElement> { Ui.Note("I file vengono cancellati definitivamente.") };
            var sizes = new List<TextBlock>();
            foreach (var item in categories)
            {
                var current = item;
                var size = Ui.Label(item.Size > 0 ? Metrics.Bytes(item.Size) : "—", 12, Ui.TextDim);
                size.Margin = new Thickness(0, 0, 12, 0);
                size.VerticalAlignment = VerticalAlignment.Center;
                sizes.Add(size);
                var trailing = new StackPanel { Orientation = Orientation.Horizontal };
                trailing.Children.Add(size);
                trailing.Children.Add(Ui.Switch(item.Selected, on => current.Selected = on));
                rows.Add(Ui.Row(item.Title, item.Detail, trailing));
            }
            Func<Task> scan = async () =>
            {
                var result = await Task.Run(() => categories.Select(c => c.Measure()).ToList());
                for (int i = 0; i < categories.Count; i++)
                {
                    categories[i].Size = result[i];
                    sizes[i].Text = categories[i].RecycleBin ? "—" : Metrics.Bytes(result[i]);
                }
            };
            rows.Add(Ui.Buttons(
                Ui.Button("Analizza", async () => await scan(), true),
                Ui.Button("Pulisci selezionati", async () =>
                {
                    var selected = categories.Where(c => c.Selected).ToList();
                    if (selected.Count == 0 || !Confirm("Cancellare definitivamente: " + string.Join(", ", selected.Select(c => c.Title)) + "?")) return;
                    int failed = await Task.Run(() => selected.Sum(c => c.Clean()));
                    message.Text = failed == 0 ? "Pulizia completata." : "Pulizia finita, " + failed + " file in uso.";
                    await scan();
                })));
            Add("Pulizia disco", rows.ToArray());
            var first = scan();
        }

        private void StartupPage()
        {
            var rows = new List<UIElement> { Ui.Note("Programmi che partono con Windows per il tuo utente. Spegnerli è reversibile.") };
            foreach (var item in Startup.Items())
            {
                var name = item.Key;
                rows.Add(Ui.Row(name, "", Ui.Switch(item.Value, on => Startup.Set(name, on))));
            }
            rows.Add(Ui.Buttons(Ui.Button("Altre app all'avvio", () =>
                Process.Start(new ProcessStartInfo("ms-settings:startupapps") { UseShellExecute = true }), true)));
            Add("Avvio automatico", rows.ToArray());
        }

        public void Snapshot(string folder)
        {
            Directory.CreateDirectory(folder);
            Show();
            for (int i = 0; i < nav.Count; i++)
            {
                nav[i].IsChecked = true;
                Pump(1.5);
                var root = (FrameworkElement)Content;
                var image = new RenderTargetBitmap((int)root.ActualWidth, (int)root.ActualHeight, 96, 96, PixelFormats.Pbgra32);
                var visual = new DrawingVisual();
                using (var dc = visual.RenderOpen())
                {
                    var area = new Rect(0, 0, root.ActualWidth, root.ActualHeight);
                    dc.DrawRectangle(Ui.Background, null, area);
                    dc.DrawRectangle(new VisualBrush(root), null, area);
                }
                image.Render(visual);
                var png = new PngBitmapEncoder();
                png.Frames.Add(BitmapFrame.Create(image));
                using (var file = File.Create(Path.Combine(folder, i + ".png"))) png.Save(file);
            }
            Close();
        }

        private static void Pump(double seconds)
        {
            var frame = new DispatcherFrame();
            var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(seconds) };
            timer.Tick += (s, e) => { timer.Stop(); frame.Continue = false; };
            timer.Start();
            Dispatcher.PushFrame(frame);
        }
    }

    /// <summary>Barretta in alto al centro. I clic le passano attraverso.</summary>
    public sealed class Overlay : Window
    {
        private readonly TextBlock text = Ui.Label("", 12, Brushes.White, true);

        public static bool Automatic
        {
            get { return (Registry.GetValue(@"HKEY_CURRENT_USER\Software\PCOptimizer", "Overlay", 1) as int? ?? 1) == 1; }
            set { Registry.SetValue(@"HKEY_CURRENT_USER\Software\PCOptimizer", "Overlay", value ? 1 : 0); }
        }

        public Overlay()
        {
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            Topmost = true;
            ShowInTaskbar = false;
            ShowActivated = false;
            Width = 200;
            Height = 28;
            Left = (SystemParameters.PrimaryScreenWidth - Width) / 2;
            Top = 2;
            text.HorizontalAlignment = HorizontalAlignment.Center;
            text.VerticalAlignment = VerticalAlignment.Center;
            Content = new Border { CornerRadius = new CornerRadius(14), Background = Ui.Hex("#B3000000"), Child = text };
            SourceInitialized += (s, e) =>
            {
                var handle = new WindowInteropHelper(this).Handle;
                // trasparente ai clic, senza voce in Alt+Tab, non prende mai il fuoco
                Native.SetWindowLong(handle, -20, Native.GetWindowLong(handle, -20) | 0x20 | 0x80 | 0x08000000);
            };
        }

        public void Set(double cpu, double ram)
        {
            text.Text = "RAM " + (int)(ram * 100) + "%     CPU " + (int)(cpu * 100) + "%";
        }
    }
}
