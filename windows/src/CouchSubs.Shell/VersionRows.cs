// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core.LgTv;

namespace CouchSubs.Shell;

/// <summary>Ayarlar'daki sürüm satırlarının durumu. <see cref="Unknown"/>: durum yazılmaz, yalnız sürüm görünür.</summary>
public enum VersionState { Unknown, UpToDate, UpdateAvailable, NotInstalled }

/// <summary>"TV Uygulaması" satırının düğmesi (metinleri: Kur, Güncelle, Yeniden Kur).</summary>
public enum TvAppRowAction { None, Install, Update, Reinstall }

/// <summary>
/// Ayarlar › Cihazlar › TV kartındaki "TV Uygulaması" satırı: TV'deki sürüm, durumu ve yapılabilecek iş. Kurulumun kendisi
/// ve açtığı adımlar değişmez; satır yalnız bilineni gösterir.
/// </summary>
public sealed record TvAppRow(string? Version, VersionState State, TvAppRowAction Action)
{
    /// <param name="version">TV'nin bildirdiği ya da bu bilgisayarın kurduğu sürüm; bilinmiyorsa null.</param>
    /// <param name="outdated">Bağlı TV uygulaması eski (<see cref="AppController.TvAppOutdated"/>).</param>
    /// <param name="bundled">Bu bilgisayardaki TV paketinin sürümü.</param>
    /// <param name="missing">TV'de uygulamanın olmadığı görüldü.</param>
    /// <param name="canInstall">Bu bilgisayar bu TV'ye kurabilir ve süren kurulum yok.</param>
    /// <param name="canReinstall">Uygulama "hazır" görünüyor ama bağlı değil (<see cref="AppController.CanReinstallTvApp"/>).</param>
    public static TvAppRow Of(string? version, TvAppOutdated? outdated, string? bundled, bool missing, bool canInstall, bool canReinstall)
    {
        // Play'den kurulan uygulama TV'deki Play Store'dan güncellenir: düğme yok, durum satırı bunu söyler.
        if (outdated is not null)
            return new(outdated.Installed, VersionState.UpdateAvailable, outdated.FromPlay || !canInstall ? TvAppRowAction.None : TvAppRowAction.Update);
        if (version is not { Length: > 0 })
            return new(null, missing ? VersionState.NotInstalled : VersionState.Unknown, canInstall ? TvAppRowAction.Install : TvAppRowAction.None);
        if (bundled is not { Length: > 0 }) return new(version, VersionState.Unknown, TvAppRowAction.None);
        return DevModeInstaller.IsNewer(bundled, version)
            ? new(version, VersionState.UpdateAvailable, canInstall ? TvAppRowAction.Update : TvAppRowAction.None)
            : new(version, VersionState.UpToDate, canInstall && canReinstall ? TvAppRowAction.Reinstall : TvAppRowAction.None);
    }
}
