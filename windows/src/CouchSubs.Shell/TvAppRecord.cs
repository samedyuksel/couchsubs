// SPDX-License-Identifier: AGPL-3.0-only
using CouchSubs.Core;
using CouchSubs.Core.LgTv;

namespace CouchSubs.Shell;

/// <summary>
/// Android TV uygulamasının bu bilgisayardaki kaydı: son bilinen sürümü ve kaynağı (TV'nin Play Store'u mu, bu bilgisayarın
/// kurduğu APK mı). Mağaza kopyası için "güncelleyin" denmez (#1809; kural <see cref="TvAppSources"/>). Kaynak kaydı yoksa sürümü
/// bu bilgisayar kurmuştur (kaynak yazılmadan önceki sürümler yalnız kendi kurduğunu yazıyordu). Mac <c>TVAppRecord</c> ile aynı.
/// </summary>
internal sealed class TvAppRecord(IAppStore store)
{
    private string? lastLine;

    /// <summary>Kayıt; TV uygulaması hiç kurulmadıysa/bildirilmediyse null.</summary>
    public KnownTvApp? Known => store.Load<string>(StoreKeys.TvAppVersion) is { Length: > 0 } version
        ? new KnownTvApp(store.Load<bool>(StoreKeys.TvAppFromPlay), version) : null;

    private void Save(string version, bool fromPlay)
    {
        store.Save(StoreKeys.TvAppVersion, version);
        store.Save(StoreKeys.TvAppFromPlay, fromPlay);
    }

    /// <summary>Kurulum ya da denetim bitti. Kurucu, paketten eski bir sürümü yalnız dokunmadığı mağaza kopyasında döndürür.</summary>
    public void SaveInstalled(string version, string bundled) => Save(version, SubtitleServer.IsTvAppOutdated(version, bundled));

    /// <summary>Kayıttaki kopya bu paketle kurulmalı/güncellenmeli mi.</summary>
    public bool NeedsInstall(string bundled) => Known is not { } known
        || TvAppSources.SuggestsUpdate(known.Version ?? "", bundled, known.FromPlay == true ? TvAppSource.Play : TvAppSource.Adb);

    /// <summary>TV uygulaması bağlanıp sürümünü bildirdi: kaynağı bulunur, kayıt düzeltilir, karar günlüğe bir kez yazılır.</summary>
    public TvAppSource Report(string version, bool fromPlay, string bundled)
    {
        var known = Known;
        var source = TvAppSources.Of(version, fromPlay ? true : null, known);
        if (source == TvAppSource.Play && version.Length > 0 && (known?.FromPlay != true || known.Version != version)) Save(version, true);
        // Mağaza kopyasının yerine telefondan ya da bilgisayardan kurulan kopya geçmiş.
        if (source == TvAppSource.Adb && known?.FromPlay == true)
        {
            if (version.Length > 0) Save(version, false);
            else store.Remove(StoreKeys.TvAppVersion);
        }
        var line = TvAppSources.LogLine(version, bundled, source);
        if (line != lastLine) SubtitleLog.Write(line);
        lastLine = line;
        return source;
    }
}
