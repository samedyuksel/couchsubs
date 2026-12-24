// SPDX-License-Identifier: AGPL-3.0-only

using System.Security.Cryptography;
using System.Text;
using CouchSubs.Shell;

namespace CouchSubs.Shell.Tests;

/// <summary>
/// secure.dat'ın güvenli okunup yazılması: bozuk ya da kilitli dosyadan sonraki ilk kayıt PSN, Microsoft, PS5 ve TV
/// girişlerini silmemeli. Şifreleme yerine baytlar ters çevrilir; başlığı tutmayan dosya DPAPI gibi çözülemez.
/// </summary>
public sealed class SecureFileTests : IDisposable
{
    private readonly string folder = Directory.CreateTempSubdirectory("couchsubs-anahtar-").FullName;
    private readonly List<string> log = [];
    private string Path => System.IO.Path.Combine(folder, "secure.dat");
    private string[] Aside => Directory.GetFiles(folder, "secure.bozuk-*.dat");

    private SecureFile Store() => new(Path, Protect, Unprotect, log.Add) { BeforeRetry = _ => { } };

    private static byte[] Protect(byte[] plain) => [0x42, .. plain.Reverse()];
    private static byte[] Unprotect(byte[] cipher) =>
        cipher[0] == 0x42 ? [.. cipher.Skip(1).Reverse()] : throw new CryptographicException("çözülemedi");

    public void Dispose() => Directory.Delete(folder, recursive: true);

    private FileStream Lock(string file) => new(file, FileMode.Open, FileAccess.ReadWrite, FileShare.None);

    [Fact]
    public void SaveLoadAndRemoveRoundTrip()
    {
        Store().Save("psn", "hesap");
        Store().Save("tv", 7);
        Assert.Equal("hesap", Store().Load<string>("psn"));
        Assert.Equal(7, Store().Load<int>("tv"));
        Store().Remove("psn");
        Assert.Null(Store().Load<string>("psn"));
        Assert.Equal(7, Store().Load<int>("tv"));
        Assert.Empty(Directory.GetFiles(folder, "*.tmp"));
        Assert.Empty(log);
        Assert.DoesNotContain("hesap", Encoding.UTF8.GetString(File.ReadAllBytes(Path)));
    }

    [Theory]
    [InlineData("")]
    [InlineData("\0\0\0\0\0\0")]
    [InlineData("çöp")]
    [InlineData("B{")]   // çözülür ama JSON değil
    public void CorruptFileIsRecoveredFromBackupAndNextSaveKeepsEveryLogin(string corrupt)
    {
        Store().Save("psn", "hesap");
        Store().Save("xbox", "oturum");
        File.WriteAllText(Path, corrupt);

        var store = Store();
        Assert.Equal("hesap", store.Load<string>("psn"));
        store.Save("tv", "anahtar");

        var again = Store();
        Assert.Equal("hesap", again.Load<string>("psn"));
        Assert.Equal("oturum", again.Load<string>("xbox"));
        Assert.Equal("anahtar", again.Load<string>("tv"));
        Assert.Equal(corrupt, File.ReadAllText(Assert.Single(Aside)));
        Assert.Contains("yedekten yüklendi", Assert.Single(log));
    }

    [Fact]
    public void CorruptFileWithoutBackupIsKeptAsideBeforeItIsOverwritten()
    {
        File.WriteAllText(Path, "çöp");
        var store = Store();
        Assert.Null(store.Load<string>("psn"));
        Assert.Null(store.Load<string>("tv"));
        // Yalnız okumak dosyaya dokunmaz: geçici bir çözme hatası bir sonraki açılışta düzelebilir.
        Assert.Equal("çöp", File.ReadAllText(Path));
        Assert.Empty(Aside);
        Assert.Contains("yedek yok", Assert.Single(log));

        store.Save("psn", "yeni");

        Assert.Equal("yeni", Store().Load<string>("psn"));
        Assert.Equal("çöp", File.ReadAllText(Assert.Single(Aside)));
    }

    [Fact]
    public void BackupIsAlwaysCurrentSoARemovedLoginDoesNotComeBack()
    {
        var store = Store();
        store.Save("psn", "hesap");
        store.Save("tv", "anahtar");
        store.Remove("psn");
        File.WriteAllText(Path, "çöp");
        Assert.Null(Store().Load<string>("psn"));
        Assert.Equal("anahtar", Store().Load<string>("tv"));
    }

    [Fact]
    public void OldInstallWithoutBackupGetsOneOnFirstRead()
    {
        Store().Save("psn", "hesap");
        File.Delete(Path + ".bak");
        Assert.Equal("hesap", Store().Load<string>("psn"));
        File.WriteAllText(Path, "çöp");
        Assert.Equal("hesap", Store().Load<string>("psn"));
    }

    [Fact]
    public void BrieflyLockedFileIsRetried()
    {
        Store().Save("psn", "hesap");
        File.Delete(Path + ".bak");
        var holder = Lock(Path);
        var retries = new List<int>();
        var store = new SecureFile(Path, Protect, Unprotect, log.Add)
        {
            BeforeRetry = attempt =>
            {
                retries.Add(attempt);
                holder.Dispose();
            },
        };
        Assert.Equal("hesap", store.Load<string>("psn"));
        Assert.Equal([1], retries);
        Assert.Empty(log);
    }

    [Fact]
    public void FileLockedThroughoutIsNeverOverwritten()
    {
        Store().Save("psn", "hesap");
        File.Delete(Path + ".bak");
        var retries = 0;
        var store = new SecureFile(Path, Protect, Unprotect, log.Add) { BeforeRetry = _ => retries++ };
        using (Lock(Path))
        {
            Assert.Null(store.Load<string>("psn"));
            var waited = retries;
            // İlk okuma boşuna beklediyse sonraki okumalar açılışı yeniden bekletmez.
            Assert.Null(store.Load<string>("tv"));
            Assert.Equal(waited, retries);
            Assert.ThrowsAny<IOException>(() => store.Save("tv", "anahtar"));
        }
        // Kilit kalkınca eski girişler yerinde ve kayıt yapılır.
        store.Save("tv", "anahtar");
        Assert.Equal("hesap", Store().Load<string>("psn"));
        Assert.Equal("anahtar", Store().Load<string>("tv"));
        Assert.Empty(Aside);
    }

    [Fact]
    public void LockedFileIsReadFromBackup()
    {
        Store().Save("psn", "hesap");
        using (Lock(Path)) Assert.Equal("hesap", Store().Load<string>("psn"));
        Assert.Contains("yedekten yüklendi", Assert.Single(log));
    }

    [Fact]
    public void MissingFileIsFirstLaunch()
    {
        Assert.Null(Store().Load<string>("psn"));
        Store().Remove("psn");
        Assert.Empty(log);
        Assert.Empty(Directory.GetFiles(folder));
    }
}
