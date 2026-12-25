using System;
using System.IO;
using System.Linq;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;

namespace PCOptimizer
{
    /// <summary>Riquadro di schermo ricevuto dal Mac.</summary>
    public sealed class Frame
    {
        public int X, Y, Width, Height, FullWidth, FullHeight;
        public byte[] Jpeg;

        public static Frame Parse(byte[] m)
        {
            if (m.Length < 13 || m[0] != (byte)'F') return null;
            Func<int, int> u16 = i => m[i] << 8 | m[i + 1];
            return new Frame
            {
                X = u16(1), Y = u16(3), Width = u16(5), Height = u16(7),
                FullWidth = u16(9), FullHeight = u16(11), Jpeg = m.Skip(13).ToArray()
            };
        }
    }

    /// <summary>Stesso protocollo di Sources/Remote.swift.</summary>
    public sealed class RemoteClient : IDisposable
    {
        private TcpClient tcp;
        private NetworkStream stream;
        private byte[] sendKey, sendMac, receiveKey, receiveMac;
        private ulong sent, received;
        private readonly object sending = new object();

        private static byte[] Join(params byte[][] parts)
        {
            var all = new MemoryStream();
            foreach (var p in parts) all.Write(p, 0, p.Length);
            return all.ToArray();
        }

        private static byte[] Hmac(byte[] key, params byte[][] parts)
        {
            using (var h = new HMACSHA256(key)) return h.ComputeHash(Join(parts));
        }

        private static byte[] Text(string s) { return Encoding.ASCII.GetBytes(s); }

        private static byte[] Random(int n)
        {
            var b = new byte[n];
            using (var r = RandomNumberGenerator.Create()) r.GetBytes(b);
            return b;
        }

        private static bool Same(byte[] a, byte[] b)
        {
            if (a.Length != b.Length) return false;
            int diff = 0;
            for (int i = 0; i < a.Length; i++) diff |= a[i] ^ b[i];
            return diff == 0;
        }

        private byte[] ReadExactly(int count)
        {
            var buffer = new byte[count];
            int done = 0;
            while (done < count)
            {
                int n = stream.Read(buffer, done, count - done);
                if (n <= 0) throw new IOException("Connessione chiusa dal Mac.");
                done += n;
            }
            return buffer;
        }

        public void Connect(string host, int port, string code)
        {
            code = new string(code.ToUpperInvariant().Where(char.IsLetterOrDigit).ToArray());
            tcp = new TcpClient();
            if (!tcp.ConnectAsync(host, port).Wait(6000)) throw new IOException("Il Mac non risponde.");
            tcp.NoDelay = true;
            tcp.ReceiveTimeout = 30000;
            tcp.SendTimeout = 10000;
            stream = tcp.GetStream();

            byte[] hello;
            try { hello = ReadExactly(20); }
            catch (IOException) { throw new IOException("Il Mac ha rifiutato: c'è già qualcuno collegato?"); }
            if (Encoding.ASCII.GetString(hello, 0, 4) != "MOR1") throw new IOException("Risposta non riconosciuta.");
            var serverNonce = hello.Skip(4).ToArray();
            var clientNonce = Random(16);
            byte[] master;
            using (var kdf = new Rfc2898DeriveBytes(code, serverNonce, 200000, HashAlgorithmName.SHA256))
                master = kdf.GetBytes(32);

            var proof = Join(clientNonce, Hmac(master, Text("client"), serverNonce, clientNonce));
            stream.Write(proof, 0, proof.Length);
            byte[] answer;
            try { answer = ReadExactly(32); }
            catch (IOException) { throw new IOException("Codice sbagliato."); }
            if (!Same(answer, Hmac(master, Text("server"), clientNonce, serverNonce)))
                throw new IOException("Il Mac non ha dimostrato di conoscere il codice.");

            sendKey = Hmac(master, Text("c2s-enc"), clientNonce);
            sendMac = Hmac(master, Text("c2s-mac"), clientNonce);
            receiveKey = Hmac(master, Text("s2c-enc"), clientNonce);
            receiveMac = Hmac(master, Text("s2c-mac"), clientNonce);
        }

        private static byte[] BigEndian(ulong value, int size)
        {
            var b = new byte[size];
            for (int i = 0; i < size; i++) b[size - 1 - i] = (byte)(value >> (8 * i));
            return b;
        }

        private static byte[] Crypt(bool encrypt, byte[] key, byte[] iv, byte[] data)
        {
            using (var aes = Aes.Create())
            using (var t = encrypt ? aes.CreateEncryptor(key, iv) : aes.CreateDecryptor(key, iv))
                return t.TransformFinalBlock(data, 0, data.Length);
        }

        public void Send(byte[] message)
        {
            lock (sending)
            {
                var iv = Random(16);
                var encrypted = Crypt(true, sendKey, iv, message);
                var mac = Hmac(sendMac, BigEndian(sent++, 8), iv, encrypted);
                var packet = Join(BigEndian((ulong)(16 + encrypted.Length + 32), 4), iv, encrypted, mac);
                stream.Write(packet, 0, packet.Length);
            }
        }

        public byte[] Receive()
        {
            var header = ReadExactly(4);
            int length = header[0] << 24 | header[1] << 16 | header[2] << 8 | header[3];
            if (length < 64 || length > 16 * 1024 * 1024) throw new IOException("Dati non validi.");
            var body = ReadExactly(length);
            var iv = body.Take(16).ToArray();
            var encrypted = body.Skip(16).Take(length - 48).ToArray();
            var mac = body.Skip(length - 32).ToArray();
            if (!Same(mac, Hmac(receiveMac, BigEndian(received++, 8), iv, encrypted)))
                throw new IOException("Dati alterati.");
            return Crypt(false, receiveKey, iv, encrypted);
        }

        public void RequestFrame(int quality, int maxWidth)
        {
            Send(new[] { (byte)'N', (byte)quality, (byte)(maxWidth >> 8), (byte)maxWidth });
        }

        public void Move(int x, int y)
        {
            Send(new[] { (byte)'M', (byte)(x >> 8), (byte)x, (byte)(y >> 8), (byte)y });
        }

        public void Button(int button, int x, int y, bool down)
        {
            Send(new[] { (byte)(down ? 'D' : 'U'), (byte)button, (byte)(x >> 8), (byte)x, (byte)(y >> 8), (byte)y });
        }

        public void Scroll(int delta)
        {
            Send(new[] { (byte)'W', (byte)(delta >> 8), (byte)delta });
        }

        public void Key(int scan, bool extended, bool down)
        {
            Send(new[] { (byte)'K', (byte)(down ? 1 : 0), (byte)(extended ? 1 : 0), (byte)(scan >> 8), (byte)scan });
        }

        public void Dispose()
        {
            if (tcp != null) tcp.Close();
        }
    }
}
