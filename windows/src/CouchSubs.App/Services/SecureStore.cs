// SPDX-License-Identifier: AGPL-3.0-only

using System.IO;
using System.Security.Cryptography;
using System.Text;
using CouchSubs.Core;
using CouchSubs.Shell;

namespace CouchSubs.App.Services;

/// <summary>
/// Hesap kimliği, PS5 anahtarları ve TV anahtarı. Windows'un veri koruması (DPAPI, yalnız bu kullanıcı)
/// ile şifrelenmiş tek bir dosyada tutulur; atomik kayıt, yedek ve bozuk dosyada kurtarma <see cref="SecureFile"/>'da.
/// </summary>
public sealed class SecureStore(string path)
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("couchsubs-secure-store");

    private readonly SecureFile file = new(path,
        plain => ProtectedData.Protect(plain, Entropy, DataProtectionScope.CurrentUser),
        cipher => ProtectedData.Unprotect(cipher, Entropy, DataProtectionScope.CurrentUser),
        line =>
        {
            StartupGuard.Log(line, null);
            SubtitleLog.Write(line);
        });

    public static SecureStore Default { get; } = new(Path.Combine(AppPaths.Data, "secure.dat"));

    public void Save<T>(string key, T value) => file.Save(key, value);
    public T? Load<T>(string key) => file.Load<T>(key);
    public void Remove(string key) => file.Remove(key);
}

/// <summary>Uygulamanın kullanıcıya özel klasörü (%LOCALAPPDATA%\CouchSubs).</summary>
public static class AppPaths
{
    public static string Data { get; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CouchSubs");
    public static string Models { get; } = Path.Combine(Data, "models");
    /// <summary>Kalıcı çeviri önbellekleri (motor ve dil çifti başına bir dosya).</summary>
    public static string Translations { get; } = Path.Combine(Data, "translations");
}
