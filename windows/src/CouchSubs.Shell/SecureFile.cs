// SPDX-License-Identifier: AGPL-3.0-only

using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace CouchSubs.Shell;

/// <summary>
/// Şifreli anahtar dosyasını (secure.dat: PSN ve Microsoft girişleri, PS5 ve TV anahtarları, çeviri anahtarları) güvenle
/// okur ve yazar. Bozuk ya da çözülemeyen dosya boş sayılıyordu; ardından gelen ilk kayıt bütün girişlerin üstüne yalnız o
/// anahtarı yazıyordu. Ayar dosyasındaki korumanın (<see cref="SettingsFile"/>) aynısı:
/// <list type="bullet">
/// <item>Kayıt atomiktir (geçici dosya, diske indirme, yer değiştirme) ve aynı içerik <c>.bak</c>'a da yazılır: yedek her
/// zaman günceldir, silinen bir giriş yedekte kalmaz.</item>
/// <item>Dosya bozuksa <c>.bak</c>'tan kurtarılır; bozuk dosya silinmez, <c>secure.bozuk-&lt;tarih&gt;.dat</c> olarak
/// yana alınır. Yana alınamıyorsa üstüne yazılmaz.</item>
/// <item>Dosya kilitliyse (antivirüs, eşitleme) okuma kısa aralarla yeniden denenir; kilit sürerse ve yedek yoksa kayıt
/// istisna fırlatır, var olan girişler ezilmez.</item>
/// </list>
/// Şifreleme dışarıdan verilir (uygulamada DPAPI, testte düz bayt).
/// </summary>
public sealed class SecureFile(string path, Func<byte[], byte[]> protect, Func<byte[], byte[]> unprotect, Action<string>? log = null)
{
    private enum MainFile { Missing, Good, Corrupt, Locked }

    /// <summary>Başarısız okumadan sonra bir sonraki denemeden önce çağrılır (testler kilidi burada bırakır).</summary>
    internal Action<int> BeforeRetry { get; init; } = _ => Thread.Sleep(SettingsFile.ReadRetryDelay);

    private readonly object gate = new();
    private readonly HashSet<string> logged = [];
    /// <summary>
    /// Kilitli dosyada kaç kez denenir. Açılışta onlarca anahtar okunur; bir okuma boşuna beklediyse sonrakiler beklemez.
    /// </summary>
    private int attempts = SettingsFile.ReadAttempts;

    public string BackupPath => path + ".bak";

    public T? Load<T>(string key)
    {
        lock (gate)
        {
            var node = Read(out _, out _)[key];
            if (node is null) return default;
            try { return node.Deserialize<T>(); } catch (JsonException) { return default; }
        }
    }

    /// <exception cref="IOException">Yazılamadı ya da var olan dosya okunamadığı için üstüne yazılmadı.</exception>
    /// <exception cref="UnauthorizedAccessException">Yazma izni yok.</exception>
    public void Save<T>(string key, T value)
    {
        lock (gate)
        {
            var all = ReadForWrite();
            all[key] = JsonSerializer.SerializeToNode(value);
            Write(all);
        }
    }

    /// <inheritdoc cref="Save{T}" path="/exception"/>
    public void Remove(string key)
    {
        lock (gate)
        {
            if (!Read(out _, out _).ContainsKey(key)) return;
            var all = ReadForWrite();
            if (all.Remove(key)) Write(all);
        }
    }

    /// <summary>Üstüne yazılacak içerik; var olan girişler görülemiyorsa istisna fırlatır.</summary>
    private JsonObject ReadForWrite()
    {
        var all = Read(out var main, out var complete);
        if (complete) return all;
        if (main == MainFile.Locked) throw new IOException("Anahtar dosyası açılamıyor; var olan girişler silinmesin diye yazılmadı");
        // Bozuk dosya ve yedek yok: girişler yeniden yapılacak ama eski dosya yanda kalır.
        if (SetAside() is null) throw new IOException("Bozuk anahtar dosyası yana alınamadı; üstüne yazılmadı");
        return all;
    }

