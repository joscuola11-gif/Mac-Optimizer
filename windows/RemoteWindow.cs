using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace PCOptimizer
{
    /// <summary>Mostra lo schermo del Mac e inoltra mouse e tastiera.</summary>
    public sealed class RemoteWindow : Window
    {
        private readonly RemoteClient client;
        private readonly Image screen = new Image { Stretch = Stretch.Uniform };
        private readonly TextBlock info = Ui.Label("", 12, Ui.TextDim);
        private readonly HashSet<int> held = new HashSet<int>(); // scan code, +0x100 se esteso
        private readonly DispatcherTimer mouseTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
        private WriteableBitmap bitmap;
        private Point? pending;
        private volatile bool closed;
        private volatile int quality = 60, maxWidth = 1280;
        private bool ctrlIsCommand = true;

        public RemoteWindow(RemoteClient connected, string address)
        {
            client = connected;
            Title = "Mac remoto — " + address;
            Width = 1280;
            Height = 800;
            Background = Brushes.Black;
            Resources.MergedDictionaries.Add(Ui.Resources);

            var bar = new StackPanel { Orientation = Orientation.Horizontal, Background = Ui.Sidebar };
            bar.Children.Add(Preset("Fluido", 45, 960, false));
            bar.Children.Add(Preset("Bilanciato", 60, 1280, true));
            bar.Children.Add(Preset("Nitido", 75, 1920, false));
            var swap = Ui.Switch(true, on => { ReleaseKeys(); ctrlIsCommand = on; });
            swap.Margin = new Thickness(16, 0, 8, 0);
            swap.Focusable = false;
            bar.Children.Add(swap);
            var swapText = Ui.Label("Ctrl = Cmd", 12);
            swapText.VerticalAlignment = VerticalAlignment.Center;
            bar.Children.Add(swapText);
            info.Margin = new Thickness(16, 0, 16, 0);
            info.VerticalAlignment = VerticalAlignment.Center;
            bar.Children.Add(info);
            var stop = Ui.Button("Disconnetti", Close, true);
            stop.Focusable = false;
            stop.Margin = new Thickness(4);
            bar.Children.Add(stop);

            var root = new DockPanel();
            DockPanel.SetDock(bar, Dock.Top);
            root.Children.Add(bar);
            root.Children.Add(new Border { Background = Brushes.Black, Child = screen });
            Content = root;

            screen.MouseMove += (s, e) => pending = e.GetPosition(screen);
            screen.MouseDown += (s, e) => Click(e, true);
            screen.MouseUp += (s, e) => Click(e, false);
            screen.MouseWheel += (s, e) => Safe(() => client.Scroll(e.Delta));
            mouseTimer.Tick += (s, e) => FlushMouse();
            mouseTimer.Start();
            ComponentDispatcher.ThreadPreprocessMessage += Keyboard_Message;
            Deactivated += (s, e) => ReleaseKeys();
            Closed += (s, e) =>
            {
                ReleaseKeys();
                closed = true;
                mouseTimer.Stop();
                ComponentDispatcher.ThreadPreprocessMessage -= Keyboard_Message;
                client.Dispose();
            };
            new Thread(ReadLoop) { IsBackground = true }.Start();
        }

        private Button Preset(string name, int q, int width, bool selected)
        {
            var button = Ui.Button(name, () => { }, !selected);
            button.Margin = new Thickness(4);
            button.Focusable = false;
            button.Click += (s, e) =>
            {
                quality = q;
                maxWidth = width;
                foreach (var child in ((StackPanel)button.Parent).Children)
                {
                    var other = child as Button;
                    if (other == null || (other.Content as string) == "Disconnetti") continue;
                    if (other == button) other.ClearValue(BackgroundProperty);
                    else other.Background = Ui.Line;
                }
            };
            return button;
        }

        private void Safe(Action send)
        {
            if (closed) return;
            try { send(); }
            catch (Exception e) when (e is IOException || e is ObjectDisposedException) { Lost(e.Message); }
        }

        private void Lost(string reason)
        {
            if (closed) return;
            closed = true;
            Dispatcher.BeginInvoke((Action)(() =>
            {
                Title = "Mac remoto — disconnesso";
                info.Foreground = Ui.Bad;
                info.Text = "Connessione persa: " + reason;
            }));
        }

        private void ReadLoop()
        {
            var clock = Stopwatch.StartNew();
            int frames = 0;
            long bytes = 0;
            try
            {
                client.RequestFrame(quality, maxWidth);
                while (!closed)
                {
                    var message = client.Receive();
                    client.RequestFrame(quality, maxWidth); // la prossima parte subito
                    bytes += message.Length;
                    var frame = Frame.Parse(message);
                    if (frame != null) { Draw(frame); frames++; }
                    else if (message.Length > 0 && message[0] == (byte)'E')
                    {
                        Dispatcher.Invoke(() => info.Text = "Il Mac non riesce a catturare lo schermo: controlla i permessi.");
                        Thread.Sleep(1000);
                    }
                    if (clock.ElapsedMilliseconds >= 1000)
                    {
                        var text = frames + " aggiornamenti/s · " + (bytes / 1024) + " KB/s";
                        Dispatcher.Invoke(() => info.Text = text);
                        frames = 0;
                        bytes = 0;
                        clock.Restart();
                    }
                }
            }
            catch (Exception e) { Lost(e.Message); }
        }

        private void Draw(Frame frame)
        {
            var decoded = BitmapFrame.Create(new MemoryStream(frame.Jpeg), BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            var converted = new FormatConvertedBitmap(decoded, PixelFormats.Bgr32, null, 0);
            int stride = converted.PixelWidth * 4;
            var pixels = new byte[stride * converted.PixelHeight];
            converted.CopyPixels(pixels, stride, 0);
            int width = converted.PixelWidth, height = converted.PixelHeight;
            // Invoke (non BeginInvoke): se il PC è lento non si accumulano immagini in coda.
            Dispatcher.Invoke(() =>
            {
                if (bitmap == null || bitmap.PixelWidth != frame.FullWidth || bitmap.PixelHeight != frame.FullHeight)
                {
                    bitmap = new WriteableBitmap(frame.FullWidth, frame.FullHeight, 96, 96, PixelFormats.Bgr32, null);
                    screen.Source = bitmap;
                }
                if (frame.X + width <= bitmap.PixelWidth && frame.Y + height <= bitmap.PixelHeight)
                    bitmap.WritePixels(new Int32Rect(frame.X, frame.Y, width, height), pixels, stride, 0);
            });
        }

        /// <summary>Posizione 0...65535 sullo schermo del Mac, tenendo conto delle bande nere.</summary>
        private bool Map(Point p, out int x, out int y)
        {
            x = y = 0;
            if (bitmap == null) return false;
            double scale = Math.Min(screen.ActualWidth / bitmap.PixelWidth, screen.ActualHeight / bitmap.PixelHeight);
            if (scale <= 0) return false;
            // Le coordinate sono relative all'angolo dell'immagine, che WPF ha già adattato e centrato.
            double w = bitmap.PixelWidth * scale, h = bitmap.PixelHeight * scale;
            x = (int)(Math.Max(0, Math.Min(1, p.X / w)) * 65535);
            y = (int)(Math.Max(0, Math.Min(1, p.Y / h)) * 65535);
            return true;
        }

        private void FlushMouse()
        {
            int x, y;
            if (pending == null || !Map(pending.Value, out x, out y)) return;
            pending = null;
            Safe(() => client.Move(x, y));
        }

        private void Click(MouseButtonEventArgs e, bool down)
        {
            int button = e.ChangedButton == MouseButton.Left ? 0 : (e.ChangedButton == MouseButton.Right ? 1 : 2);
            int x, y;
            if (!Map(e.GetPosition(screen), out x, out y)) return;
            pending = null;
            if (down) screen.CaptureMouse(); else screen.ReleaseMouseCapture();
            Safe(() => client.Button(button, x, y, down));
        }

        private void Keyboard_Message(ref MSG msg, ref bool handled)
        {
            bool down = msg.message == 0x100 || msg.message == 0x104;
            bool up = msg.message == 0x101 || msg.message == 0x105;
            if (!IsActive || (!down && !up)) return;
            long data = msg.lParam.ToInt64();
            int scan = (int)((data >> 16) & 0xFF);
            bool extended = ((data >> 24) & 1) != 0;
            handled = true;
            if (ctrlIsCommand)
            {
                if (scan == 0x1D) { scan = 0x5B; extended = true; }
                else if (scan == 0x5B && extended) { scan = 0x1D; extended = false; }
            }
            // AltGr arriva come Ctrl sinistro + Alt destro: il Ctrl finto va rilasciato.
            if (down && scan == 0x38 && extended)
            {
                int fake = ctrlIsCommand ? 0x15B : 0x1D;
                if (held.Remove(fake)) Safe(() => client.Key(fake & 0xFF, fake > 0xFF, false));
            }
            int id = scan | (extended ? 0x100 : 0);
            if (down) held.Add(id); else held.Remove(id);
            int code = scan;
            bool ext = extended;
            Safe(() => client.Key(code, ext, down));
        }

        private void ReleaseKeys()
        {
            foreach (var id in held) Safe(() => client.Key(id & 0xFF, id > 0xFF, false));
            held.Clear();
        }
    }
}
