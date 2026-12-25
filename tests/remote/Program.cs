using System;
using System.Threading;
using PCOptimizer;

// Verifica il client Windows contro il server Swift acceso con --remote-test.
int failed = 0;
void Check(bool ok, string name)
{
    Console.WriteLine((ok ? "OK    " : "ERRORE ") + name);
    if (!ok) failed++;
}

using (var client = new RemoteClient())
{
    client.Connect("127.0.0.1", 5959, "test-test");
    Check(true, "accesso con il codice giusto");

    client.RequestFrame(60, 1280);
    var first = client.Receive();
    var frame = Frame.Parse(first);
    Check(frame != null || first[0] == (byte)'E', "prima immagine (tipo " + (char)first[0] + ")");
    if (frame != null)
    {
        Console.WriteLine($"      {frame.FullWidth}x{frame.FullHeight}, riquadro {frame.Width}x{frame.Height}, {frame.Jpeg.Length} byte");
        Check(frame.Width == frame.FullWidth && frame.Height == frame.FullHeight, "la prima immagine è intera");
        Check(frame.Jpeg.Length > 100 && frame.Jpeg[0] == 0xFF && frame.Jpeg[1] == 0xD8, "è un JPEG");
    }

    client.Move(30000, 30000);
    client.Button(0, 30000, 30000, true);
    client.Button(0, 30000, 30000, false);
    client.Scroll(-120);
    client.Key(0x1E, false, true);
    client.Key(0x1E, false, false);
    for (int i = 0; i < 20; i++)
    {
        client.RequestFrame(60, 1280);
        var reply = client.Receive();
        if (reply[0] != 'F' && reply[0] != 'S' && reply[0] != 'E') { Check(false, "risposta inattesa"); break; }
    }
    Check(true, "mouse, tastiera e 20 richieste di fila");
}

Thread.Sleep(1000);
for (int attempt = 1; attempt <= 5; attempt++)
{
    try
    {
        using var wrong = new RemoteClient();
        wrong.Connect("127.0.0.1", 5959, "AAAAAAAA");
        Check(false, "codice sbagliato accettato");
    }
    catch (Exception e) { Check(e.Message.Contains("sbagliato") || e.InnerException != null, $"codice sbagliato rifiutato ({attempt})"); }
    Thread.Sleep(1000);
}

try
{
    using var late = new RemoteClient();
    late.Connect("127.0.0.1", 5959, "TESTTEST");
    Check(false, "dopo 5 errori doveva essere spento");
}
catch (Exception) { Check(true, "spento dopo 5 codici sbagliati"); }

return failed == 0 ? 0 : 1;