    /// <param name="main">Asıl dosyanın durumu.</param>
    /// <param name="complete">Var olan girişlerin tamamı elde (dosyadan ya da yedekten); false ise üstüne yazmak giriş siler.</param>
    private JsonObject Read(out MainFile main, out bool complete)
    {
        string problem;
        try
        {
            var bytes = ReadWithRetry(path);
            var all = Decode(bytes);
            main = MainFile.Good;
            complete = true;
            // Yedeksiz eski kurulum: ilk sağlam okumada yedek oluşur.
            if (!File.Exists(BackupPath)) WriteBackup(bytes);
            return all;
        }
        catch (Exception error) when (error is FileNotFoundException or DirectoryNotFoundException)
        {
            main = MainFile.Missing;
            problem = "dosya yok";
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            main = MainFile.Locked;
            problem = $"dosya açılamadı ({error.GetType().Name})";
        }
        catch (Exception error) when (error is CryptographicException or JsonException)
        {
            main = MainFile.Corrupt;
            problem = $"dosya bozuk ya da çözülemiyor ({error.GetType().Name})";
        }

        if (FromBackup() is { } backup)
        {
            complete = true;
            Log($"Anahtar dosyası okunamadı, yedekten yüklendi: {problem}");
            if (main == MainFile.Missing || main == MainFile.Corrupt && SetAside() is not null) Restore(backup.Bytes);
            return backup.All;
        }
        complete = main == MainFile.Missing;
        if (!complete) Log($"Anahtar dosyası okunamadı, yedek yok, girişler boş sayıldı: {problem}");
        return [];
    }

    private JsonObject Decode(byte[] bytes)
    {
        // Elektrik kesilince boş ya da NUL dolu kalan dosya da bozuk sayılır.
        if (bytes.Length == 0) throw new CryptographicException("Dosya boş");
        return JsonNode.Parse(unprotect(bytes)) as JsonObject ?? throw new JsonException("Nesne değil");
    }

    private (JsonObject All, byte[] Bytes)? FromBackup()
    {
        try
        {
            var bytes = ReadWithRetry(BackupPath);
            return (Decode(bytes), bytes);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or CryptographicException or JsonException)
        {
            return null;
        }
    }

    private byte[] ReadWithRetry(string file)
    {
        for (var attempt = 1; ; attempt++)
        {
            try
            {
                var bytes = File.ReadAllBytes(file);
                attempts = SettingsFile.ReadAttempts;
                return bytes;
            }
            catch (IOException error) when (error is not FileNotFoundException and not DirectoryNotFoundException)
            {
                if (attempt >= attempts)
                {
                    attempts = 1;
                    throw;
                }
                BeforeRetry(attempt);
            }
        }
    }

    private void Write(JsonObject all)
    {
        if (Path.GetDirectoryName(Path.GetFullPath(path)) is { Length: > 0 } folder) Directory.CreateDirectory(folder);
        var bytes = protect(Encoding.UTF8.GetBytes(all.ToJsonString()));
        WriteAtomic(path, bytes);
        WriteBackup(bytes);
    }

    /// <summary>Yedek yazılamasa da kayıt yapılmış sayılır; bir sonraki kayıtta yeniden yazılır.</summary>
    private void WriteBackup(byte[] bytes)
    {
        try
        {
            WriteAtomic(BackupPath, bytes);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            Log($"Anahtar dosyasının yedeği yazılamadı ({error.GetType().Name})");
        }
    }

    /// <summary>Yedekten okunan içeriği asıl dosyaya geri yazar; olmazsa okuma yedekten sürer.</summary>
    private void Restore(byte[] bytes)
    {
        try
        {
            WriteAtomic(path, bytes);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            Log($"Anahtar dosyası yedekten geri yazılamadı ({error.GetType().Name})");
        }
    }

    private static void WriteAtomic(string file, byte[] bytes)
    {
        var temporary = file + ".tmp";
        try
        {
            using (var stream = new FileStream(temporary, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                stream.Write(bytes);
                stream.Flush(flushToDisk: true);
            }
            File.Move(temporary, file, overwrite: true);
        }
        catch
        {
            try { File.Delete(temporary); } catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
            throw;
        }
    }

    /// <summary>Bozuk dosyayı <c>secure.bozuk-&lt;tarih&gt;.dat</c> olarak kopyalar; kopyalanamazsa null.</summary>
    private string? SetAside()
    {
        var folder = Path.GetDirectoryName(Path.GetFullPath(path)) ?? ".";
        var (stem, extension) = (Path.GetFileNameWithoutExtension(path), Path.GetExtension(path));
        var stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
        var target = Path.Combine(folder, $"{stem}.bozuk-{stamp}{extension}");
        for (var n = 2; File.Exists(target); n++) target = Path.Combine(folder, $"{stem}.bozuk-{stamp}-{n}{extension}");
        try
        {
            File.Copy(path, target);
            return target;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    /// <summary>Aynı satır bir kez yazılır: açılışta her anahtar için dosya yeniden okunur.</summary>
    private void Log(string line)
    {
        if (!logged.Add(line)) return;
        try { log?.Invoke(line); } catch (Exception) { /* günlük yazılamasa da girişler yüklenir */ }
    }
}
