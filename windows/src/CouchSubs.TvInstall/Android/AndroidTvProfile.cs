// SPDX-License-Identifier: AGPL-3.0-only

namespace CouchSubs.TvInstall.Android;

/// <summary>
/// Android TV'de APK'nın kurulacağı profil. <c>pm install</c> seçeneksiz bütün profillere kurar (AOSP: USER_ALL): kullanıcı
/// uygulamayı TV'nin ayarlarından kaldırınca yalnız o profilden kalkıyor, kopya öbür profillerde kalıyor, Play Store da başka
/// imzalı kopya durduğu için kuramıyordu (#1809, CS-XDRMVH). Artık yalnız TV'de açık profile kurulur (telefonlardaki
/// <c>AndroidTVProfile</c> / <c>AndroidTvInstaller.userOption</c> ile aynı).
/// </summary>
public static class AndroidTvProfile
{
    /// <summary>TV'nin ana profili (Android'de kullanıcı 0).</summary>
    public const string Main = "0";

    /// <summary>TV'de şu an açık olan profilin numarası (Android 7+; daha eskisinde komut yok).</summary>
    public const string CurrentCommand = "shell:am get-current-user";

    /// <summary><see cref="CurrentCommand"/> çıktısı yalnız bir sayıysa profil numarası, değilse null.</summary>
    public static string? Number(string output)
    {
        var value = output.Trim();
        return value.Length is >= 1 and <= 9 && value.All(char.IsAsciiDigit) ? value : null;
    }

    /// <summary>Kurulum komutunun profil seçeneği; profil bilinmiyorsa boş (bütün profiller).</summary>
    public static string Option(string? user) => user is null ? "" : $"--user {user} ";

    /// <summary>Profil seçenekli kurulumu TV anlamadı (ne "Success" ne "Failure") ya da o profile izin vermedi: seçeneksiz denenir.</summary>
    public static bool Refused(string output) =>
        AndroidTvInstaller.StreamInstallUnsupported(output) || output.Contains("INSTALL_FAILED_USER_RESTRICTED", StringComparison.Ordinal);

    /// <summary>TV'de şu an açık profil; sorulamıyorsa null.</summary>
    internal static async Task<string?> CurrentAsync(AdbConnection adb, CancellationToken cancellationToken)
    {
        try { return Number(await adb.RunAsync(CurrentCommand, cancellationToken: cancellationToken)); }
        catch (AndroidInstallException) { return null; }
    }
}
