// SPDX-License-Identifier: AGPL-3.0-only

namespace CouchSubs.Core.LgTv;

/// <summary>Android TV'deki CouchSubs TV'nin kaynağı.</summary>
public enum TvAppSource { Play, Adb, Unknown }

/// <summary>Bu bilgisayarın TV kaydında kopya için bilinenler: Play kopyası mı (null: bilinmiyor) ve son bilinen sürümü.</summary>
public sealed record KnownTvApp(bool? FromPlay, string? Version);

/// <summary>
/// Android TV uygulamasının kaynağı ve güncelleme önerisi (#1809, CS-XDRMVH). TV'nin Play Store'undan kurulan kopyanın
/// güncellemesi yalnız mağazadan gelir, mağazadaki sürüm bu bilgisayardaki paketten haftalarca geride kalabilir: "güncelleyin"
/// denince TV'de yalnız "Aç" ve "Kaldır" çıkıyordu. Bu yüzden mağaza kopyası için öneri, kopya ancak
/// <see cref="MinPlayVersion"/>'dan eskiyse çıkar.
/// </summary>
/// <remarks>
/// TV 0.9.149'dan beri Play kopyası akışta <c>store=play</c> bildirir. Mağazaya ondan önce yalnız
/// <see cref="UnmarkedPlayVersions"/> çıktı; bu iki sürümde kaynak, bu bilgisayarın kaydından ya da TV'deki kopyanın imzasından
/// anlaşılır, yoksa bilinmiyordur ve öneri çıkmaz. Kaynağını bildirmeyen başka her sürüm telefondan ya da bilgisayardan hata
/// ayıklamayla (ADB) kurulmuştur. Mac/iPhone <c>TVAppSource</c>, Android <c>TvAppSource</c> ile aynı; ortak deneme dosyası
/// tv-app-source.json.
/// </remarks>
public static class TvAppSources
{
    /// <summary>
    /// Desteklenen en eski mağaza sürümü: bu sürümün kullandığı sunucu yolları ve olayları bugün de aynı (sonraki sürümler yalnız
    /// alan ekledi). TV ile bu bilgisayar arasındaki bir değişiklik eski TV uygulamasını bozarsa artırılır; kurucudaki
    /// <c>AndroidTvInstaller.MinPlayVersion</c> ile birlikte.
    /// </summary>
    public const string MinPlayVersion = "0.9.140";

    /// <summary>Mağazaya gönderilmiş, kaynağını bildirmeyen sürümler.</summary>
    public static readonly IReadOnlySet<string> UnmarkedPlayVersions = new HashSet<string> { "0.9.140", "0.9.148" };

    /// <summary>Kopyanın kaynağı. <paramref name="evidence"/>: TV'nin bildirdiği <c>store=play</c> ya da kopyanın okunan imzası
    /// (true: Play, false: bizim anahtarımız, null: yok).</summary>
    public static TvAppSource Of(string version, bool? evidence, KnownTvApp? known = null)
    {
        if (evidence is { } play) return play ? TvAppSource.Play : TvAppSource.Adb;
        if (!UnmarkedPlayVersions.Contains(version)) return TvAppSource.Adb;
        return known?.FromPlay switch
        {
            true => TvAppSource.Play,
            // Bu bilgisayar daha yeni bir sürüm kurmuştu; TV eskisini bildiriyorsa kopya kaldırılıp mağazadan kurulmuştur.
            false => IsNewer(known.Version ?? "", version) ? TvAppSource.Play : TvAppSource.Adb,
            null => TvAppSource.Unknown,
        };
    }

    /// <summary>Mağaza kopyası bu bilgisayarla çalışmayacak kadar eski mi.</summary>
    public static bool IsPlayCopyTooOld(string version) => version.Length == 0 || IsNewer(MinPlayVersion, version);

    /// <summary>TV'deki sürüm için güncelleme önerilsin mi (<paramref name="bundled"/>: bu bilgisayardaki paketin sürümü).</summary>
    public static bool SuggestsUpdate(string version, string bundled, TvAppSource source) =>
        SubtitleServer.IsTvAppOutdated(version, bundled) && (source == TvAppSource.Adb || IsPlayCopyTooOld(version));

    /// <summary>
    /// TV'ye <c>link</c> olayıyla bildirilecek paket sürümü (boş: bildirilmez). TV uygulaması kendisinden yenisini görünce
    /// panelinde "TV uygulaması eski" yazıyor; öneri çıkmayacak Android TV kopyasına bildirilmez.
    /// </summary>
    public static string LatestFor(TvAppPlatform? platform, string version, bool reportsPlay, string bundled, KnownTvApp? known)
    {
        if (platform != TvAppPlatform.Android || !SubtitleServer.IsTvAppOutdated(version, bundled)) return bundled;
        return SuggestsUpdate(version, bundled, Of(version, reportsPlay ? true : null, known)) ? bundled : "";
    }

    /// <summary>Günlük satırı: TV'de çalışan sürüm, kaynağı, bu bilgisayardaki paket ve önerinin neden çıktığı ya da çıkmadığı.</summary>
    public static string LogLine(string version, string bundled, TvAppSource source)
    {
        var suggests = SuggestsUpdate(version, bundled, source);
        var reason = bundled.Length == 0 ? "paket sürümü bilinmiyor"
            : !SubtitleServer.IsTvAppOutdated(version, bundled) ? "güncel"
            : source == TvAppSource.Adb ? "paket daha yeni"
            : suggests ? $"mağaza kopyası desteklenen en eski sürümden, {MinPlayVersion}, eski"
            : $"mağaza kopyası desteklenen en eski sürümden, {MinPlayVersion}, eski değil; güncellemesi mağazadan kendiliğinden gelir";
        return $"TV uygulaması {(version.Length == 0 ? "< 0.9.69" : version)} (kaynak: {Label(source)}), "
            + $"paket {(bundled.Length == 0 ? "?" : bundled)}: güncelleme {(suggests ? "önerildi" : "önerilmedi")} ({reason})";
    }

    private static string Label(TvAppSource source) => source switch
    {
        TvAppSource.Play => "Google Play",
        TvAppSource.Adb => "hata ayıklama/ADB",
        _ => "bilinmiyor, Google Play kopyası olabilir",
    };

    private static bool IsNewer(string version, string than) => version.Length > 0 && SubtitleServer.IsTvAppOutdated(than, version);
}
